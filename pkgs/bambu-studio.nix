# Bambu Studio（Bambu Lab 公式スライサ）。
#
# 固定済み nixpkgs（nixos-26.05）の収録版 02.05.00.67 は 2026-01 時点で古く、
# また unfree 指定のため cache.nixos.org にキャッシュされず長時間のソースビルドが
# 発生する。代わりに公式 GitHub Releases の Linux AppImage（Ubuntu 24.04 向け）を
# SHA256 digest 固定で取得し、appimageTools.wrapType2 でラップする。
#
# 更新元（公開後 7 日以上経過した安定版を GitHub Releases で確認する）:
#   https://github.com/bambulab/BambuStudio/releases/tag/v02.09.01.70
#
# 注意: 初回起動時に Bambu Lab のプロプライエタリなネットワークプラグインが
# ~/.config/BambuStudio/plugins/ へ取得される仕様である。
{
  lib,
  appimageTools,
  fetchurl,
  cacert,
  gst_all_1,
  libglvnd,
  libsecret,
  mesa,
  udev,
  webkitgtk_4_1,
}:
let
  pname = "bambu-studio";
  version = "02.09.01.70";
  buildTimestamp = "20261103183404";

  src = fetchurl {
    url = "https://github.com/bambulab/BambuStudio/releases/download/v${version}/BambuStudio_ubu24-v${version}-${buildTimestamp}.AppImage";
    hash = "sha256-Zo2rsb5Tx1gYnta8iZNShd6l4K9GIWVGsbr9aILpr/A=";
  };

  appimageContents = appimageTools.extractType2 {
    inherit pname version src;
  };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraPkgs = _: [
    cacert
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
    libglvnd
    libsecret
    mesa
    udev
    webkitgtk_4_1
  ];

  # Wayland + NVIDIA 環境で WebKit ログイン / デバイス画面が白画面・クラッシュする既知問題の回避。
  profile = ''
    export WEBKIT_DISABLE_COMPOSITING_MODE=1
    export WEBKIT_DISABLE_DMABUF_RENDERER=1
    export SSL_CERT_FILE="''${SSL_CERT_FILE:-${cacert}/etc/ssl/certs/ca-bundle.crt}"
    export CURL_CA_BUNDLE="''${CURL_CA_BUNDLE:-${cacert}/etc/ssl/certs/ca-bundle.crt}"
  '';

  extraInstallCommands = ''
    if [ -f "${appimageContents}/BambuStudio.desktop" ]; then
      install -Dm644 "${appimageContents}/BambuStudio.desktop" "$out/share/applications/bambu-studio.desktop"
      substituteInPlace "$out/share/applications/bambu-studio.desktop" \
        --replace-fail 'Exec=AppRun' 'Exec=bambu-studio'
    fi
    if [ -d "${appimageContents}/usr/share/icons" ]; then
      cp -r "${appimageContents}/usr/share/icons" "$out/share/"
    fi
    if [ -f "${appimageContents}/BambuStudio.png" ]; then
      install -Dm644 "${appimageContents}/BambuStudio.png" "$out/share/pixmaps/BambuStudio.png"
    fi
  '';

  meta = {
    description = "PC Software for Bambu Lab 3D printers (official AppImage)";
    homepage = "https://github.com/bambulab/BambuStudio";
    changelog = "https://github.com/bambulab/BambuStudio/releases/tag/v${version}";
    license = with lib.licenses; [
      agpl3Plus
      unfree
    ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "bambu-studio";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
