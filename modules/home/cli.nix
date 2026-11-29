{ pkgs, ... }:
{
  programs = {
    # direnv や fzf のシェル統合、および home.sessionVariables の読み込みを有効にする。
    bash = {
      enable = true;
      historyControl = [
        "ignoredups"
        "ignorespace"
      ];
    };

    vim = {
      enable = true;
      defaultEditor = true;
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
  };

  home.packages = with pkgs; [
    # 検索・テキスト処理・圧縮・HTTP
    ripgrep
    fd
    jq
    yq-go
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

    # Wayland 連携・監視・システム / NW 調査・リモート転送
    wl-clipboard
    btop
    dnsutils
    lsof
    pciutils
    usbutils
    rsync
    sshfs

    # UART / シリアルコンソール（一般ユーザでの接続には dialout グループが必要）
    tio
    picocom
    minicom
  ];
}
