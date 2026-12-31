local on = function(event, opts) vim.api.nvim_create_autocmd(event, vim.tbl_extend("force", { group = vim.api.nvim_create_augroup("rice", { clear = false }) }, opts)) end

-- Flash what was copied
on("TextYankPost", { callback = function() vim.hl.hl_op({ higroup = "IncSearch", timeout = 140 }) end })

-- Open files where you left them
on("BufReadPost", { callback = function(ev)
  local mark = vim.api.nvim_buf_get_mark(ev.buf, '"')
  if vim.bo[ev.buf].filetype ~= "gitcommit" and mark[1] > 0 and mark[1] <= vim.api.nvim_buf_line_count(ev.buf) then pcall(vim.api.nvim_win_set_cursor, 0, mark) end
end })

-- Make missing folders when saving
on("BufWritePre", { callback = function(ev)
  if not ev.match:match("^%w%w+:[\\/][\\/]") then vim.fn.mkdir(vim.fn.fnamemodify(ev.match, ":p:h"), "p") end
end })

-- Colors, folds and indents from the code itself, for every language with a parser
on("FileType", { callback = function(ev)
  if vim.bo[ev.buf].buftype ~= "" and vim.bo[ev.buf].filetype ~= "help" then return end
  if pcall(vim.treesitter.start, ev.buf) and vim.treesitter.query.get(vim.treesitter.language.get_lang(ev.match) or ev.match, "indents") then
    vim.bo[ev.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
  end
end })

-- Indents that languages agree on
on("FileType", { pattern = { "go", "make", "gomod" }, callback = function() vim.bo.expandtab = false; vim.bo.shiftwidth = 4; vim.bo.tabstop = 4 end })
on("FileType", { pattern = { "python", "rust", "kotlin", "java", "swift", "c", "cpp" }, callback = function() vim.bo.shiftwidth = 4; vim.bo.tabstop = 4 end })

-- Text to read wraps
on("FileType", { pattern = { "markdown", "text", "gitcommit" }, callback = function() vim.wo[0][0].wrap = true end })

-- q closes helper windows
on("FileType", { pattern = { "help", "qf", "checkhealth", "man", "lspinfo", "nvim-undotree", "neotest-output" }, callback = function(ev)
  vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = ev.buf, silent = true, nowait = true })
end })

-- The first real file brings the tool panels. Not for commit messages, and not when comparing files.
local function begin()
  local buf, kind = vim.api.nvim_get_current_buf(), vim.bo.filetype
  if vim.g.rice_begun or vim.bo[buf].buftype ~= "" or vim.api.nvim_buf_get_name(buf) == "" or vim.wo.diff or vim.o.columns < 60 then return end
  if kind == "gitcommit" or kind == "gitrebase" or vim.api.nvim_win_get_config(0).relative ~= "" then return end
  vim.g.rice_begun = true
  require("rice.dock").start()
end
on("VimEnter", { callback = function()
  local folder = vim.fn.argc() == 1 and vim.fn.isdirectory(vim.fn.argv(0)) == 1 and vim.fn.fnamemodify(vim.fn.argv(0), ":p")
  if folder and not vim.wo.diff then require("rice.start").here(folder) else begin() end
end })
on({ "BufReadPost", "BufNewFile", "BufWinEnter" }, { callback = function() if vim.v.vim_did_enter == 1 and not vim.g.rice_begun then vim.schedule(begin) end end })

on("FileType", { pattern = { "dap-view", "dap-repl", "neotest-summary", "neotest-output-panel", "grug-far", "trouble" }, callback = function(ev)
  vim.keymap.set("n", "q", function()
    local panels = require("rice.dock")
    local name = panels.focused()
    if name then panels.hide(name) else vim.cmd.close() end
  end, { buffer = ev.buf, silent = true, nowait = true })
end })

-- The mouse preview is needed only after the start
on("UIEnter", { once = true, callback = function() vim.schedule(function() require("rice.hover") end) end })

-- After a crash, the open files come back
require("rice.recover")
