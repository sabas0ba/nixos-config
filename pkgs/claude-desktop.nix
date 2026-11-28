# Claude Desktop（Linux beta）。nixpkgs 未収録のため公式 apt の .deb を digest 固定する。
#
# 更新元（公開後 7 日以上経過した版を HTTP HEAD の Last-Modified で確認する）:
#   https://downloads.claude.ai/claude-desktop/apt/stable/dists/stable/main/binary-amd64/Packages
#
# Cowork が要する QEMU・OVMF は modules/nixos/virtualisation.nix が提供する（virtiofsd は同梱）。
{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  wrapGAppsHook3,
  makeWrapper,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  atk,
  bubblewrap,
  cairo,
  cups,
  dbus,
  expat,
  glib,
  gtk3,
  libcap_ng,
  libgbm,
  libglvnd,
  libsecret,
  libseccomp,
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
  openssh,
  pango,
  pipewire,
  socat,
  systemd,
  xdg-utils,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "claude-desktop";
  version = "6.28899.2";

  src = fetchurl {
    url = "https://downloads.claude.ai/claude-desktop/apt/stable/pool/main/c/claude-desktop/claude-desktop_${finalAttrs.version}_amd64.deb";
    hash = "sha256-t8vMR6jDfP5AnrFGiFsBlv/Nmx8pvhZC63iolNie9rE=";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    wrapGAppsHook3
    makeWrapper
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
    libcap_ng
    libgbm
    libseccomp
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

  # 同梱の chrome-sandbox に付与された setuid ビットをビルド時に除外して展開する。
  unpackPhase = ''
    runHook preUnpack
    dpkg-deb --fsys-tarfile "$src" | tar -x --no-same-permissions --no-same-owner
    runHook postUnpack
  '';

  # wrapGAppsHook3 の引数を makeWrapper へ渡すため自動ラップを無効化する。
  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib" "$out/share"
    cp -r usr/lib/claude-desktop "$out/lib/"
    cp -r usr/share/applications usr/share/icons usr/share/pixmaps "$out/share/"

    makeWrapper "$out/lib/claude-desktop/claude-desktop" "$out/bin/claude-desktop" \
      "''${gappsWrapperArgs[@]}" \
      --prefix PATH : ${
        lib.makeBinPath [
          bubblewrap
          openssh
          socat
          xdg-utils
        ]
      }

    runHook postInstall
  '';

  meta = {
    description = "Claude Desktop: Anthropic's desktop application for Claude";
    homepage = "https://claude.com/download";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "claude-desktop";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
