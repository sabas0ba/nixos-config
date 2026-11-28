{ pkgs, lib, ... }:
{
  imports = [
    ../modules/home/agents
    ../modules/home/cli.nix
    ../modules/home/mozc
  ];

  home = {
    stateVersion = "26.05";

    # gh は Nix で版を固定しているため、実行時の更新通知チェックを無効化する。
    sessionVariables = {
      GH_NO_UPDATE_NOTIFIER = "1";
    };

    packages = with pkgs; [
      google-chrome
      vscode

      # coding agent。利用者共通の規約ファイル（~/.codex/AGENTS.md、
      # ~/.gemini/AGENTS.md、~/.claude/CLAUDE.md 等）と telemetry 無効化は
      # modules/home/agents が配置する。
      claude-code
      codex
      antigravity

      # Antigravity CLI（agy）。nixpkgs には無いため自前の derivation を使う。
      (callPackage ../pkgs/antigravity-cli.nix { })

      # Git の SSH 認証用。鍵の生成と登録は利用者が各ホストで実施する。
      openssh
    ];
  };

  xdg.userDirs = {
    enable = true;
    createDirectories = true;
  };
  programs = {
    git = {
      enable = true;
      settings = {
        user = {
          name = "sabas0ba";
          email = "sabas0ba@outlook.com";
        };
        ghq.root = "~/repos";
      };
    };

    # GitHub の操作。認証情報はリポジトリに置かず、各ホストで gh auth login
    # により OS キーリングへ保持する。短命トークンとテレメトリ無効化を既定とし、
    # Git 操作は SSH 鍵へ分離するため credential helper は無効にする。
    gh = {
      enable = true;
      gitCredentialHelper.enable = false;
      settings = {
        expiring_credentials = "enabled";
        git_protocol = "ssh";
        telemetry = "disabled";
      };
    };
  };

  # GNOME の入力ソース。GUI で追加すると宣言的管理の外に出るため dconf で与える。
  #
  # xkb レイアウトが us のため、JIS のモードキー（半角/全角、変換、無変換、英数、
  # カタカナ/ひらがな）が物理的に存在しない。Mozc の既定キーマップは MS-IME 相当で
  # モード切り替えをこれらのキーに割り当てるため、Mozc 内部では IME on/off が
  # できない。
  #
  # そのため engine は composition_mode が HIRAGANA 固定の mozc-on を使い、入力
  # ソースの切り替え自体を「英数 ⇄ かな」のトグルとする。mozc-jp は起動時のモードが
  # 固定されず、DIRECT で入ると US レイアウトではかなに移る手段が無い。
  dconf.settings = {
    "org/gnome/desktop/input-sources" = {
      sources = [
        (lib.gvariant.mkTuple [
          "xkb"
          "us"
        ])
        (lib.gvariant.mkTuple [
          "ibus"
          "mozc-on"
        ])
      ];
      per-window = false;
    };

    # 既定は Super+Space である。Ctrl+Space は VSCode の候補表示と競合するが、
    # 利用者の指定により優先する。
    "org/gnome/desktop/wm/keybindings" = {
      switch-input-source = [ "<Control>space" ];
      switch-input-source-backward = [ "<Shift><Control>space" ];
    };
  };
}
