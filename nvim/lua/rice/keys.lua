-- Keys. <D- is cmd: Ghostty sends those to tmux, and tmux passes them on to Neovim
-- only (see "Mac shortcuts" in ghostty/config and tmux/tmux.conf).
local map = function(mode, keys, to, desc, opts) vim.keymap.set(mode, keys, to, vim.tbl_extend("force", { desc = desc, silent = true }, opts or {})) end
local snacks = function(name, ...) local args = { ... }; return function() local f = require("snacks"); for part in name:gmatch("[^.]+") do f = f[part] end; f(unpack(args)) end end

local panel = function(what, ...) local args = { ... }; return function() if vim.fn.mode() ~= "n" then vim.cmd.stopinsert() end require("rice.dock")[what](unpack(args)) end end

-- ---- Mac shortcuts ----
map({ "n", "i", "x" }, "<D-p>", snacks("picker.smart"), "Open file")
map({ "n", "i", "x" }, "<D-S-f>", snacks("picker.grep"), "Search in all files")
map({ "n", "i", "x" }, "<D-S-o>", snacks("picker.lsp_symbols"), "Go to symbol")
map({ "n", "i", "x", "t" }, "<D-b>", panel("toggle_side", "left"), "Left panel: files")
map({ "n", "i", "x", "t" }, "<D-j>", panel("toggle_side", "bottom"), "Panel below: terminal")
map({ "n", "i", "x", "t" }, "<D-l>", panel("toggle", "claude"), "Claude Code")
map({ "n", "i", "x", "t" }, "<D-S-x>", panel("toggle", "extensions"), "Extensions")
map({ "n", "i", "x", "t" }, "<D-S-g>", panel("toggle", "git"), "Changes")
map({ "n", "i", "x", "t" }, "<D-r>", function() vim.cmd.stopinsert(); require("rice.dock"); require("rice.terminals").run() end, "Run this project, or this file")
map({ "n", "i", "x" }, "<D-s>", "<cmd>silent! update<cr><esc>", "Save")
map({ "n", "i" }, "<D-f>", "<esc>/", "Find in file", { silent = false })
map("x", "<D-f>", "<esc>/\\%V", "Find in selection", { silent = false })
map("n", "<D-/>", "gcc", "Comment line", { remap = true })
map("x", "<D-/>", "gcgv", "Comment lines", { remap = true })
map("i", "<D-/>", "<cmd>normal gcc<cr>", "Comment line")
map({ "n", "i" }, "<D-z>", "<cmd>undo<cr>", "Undo")
map({ "n", "i" }, "<D-S-z>", "<cmd>redo<cr>", "Redo")
map({ "n", "i", "x" }, "<D-.>", function() vim.lsp.buf.code_action() end, "Quick fix")
map("x", "<D-c>", '"+ygv', "Copy")
map("x", "<D-x>", '"+d', "Cut")
map({ "n", "x" }, "<D-Left>", "^", "Start of line")
map({ "n", "x" }, "<D-Right>", "$", "End of line")
map("i", "<D-Left>", "<C-o>^", "Start of line")
map("i", "<D-Right>", "<End>", "End of line")

-- ---- Windows: ctrl + h j k l, also out into the next tmux pane ----
for key, side in pairs({ h = "L", j = "D", k = "U", l = "R" }) do
  local go = function()
    local panels = package.loaded["rice.panels"]
    if panels and panels.here() then
      if panels.go(key) then return end
    else
      local before = vim.api.nvim_get_current_win()
      vim.cmd.wincmd(key)
      if vim.api.nvim_get_current_win() ~= before or vim.api.nvim_win_get_config(0).relative ~= "" then return end
    end
    if vim.env.TMUX then vim.system({ "tmux", "select-pane", "-t", vim.env.TMUX_PANE, "-" .. side }) end
  end
  map({ "n", "t" }, "<C-" .. key .. ">", go, "Window " .. ({ h = "left", j = "below", k = "above", l = "right" })[key])
end
map("n", "<C-Up>", "<cmd>resize +2<cr>", "Taller window")
map("n", "<C-Down>", "<cmd>resize -2<cr>", "Shorter window")
map("n", "<C-Left>", "<cmd>vertical resize -3<cr>", "Narrower window")
map("n", "<C-Right>", "<cmd>vertical resize +3<cr>", "Wider window")
map("n", "<leader>|", "<C-w>v", "Split right")
map("n", "<leader>-", "<C-w>s", "Split below")
map("n", "<leader>w", "<C-w>", "Windows", { remap = true })

-- ---- Moving and editing ----
map({ "n", "x" }, "j", "v:count == 0 ? 'gj' : 'j'", nil, { expr = true })
map({ "n", "x" }, "k", "v:count == 0 ? 'gk' : 'k'", nil, { expr = true })
map("n", "<esc>", "<cmd>nohlsearch<cr><esc>", "Clear search")
map("n", "n", "'Nn'[v:searchforward] . 'zv'", "Next match", { expr = true })
map("n", "N", "'nN'[v:searchforward] . 'zv'", "Previous match", { expr = true })
map("n", "<A-Down>", "<cmd>move .+1<cr>==", "Move line down")
map("n", "<A-Up>", "<cmd>move .-2<cr>==", "Move line up")
map("x", "<A-Down>", ":move '>+1<cr>gv=gv", "Move lines down")
map("x", "<A-Up>", ":move '<-2<cr>gv=gv", "Move lines up")
map("x", "<", "<gv")
map("x", ">", ">gv")
map("x", "p", "P", "Paste, and keep what was copied")
map({ "n", "x" }, "x", '"_x', "Delete letter without copying it")
map("t", "<esc><esc>", "<C-\\><C-n>", "Leave typing in the terminal")

-- ---- Files ----
map("n", "<S-l>", function() require("rice.ribbon").step(1) end, "Next open file")
map("n", "<S-h>", function() require("rice.ribbon").step(-1) end, "Previous open file")
map("n", "<leader><space>", snacks("picker.smart"), "Open file")
map("n", "<leader>/", snacks("picker.grep"), "Search in all files")
map("n", "<leader>,", snacks("picker.buffers"), "Open files")
map("n", "<leader>e", panel("open", "files"), "Go to the file tree")
map("n", "<leader>x", snacks("bufdelete"), "Close file")
map("n", "<leader>X", snacks("bufdelete.other"), "Close other files")
map("n", "<leader>n", "<cmd>enew<cr>", "New file")
map("n", "<leader>?", snacks("picker.keymaps"), "All keys")
map("n", "<leader>:", snacks("picker.commands"), "Commands")

map("n", "<leader>ff", snacks("picker.files"), "Files")
map("n", "<leader>fr", snacks("picker.recent"), "Recent files")
map("n", "<leader>fp", snacks("picker.projects"), "Projects")
map("n", "<leader>fg", snacks("picker.git_files"), "Files in git")
map("n", "<leader>fc", snacks("picker.files", { cwd = vim.fn.stdpath("config"), follow = true }), "Neovim settings")
map("n", "<leader>fR", snacks("rename.rename_file"), "Rename file and fix imports")

map({ "n", "x" }, "<leader>sw", snacks("picker.grep_word"), "This word")
map("n", "<leader>sb", snacks("picker.lines"), "Lines in this file")
map("n", "<leader>sh", snacks("picker.help"), "Help")
map("n", "<leader>sd", snacks("picker.diagnostics"), "Problems")
map("n", "<leader>ss", snacks("picker.lsp_symbols"), "Symbols in this file")
map("n", "<leader>sS", snacks("picker.lsp_workspace_symbols"), "Symbols in the project")
map("n", "<leader>sm", snacks("picker.marks"), "Marks")
map("n", "<leader>sj", snacks("picker.jumps"), "Places you were")
map("n", "<leader>su", snacks("picker.undo"), "Undo history")
map("n", "<leader>si", snacks("picker.icons"), "Icons")
map("n", "<leader>s.", snacks("picker.resume"), "Last search again")

-- ---- Panels: also the icons at the edges of the window ----
for key, p in pairs({ f = { "files", "Files" }, c = { "git", "Changes" }, s = { "search", "Find and replace" }, x = { "extensions", "Extensions" }, o = { "outline", "Outline" }, a = { "claude", "Claude Code" },
  t = { "terminal", "Terminal" }, p = { "problems", "Problems" }, r = { "run", "Run" }, e = { "tests", "Tests" }, d = { "debug", "Debug" }, g = { "gitter", "Gitter" } }) do
  map("n", "<leader>o" .. key, panel("toggle", p[1]), p[2])
end
map("n", "<leader>ob", panel("bigger"), "Bigger or smaller")
map("n", "<leader>oh", panel("only_code"), "Hide all, or bring them back")
map("n", "<leader>cr", function() require("rice.dock"); require("rice.terminals").run() end, "Run (cmd+r)")
map("n", "<leader>cR", function() require("rice.dock"); require("rice.terminals").run(true) end, "Run something else")

-- ---- Git ----
map("n", "<leader>gg", panel("toggle", "gitter"), "Gitter: branches and history")
map("n", "<leader>gc", panel("toggle", "git"), "Changes and commit")
map("n", "<leader>gz", snacks("lazygit"), "lazygit")
map("n", "<leader>gl", snacks("picker.git_log"), "History")
map("n", "<leader>gf", function() require("rice.dock").gitter("log", "%") end, "History of this file")
map("n", "<leader>gB", function() require("rice.dock").gitter("blame", "%:#") end, "Who wrote this file")
map("n", "<leader>gs", snacks("picker.git_status"), "Changed files")
map({ "n", "x" }, "<leader>go", snacks("gitbrowse"), "Open on GitHub")

-- ---- Code (gd, gr… come alive with a language server, see plugins/code.lua) ----
map("n", "<M-LeftMouse>", "<LeftMouse><cmd>lua vim.lsp.buf.definition()<cr>", "Go to definition")
map("n", "[d", function() vim.diagnostic.jump({ count = -1 }) end, "Previous problem")
map("n", "]d", function() vim.diagnostic.jump({ count = 1 }) end, "Next problem")
map("n", "]e", function() vim.diagnostic.jump({ count = 1, severity = vim.diagnostic.severity.ERROR }) end, "Next error")
map("n", "[e", function() vim.diagnostic.jump({ count = -1, severity = vim.diagnostic.severity.ERROR }) end, "Previous error")

-- ---- Look ----
map("n", "<leader>ub", function()
  vim.g.rice_solid = not vim.g.rice_solid
  vim.cmd.colorscheme("bluehour")
end, "Solid background on or off")
map("n", "<leader>uw", "<cmd>set wrap!<cr>", "Wrap lines on or off")
map("n", "<leader>un", "<cmd>set relativenumber!<cr>", "Relative numbers on or off")
map("n", "<leader>uh", function() vim.lsp.inlay_hint.enable(not vim.lsp.inlay_hint.is_enabled()) end, "Type hints on or off")
map("n", "<leader>us", "<cmd>set spell!<cr>", "Spelling on or off")
map("n", "<leader>uf", function()
  vim.g.no_format = not vim.g.no_format
  vim.notify("Format when saving: " .. (vim.g.no_format and "off" or "on"))
end, "Format when saving on or off")
map("n", "<leader>uz", snacks("zen"), "Only this file (zen)")
map("n", "<leader>um", snacks("picker.notifications"), "Past messages")
map("n", "<leader>ut", "<cmd>packadd nvim.undotree | Undotree<cr>", "Undo tree")

map("n", "<leader>qx", panel("open", "extensions"), "Extensions")
map("n", "<leader>ql", "<cmd>Lazy<cr>", "Plugins")
map("n", "<leader>qm", "<cmd>Mason<cr>", "Language tools")
map("n", "<leader>qq", "<cmd>qall<cr>", "Quit")
