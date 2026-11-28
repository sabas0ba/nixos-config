{ pkgs, lib, ... }:
{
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

  # GNOME の入力ソース。GUI で追加すると宣言的管理の外に出るため dconf で与える。
  # engine 名は `ibus list-engine` で確認する（mozc-jp が日本語入力の本体で、
  # mozc-on / mozc-off は入力モードを固定した変種である）。
  dconf.settings."org/gnome/desktop/input-sources" = {
    sources = [
      (lib.gvariant.mkTuple [
        "xkb"
        "us"
      ])
      (lib.gvariant.mkTuple [
        "ibus"
        "mozc-jp"
      ])
    ];
    per-window = false;
  };

  home.packages = with pkgs; [
    google-chrome
    vscode

    # coding agent。利用者共通の規約ファイル（~/.codex/AGENTS.md、
    # ~/.gemini/AGENTS.md 等）の配置は dotfiles の nix/home.nix が行う。
    claude-code
    codex
    antigravity

    # Antigravity CLI（agy）。nixpkgs には無いため自前の derivation を使う。
    (callPackage ../pkgs/antigravity-cli.nix { })

    # GitHub の操作。認証情報はリポジトリに置かず、各ホストで gh auth login
    # または SSH 鍵により保持する。
    gh
    openssh
  ];
}
