-- The logo on the start screen: src/logo.c plays the animation of fastfetch once.
-- It prints one short command for each frame, and Neovim passes that on to Ghostty.
-- The cells of the logo carry a private character, and their color is the image's number.
local M = {}
local program = vim.env.HOME .. "/.cache/rice/logo"
local id = 0x593a00 + vim.fn.getpid() % 200
local job

local function marks() -- row and column marks, from the program itself so both agree
  local out = vim.system({ program, "hold", tostring(id) }, { text = true }):wait(500)
  local rows = {}
  for line in (out.stdout or ""):gmatch("[^\n]+") do rows[#rows + 1] = (line:gsub("\27%[[%d;]*m", "")) end
  return rows
end

function M.header() -- the empty logo, or nothing where it does not fit
  if vim.fn.executable(program) == 0 or vim.o.lines < 30 or vim.o.columns < 60 then return nil end
  local rows = marks()
  if #rows ~= 15 or not rows[1]:find(vim.fn.nr2char(0x10eeee), 1, true) then return nil end -- another terminal
  vim.api.nvim_set_hl(0, "RiceLogo", { fg = ("#%06x"):format(id) })
  M.fits = true
  return { text = { { table.concat(rows, "\n"), hl = "RiceLogo" } }, align = "center", padding = 1 }
end

function M.play()
  if not M.fits or job then return end
  local cell = { "17", "37" }
  if vim.env.TMUX then
    local w, h = vim.fn.system({ "tmux", "display-message", "-p", "#{client_cell_width} #{client_cell_height}" }):match("(%d+) (%d+)")
    if w and tonumber(w) > 3 then cell = { w, h } end
  end
  job = vim.fn.jobstart({ program, "pipe", tostring(id), "44", "15", cell[1], cell[2] }, {
    on_stdout = function(_, data) vim.api.nvim_ui_send(table.concat(data, "\n")) end,
    on_exit = function() job = nil end,
  })
end
function M.stop() if job then vim.fn.jobstop(job) end end

function M.projects() -- git folders on the Desktop, the ones you worked in last first
  local found = {}
  for _, top in ipairs({ "~/Desktop", "~/Desktop/Projects" }) do
    top = vim.fs.normalize(top)
    for name, kind in vim.fs.dir(top) do
      local used = kind == "directory" and vim.uv.fs_stat(top .. "/" .. name .. "/.git/index")
      if used then found[#found + 1] = { top .. "/" .. name, used.mtime.sec } end
    end
  end
  table.sort(found, function(a, b) return a[2] > b[2] end)
  return vim.tbl_map(function(p) return p[1] end, vim.list_slice(found, 1, 4))
end

-- The whole editor in a folder, also when there is nothing in it yet: the file tree with an
-- empty page beside it. "v ." and "v folder" come here too (events.lua).
function M.here(folder)
  if folder then
    vim.cmd.cd(vim.fn.fnameescape(folder))
    vim.cmd("silent! argdelete *")
  end
  vim.g.rice_begun = true
  local before = vim.api.nvim_get_current_buf()
  vim.cmd.enew()
  if folder and vim.api.nvim_buf_is_valid(before) and before ~= vim.api.nvim_get_current_buf() then vim.api.nvim_buf_delete(before, { force = true }) end
  local panels = require("rice.dock")
  panels.start({ files = false })
  if vim.o.columns >= 80 then panels.open("files", true) end
end

-- After a restart: the files that were open in this folder, or the folder without them.
function M.again()
  vim.schedule(function()
    if require("rice.recover").open() then return end -- it crashed the last time
    local ok, last = pcall(function()
      local files = require("persistence")
      return vim.uv.fs_stat(files.current()) or vim.uv.fs_stat(files.current({ branch = false }))
    end)
    if ok and last then require("persistence").load() else M.here() end
  end)
end

vim.api.nvim_create_autocmd("User", { pattern = "SnacksDashboardOpened", callback = function() vim.schedule(M.play) end })
vim.api.nvim_create_autocmd("User", { pattern = "SnacksDashboardClosed", callback = M.stop })
return M
