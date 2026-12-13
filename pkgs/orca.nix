# Orca（stablyai/orca、複数 coding agent を並行運用する Electron 製 IDE）の digest 固定パッケージ。
#
# nixpkgs には未収録。GNOME のスクリーンリーダ Orca とは別製品であり、upstream も実行ファイル名に
# orca-ide を用いて衝突を避けている。本パッケージも bin/orca-ide のみを提供する。
#
# 公式 GitHub Releases の deb を SHA256 digest 固定で取得し、展開物を autoPatchelfHook で
# パッチする。AppImage + appimageTools（buildFHSEnv）を採用しない理由は次の 3 点である。
#   - bwrap 内の /etc は選択した項目のみが見えるため、Orca 上で起動する agent から
#     /etc/codex/config.toml 等の system 層 telemetry 設定が見えなくなる。
#   - /etc/orca/managed-policy.json を bind しても user namespace 内では所有者が root に
#     見えず、Orca が fail-closed で起動を止める。
#   - AppImage 版は自己更新が有効になる。deb 版は dpkg の管理下にない場合に
#     externally managed と判定され、更新のダウンロードとインストールを行わない。
#
# resources/orcad-template は SSH 先・ローカル daemon へ配布する payload であり、
# orcad-template.json が各ファイルの SHA256 を固定している。patchelf・strip・
# patchShebangs で書き換えると検証に失敗するため、改変しない（NixOS 上での直接実行は
# modules/nixos/base.nix の nix-ld が担う）。arm64・musl 向けの同梱物も同様に対象外とする。
#
# telemetry は起動 wrapper で DO_NOT_TRACK と ORCA_TELEMETRY_DISABLED を強制し、
# modules/nixos/telemetry.nix の /etc/orca/managed-policy.json でも無効化する。
#   https://github.com/stablyai/orca/blob/v1.4.290/docs/site/content/docs/telemetry.mdx
#   https://github.com/stablyai/orca/blob/v1.4.290/docs/site/content/docs/managed-configuration.mdx
#
# 更新元（公開後 7 日以上経過した版を選ぶ。公開日は同じ release の latest-linux.yml の
# releaseDate で確認し、同ファイルの sha512 と取得物の digest を照合する）:
#   https://github.com/stablyai/orca/releases/tag/v1.4.290
{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  wrapGAppsHook3,
  makeWrapper,
  dpkg,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  cairo,
  cups,
  dbus,
  expat,
  glib,
  gtk3,
  libgbm,
  libglvnd,
  libnotify,
  libsecret,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxkbcommon,
  libxrandr,
  nspr,
  nss,
  pango,
  systemd,
  wayland,
  xdg-utils,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "orca";
  version = "1.4.290";

  src = fetchurl {
    url = "https://github.com/stablyai/orca/releases/download/v${finalAttrs.version}/orca-ide_${finalAttrs.version}_amd64.deb";
    hash = "sha256-uiyNihK4VuQZGY0A9fMurOEeDfzjBz4X9zGQ7Ryh888=";
  };

  nativeBuildInputs = [
    autoPatchelfHook
    wrapGAppsHook3
    makeWrapper
    dpkg
  ];

  buildInputs = [
    alsa-lib
    at-spi2-atk
    at-spi2-core
    atk
    cairo
    cups
    dbus
    expat
    glib
    gtk3
    libgbm
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxkbcommon
    libxrandr
    nspr
    nss
    pango
    stdenv.cc.cc.lib
    systemd
  ];

  # dlopen 経由で参照されるため NEEDED に現れない
  # （GPU 描画・keyring・通知・orca-wayland-clipboard の Wayland / GTK3 bridge）。
  runtimeDependencies = [
    gtk3
    libglvnd
    libnotify
    libsecret
    wayland
  ];

  unpackPhase = ''
    runHook preUnpack
    dpkg-deb --fsys-tarfile "$src" | tar -x --no-same-permissions --no-same-owner
    runHook postUnpack
  '';

  # orcad-template の hash 固定ファイルを守るため、全体に作用する fixup は無効化し、
  # パッチ対象を明示して postFixup で個別に処理する。
  dontAutoPatchelf = true;
  dontPatchShebangs = true;
  dontStrip = true;
  dontPatchELF = true;
  # wrapGAppsHook3 の引数を makeWrapper へ渡すため自動ラップを無効化する。
  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib" "$out/bin" "$out/share/applications"
    cp -r opt/Orca "$out/lib/orca"
    cp -r usr/share/icons "$out/share/"

    # setuid を付与できないため削除し、Chromium の user namespace sandbox を用いる。
    rm "$out/lib/orca/chrome-sandbox"

    # deb の postinst が作る /usr/bin/orca-ide 相当。CLI と GUI 起動の入口を兼ねる。
    ln -s "$out/lib/orca/resources/bin/orca-ide" "$out/bin/orca-ide"

    install -Dm644 usr/share/applications/orca-ide.desktop "$out/share/applications/orca-ide.desktop"
    substituteInPlace "$out/share/applications/orca-ide.desktop" \
      --replace-fail 'Exec=/opt/Orca/orca-ide' "Exec=$out/lib/orca/orca-ide"

    runHook postInstall
  '';

  postFixup = ''
    app="$out/lib/orca"

    autoPatchelf \
      "$app/orca-ide" \
      "$app/chrome_crashpad_handler" \
      "$app/libffmpeg.so" \
      "$app/libvulkan.so.1" \
      "$app/libvk_swiftshader.so" \
      "$app/resources/agent-browser-linux-x64" \
      "$app/resources/bin" \
      "$app/resources/node_modules/@parcel/watcher-linux-x64-glibc" \
      "$app/resources/node_modules/node-pty/build/Release" \
      "$app/resources/node_modules/@koromix/koffi-linux-x64/linux_x64" \
      "$app/resources/node_modules/@transcribe-cpp/linux-x64-cpu-vulkan"

    patchShebangs "$app/resources/bin/orca-ide"

    # CLI 起動時（ELECTRON_RUN_AS_NODE）にも同じ wrapper を経由するため、引数は追加しない。
    # Electron 45 は Wayland を自動選択する。
    # libsecret（secret-tool）は Antigravity 使用率取得前の keyring 確認で使用される。
    wrapProgram "$app/orca-ide" \
      "''${gappsWrapperArgs[@]}" \
      --set DO_NOT_TRACK 1 \
      --set ORCA_TELEMETRY_DISABLED 1 \
      --prefix PATH : ${
        lib.makeBinPath [
          libsecret
          xdg-utils
        ]
      }
  '';

  meta = {
    description = "IDE for running coding agents in parallel (official deb)";
    homepage = "https://github.com/stablyai/orca";
    changelog = "https://github.com/stablyai/orca/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "orca-ide";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
