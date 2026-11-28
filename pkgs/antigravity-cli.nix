# Antigravity CLI（agy）。nixpkgs には IDE の antigravity のみがあり、CLI は無い。
#
# 公式の導入手順は `curl -fsSL https://antigravity.google/cli/install.sh | bash`
# であり、外部スクリプトの実行と ~/.local/bin への配置を伴うため採用しない。
# 代わりに同じ artifact を URL と digest で固定して取得する。
#
# 版と digest の取得元は公式の auto-updater manifest である。
#
#   https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests/linux_amd64.json
#
# manifest の url と sha512 をそのまま用いる。更新時は manifest を読み直し、
# version と hash の両方を書き換える。
#
# 注意: 本 CLI は通常の実行中に背景で自己更新する設計である。Nix store は
# 読み取り専用のため自己更新は失敗する。版の更新は manifest を見て本ファイルを
# 書き換えることで行う。
{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "antigravity-cli";
  version = "1.5.19";

  src = fetchurl {
    url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/${finalAttrs.version}-4821414830800896/linux-x64/cli_linux_x64.tar.gz";
    hash = "sha512-gWDabO7yt7YrtKYwtUs/tO5Sgzd1CSMHNogMS6SBXoSKJc80aVSpgTS2R+svXTTgNk53+/dDZ//X3CnFJd3YLQ==";
  };

  nativeBuildInputs = [ autoPatchelfHook ];

  sourceRoot = ".";

  # tarball 内のバイナリ名は antigravity だが、公式インストーラは agy として
  # 配置する。nixpkgs の antigravity（IDE）と衝突させないため agy で入れる。
  installPhase = ''
    runHook preInstall
    install -Dm755 antigravity "$out/bin/agy"
    runHook postInstall
  '';

  meta = {
    description = "Antigravity CLI: agent-first coding assistant in the terminal";
    homepage = "https://antigravity.google/docs/getting-started?tab=cli";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "agy";
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
