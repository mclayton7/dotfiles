-- Managed by chezmoi. Windows only: Neovim looks here (%LOCALAPPDATA%\nvim), not in ~/.config/nvim.
-- Loads the shared config, so edit that instead: `chezmoi edit ~/.config/nvim/init.lua`.
local config = vim.fn.expand("~/.config/nvim")
vim.opt.runtimepath:prepend(config)
dofile(config .. "/init.lua")

-- The shared config looks for init.lua.local in stdpath("config"), which is this folder on Windows.
local local_config = config .. "/init.lua.local"
if vim.fn.filereadable(local_config) == 1 then
  dofile(local_config)
end
