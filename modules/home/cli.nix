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
    zellij.enable = true;
    lazygit.enable = true;
  };

  home.packages = with pkgs; [
    # 検索・テキスト処理・アーカイブ・HTTP
    ripgrep
    fd
    jq
    tree
    curl
    unzip
    zip

    # 端末・リポジトリ管理
    byobu
    ghq

    # UART / シリアルコンソール（一般ユーザ権限での接続には dialout グループが必要）
    tio
    picocom
    minicom
  ];
}
