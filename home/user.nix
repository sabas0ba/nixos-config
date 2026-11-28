{ pkgs, ... }: {
  home.stateVersion = "26.05";
  xdg.userDirs = {
    enable = true;
    createDirectories = true;
  };
  programs.git = {
    enable = true;
    settings.user = {
      name = "sabas0ba";
      email = "sabas0ba@outlook.com";
    };
  };
  home.packages = with pkgs; [
    google-chrome
    vscode

    # coding agent。利用者共通の規約ファイル（~/.codex/AGENTS.md、
    # ~/.gemini/AGENTS.md 等）の配置は dotfiles の nix/home.nix が行う。
    claude-code
    codex
    antigravity
  ];
}
