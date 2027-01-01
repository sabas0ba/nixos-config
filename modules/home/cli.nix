{ pkgs, lib, ... }:
{
  programs = {
    # direnv や fzf のシェル統合、および home.sessionVariables の読み込みを有効にする。
    bash = {
      enable = true;
      historyControl = [
        "ignoredups"
        "ignorespace"
      ];
      # 非推奨アルゴリズム（Ed25519・P-256・RSA 等）での SSH 鍵生成を対話シェル上で抑止する。
      # 鍵情報の表示・変換・known_hosts 操作等の非生成操作はそのまま通す。
      initExtra = ''
        ssh-keygen() {
          local key_type="" key_bits="" arg next="" is_non_keygen=0
          for arg in "$@"; do
            if [ -n "$next" ]; then
              case "$next" in
                t) key_type="$arg" ;;
                b) key_bits="$arg" ;;
              esac
              next=""
              continue
            fi
            case "$arg" in
              -t) next="t" ;;
              -t*) key_type="''${arg#-t}" ;;
              -b) next="b" ;;
              -b*) key_bits="''${arg#-b}" ;;
              -[lFRHyieDBGTKcpQY]* | -h | --help) is_non_keygen=1 ;;
            esac
          done

          if [ "$is_non_keygen" -eq 1 ]; then
            command ssh-keygen "$@"
            return $?
          fi

          if [ -z "$key_type" ]; then
            command ssh-keygen -t ecdsa -b 384 "$@"
            return $?
          fi

          case "$key_type" in
            ecdsa)
              if [ -z "$key_bits" ]; then
                command ssh-keygen -b 384 "$@"
                return $?
              fi
              case "$key_bits" in
                384 | 521)
                  command ssh-keygen "$@"
                  return $?
                  ;;
                *)
                  printf 'ssh-keygen: ECDSA は 384 または 521 bit のみ許可されている（指定: %s）\n' "$key_bits" >&2
                  return 1
                  ;;
              esac
              ;;
            *)
              printf 'ssh-keygen: %s は本環境のポリシーにより禁止されている（ECDSA P-384 / P-521、または YubiKey PIV を使用すること）\n' "$key_type" >&2
              return 1
              ;;
          esac
        }
      '';
    };

    # 既定エディタ（EDITOR）は modules/home/neovim で設定し、vim は軽量フォールバックとして残す。
    vim = {
      enable = true;
      settings = {
        number = true;
        expandtab = true;
        shiftwidth = 2;
        tabstop = 2;
        ignorecase = true;
        smartcase = true;
      };
      extraConfig = ''
        set encoding=utf-8
        set smartindent
        set incsearch
        set hlsearch
        set backspace=indent,eol,start
        set laststatus=2
        set noswapfile
        syntax on
      '';
    };

    tmux = {
      enable = true;
      mouse = true;
      baseIndex = 1;
      escapeTime = 0;
      historyLimit = 50000;
      keyMode = "vi";
      terminal = "tmux-256color";
      extraConfig = ''
        set -ga terminal-overrides ",*256col*:Tc"
        set -g renumber-windows on
        setw -g pane-base-index 1
        bind | split-window -h -c "#{pane_current_path}"
        bind - split-window -v -c "#{pane_current_path}"
        bind c new-window -c "#{pane_current_path}"
      '';
    };

    direnv = {
      enable = true;
      enableBashIntegration = true;
      nix-direnv.enable = true;
    };

    fzf = {
      enable = true;
      enableBashIntegration = true;
    };

    bat.enable = true;
    delta = {
      enable = true;
      enableGitIntegration = true;
    };
    zellij.enable = true;
    lazygit.enable = true;

    # 2 行プロンプト: ホスト名・sshd 起動中警告・適用中 nixos-config rev・Git 状態を表示する。
    # 既知の脆弱性を修正済みの digest 固定パッケージ（v1.28.0、詳細は pkgs/starship.nix）を使用する。
    starship = {
      enable = true;
      enableBashIntegration = true;
      package = pkgs.callPackage ../../pkgs/starship.nix { };
      settings = {
        add_newline = false;
        format = lib.concatStrings [
          "$username"
          "$hostname"
          "\${custom.sshd}"
          "\${custom.nixos_rev}"
          "$nix_shell"
          "$directory"
          "$git_branch"
          "$git_status"
          "$cmd_duration"
          "$line_break"
          "$character"
        ];

        username = {
          show_always = true;
          format = "[$user]($style)";
          style_user = "bold cyan";
          style_root = "bold red";
        };

        hostname = {
          ssh_only = false;
          ssh_symbol = "(ssh)";
          format = "[@$hostname$ssh_symbol]($style) ";
          style = "bold green";
        };

        directory = {
          truncation_length = 4;
          truncate_to_repo = false;
          format = "[$path]($style)[$read_only]($read_only_style) ";
          read_only = " [ro]";
        };

        git_branch = {
          symbol = "";
          format = "[\\($branch(:$remote_branch)\\)]($style) ";
          style = "bold purple";
        };

        git_status = {
          format = "([\\[$all_status$ahead_behind\\]]($style) )";
          style = "bold yellow";
          conflicted = "=";
          ahead = "^$count";
          behind = "v$count";
          diverged = "^$ahead_count/v$behind_count";
          untracked = "?";
          stashed = "$";
          modified = "*";
          staged = "+";
          renamed = "r";
          deleted = "-";
        };

        nix_shell = {
          symbol = "";
          format = "[\\(nix:$name\\)]($style) ";
          style = "bold blue";
        };

        cmd_duration = {
          min_time = 2000;
          format = "[$duration]($style) ";
        };

        character = {
          success_symbol = "[\\$](bold green)";
          error_symbol = "[\\$](bold red)";
        };

        custom = {
          # オンデマンド sshd の消し忘れ防止: 起動中（active）のときだけ強調表示する。
          sshd = {
            command = "echo SSHD:ON";
            when = "systemctl is-active --quiet sshd";
            format = "[\\[$output\\]]($style) ";
            style = "bold red";
          };

          # 起動中世代に適用された nixos-config の commit hash を常時表示する。
          nixos_rev = {
            command = "cat /etc/nixos-config-rev";
            when = "test -r /etc/nixos-config-rev";
            format = "[\\[sys:$output\\]]($style) ";
            style = "dimmed white";
          };
        };
      };
    };
  };

  home.packages = with pkgs; [
    # 検索・テキスト・バイナリ処理・圧縮・HTTP
    ripgrep
    fd
    jq
    yq-go
    fq
    hexyl
    tree
    curl
    wget
    unzip
    zip
    p7zip

    # 端末・リポジトリ・開発基盤
    byobu
    ghq
    gitleaks
    gnumake
    nil
    shellcheck
    shfmt

    # Wayland 連携・監視・システム / NW 調査・TLS 証明書
    wl-clipboard
    btop
    dnsutils
    lsof
    openssl
    pciutils
    usbutils

    # Android 実機デバッグ（ADB / Fastboot。USB 権限は systemd の 70-uaccess.rules が付与）
    android-tools

    # UART / シリアルコンソール（一般ユーザでの接続には dialout グループが必要）
    tio
    picocom
    minicom

    # YubiKey PIV（age-plugin-yubikey・SSH PKCS#11）による暗号化・認証・復旧（docs/yubikey-vault.md, docs/setup.md）
    (callPackage ../../pkgs/yk-vault { })
    age
    age-plugin-yubikey
    opensc
    sops
    yubikey-manager

    # 本環境で利用できる独自コマンド・運用操作の一覧表示（nix run .#help）
    (callPackage ../../pkgs/env-help { })
  ];
}
