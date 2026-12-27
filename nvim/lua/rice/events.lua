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
on("FileType", { pattern = { "help", "qf", "checkhealth", "man", "lspinfo", "dap-view", "nvim-undotree", "neotest-output", "neotest-summary", "neotest-output-panel", "grug-far" }, callback = function(ev)
  vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = ev.buf, silent = true, nowait = true })
end })

-- Splits keep their share when the window changes size
on("VimResized", { callback = function() vim.cmd("tabdo wincmd =") end })

-- The mouse preview is needed only after the start
on("UIEnter", { once = true, callback = function() vim.schedule(function() require("rice.hover") end) end })
