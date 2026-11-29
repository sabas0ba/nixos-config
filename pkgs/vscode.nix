# Visual Studio Code（Microsoft 公式 Linux x64 安定版の digest 固定パッケージ）。
#
# 固定済み nixpkgs（nixos-26.05）収録の 1.119.0 は 2026-05 時点で古く、
# 1.121.0 で本体へビルトイン化された Markdown Preview の Mermaid 描画や
# 2026 年後半のセキュリティ修正が含まれない。
# nixpkgs のラッパ定義（autoPatchelfHook・Wayland / IME・desktopItem 等）を
# overrideAttrs で継承しつつ、公式 API の公開後 7 日以上経過した安定版 tarball を
# commit + SHA256 digest 固定で上書きする。
#
# 更新確認先（公開後 7 日以上経過した安定版を選ぶ）:
#   https://update.code.visualstudio.com/api/versions/<version>/linux-x64/stable
{
  fetchurl,
  vscode,
}:
let
  version = "1.147.0";
  rev = "8a14f0cc1b08d531eb83255ea3764ae22aa932b5";
  buildTimestamp = "1794902874";
in
vscode.overrideAttrs (old: {
  inherit version;

  src = fetchurl {
    name = "VSCode_${version}_linux-x64.tar.gz";
    url = "https://vscode.download.prss.microsoft.com/dbazure/download/stable/${rev}/code-stable-x64-${buildTimestamp}.tar.gz";
    hash = "sha256-b9ixRgDyqN24tIM9i/KI89xMNLKHjSxsP+x+FsgQI7w=";
  };

  # VS Code 1.147.0 では同梱 ripgrep の配置が @vscode/ripgrep から
  # @vscode/ripgrep-universal/bin/linux-x64/rg へ移動したため postPatch の置換先を合わせる。
  postPatch =
    builtins.replaceStrings
      [ "resources/app/node_modules/@vscode/ripgrep/bin/rg" ]
      [ "resources/app/node_modules/@vscode/ripgrep-universal/bin/linux-x64/rg" ]
      old.postPatch;

  passthru = (old.passthru or { }) // {
    inherit rev;
    vscodeVersion = version;
  };
})
