-- Which files are open, written down while you work. A normal exit saves the whole session and
-- removes this list, so it only matters after a crash. bin/keep opens Neovim again then.
local M = {}
local folder = vim.fn.stdpath("state") .. "/rice/open"
local timer = vim.uv.new_timer()

local function list() return folder .. "/" .. vim.fn.getcwd():gsub("[\\/:]+", "%%") end

local function wanted(buf)
  return vim.bo[buf].buflisted and vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) ~= "" and vim.bo[buf].filetype ~= "gitcommit" and vim.bo[buf].filetype ~= "gitrebase"
end

local function save()
  local here, files = vim.api.nvim_get_current_buf(), {}
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if wanted(buf) then files[#files + 1] = vim.api.nvim_buf_get_name(buf) end
  end
  if #files == 0 then vim.uv.fs_unlink(list()); return end
  local front = wanted(here) and vim.api.nvim_buf_get_name(here) or files[#files]
  local line = wanted(here) and vim.api.nvim_win_get_cursor(0)[1] or 1
  vim.fn.mkdir(folder, "p", tonumber("700", 8))
  pcall(vim.fn.writefile, { vim.json.encode({ files = files, front = front, line = line }) }, list())
end

-- True if there was a list, and its files are open now
function M.open()
  local ok, text = pcall(vim.fn.readfile, list())
  local good, was = pcall(vim.json.decode, ok and text[1] or "")
  if not good or type(was) ~= "table" or type(was.files) ~= "table" then return false end
  local found = false
  for _, file in ipairs(was.files) do
    if vim.uv.fs_stat(file) then
      vim.cmd.badd(vim.fn.fnameescape(file))
      found = true
    end
  end
  if not found then return false end
  if vim.uv.fs_stat(was.front) then
    vim.cmd.edit(vim.fn.fnameescape(was.front))
    pcall(vim.api.nvim_win_set_cursor, 0, { was.line, 0 })
  else
    vim.cmd("silent! blast")
  end
  return true
end

local group = vim.api.nvim_create_augroup("rice_recover", { clear = true })
vim.api.nvim_create_autocmd({ "BufEnter", "BufDelete", "BufWritePost" }, { group = group, callback = function()
  if vim.v.vim_did_enter == 1 then timer:start(1000, 0, vim.schedule_wrap(save)) end
end })
-- Not VimLeavePre: the session has to be saved before the list goes
vim.api.nvim_create_autocmd("VimLeave", { group = group, callback = function()
  timer:stop()
  vim.uv.fs_unlink(list())
end })

return M
