local o = vim.o

-- Lines and columns
o.number = true
o.relativenumber = true
o.cursorline = true
o.signcolumn = "yes"
o.scrolloff = 6
o.sidescrolloff = 8
o.wrap = false
o.linebreak = true -- where wrapping is on, break between words
o.breakindent = true
o.smoothscroll = true
o.fillchars = "eob: ,fold: ,foldopen:▾,foldclose:▸,foldsep: ,diff:╱"
o.list = true
o.listchars = "tab:  ,trail:·,nbsp:␣"

-- Indent: two spaces unless the file or an .editorconfig says otherwise (see events.lua)
o.expandtab = true
o.shiftwidth = 2
o.tabstop = 2
o.shiftround = true

-- Search
o.ignorecase = true
o.smartcase = true
o.inccommand = "split" -- shows a replacement while you type it
o.grepprg = "rg --vimgrep"

-- Files
o.undofile = true -- undo still works after closing a file
o.confirm = true -- asks instead of refusing to quit
o.swapfile = false
o.updatetime = 200
o.timeoutlen = 300
o.clipboard = "unnamedplus" -- one clipboard with the Mac

-- Windows
o.splitright = true
o.splitbelow = true
o.splitkeep = "screen"
o.laststatus = 3 -- one ribbon at the bottom, not one per window
o.showmode = false
o.cmdheight = 0
o.winborder = "rounded"
o.pumheight = 12
o.mouse = "a"
o.mousemoveevent = true -- for lua/rice/hover.lua
o.mousescroll = "ver:3,hor:4"
o.termguicolors = true
o.title = true
o.titlestring = "%{fnamemodify(getcwd(), ':t')}"
o.shortmess = o.shortmess .. "IcCsW"

-- Folds follow the code; everything starts open
o.foldlevel = 99
o.foldlevelstart = 99
o.foldmethod = "expr"
o.foldexpr = "v:lua.vim.treesitter.foldexpr()"
o.foldtext = ""

-- A thin line in every mode, as in the terminal. Its color is one shade off the
-- terminal's pink: that is how the shaders in ghostty/ know to dim the scenery.
o.guicursor = "n-v-c-sm-i-ci-ve-t:ver25-Cursor,r-cr:hor20-Cursor,o:hor50-Cursor"

-- Messages and the command line without "Press ENTER"
o.messagesopt = "hit-enter,history:500"
pcall(function() require("vim._core.ui2").enable({ msg = { targets = { default = "msg", progress = "msg" } } }) end)

-- Tools from Homebrew and Go also when Neovim was not started from the shell
for _, dir in ipairs({ "/opt/homebrew/bin", "/usr/local/go/bin", vim.env.HOME .. "/.cargo/bin" }) do
  if not (":" .. vim.env.PATH .. ":"):find(":" .. dir .. ":", 1, true) then vim.env.PATH = vim.env.PATH .. ":" .. dir end
end

-- No plugin here is written in these, and looking for Python alone takes 28 ms
for _, language in ipairs({ "python3", "node", "perl", "ruby" }) do vim.g["loaded_" .. language .. "_provider"] = 0 end

vim.filetype.add({ extension = { mdx = "markdown" } })
