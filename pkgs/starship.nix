# Starship（クロスシェルプロンプト）。
#
# 固定済み nixpkgs（nixos-26.05）の収録版 1.25.1 は GHSA-679r-jwc5-r5m3（Git 所有権
# チェック迂回）が未修正のため、公式リリースを SHA256 digest 固定で取得する。
# v1.27.0 は次の 3 件が未修正であり、修正済みの v1.28.0（2026-12-06 公開）へ更新した。
#   - GHSA-pm3v-fg6w-qmc6  git_status の ahead/behind 計算経由で、他ユーザ所有の
#                          部分クローンに設定されたプログラムが実行される
#   - GHSA-xx2g-fvcw-25r5  ディレクトリ名等の制御文字が無加工で端末へ出力される
#   - GHSA-r2hw-7cvg-2mf3  rust モジュール経由のコード実行（本構成の format は
#                          $rust・$all を含まないため非該当）
#
# 更新時は GitHub Releases の公式 .sha256 と一致することを確認する:
#   https://github.com/starship/starship/releases/tag/v1.28.0
{
  lib,
  stdenvNoCC,
  fetchurl,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "starship";
  version = "1.28.0";

  src = fetchurl {
    url = "https://github.com/starship/starship/releases/download/v${finalAttrs.version}/starship-x86_64-unknown-linux-musl.tar.gz";
    hash = "sha256-+7GmsQ8UiwzHoXRgFDDQ8puA3yoRXyqyz8Oxx0TfDgQ=";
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
