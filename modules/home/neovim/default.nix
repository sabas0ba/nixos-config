# Neovim の宣言的構成（nixpkgs 収録プラグイン・事前ビルド済み Treesitter grammar・言語別 LSP / formatter / linter）。
# extraPackages は nvim 起動時の PATH 末尾へ追加されるため、各プロジェクトの devShell が提供する
# toolchain が存在する場合はそちらが優先される。
{ pkgs, ... }:
{
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = false;
    vimAlias = false;
    withRuby = false;
    withPython3 = false;
    withNodeJs = false;

    extraPackages = with pkgs; [
      # 検索・クリップボード補助（Telescope 等）
      fd
      ripgrep

      # C / C++
      clang-tools

      # Python
      basedpyright
      ruff

      # Rust
      rust-analyzer
      rustfmt

      # Shell script
      bash-language-server
      shellcheck
      shfmt

      # Markdown / YAML / TOML / JSON / CSS / HTML / TypeScript / JavaScript
      marksman
      prettier
      taplo
      typescript-language-server
      vscode-langservers-extracted
      yaml-language-server

      # Nix
      nil
      nixfmt

      # OpenTofu / Terraform
      opentofu
      tofu-ls

      # Lua（Neovim 設定編集用）
      lua-language-server
      stylua
    ];

    plugins = with pkgs.vimPlugins; [
      # UI・操作補助
      tokyonight-nvim
      lualine-nvim
      nvim-web-devicons
      which-key-nvim

      # 検索・ファイル操作
      plenary-nvim
      telescope-nvim
      telescope-fzf-native-nvim
      oil-nvim

      # 構文解析（実行時のダウンロード・コンパイルを行わず Nix 側で事前ビルドする）
      (nvim-treesitter.withPlugins (p: [
        p.bash
        p.c
        p.cpp
        p.css
        p.hcl
        p.html
        p.javascript
        p.json
        p.lua
        p.markdown
        p.markdown_inline
        p.nix
        p.python
        p.query
        p.rust
        p.terraform
        p.toml
        p.tsx
        p.typescript
        p.vim
        p.vimdoc
        p.yaml
      ]))

      # Git 連携・編集補助
      gitsigns-nvim
      nvim-autopairs

      # LSP・補完・整形
      nvim-lspconfig
      blink-cmp
      friendly-snippets
      conform-nvim
    ];

    initLua = builtins.readFile ./init.lua;
  };
}
