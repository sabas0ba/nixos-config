# Proton-RTSP（VRChat 向け Proton 派生版）。
#
# 固定済み nixpkgs（nixos-26.05）は収録していない。VRChat のワールド内動画
# プレーヤ（AVPro）は Wine の Windows Media Foundation 実装に依存し、標準の
# Proton および GE-Proton では再生できない形式（RTSP、一部の HLS 等）がある。
# 本派生版はその修正を含むため、VRChat 専用の互換ツールとして導入する。
#
# 公式 GitHub Releases の tarball を SHA256 digest（GitHub API の asset digest）で
# 固定して取得し、programs.steam.extraCompatPackages 向けの steamcompattool 出力を作る。
#
# 更新元（公開後 7 日以上経過した安定版を GitHub Releases で確認する）:
#   https://github.com/SpookySkeletons/proton-rtsp/releases/tag/proton-rtsp-11.0-20260609-4
#
# 注意: compatibilitytool.vdf の表示名は版ごとに変わる。更新後は Steam の
# VRChat 互換性設定で新しい版を選択し直す。
{
  lib,
  stdenvNoCC,
  fetchurl,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "proton-rtsp";
  version = "11.0-20260609-4";

  src = fetchurl {
    url = "https://github.com/SpookySkeletons/proton-rtsp/releases/download/proton-rtsp-${finalAttrs.version}/proton-rtsp-${finalAttrs.version}.tar.gz";
    hash = "sha256-tS8jGhFunQ8fnRn06HD/hDkvNdquAjkab3n9+cpYNBU=";
  };

  # 最上位ディレクトリの有無・個数に依存しないよう、展開先そのものを起点とする。
  sourceRoot = ".";

  dontConfigure = true;
  dontBuild = true;
  # 同梱の Windows 向けバイナリおよびビルド済み Linux バイナリを改変しない。
  dontFixup = true;

  outputs = [
    "out"
    "steamcompattool"
  ];

  # tarball の最上位ディレクトリ名に依存せず、compatibilitytool.vdf を含む
  # ディレクトリを互換ツールの本体として配置する。
  installPhase = ''
    runHook preInstall

    vdf=$(find . -maxdepth 2 -name compatibilitytool.vdf -print -quit)
    if [ -z "$vdf" ]; then
      echo "compatibilitytool.vdf が tarball 内に見つからない" >&2
      exit 1
    fi
    cp -a "$(dirname "$vdf")" "$steamcompattool"

    # 環境への直接導入を防ぐ（proton-ge-bin と同じ扱い）。
    echo "${finalAttrs.pname} は programs.steam.extraCompatPackages でのみ使用する。" > "$out"

    runHook postInstall
  '';

  meta = {
    description = "Proton fork with Media Foundation fixes for VRChat video players (for programs.steam.extraCompatPackages only)";
    homepage = "https://github.com/SpookySkeletons/proton-rtsp";
    license = lib.licenses.bsd3;
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
