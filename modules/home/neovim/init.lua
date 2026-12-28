-- Leader キー（プラグイン初期化より先に設定する）
vim.g.mapleader = " "
vim.g.maplocalleader = " "

-- Nix の pack/*/start/* プラグインを init.lua 内の require より先に runtimepath へ読み込む
vim.cmd("packloadall")

-- 基本オプション
local opt = vim.opt
opt.number = true
opt.relativenumber = true
opt.signcolumn = "yes"
opt.cursorline = true
opt.expandtab = true
opt.shiftwidth = 2
opt.tabstop = 2
opt.smartindent = true
opt.ignorecase = true
opt.smartcase = true
opt.hlsearch = true
opt.incsearch = true
opt.clipboard = "unnamedplus"
opt.splitright = true
opt.splitbelow = true
opt.undofile = true
opt.swapfile = false
opt.updatetime = 250
opt.timeoutlen = 300
opt.termguicolors = true
opt.scrolloff = 8
opt.completeopt = { "menu", "menuone", "noselect" }

-- 基本キーマップ
vim.keymap.set("n", "<Esc>", "<cmd>nohlsearch<CR>", { desc = "検索ハイライトを解除" })

-- カラースキーム
require("tokyonight").setup({
  style = "night",
})
vim.cmd.colorscheme("tokyonight")

-- ステータスライン
require("lualine").setup({
  options = {
    theme = "tokyonight",
    globalstatus = true,
  },
})

-- キーバインド補助
local wk = require("which-key")
wk.setup({})
wk.add({
  { "<leader>c", group = "Code" },
  { "<leader>f", group = "Find" },
  { "<leader>g", group = "Git" },
})

-- ファイル操作（Oil）
require("oil").setup({
  view_options = {
    show_hidden = true,
  },
})
vim.keymap.set("n", "-", "<cmd>Oil<CR>", { desc = "親ディレクトリを開く" })

-- Fuzzy finder（Telescope）
local telescope = require("telescope")
telescope.setup({
  defaults = {
    file_ignore_patterns = { "^.git/" },
  },
})
pcall(telescope.load_extension, "fzf")

local builtin = require("telescope.builtin")
vim.keymap.set("n", "<leader>ff", builtin.find_files, { desc = "ファイル検索" })
vim.keymap.set("n", "<leader>fg", builtin.live_grep, { desc = "文字列検索 (ripgrep)" })
vim.keymap.set("n", "<leader>fb", builtin.buffers, { desc = "バッファ一覧" })
vim.keymap.set("n", "<leader>fh", builtin.help_tags, { desc = "ヘルプ検索" })
vim.keymap.set("n", "<leader>fd", builtin.diagnostics, { desc = "診断一覧" })

-- Treesitter（Neovim 0.12 標準 API + nvim-treesitter インデント）
vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("user-treesitter", { clear = true }),
  callback = function(args)
    if pcall(vim.treesitter.start, args.buf) then
      vim.bo[args.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end
  end,
})

-- Git 連携（Gitsigns）
require("gitsigns").setup({
  on_attach = function(bufnr)
    local gs = require("gitsigns")
    local map = function(mode, lhs, rhs, desc)
      vim.keymap.set(mode, lhs, rhs, { buffer = bufnr, desc = desc })
    end
    map("n", "]c", function()
      if vim.wo.diff then
        vim.cmd.normal({ "]c", bang = true })
      else
        gs.nav_hunk("next")
      end
    end, "次の変更箇所へ移動")
    map("n", "[c", function()
      if vim.wo.diff then
        vim.cmd.normal({ "[c", bang = true })
      else
        gs.nav_hunk("prev")
      end
    end, "前の変更箇所へ移動")
    map("n", "<leader>gp", gs.preview_hunk, "Hunk プレビュー")
    map("n", "<leader>gs", gs.stage_hunk, "Hunk ステージ")
    map("n", "<leader>gr", gs.reset_hunk, "Hunk リセット")
    map("n", "<leader>gb", gs.blame_line, "行の Git blame")
  end,
})

-- 括弧の自動補完
require("nvim-autopairs").setup({})

-- 補完（blink.cmp）
local blink = require("blink.cmp")
blink.setup({
  keymap = { preset = "default" },
  appearance = {
    nerd_font_variant = "mono",
  },
  completion = {
    documentation = { auto_show = true, auto_show_delay_ms = 200 },
  },
  sources = {
    default = { "lsp", "path", "snippets", "buffer" },
  },
  fuzzy = {
    implementation = "prefer_rust_with_warning",
  },
})

-- LSP（Neovim 0.12 標準 vim.lsp.config / vim.lsp.enable）
vim.diagnostic.config({
  severity_sort = true,
  virtual_text = true,
})

vim.lsp.config("*", {
  capabilities = blink.get_lsp_capabilities(),
})

vim.lsp.config("lua_ls", {
  settings = {
    Lua = {
      diagnostics = { globals = { "vim" } },
      telemetry = { enable = false },
    },
  },
})

vim.lsp.config("yamlls", {
  settings = {
    redhat = {
      telemetry = { enabled = false },
    },
  },
})

local lsp_servers = {
  "basedpyright",
  "bashls",
  "clangd",
  "cssls",
  "html",
  "jsonls",
  "lua_ls",
  "marksman",
  "nil_ls",
  "ruff",
  "rust_analyzer",
  "taplo",
  "tofu_ls",
  "ts_ls",
  "yamlls",
}
vim.lsp.enable(lsp_servers)

vim.api.nvim_create_autocmd("LspAttach", {
  group = vim.api.nvim_create_augroup("user-lsp-attach", { clear = true }),
  callback = function(event)
    local map = function(mode, lhs, rhs, desc)
      vim.keymap.set(mode, lhs, rhs, { buffer = event.buf, desc = desc })
    end
    map("n", "gd", vim.lsp.buf.definition, "定義へ移動")
    map("n", "gD", vim.lsp.buf.declaration, "宣言へ移動")
    map("n", "gi", vim.lsp.buf.implementation, "実装へ移動")
    map("n", "gr", vim.lsp.buf.references, "参照一覧")
    map("n", "K", vim.lsp.buf.hover, "ホバー情報")
    map("n", "<leader>cr", vim.lsp.buf.rename, "シンボル名変更")
    map({ "n", "v" }, "<leader>ca", vim.lsp.buf.code_action, "コードアクション")
    map("n", "<leader>cd", vim.diagnostic.open_float, "診断詳細を表示")
  end,
})

-- フォーマッタ（conform.nvim）
local conform = require("conform")
conform.setup({
  formatters_by_ft = {
    bash = { "shfmt" },
    c = { "clang-format" },
    cpp = { "clang-format" },
    css = { "prettier" },
    html = { "prettier" },
    javascript = { "prettier" },
    javascriptreact = { "prettier" },
    json = { "prettier" },
    jsonc = { "prettier" },
    lua = { "stylua" },
    markdown = { "prettier" },
    nix = { "nixfmt" },
    opentofu = { "tofu_fmt" },
    python = { "ruff_organize_imports", "ruff_format" },
    rust = { "rustfmt" },
    sh = { "shfmt" },
    terraform = { "tofu_fmt" },
    tf = { "tofu_fmt" },
    toml = { "taplo" },
    typescript = { "prettier" },
    typescriptreact = { "prettier" },
    yaml = { "prettier" },
  },
  format_on_save = function(bufnr)
    if vim.g.disable_autoformat or vim.b[bufnr].disable_autoformat then
      return
    end
    return {
      timeout_ms = 1000,
      lsp_format = "fallback",
    }
  end,
})

vim.api.nvim_create_user_command("FormatDisable", function(args)
  if args.bang then
    vim.b.disable_autoformat = true
  else
    vim.g.disable_autoformat = true
  end
end, { desc = "保存時の自動フォーマットを無効化（! でバッファ単位）", bang = true })

vim.api.nvim_create_user_command("FormatEnable", function()
  vim.b.disable_autoformat = false
  vim.g.disable_autoformat = false
end, { desc = "保存時の自動フォーマットを有効化" })

vim.keymap.set({ "n", "v" }, "<leader>cf", function()
  conform.format({ async = true, lsp_format = "fallback" })
end, { desc = "フォーマットを実行" })
-- 注: sh / bash の shellcheck 診断は bashls が PATH 上の shellcheck を自動連携する。
