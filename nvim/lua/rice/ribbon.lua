-- The ribbon at the bottom and the pills for open files at the top, in the shapes
-- and colors of the tmux ribbon. Everything in them can be clicked.
local M = {}
local c = vim.g.rice_colors
local LEFT, RIGHT = "", "" -- round ends

local function colors()
  c = vim.g.rice_colors
  local set = vim.api.nvim_set_hl
  for name, color in pairs({ Pink = c.pink, Blue = c.blue, Violet = c.violet, Green = c.green, Yellow = c.yellow, Rose = c.rose, Dark = c.raised }) do
    local ink = name == "Dark" and c.text or c.ink
    set(0, "Rice" .. name, { fg = ink, bg = color, bold = name ~= "Dark" })
    set(0, "RiceCap" .. name, { fg = color })
  end
  set(0, "RiceJoin", { fg = c.blue, bg = c.violet })
  set(0, "RiceDim", { fg = c.comment })
  set(0, "RiceDarkDim", { fg = c.soft, bg = c.raised })
  set(0, "RiceName", { fg = c.text, bold = true })
  for name, color in pairs({ Add = c.green, Change = c.blue, Delete = c.red, Error = c.red, Warn = c.yellow, Info = c.cyan, Hint = c.violet }) do set(0, "RiceText" .. name, { fg = color }) end
end
colors()
vim.api.nvim_create_autocmd("ColorScheme", { callback = colors })

local function plain(text) return (text:gsub("%%", "%%%%")) end
local function pill(color, text) return ("%%#RiceCap%s#%s%%#Rice%s#%s%%#RiceCap%s#%s%%*"):format(color, LEFT, color, text, color, RIGHT) end
local function click(name, text) return ("%%@v:lua.Rice%s@%s%%X"):format(name, text) end
local function icon(name, kind)
  local ok, icons = pcall(require, "mini.icons")
  if not ok then return "󰈔", "RiceDim" end
  return icons.get(kind or "file", name)
end

local modes = {
  n = { "Pink", "normal" }, i = { "Blue", "insert" }, v = { "Violet", "select" }, V = { "Violet", "lines" }, ["\22"] = { "Violet", "block" },
  s = { "Violet", "snippet" }, S = { "Violet", "snippet" }, c = { "Yellow", "command" }, R = { "Rose", "replace" }, t = { "Green", "terminal" }, r = { "Yellow", "prompt" },
}

-- What a language server is busy with, until it is done
local busy, shown = "", 0
vim.api.nvim_create_autocmd("LspProgress", {
  callback = function(ev)
    local value = ev.data.params.value
    if type(value) ~= "table" then return end
    busy = value.kind == "end" and "" or table.concat({ value.title or "", value.percentage and value.percentage .. "%" or nil }, " ")
    if value.kind == "report" and vim.uv.now() - shown < 150 then return end
    shown = vim.uv.now()
    vim.cmd.redrawstatus()
  end,
})

local function file()
  local buf = vim.api.nvim_get_current_buf()
  local name, kind = vim.api.nvim_buf_get_name(buf), vim.bo[buf].filetype
  if vim.bo[buf].buftype ~= "" then return "%#RiceDim#" .. plain(kind:gsub("^snacks_", ""):gsub("_", " ")) end
  if name == "" then return "%#RiceDim#new file" end
  name = vim.fn.fnamemodify(name, ":~:.")
  local dir, tail = name:match("^(.*/)([^/]+)$")
  if dir and #dir > 40 then dir = vim.fn.pathshorten(dir) end
  local sign, color = icon(tail or name)
  return ("%%#%s#%s %%#RiceDim#%s%%#RiceName#%s%s"):format(color, sign, plain(dir or ""), plain(tail or name),
    (vim.bo[buf].modified and " %#RiceTextWarn#●" or "") .. (vim.bo[buf].readonly and " %#RiceTextError#󰌾" or ""))
end

local function git()
  local head, count = vim.b.gitsigns_head, vim.b.gitsigns_status_dict or {}
  if not head or head == "" then return "" end
  local out = " %#RiceCapPink#󰘬 " .. plain(head)
  for _, k in ipairs({ { "added", "Add", "+" }, { "changed", "Change", "~" }, { "removed", "Delete", "-" } }) do
    if (count[k[1]] or 0) > 0 then out = out .. (" %%#RiceText%s#%s%d"):format(k[2], k[3], count[k[1]]) end
  end
  return click("Git", out)
end

local function problems()
  local count, out = vim.diagnostic.count(0), ""
  for i, k in ipairs({ { "Error", "󰅙" }, { "Warn", "󰀦" }, { "Info", "󰋼" }, { "Hint", "󰌵" } }) do
    if count[i] then out = out .. ("%%#RiceText%s#%s %d "):format(k[1], k[2], count[i]) end
  end
  return out == "" and "" or click("Problems", out)
end

local function language()
  local names = {}
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = 0 })) do names[#names + 1] = client.name end
  local kind = vim.bo.filetype
  if kind == "" then kind = "text" end
  local sign = icon(kind, "filetype")
  return (" %s %s%s "):format(sign, plain(kind), #names > 0 and " 󰒋 " .. #names or "")
end

function M.line()
  local mode = modes[vim.fn.mode()] or modes.n
  local wide = vim.o.columns >= 100
  local left = pill(mode[1], " " .. mode[2] .. " ") .. " " .. file() .. " " .. (wide and git() or "")
  local right = ""
  local recording = vim.fn.reg_recording()
  if recording ~= "" then right = right .. "%#RiceTextError#● recording " .. recording .. "  " end
  if vim.v.hlsearch == 1 then
    local ok, found = pcall(vim.fn.searchcount, { maxcount = 999, timeout = 20 })
    if ok and found.total and found.total > 0 then right = right .. ("%%#RiceDim#󰍉 %d of %d  "):format(found.current, found.total) end
  end
  if wide and busy ~= "" then right = right .. "%#RiceDim#󰔟 " .. plain(busy) .. "  " end
  if vim.bo.buftype ~= "" then return left .. "%=" .. right end
  right = right .. problems()
  right = right .. "%#RiceCapViolet#" .. LEFT .. "%#RiceViolet#" .. click("Language", language()) .. "%#RiceJoin#" .. LEFT .. "%#RiceBlue# %l:%c  %P %#RiceCapBlue#" .. RIGHT .. "%*"
  return left .. "%=" .. right
end

-- One pill for each open file, as soon as there are two
local function open_files()
  return vim.tbl_filter(function(b) return vim.bo[b].buflisted and vim.bo[b].buftype == "" and (vim.api.nvim_buf_get_name(b) ~= "" or vim.bo[b].modified) end, vim.api.nvim_list_bufs())
end
-- Around the pills of open files: the project above the left panel, run and debug on the right
function M.sides()
  local panels = package.loaded["rice.panels"]
  if not panels or not panels.active() then return "", "", 0 end
  local pages, more = vim.api.nvim_list_tabpages(), ""
  if #pages > 1 then -- a comparison is open in its own tab page
    for i, page in ipairs(pages) do more = more .. ("%%%dT%%#%s# %d %%T"):format(i, page == vim.api.nvim_get_current_tabpage() and "RiceCapPink" or "RiceDim", i) end
  end
  local column, before = panels.code_column(), ""
  if column > 8 then
    local name = vim.fn.fnamemodify(vim.fn.getcwd(), ":t")
    local room = column - 6
    if vim.fn.strdisplaywidth(name) > room then name = vim.fn.strcharpart(name, 0, room - 1) .. "…" end
    before = " %@v:lua.RiceProject@%#RiceCapBlue#\u{f024b} %#RicePanelTitle#" .. plain(name) .. "%X" .. (" "):rep(column - vim.fn.strdisplaywidth(name) - 3)
  else
    before, column = "    ", 4
  end
  local run = package.loaded["rice.terminals"]
  local running, name = run and run.running(), run and run.run_name()
  local text = running and "%@v:lua.RiceStop@%#RiceTextError# \u{f04db} stop %X" or "%@v:lua.RiceRun@%#RiceTextAdd# \u{f040a} %#RiceDim#" .. plain(name or "run") .. " %X"
  local after = more .. text .. "%@v:lua.RiceDebugStart@%#RiceCapPink# \u{f00e4} %X  "
  return before, after, column + vim.fn.strdisplaywidth(name or "run") + 12 + (#pages > 1 and #pages * 3 or 0)
end
function _G.RiceProject() require("snacks").picker.projects() end
function _G.RiceRun(_, _, button) require("rice.terminals").run(button == "r") end
function _G.RiceStop() require("rice.terminals").stop() end
function _G.RiceDebugStart() require("dap").continue() end

function M.tabs()
  local files, names, seen = open_files(), {}, {}
  for _, b in ipairs(files) do
    local name = vim.fs.basename(vim.api.nvim_buf_get_name(b))
    names[b] = name == "" and "new file" or name
    seen[names[b]] = (seen[names[b]] or 0) + 1
  end
  local parts, width, current, at = {}, {}, vim.api.nvim_get_current_buf(), 1
  for i, b in ipairs(files) do
    local name = names[b]
    if seen[name] > 1 then name = vim.fs.basename(vim.fs.dirname(vim.api.nvim_buf_get_name(b))) .. "/" .. name end -- same name twice: show the folder
    local on = b == current
    if on then at = i end
    local sign = icon(names[b])
    local color = on and "Pink" or "Dark"
    local close = vim.bo[b].modified and "●" or "󰅖"
    parts[i] = ("%%%d@v:lua.RiceOpen@"):format(b) .. ("%%#RiceCap%s#%s%%#Rice%s#%s %s "):format(color, LEFT, color, sign, plain(name))
      .. ("%%%d@v:lua.RiceClose@"):format(b) .. (on and "" or "%#RiceDarkDim#") .. close .. ("%%#RiceCap%s#%s%%X%%* "):format(color, RIGHT)
    width[i] = vim.fn.strdisplaywidth(name) + 8
  end
  local before, after, taken = M.sides()
  -- Too many for one line: keep those around the current file
  local first, last, used = at, at, (width[at] or 0) + taken
  while true do
    local grew = false
    if parts[last + 1] and used + width[last + 1] < vim.o.columns - 6 then last = last + 1; used = used + width[last]; grew = true end
    if first > 1 and used + width[first - 1] < vim.o.columns - 6 then first = first - 1; used = used + width[first]; grew = true end
    if not grew then break end
  end
  return before .. (first > 1 and "%#RiceDim#‹ " or "") .. table.concat(parts, "", math.min(first, #parts + 1), last > #parts and #parts or last) .. (last < #parts and "%#RiceDim#›" or "") .. "%*%=" .. after
end

function _G.RiceOpen(buf, _, button)
  if button == "m" then return _G.RiceClose(buf) end
  local panels = package.loaded["rice.panels"]
  if panels and panels.here() then panels.code() elseif vim.bo.buftype ~= "" then vim.cmd.wincmd("p") end
  vim.api.nvim_set_current_buf(buf)
end
function _G.RiceClose(buf) require("snacks").bufdelete(buf) end
function _G.RiceGit() require("rice.dock").toggle("gitter") end
function _G.RiceProblems() require("rice.dock").toggle("problems") end
function _G.RiceLanguage() vim.cmd("checkhealth vim.lsp") end

function M.step(by) -- to the next or previous file
  local files, current = open_files(), vim.api.nvim_get_current_buf()
  for i, b in ipairs(files) do
    if b == current then return vim.api.nvim_set_current_buf(files[(i - 1 + by) % #files + 1]) end
  end
  if files[1] then vim.api.nvim_set_current_buf(files[1]) end
end

vim.o.statusline = "%!v:lua.require'rice.ribbon'.line()"
vim.o.tabline = "%!v:lua.require'rice.ribbon'.tabs()"
vim.o.showtabline = 0
vim.api.nvim_create_autocmd({ "BufAdd", "BufDelete", "BufEnter", "BufWipeout", "BufFilePost" }, {
  callback = vim.schedule_wrap(function()
    local want = (#open_files() > 1 or package.loaded["rice.panels"]) and 2 or 0
    if vim.o.showtabline ~= want then vim.o.showtabline = want end
  end),
})
vim.api.nvim_create_autocmd({ "RecordingEnter", "RecordingLeave", "DiagnosticChanged", "LspAttach" }, { callback = vim.schedule_wrap(function() vim.cmd.redrawstatus() end) })
vim.api.nvim_create_autocmd("User", { pattern = "GitSignsUpdate", callback = vim.schedule_wrap(function() vim.cmd.redrawstatus() end) })

return M
