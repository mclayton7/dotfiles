-- Managed by chezmoi - edit with `chezmoi edit ~/.config/nvim/init.lua`.
-- Machine-only additions go in ~/.vimrc.local or ~/.config/nvim/init.lua.local.

vim.g.mapleader = " "

-- Editing
vim.opt.encoding = "utf-8"
vim.opt.expandtab = true
vim.opt.tabstop = 4
vim.opt.shiftwidth = 4
vim.opt.softtabstop = 4
vim.opt.shiftround = true
vim.opt.autoindent = true
vim.opt.smarttab = true
vim.opt.backspace = "indent,eol,start"
vim.opt.hidden = true
vim.opt.nrformats:remove("octal")
vim.opt.formatoptions:append("j")
if vim.fn.has("clipboard") == 1 then
  vim.opt.clipboard:prepend({ "unnamed", "unnamedplus" })
end
vim.opt.mouse = "a"

-- Search
vim.opt.hlsearch = true
vim.opt.incsearch = true
vim.opt.ignorecase = true
vim.opt.smartcase = true
vim.keymap.set("n", "<Esc><Esc>", ":nohlsearch<CR>", { silent = true })

-- Display
vim.opt.number = true
vim.opt.relativenumber = true
vim.opt.cursorline = true
vim.opt.signcolumn = "auto"
vim.opt.laststatus = 2
vim.opt.ruler = true
vim.opt.showcmd = true
vim.opt.wildmenu = true
vim.opt.wildmode = "longest:full,full"
vim.opt.scrolloff = 5
vim.opt.sidescrolloff = 5
vim.opt.linebreak = true
vim.opt.breakindent = true
vim.opt.list = true
vim.opt.listchars = { tab = "» ", trail = "·", nbsp = "␣", extends = "›", precedes = "‹" }
vim.opt.splitbelow = true
vim.opt.splitright = true
vim.opt.shortmess:append("c")
vim.opt.belloff = "all"
vim.opt.updatetime = 300
if vim.env.COLORTERM == "truecolor" or vim.env.COLORTERM == "24bit" then
  vim.opt.termguicolors = true
end
vim.opt.background = "dark"
if vim.fn.globpath(vim.o.runtimepath, "colors/habamax.*") ~= "" then
  vim.cmd.colorscheme("habamax")
end

-- Files
vim.opt.autoread = true
vim.opt.backup = false
vim.opt.writebackup = false
vim.opt.swapfile = false
local undo_dir = vim.fn.stdpath("state") .. "/undo"
vim.fn.mkdir(undo_dir, "p")
vim.opt.undodir = undo_dir
vim.opt.undofile = true

-- Keys
vim.keymap.set("n", "<leader>w", ":write<CR>")
vim.keymap.set("n", "<leader>q", ":quit<CR>")
vim.keymap.set("n", "<leader>e", ":Explore<CR>")
vim.keymap.set("n", "<C-h>", "<C-w>h")
vim.keymap.set("n", "<C-j>", "<C-w>j")
vim.keymap.set("n", "<C-k>", "<C-w>k")
vim.keymap.set("n", "<C-l>", "<C-w>l")
vim.keymap.set("v", "<", "<gv")
vim.keymap.set("v", ">", ">gv")
vim.keymap.set("n", "Y", "y$")

local spider_dir = vim.fn.expand("~/.local/share/nvim-plugins/nvim-spider")
if vim.fn.isdirectory(spider_dir) == 1 then
  vim.opt.runtimepath:prepend(spider_dir)
  for _, motion in ipairs({ "w", "e", "b", "ge" }) do
    vim.keymap.set({ "n", "o", "x" }, motion, "<cmd>lua require('spider').motion('" .. motion .. "')<CR>")
  end
else
  vim.notify("nvim-spider is not installed; run chezmoi apply", vim.log.levels.WARN)
end

local surround_dir = vim.fn.expand("~/.local/share/nvim-plugins/nvim-surround")
if vim.fn.isdirectory(surround_dir) == 1 then
  vim.opt.runtimepath:prepend(surround_dir)
  require("nvim-surround").setup()
else
  vim.notify("nvim-surround is not installed; run chezmoi apply", vim.log.levels.WARN)
end

local fzf_dir = vim.fn.expand("~/.local/share/nvim-plugins/fzf-lua")
if vim.fn.isdirectory(fzf_dir) == 1 then
  vim.opt.runtimepath:prepend(fzf_dir)
  vim.keymap.set("n", "<leader>ff", function() require("fzf-lua").files() end, { desc = "Find files" })
  vim.keymap.set("n", "<leader>fg", function() require("fzf-lua").live_grep() end, { desc = "Search text" })
  vim.keymap.set("n", "<leader>fb", function() require("fzf-lua").buffers() end, { desc = "Find buffers" })
else
  vim.notify("fzf-lua is not installed; run chezmoi apply", vim.log.levels.WARN)
end

local mason_dir = vim.fn.expand("~/.local/share/nvim-plugins/mason.nvim-v2")
local lspconfig_dir = vim.fn.expand("~/.local/share/nvim-plugins/nvim-lspconfig-v2")
if vim.fn.has("nvim-0.11.3") == 0 then
  vim.notify("LSP requires Neovim 0.11.3 or newer", vim.log.levels.WARN)
elseif vim.fn.isdirectory(mason_dir) == 1 and vim.fn.isdirectory(lspconfig_dir) == 1 then
  vim.opt.runtimepath:prepend(mason_dir)
  vim.opt.runtimepath:prepend(lspconfig_dir)
  require("mason").setup()
  local servers = {
    { package = "pyright", config = "pyright" },
    { package = "csharp-language-server", config = "csharp_ls" },
    { package = "rust-analyzer", config = "rust_analyzer" },
  }
  for _, server in ipairs(servers) do
    vim.lsp.enable(server.config)
  end

  vim.api.nvim_create_autocmd("LspAttach", {
    callback = function(event)
      local opts = { buffer = event.buf }
      vim.keymap.set("n", "gd", vim.lsp.buf.definition, opts)
      vim.keymap.set("n", "gr", vim.lsp.buf.references, opts)
      vim.keymap.set("n", "K", vim.lsp.buf.hover, opts)
      vim.keymap.set("n", "<leader>rn", vim.lsp.buf.rename, opts)
      vim.keymap.set("n", "<leader>ca", vim.lsp.buf.code_action, opts)
    end,
  })

  local registry = require("mason-registry")
  local missing = false
  for _, server in ipairs(servers) do
    if not registry.is_installed(server.package) then missing = true end
  end
  if missing then
    registry.refresh(function(success)
      if not success then
        vim.notify("Failed to refresh Mason registry; see :MasonLog", vim.log.levels.ERROR)
        return
      end
      for _, server in ipairs(servers) do
        if not registry.is_installed(server.package) then
          if registry.has_package(server.package) then
            local package = registry.get_package(server.package)
            package:once("install:success", function()
              vim.schedule(function()
                vim.lsp.enable(server.config, false)
                vim.lsp.enable(server.config)
              end)
            end)
            package:once("install:failed", function()
              vim.schedule(function()
                vim.notify("Failed to install " .. server.package .. "; see :MasonLog", vim.log.levels.ERROR)
              end)
            end)
            package:install()
          else
            vim.notify("Mason package unavailable: " .. server.package .. "; see :MasonLog", vim.log.levels.ERROR)
          end
        end
      end
    end)
  end
else
  vim.notify("Mason or nvim-lspconfig is not installed; run chezmoi apply", vim.log.levels.WARN)
end

-- netrw
vim.g.netrw_banner = 0
vim.g.netrw_liststyle = 3

-- Filetypes
vim.api.nvim_create_autocmd("FileType", {
  pattern = { "make", "go" },
  callback = function() vim.opt_local.expandtab = false end,
})
vim.api.nvim_create_autocmd("FileType", {
  pattern = { "yaml", "json", "javascript", "typescript", "html", "css", "ruby", "lua", "sh", "zsh", "vim", "toml" },
  callback = function()
    vim.opt_local.tabstop = 2
    vim.opt_local.shiftwidth = 2
    vim.opt_local.softtabstop = 2
  end,
})
vim.api.nvim_create_autocmd("FileType", {
  pattern = { "gitcommit", "markdown", "text" },
  callback = function() vim.opt_local.spell = true end,
})
vim.api.nvim_create_autocmd("FileType", {
  pattern = "gitcommit",
  callback = function()
    vim.opt_local.textwidth = 72
    vim.opt_local.colorcolumn = "+1"
  end,
})

local vim_local = vim.fn.expand("~/.vimrc.local")
if vim.fn.filereadable(vim_local) == 1 then
  vim.cmd.source(vim.fn.fnameescape(vim_local))
end
local local_config = vim.fn.stdpath("config") .. "/init.lua.local"
if vim.fn.filereadable(local_config) == 1 then
  dofile(local_config)
end
