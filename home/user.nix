{
  config,
  pkgs,
  lib,
  ...
}:
{
  imports = [
    ../modules/home/agents
    ../modules/home/cli.nix
    ../modules/home/mozc
  ];

  home = {
    stateVersion = "26.05";

    # gh は Nix で版を固定しているため、更新通知チェックを無効化する。
    sessionVariables = {
      GH_NO_UPDATE_NOTIFIER = "1";
    };

    packages = with pkgs; [
      google-chrome
      vscode

      # coding agent（共通規約と telemetry 無効化は modules/home/agents で管理）
      codex
      antigravity

      # 公式配布物を digest 固定で取得するパッケージ（nixpkgs 未収録または収録版が古いもの）。
      (callPackage ../pkgs/antigravity-cli.nix { })
      (callPackage ../pkgs/claude-desktop.nix { })
      (callPackage ../pkgs/claude-code.nix { })

      # Git・ホスト間リモート接続用（鍵の生成と登録は各ホストで実施する）。
      openssh
      gnome-connections

      # Windows 互換の Super+矢印 四隅スナップおよび下部常駐 Dock を提供する GNOME 拡張。
      gnomeExtensions.dash-to-dock
      gnomeExtensions.tiling-assistant
    ];
  };

  xdg = {
    userDirs = {
      enable = true;
      createDirectories = true;
    };

    # 全リポジトリ共通の pre-commit hook。外部フック管理フレームワークに依存せず、
    # 固定済み nixpkgs の gitleaks 単体でステージ済み差分の秘密情報混入を防ぐ。
    configFile."git/hooks/pre-commit" = {
      executable = true;
      text = ''
        #!${pkgs.bash}/bin/bash
        set -euo pipefail

        ${pkgs.gitleaks}/bin/gitleaks git --staged --no-banner --redact

        git_common_dir=$(${pkgs.git}/bin/git rev-parse --git-common-dir 2>/dev/null || true)
        if [ -n "$git_common_dir" ]; then
          local_hook="$git_common_dir/hooks/pre-commit"
          if [ -x "$local_hook" ] && [ "$(${pkgs.coreutils}/bin/realpath "$local_hook")" != "$(${pkgs.coreutils}/bin/realpath "$0")" ]; then
            exec "$local_hook" "$@"
          fi
        fi
      '';
    };
  };
  programs = {
    git = {
      enable = true;
      settings = {
        user = {
          name = "sabas0ba";
          email = "sabas0ba@outlook.com";
        };
        core.hooksPath = "${config.xdg.configHome}/git/hooks";
        init.defaultBranch = "main";
        pull.rebase = true;
        push.autoSetupRemote = true;
        ghq.root = "~/repos";
      };
    };

    # 認証情報はリポジトリに置かず、各ホストで gh auth login により OS キーリングへ保持する。
    # Git 操作は SSH 鍵に分離するため credential helper は無効化する。
    gh = {
      enable = true;
      gitCredentialHelper.enable = false;
      settings = {
        expiring_credentials = "enabled";
        git_protocol = "ssh";
        telemetry = "disabled";
      };
    };

    # ローカル LAN 上の自ホストへ短い名前（`ssh o25l` / `ssh e14`）で接続するための設定。
    # GitHub 用鍵とは分離した id_ed25519_remote のみを明示使用する。
    ssh = {
      enable = true;
      enableDefaultConfig = false;
      settings = {
        "*" = {
          AddKeysToAgent = "no";
          ControlMaster = "no";
          HashKnownHosts = false;
          ServerAliveInterval = 60;
          ServerAliveCountMax = 3;
        };
        "o25l" = {
          HostName = "o25l.local";
          User = "user";
          IdentityFile = "~/.ssh/id_ed25519_remote";
          IdentitiesOnly = true;
        };
        "e14" = {
          HostName = "e14.local";
          User = "user";
          IdentityFile = "~/.ssh/id_ed25519_remote";
          IdentitiesOnly = true;
        };
      };
    };
  };

  # US 配列では JIS の IME 切替キーが無いため、入力ソース自体の切替で英数 ⇄ かなをトグルする。
  # mozc-on は起動時モードを HIRAGANA に固定できるため、mozc-jp の代わりに採用している。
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

    # 入力ソース切替は Ctrl+Space（VS Code の候補表示より優先）、Super+D はデスクトップ表示。
    # Alt+Tab はアプリ単位ではなく全ウィンドウの最近使用順（プレビュー付き）で切り替える。
    # unmaximize は Tiling Assistant の tile-bottom-half（Super+Down）との競合を避けるため無効化する。
    "org/gnome/desktop/wm/keybindings" = {
      switch-input-source = [ "<Control>space" ];
      switch-input-source-backward = [ "<Shift><Control>space" ];
      switch-applications = [ "<Super>Tab" ];
      switch-applications-backward = [ "<Shift><Super>Tab" ];
      switch-windows = [ "<Alt>Tab" ];
      switch-windows-backward = [ "<Shift><Alt>Tab" ];
      show-desktop = [ "<Super>d" ];
      unmaximize = lib.gvariant.mkEmptyArray lib.gvariant.type.string;
    };

    # Super+E でホームフォルダ（ファイルマネージャ）を開く。
    "org/gnome/settings-daemon/plugins/media-keys" = {
      home = [ "<Super>e" ];
    };

    "org/gnome/shell" = {
      disable-user-extensions = false;
      enabled-extensions = [
        "dash-to-dock@micxgx.gmail.com"
        "tiling-assistant@leleat-on-github"
      ];
    };

    # Alt+Tab のウィンドウ切替で全ワークスペースを対象とし、サムネイルプレビューとアイコンを併示する。
    "org/gnome/shell/window-switcher" = {
      app-icon-mode = "both";
      current-workspace-only = false;
    };

    # 画面下端に横幅いっぱいの常駐 Dock を配置する（左詰め・アイコン 16px・余白縮小）。
    "org/gnome/shell/extensions/dash-to-dock" = {
      always-center-icons = false;
      custom-theme-shrink = true;
      dash-max-icon-size = 16;
      dock-fixed = true;
      dock-position = "BOTTOM";
      extend-height = true;
      show-apps-at-top = true;
    };

    # dynamic-keybinding-behavior = 3 は Tiling State (Windows)。
    # 既定では Super+Down が restore-window（常にタイリング解除）に割り当てられているため、
    # tile-bottom-half へ付け替えて左半→左下・右半→右下・未タイリング時→最小化の Windows 互換動作にする。
    "org/gnome/shell/extensions/tiling-assistant" = {
      dynamic-keybinding-behavior = 3;
      enable-tiling-popup = false;
      restore-window = lib.gvariant.mkEmptyArray lib.gvariant.type.string;
      tile-bottom-half = [
        "<Super>Down"
        "<Super>KP_2"
      ];
      window-gap = 0;
    };
  };
}
