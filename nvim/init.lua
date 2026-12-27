-- Neovim in Blue Hour. Press space for a menu of all keys.
--   lua/rice/      made for this setup: options, keys, ribbon, start screen, mouse hover, Claude pane
--   lua/plugins/   plugins by task: look, find, edit, code, git, run (debugger and tests), ai
--   colors/        the theme, same colors as Ghostty and tmux
vim.loader.enable()
vim.g.mapleader, vim.g.maplocalleader = " ", "\\"

require("rice.options")
vim.cmd.colorscheme("bluehour")
require("rice.ribbon")
require("rice.keys")
require("rice.events")

local lazy = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not vim.uv.fs_stat(lazy) then
  print("Installing plugins …")
  local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", "https://github.com/folke/lazy.nvim.git", lazy })
  if vim.v.shell_error ~= 0 then error("Could not download lazy.nvim:\n" .. out) end
end
vim.opt.rtp:prepend(lazy)
require("lazy").setup("plugins", {
  defaults = { lazy = true }, -- plugins load when they are needed
  install = { colorscheme = { "bluehour" } },
  change_detection = { notify = false },
  rocks = { enabled = false },
  ui = { border = "rounded", backdrop = 100, title = " plugins " },
  performance = { rtp = { disabled_plugins = { "gzip", "netrwPlugin", "tarPlugin", "tohtml", "tutor", "zipPlugin" } } },
})
