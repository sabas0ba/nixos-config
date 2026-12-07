# Antigravity（agent 管理用デスクトップアプリ、配布名 antigravity-hub）の digest 固定パッケージ。
#
# Antigravity IDE（pkgs/antigravity-ide.nix）とは別製品である。公式配布物は Electron の
# tar.gz のみで、nixpkgs には未収録。同梱の electron-updater は AppImage 以外では更新を
# 行わないため、更新は本ファイルの version・buildId・hash の書き換えで行う。
#
# ブラウザエージェントは公式 Google Chrome を固定パス（/usr/bin/google-chrome-stable、
# /opt/google/chrome/chrome）から探す。asar は integrity hash を持つため改変せず、
# IDE と同じく buildFHSEnv の bwrap 内で /opt/google/chrome/chrome に PATH 上の Chrome を
# symlink する。
#
# app.asar に埋め込まれたローカル HTTP/2 用自己署名証明書（CN=localhost）の有効期限は
# 2027-03-26 である。IDE 1.23.2 と同様に期限切れで動作しなくなる可能性があるため、
# それまでに更新する。
#
# 更新確認先（公開後 7 日以上経過した版を選ぶ。公開日は changelog の App タブ、または
# tar.gz への HTTP HEAD の Last-Modified で確認する）:
#   https://antigravity.google/download
#   https://antigravity.google/docs/changelog
{
  lib,
  stdenv,
  buildFHSEnv,
  writeShellScript,
  coreutils,
  fetchurl,
  autoPatchelfHook,
  wrapGAppsHook3,
  makeWrapper,
  copyDesktopItems,
  makeDesktopItem,
  asar,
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
  pipewire,
  systemd,
  xdg-utils,
}:
let
  unwrapped = stdenv.mkDerivation (finalAttrs: {
    pname = "antigravity-unwrapped";
    version = "2.38.0";
    buildId = "4725664708952064";

    src = fetchurl {
      url = "https://storage.googleapis.com/antigravity-public/antigravity-hub/${finalAttrs.version}-${finalAttrs.buildId}/linux-x64/Antigravity.tar.gz";
      hash = "sha256-fkq2mx5QdPr0OOxmkWvFoezjQFRH/h04FbIOve5P4Hs=";
    };

    nativeBuildInputs = [
      autoPatchelfHook
      wrapGAppsHook3
      makeWrapper
      copyDesktopItems
      asar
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
      pipewire
      systemd
    ];

    # dlopen 経由で参照されるため NEEDED に現れない（GPU 描画・keyring）。
    runtimeDependencies = [
      libglvnd
      libsecret
    ];

    # 同梱の chrome-sandbox は setuid されておらず Nix store でも付与できないため、
    # Chromium の user namespace sandbox を用いる（NixOS は既定で有効）。
    unpackPhase = ''
      runHook preUnpack
      tar -xzf "$src" --no-same-permissions --no-same-owner
      runHook postUnpack
    '';

    sourceRoot = "Antigravity-x64";

    # wrapGAppsHook3 の引数を makeWrapper へ渡すため自動ラップを無効化する。
    dontWrapGApps = true;

    desktopItems = [
      (makeDesktopItem {
        name = "antigravity";
        desktopName = "Antigravity";
        comment = "Agent-first development platform";
        exec = "antigravity %U";
        icon = "antigravity";
        categories = [ "Development" ];
        # サインイン後のブラウザからの復帰に `antigravity://` スキームを用いる
        # （productName を小文字化した値）。
        mimeTypes = [ "x-scheme-handler/antigravity" ];
        startupWMClass = "Antigravity";
      })
    ];

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/lib/antigravity" "$out/share/icons/hicolor/512x512/apps"
      cp -r . "$out/lib/antigravity/"
      rm "$out/lib/antigravity/chrome-sandbox"

      asar extract-file resources/app.asar icon.png
      mv icon.png "$out/share/icons/hicolor/512x512/apps/antigravity.png"

      makeWrapper "$out/lib/antigravity/antigravity" "$out/bin/antigravity" \
        "''${gappsWrapperArgs[@]}" \
        --prefix PATH : ${lib.makeBinPath [ xdg-utils ]} \
        --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations}}"

      runHook postInstall
    '';

    meta = {
      license = lib.licenses.unfree;
      platforms = [ "x86_64-linux" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  });
in
buildFHSEnv {
  pname = "antigravity";
  inherit (unwrapped) version;

  targetPkgs = _: [ unwrapped ];

  extraBwrapArgs = [ "--tmpfs /opt/google/chrome" ];
  extraBuildCommands = ''
    mkdir -p "$out/opt/google/chrome"
  '';

  runScript = writeShellScript "antigravity-wrapper" ''
    for candidate in google-chrome-stable google-chrome chromium-browser chromium; do
      if target=$(command -v "$candidate"); then
        ${coreutils}/bin/ln -sf "$target" /opt/google/chrome/chrome
        break
      fi
    done
    exec ${unwrapped}/bin/antigravity "$@"
  '';

  extraInstallCommands = ''
    mkdir -p "$out/share"
    ln -s ${unwrapped}/share/applications "$out/share/applications"
    ln -s ${unwrapped}/share/icons "$out/share/icons"
  '';

  meta = {
    description = "Antigravity: Google's agent-first desktop application";
    homepage = "https://antigravity.google/";
    downloadPage = "https://antigravity.google/download";
    changelog = "https://antigravity.google/docs/changelog";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "antigravity";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
