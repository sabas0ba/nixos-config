# 開発エディタ・coding agent 関連ソフトウェアスタック。
# 共通規約と telemetry 無効化は modules/home/agents で管理する。
{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.stacks.dev.enable = lib.mkEnableOption "Editor and coding agent software stack" // {
    default = true;
  };

  config = lib.mkIf config.stacks.dev.enable {
    home.packages = with pkgs; [
      codex
      imhex

      # 公式配布物を digest 固定で取得するパッケージ（nixpkgs 未収録または収録版が古いもの）。
      (callPackage ../../../pkgs/antigravity.nix { })
      (callPackage ../../../pkgs/antigravity-cli.nix { })
      (callPackage ../../../pkgs/antigravity-ide.nix { })
      (callPackage ../../../pkgs/claude-desktop.nix { })
      (callPackage ../../../pkgs/claude-code.nix { })
      (callPackage ../../../pkgs/orca.nix { })
      (callPackage ../../../pkgs/vscode.nix { })
    ];
  };
}
