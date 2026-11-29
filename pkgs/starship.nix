# Starship（クロスシェルプロンプト）。
#
# 固定済み nixpkgs（nixos-26.05）の収録版 1.25.1 は GHSA-679r-jwc5-r5m3（Git 所有権
# チェック迂回）およびメタデータ symlink のメモリ消費問題が未修正のため、修正済みの
# 公式リリース v1.27.0（2026-10-17 公開）を SHA256 digest 固定で取得する。
#
# 更新時は GitHub Releases の公式 .sha256 と一致することを確認する:
#   https://github.com/starship/starship/releases/tag/v1.27.0
{
  lib,
  stdenvNoCC,
  fetchurl,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "starship";
  version = "1.27.0";

  src = fetchurl {
    url = "https://github.com/starship/starship/releases/download/v${finalAttrs.version}/starship-x86_64-unknown-linux-musl.tar.gz";
    hash = "sha256-EMjrTLO3Ydm/WeqChETC2rNskAt9aaaeCIFLKGlp34k=";
  };

  sourceRoot = ".";

  installPhase = ''
    runHook preInstall
    install -Dm755 starship "$out/bin/starship"
    runHook postInstall
  '';

  meta = {
    description = "Minimal, blazing-fast, and infinitely customizable prompt for any shell";
    homepage = "https://starship.rs";
    license = lib.licenses.isc;
    platforms = [ "x86_64-linux" ];
    mainProgram = "starship";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
