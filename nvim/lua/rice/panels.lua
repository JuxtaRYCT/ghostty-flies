-- Tool panels around the code, laid out like IntelliJ:
--
--   strip | left panel | code … | right panel | strip
--         | bottom panel                      |
--
-- One panel at a time on each side. The strips are thin windows with an icon for each
-- panel; rice/hover.lua reports the mouse to them. What is in the panels comes from
-- rice/dock.lua, and rice/commit.lua, extensions.lua and terminals.lua draw their own.
local M = { all = {}, order = { left = {}, right = {}, bottom = {} }, shown = {}, last = { left = "files", right = "claude", bottom = "terminal" } }
local api, fn = vim.api, vim.fn
local STRIP = 4 -- columns
local ROOM = 100 -- narrower than this, files don't open by themselves
local SPLIT = { left = "left", right = "right", bottom = "below" }

local strips = {} -- left and right: { win, buf, rows = { [line] = panel name } }
local home, code -- the tab page with the panels, and the code window used last
local size, leaving = {}, {} -- sizes changed by hand, and panels to close when the next one is there
local set_to = {} -- the size arrange() gave each panel, to notice when you drag one
local over -- icon under the mouse: { side, name }
local tip -- its name, in a small window
local moving = false -- while windows are rearranged

local function valid(win) return win and api.nvim_win_is_valid(win) end
local function float(win) return api.nvim_win_get_config(win).relative ~= "" end
local function windows() return home and api.nvim_tabpage_is_valid(home) and vim.tbl_filter(function(w) return not float(w) end, api.nvim_tabpage_list_wins(home)) or {} end
local function quiet(run) -- without telling other plugins
  local before = vim.o.eventignore
  vim.o.eventignore = "all"
  local ok, result = pcall(run)
  vim.o.eventignore = before
  if not ok then error(result, 0) end
  return result
end

local function close_tip() if valid(tip) then api.nvim_win_close(tip, true) end tip = nil end

-- panel: side, icon, title, keys, size, open(focus), and maybe match(win), close(), focus(), actions, badge(), extra(), hint
function M.add(name, panel)
  panel.name, panel.id = name, #vim.tbl_keys(M.all) + 1
  M.all[name] = panel
  table.insert(M.order[panel.side], name)
end

-- ---- Which windows are what ----
function M.of(win) -- the panel a window belongs to
  if not valid(win) then return nil end
  local name = vim.w[win].rice_panel
  if name then return name end
  for _, side in ipairs({ "left", "right", "bottom" }) do
    for _, n in pairs({ M.shown[side], leaving[side] }) do
      local match = M.all[n].match
      if match and match(win, vim.bo[api.nvim_win_get_buf(win)].filetype) then return n end
    end
  end
end
function M.windows(name) return vim.tbl_filter(function(w) return M.of(w) == name end, windows()) end
function M.is_strip(win) return valid(win) and vim.w[win].rice_strip ~= nil end
local function is_code(win) return not M.is_strip(win) and not M.of(win) end
local function code_windows() return vim.tbl_filter(is_code, windows()) end

function M.code() -- go to the code
  if valid(code) and is_code(code) and api.nvim_win_get_tabpage(code) == home then return api.nvim_set_current_win(code) end
  local win = code_windows()[1]
  if win then api.nvim_set_current_win(win) end
end
function M.active() return home ~= nil and api.nvim_tabpage_is_valid(home) end
function M.here() return M.active() and api.nvim_get_current_tabpage() == home end
function M.code_column() -- where the code begins on the screen, for the pills of open files
  if not M.here() then return 0 end
  local first
  for _, w in ipairs(code_windows()) do
    local col = api.nvim_win_get_position(w)[2]
    if not first or col < first then first = col end
  end
  return first or 0
end

-- ---- Strips ----
local function hl_colors()
  local c = vim.g.rice_colors
  local set = api.nvim_set_hl
  set(0, "RiceStrip", { fg = c.comment })
  set(0, "RiceStripOver", { fg = c.white, bg = c.raised })
  set(0, "RiceStripOverCap", { fg = c.raised })
  set(0, "RiceStripOpen", { fg = c.pink, bg = c.raised })
  set(0, "RiceStripOn", { fg = c.ink, bg = c.pink })
  set(0, "RiceStripOnCap", { fg = c.pink })
  set(0, "RicePanelTitle", { fg = c.text, bold = true })
  set(0, "RicePanelTab", { fg = c.comment })
  set(0, "RicePanelButton", { fg = c.soft })
  set(0, "RiceTip", { fg = c.text, bg = c.raised })
  set(0, "RiceTipKey", { fg = c.pink, bg = c.raised, bold = true })
  set(0, "RiceOver", { bg = c.line })
end
hl_colors()
api.nvim_create_autocmd("ColorScheme", { callback = hl_colors })

local ns = api.nvim_create_namespace("rice.strips")
local digits = { ["0"] = "₀", "₁", "₂", "₃", "₄", "₅", "₆", "₇", "₈", "₉" }
local function layout(side, height) -- which icon is on which line; the bottom panels share the left strip
  local top = side == "left" and M.order.left or M.order.right
  local low = side == "left" and M.order.bottom or { "keys", "settings" }
  local step = height >= (#top + #low) * 2 + 1 and 2 or 1
  local rows = {}
  for i, name in ipairs(top) do rows[(i - 1) * step + 1] = name end
  for i, name in ipairs(low) do rows[height - (#low - i) * step - (step - 1)] = name end
  return rows
end
local buttons = { -- icons that are not panels
  keys = { icon = "\u{f030c}", title = "All keys", keys = "space ?", run = function() require("snacks").picker.keymaps() end },
  settings = { icon = "\u{f0493}", title = "Neovim settings", keys = "space f c", run = function() require("snacks").picker.files({ cwd = fn.stdpath("config"), follow = true }) end },
}

function M.draw()
  if not M.active() then return end
  local focused = M.here() and M.focused() or nil
  for side, strip in pairs(strips) do
    if valid(strip.win) then
      local height = api.nvim_win_get_height(strip.win)
      strip.rows = layout(side, height)
      local lines, marks = {}, {}
      for i = 1, height do lines[i] = "" end
      for row, name in pairs(strip.rows) do
        local p = M.all[name] or buttons[name]
        local open = p.side and M.shown[p.side] == name
        local look = open and (focused == name and "RiceStripOn" or "RiceStripOpen") or (over and over.name == name and "RiceStripOver") or nil
        if look then
          local cap = look == "RiceStripOn" and "RiceStripOnCap" or "RiceStripOverCap"
          lines[row] = "\u{e0b6}" .. p.icon .. " \u{e0b4}"
          marks[#marks + 1] = { row, 0, 3, cap }
          marks[#marks + 1] = { row, 3, #lines[row] - 3, look }
          marks[#marks + 1] = { row, #lines[row] - 3, #lines[row], cap }
        else
          lines[row] = " " .. p.icon .. "  "
          marks[#marks + 1] = { row, 0, #lines[row], "RiceStrip" }
        end
        local count, color = nil, nil
        if p.badge then count, color = p.badge() end
        if count and lines[row + 1] == "" then
          local text = type(count) == "string" and count or count > 99 and "₉₉" or tostring(count):gsub("%d", function(d) return digits[tonumber(d)] or digits[d] end)
          lines[row + 1] = " " .. text
          marks[#marks + 1] = { row + 1, 0, #lines[row + 1], color or "RiceDim" }
        end
      end
      local key = table.concat(lines, "\n") .. vim.inspect(marks)
      if strip.key ~= key then
        strip.key = key
        vim.bo[strip.buf].modifiable = true
        api.nvim_buf_set_lines(strip.buf, 0, -1, false, lines)
        vim.bo[strip.buf].modifiable = false
        api.nvim_buf_clear_namespace(strip.buf, ns, 0, -1)
        for _, m in ipairs(marks) do api.nvim_buf_set_extmark(strip.buf, ns, m[1] - 1, m[2], { end_col = m[3], hl_group = m[4] }) end
      end
    end
  end
end

local plain_window = { number = false, relativenumber = false, signcolumn = "no", foldcolumn = "0", statuscolumn = "", list = false, wrap = false, spell = false, cursorline = false }
local function options(win, more)
  for name, value in pairs(vim.tbl_extend("force", plain_window, more or {})) do api.nvim_set_option_value(name, value, { win = win, scope = "local" }) end
end
local function add_strip(side)
  local strip = strips[side] or {}
  if not strip.buf or not api.nvim_buf_is_valid(strip.buf) then
    strip.buf = api.nvim_create_buf(false, true)
    vim.bo[strip.buf].filetype = "rice-strip"
    vim.bo[strip.buf].modifiable = false
  end
  strip.win = quiet(function() return api.nvim_open_win(strip.buf, false, { split = side, win = -1, width = STRIP, focusable = false }) end)
  vim.w[strip.win].rice_strip = side
  options(strip.win, { winfixwidth = true, winfixbuf = true, winbar = "" })
  strip.key = nil
  strips[side] = strip
end

-- ---- Arranging ----
-- Plugins open their windows wherever they like. Moving each one to the outer edge, in
-- a fixed order, always ends in the picture at the top of this file.
function M.height() -- of the panel below, whichever it is, so that switching moves nothing
  return math.max(6, math.min(size.bottom or math.floor(vim.o.lines * 0.36), vim.o.lines - 8))
end
local function wanted_size(name)
  local p = M.all[name]
  if p.side == "bottom" then return M.height() end
  local want = size[name] or (type(p.size) == "function" and p.size()) or p.size
  return math.max(20, math.min(want, vim.o.columns - 2 * STRIP - 40))
end
local function in_place(groups)
  local left, right = (strips.left or {}).win, (strips.right or {}).win
  if not valid(left) or not valid(right) then return false end
  local function box(w) local p = api.nvim_win_get_position(w); return p[1], p[2], p[1] + api.nvim_win_get_height(w), p[2] + api.nvim_win_get_width(w) end
  local top, _, low = box(left)
  local first, last = STRIP + 1, vim.o.columns - STRIP - 1
  if select(2, box(left)) ~= 0 or select(4, box(right)) ~= vim.o.columns or select(3, box(right)) ~= low then return false end
  if groups.left[1] and (select(2, box(groups.left[1])) ~= first or box(groups.left[1]) ~= top) then return false end
  if groups.right[1] and (select(4, box(groups.right[1])) ~= last or box(groups.right[1]) ~= top) then return false end
  local b = groups.bottom
  if b[1] and (select(2, box(b[1])) ~= first or select(3, box(b[1])) ~= low or select(4, box(b[#b])) ~= last) then return false end
  for i = 2, #b do if box(b[i]) ~= box(b[1]) then return false end end
  return true
end

-- Changes windows without moving the code: Neovim shows only the end result. If one panel
-- takes the place of another, the code keeps its size and its lines.
local steady_now = false
local function steady(run, swap)
  if steady_now then return run() end
  local views, equal = {}, vim.o.equalalways
  for _, win in ipairs(code_windows()) do
    views[win] = { height = api.nvim_win_get_height(win), width = api.nvim_win_get_width(win), at = api.nvim_win_call(win, fn.winsaveview) }
  end
  steady_now, vim.o.equalalways = true, false
  local ok, err = pcall(run)
  steady_now, vim.o.equalalways = false, equal
  if swap then
    for _, win in ipairs(code_windows()) do -- from left to right
      local v = views[win]
      if v and api.nvim_win_get_height(win) ~= v.height then api.nvim_win_set_height(win, v.height) end
      if v and api.nvim_win_get_width(win) ~= v.width then api.nvim_win_set_width(win, v.width) end
    end
  end
  for win, v in pairs(views) do
    if valid(win) then
      if api.nvim_win_get_height(win) == v.height and api.nvim_win_get_width(win) == v.width then api.nvim_win_call(win, function() fn.winrestview(v.at) end) end
    end
  end
  if not ok then error(err, 0) end
end

-- Where a new window goes: into the place of the panel that leaves, if there is one
local empty
local function place(name)
  local side = M.all[name].side
  local there = M.windows(name)
  if #there == 0 and leaving[side] then there = M.windows(leaving[side]) end
  if #there == 0 then return { split = SPLIT[side], win = -1, [side == "bottom" and "height" or "width"] = wanted_size(name) } end
  quiet(function() -- a program in there would draw itself again for the smaller window
    for _, win in ipairs(there) do
      if vim.bo[api.nvim_win_get_buf(win)].buftype == "terminal" and M.of(win) ~= name then
        if not empty or not api.nvim_buf_is_valid(empty) then empty = api.nvim_create_buf(false, true) end
        vim.wo[win].winfixbuf = false
        api.nvim_win_set_buf(win, empty)
      end
    end
  end)
  return { split = side == "bottom" and "right" or "below", win = there[#there] }
end

function M.arrange()
  if moving or not M.here() then return end
  moving = true
  local ok, err = pcall(function()
    local groups = {}
    for side in pairs(SPLIT) do
      local name = M.shown[side]
      groups[side] = name and M.windows(name) or {}
      if leaving[side] and #groups[side] > 0 then -- the new one is there: now the old one can go
        local old = leaving[side]
        leaving[side] = nil
        M.close(old)
      end
    end
    local current = api.nvim_get_current_win()
    if not in_place(groups) then
      quiet(function()
        for _, side in ipairs({ "left", "right", "bottom" }) do
          for i, win in ipairs(groups[side]) do
            vim.wo[win].winfixwidth, vim.wo[win].winfixheight = false, false
            api.nvim_win_set_config(win, { split = i == 1 and SPLIT[side] or side == "bottom" and "right" or "below", win = i == 1 and -1 or groups[side][i - 1] })
          end
        end
        for _, side in ipairs({ "left", "right" }) do
          if strips[side] and valid(strips[side].win) then api.nvim_win_set_config(strips[side].win, { split = side, win = -1 }) end
        end
        if valid(current) then api.nvim_set_current_win(current) end
      end)
    end
    for _, side in ipairs({ "left", "right" }) do
      if not strips[side] or not valid(strips[side].win) then add_strip(side) end
      api.nvim_win_set_width(strips[side].win, STRIP)
    end
    for side, wins in pairs(groups) do
      local name = M.shown[side]
      for i, win in ipairs(wins) do
        if not vim.w[win].rice_panel then
          vim.w[win].rice_panel = name
          if M.all[name].side ~= "left" or name ~= "files" then options(win, { cursorline = true }) end
        end
        if name ~= "files" then vim.wo[win].winbar = ("%%!v:lua.require'rice.panels'.bar('%s',%d)"):format(name, i) end
        if side == "bottom" then vim.wo[win].winfixheight = true else vim.wo[win].winfixwidth = true end
      end
      if name then M.all[name].was_open = #wins > 0 end
      if wins[1] then
        if side == "bottom" then
          api.nvim_win_set_height(wins[1], wanted_size(name))
          set_to[side] = api.nvim_win_get_height(wins[1])
        else
          api.nvim_win_set_width(wins[1], wanted_size(name))
          set_to[side] = api.nvim_win_get_width(wins[1])
        end
        if M.all[name].arranged then M.all[name].arranged(wins) end
      end
    end
  end)
  moving = false
  if not ok then vim.notify("Panels: " .. tostring(err), vim.log.levels.ERROR) end
  M.draw()
  vim.cmd.redrawtabline()
end

-- A window for panels that draw themselves
function M.window(name, buf, focus)
  local win
  steady(function()
    local blank = api.nvim_create_buf(false, true)
    vim.bo[blank].bufhidden = "wipe"
    moving = true
    local ok, result = pcall(function() return api.nvim_open_win(blank, focus or false, place(name)) end)
    moving = false
    if not ok then error(result, 0) end
    win = result
    vim.w[win].rice_panel = name
    M.arrange()
    M.put(name, win, buf) -- only now, so that a program in it sees one size and draws once
  end, leaving[M.all[name].side] ~= nil)
  return win
end
function M.put(name, win, buf) -- buffers bring their own window options along
  vim.wo[win].winfixbuf = false
  api.nvim_win_set_buf(win, buf)
  options(win, { cursorline = true, winfixheight = M.all[name].side == "bottom", winfixwidth = M.all[name].side ~= "bottom",
    winbar = ("%%!v:lua.require'rice.panels'.bar('%s',1)"):format(name) })
end

-- Trouble opens its windows later and tells nobody. This puts them in place in the same moment.
function M.adopt(name, view)
  if not view or view.rice then return end
  view.rice = true
  local window = view.win
  local open = window.open
  window.open = function(self)
    if self:valid() then return self end
    local side = M.all[name].side
    if not M.here() or M.shown[side] ~= name then -- another panel was faster
      vim.schedule(function() if M.shown[side] ~= name then self:close() end end)
      return open(self)
    end
    steady(function()
      local at = place(name)
      local inside = at.win ~= -1
      local o = self.opts
      o.relative, o.win, o.size = inside and "win" or "editor", inside and at.win or 0, inside and 0.5 or wanted_size(name)
      o.position = inside and (side == "bottom" and "right" or "bottom") or side
      open(self)
      M.arrange()
      -- Trouble's own click would hide clicks on the strips from us
      vim.keymap.set("n", "<LeftMouse>", function()
        view.clicked:start(100, 0, function() end)
        return M.click("<LeftMouse>")
      end, { buffer = self.buf, expr = true })
    end, leaving[side] ~= nil)
    return self
  end
end

-- ---- Opening and closing ----
function M.focused() -- the panel you are in; the file tree is made of floating windows
  return M.of(api.nvim_get_current_win()) or (M.shown.left == "files" and M.all.files.focused() and "files") or nil
end

function M.open(name, focus)
  local p = M.all[name]
  if focus == nil then focus = true end
  if focus and fn.mode():find("^[iR]") then vim.cmd.stopinsert() end
  if home and api.nvim_tabpage_is_valid(home) and not M.here() then api.nvim_set_current_tabpage(home) end
  if not M.active() then M.start({ files = false }) end
  if M.shown[p.side] == name and #M.windows(name) > 0 then
    if focus then M.focus(name) end
    return
  end
  if p.side == "right" and M.shown.left and vim.o.columns - 2 * STRIP - wanted_size(name) - wanted_size(M.shown.left) < 60 then M.hide(M.shown.left, true) end
  if leaving[p.side] then M.close(leaving[p.side]) end
  leaving[p.side] = M.shown[p.side] ~= name and M.shown[p.side] or nil
  M.shown[p.side], M.last[p.side] = name, name
  p.was_open = false
  steady(function()
    p.open(focus)
    if #M.windows(name) > 0 then M.arrange() end
  end, leaving[p.side] ~= nil)
  if #M.windows(name) == 0 then -- some appear a moment later; arrange() runs again when they do
    vim.defer_fn(function()
      if leaving[p.side] then local old = leaving[p.side]; leaving[p.side] = nil; M.close(old) end
      if M.shown[p.side] == name and #M.windows(name) == 0 and not p.waits then M.shown[p.side] = nil end
      M.arrange()
    end, 600)
  elseif focus then
    M.focus(name)
  end
end

function M.focus(name)
  local p = M.all[name]
  if p.focus then return p.focus() end
  local win = M.windows(name)[1]
  if win then api.nvim_set_current_win(win) end
end

function M.close(name) -- its windows, nothing else
  local p, wins = M.all[name], M.windows(name)
  if #wins == 0 then return end
  if vim.tbl_contains(wins, api.nvim_get_current_win()) or M.focused() == name then M.code() end
  if p.close then p.close() end
  for _, win in ipairs(wins) do if valid(win) then pcall(api.nvim_win_close, win, true) end end
end

function M.hide(name, keep_focus)
  local side = M.all[name].side
  if M.shown[side] ~= name then return end
  local inside = M.focused() == name
  M.shown[side] = nil
  moving = true
  M.close(name)
  moving = false
  if inside and not keep_focus then M.code() end
  M.arrange()
end

-- All panels away for a moment, and back
local put_away
function M.only_code()
  if next(M.shown) then
    put_away = vim.deepcopy(M.shown)
    for _, name in pairs(put_away) do M.hide(name) end
  elseif put_away then
    for _, side in ipairs({ "left", "bottom", "right" }) do if put_away[side] then M.open(put_away[side], false) end end
    put_away = nil
  end
end

-- The panel below, almost as high as the window, and small again
local small
function M.bigger(name)
  name = type(name) == "string" and name or M.shown.bottom or M.last.bottom
  if M.shown.bottom ~= name then M.open(name) end
  if small then size.bottom, small = small, nil else small, size.bottom = M.height(), vim.o.lines - 8 end
  M.arrange()
end

function M.toggle(name, focus) if M.shown[M.all[name].side] == name and M.here() then M.hide(name) else M.open(name, focus) end end
function M.toggle_side(side) M.toggle(M.shown[side] or M.last[side], side ~= "left") end -- beside the files you go on typing

function M.press(name) -- a click on an icon
  close_tip()
  if buttons[name] then return buttons[name].run() end
  if fn.mode() ~= "n" then vim.cmd.stopinsert() end
  M.toggle(name)
end

-- ---- Bars above the panels ----
local function plain(text) return (text:gsub("%%", "%%%%")) end
local function act(p, i, text) return ("%%%d@v:lua.RicePanelAct@%s%%X"):format(p.id * 100 + i, text) end
function _G.RicePanelAct(id)
  for name, p in pairs(M.all) do
    if p.id == math.floor(id / 100) then
      local i = id % 100
      if i == 99 then return M.hide(name) end
      if i == 97 then return M.bigger(name) end
      if i == 98 then return M.open(name) end
      return p.actions[i].run()
    end
  end
end
function M.bar(name, part)
  local p = M.all[name]
  local out = {}
  if part == 1 and p.side == "bottom" then
    local narrow = api.nvim_win_get_width(M.windows(name)[1] or 0) < 78
    for _, n in ipairs(M.order.bottom) do
      local other = M.all[n]
      local text = " " .. other.icon .. " " .. (narrow and n ~= name and "" or other.title .. " ")
      out[#out + 1] = act(other, 98, n == name and "%#RiceCapPink#\u{e0b6}%#RicePink#" .. text:sub(2, -2) .. "%#RiceCapPink#\u{e0b4}" or "%#RicePanelTab#" .. text)
    end
  elseif part == 1 then
    out[1] = "%#RiceCapPink# " .. p.icon .. " %#RicePanelTitle#" .. p.title .. " "
  end
  if p.extra then out[#out + 1] = p.extra(part) or "" end
  out[#out + 1] = "%#RicePanelButton#%="
  local last = part == #M.windows(name)
  if last then
    for i, a in ipairs(p.actions or {}) do
      if not a.when or a.when() then out[#out + 1] = act(p, i, "%#" .. (a.color or "RicePanelButton") .. "# " .. a.icon .. " ") end
    end
    if p.side == "bottom" then out[#out + 1] = act(p, 97, "%#RicePanelButton# " .. (small and "\u{f0140}" or "\u{f0143}") .. " ") end
    out[#out + 1] = act(p, 99, "%#RicePanelButton# \u{f0156} ")
  end
  return table.concat(out)
end
function M.refresh_bars() if M.active() then vim.cmd("redrawstatus!") end end

-- ---- Mouse on the strips ----
local function hit(at)
  local side = M.is_strip(at.winid) and vim.w[at.winid].rice_strip
  local strip = side and strips[side]
  return strip and strip.rows and (strip.rows[at.winrow] or strip.rows[at.winrow - 1]), side
end
function M.hover(at) -- true if the mouse is on a strip
  local name, side = hit(at)
  if (over and over.name) ~= name then
    over = name and { name = name, side = side } or nil
    vim.schedule(function()
      close_tip()
      M.draw()
      if not over or over.name ~= name then return end
      local p = M.all[name] or buttons[name]
      local text, keys = " " .. p.title .. " ", p.keys and p.keys .. " " or ""
      local buf = api.nvim_create_buf(false, true)
      vim.bo[buf].bufhidden = "wipe"
      api.nvim_buf_set_lines(buf, 0, -1, false, { text .. keys })
      api.nvim_buf_set_extmark(buf, ns, 0, #text, { end_col = #text + #keys, hl_group = "RiceTipKey" })
      local width, row = fn.strdisplaywidth(text .. keys), nil
      for r, n in pairs(strips[side].rows) do if n == name then row = r end end
      row = row - 1 + api.nvim_win_get_position(strips[side].win)[1]
      tip = api.nvim_open_win(buf, false, { relative = "editor", row = row, col = side == "left" and STRIP + 1 or vim.o.columns - STRIP - 1 - width, width = width, height = 1, style = "minimal", border = "none", focusable = false, zindex = 200, noautocmd = true })
      vim.wo[tip].winhighlight = "Normal:RiceTip,NormalFloat:RiceTip"
    end)
  end
  return side ~= nil and side ~= false
end
function M.click(key) -- returns what Neovim should do with it
  if not M.active() then return key end
  local at = fn.getmousepos()
  if key == "<RightMouse>" and M.all.files.menu(at) then return "" end
  if not M.is_strip(at.winid) then return key end
  local name = hit(at)
  if name and (key == "<LeftMouse>" or key == "<2-LeftMouse>") then vim.schedule(function() M.press(name) end) end
  return ""
end
for _, key in ipairs({ "<LeftMouse>", "<2-LeftMouse>", "<3-LeftMouse>", "<LeftDrag>", "<LeftRelease>", "<RightMouse>", "<MiddleMouse>" }) do
  vim.keymap.set({ "n", "x", "i", "t" }, key, function() return M.click(key) end, { expr = true, desc = "Click" })
end

-- ---- Moving between windows with ctrl + h j k l; false at the edge ----
function M.go(key)
  local from = api.nvim_get_current_win()
  if key == "k" and M.of(from) and M.all[M.of(from)].side == "bottom" then M.code() return true end
  if float(from) then
    if M.focused() ~= "files" then return true end
    from = M.windows("files")[1]
  end
  local to = api.nvim_win_call(from, function() return fn.win_getid(fn.winnr(key)) end)
  if to == from or M.is_strip(to) then return false end
  local name = M.of(to)
  if name then M.focus(name) else api.nvim_set_current_win(to) end
  return true
end

-- ---- Start, and keeping it all in place ----
function M.start(opts)
  opts = opts or {}
  if M.active() then return end
  home = api.nvim_get_current_tabpage()
  code = code or api.nvim_get_current_win()
  add_strip("left")
  add_strip("right")
  vim.o.showtabline = 2
  if opts.files ~= false and vim.o.columns >= ROOM then M.open("files", false) end
  M.arrange()
  api.nvim_exec_autocmds("User", { pattern = "RicePanels" })
end

function M.away() -- take everything off the screen; returns what was open
  local open = vim.deepcopy(M.shown)
  moving = true
  for side in pairs(SPLIT) do
    if M.shown[side] then local name = M.shown[side]; M.shown[side] = nil; M.close(name) end
    leaving[side] = nil
  end
  for _, strip in pairs(strips) do if valid(strip.win) then pcall(api.nvim_win_close, strip.win, true) end end
  moving = false
  home = nil
  return open
end
function M.back(open)
  if M.active() then return end
  M.start({ files = false })
  for _, side in ipairs({ "left", "bottom", "right" }) do if open[side] then M.open(open[side], false) end end
end

local group = api.nvim_create_augroup("rice.panels", {})
local on = function(event, run, opts) api.nvim_create_autocmd(event, vim.tbl_extend("force", { group = group, callback = run }, opts or {})) end

local pending = false
local function settle()
  if pending or not home then return end
  pending = true
  vim.schedule(function()
    pending = false
    if not home or moving then return end
    if not api.nvim_tabpage_is_valid(home) then home = nil; return M.start() end
    if not M.here() then return end
    for side in pairs(SPLIT) do -- closed by hand
      local name = M.shown[side]
      if name and #M.windows(name) == 0 and M.all[name].was_open then M.shown[side], M.all[name].was_open = nil, false end
    end
    if #code_windows() == 0 then -- the last code window is gone, but not Neovim
      local buf = vim.tbl_filter(function(b) return vim.bo[b].buflisted and vim.bo[b].buftype == "" end, api.nvim_list_bufs())[1] or api.nvim_create_buf(true, false)
      code = api.nvim_open_win(buf, true, { split = "left", win = strips.right and valid(strips.right.win) and strips.right.win or -1 })
      for name in pairs(plain_window) do vim.wo[code][name] = vim.go[name] end
    end
    M.arrange()
  end)
end
on({ "WinNew", "WinClosed" }, function() if not moving then settle() end end)
on("VimResized", settle)
on({ "WinEnter", "BufWinEnter" }, function()
  if not M.here() or moving then return end
  local win = api.nvim_get_current_win()
  if M.is_strip(win) then return vim.schedule(M.code) end
  if not float(win) and is_code(win) then code = win end
  vim.schedule(M.draw)
end)
on("TabEnter", function() vim.schedule(M.draw) end)
on("WinResized", function()
  if moving or not M.here() then return end
  for _, win in ipairs(vim.v.event.windows or {}) do
    local name = valid(win) and vim.w[win].rice_panel
    if name and M.windows(name)[1] == win and M.shown[M.all[name].side] == name and vim.g.rice_columns == vim.o.columns .. "x" .. vim.o.lines then
      local side = M.all[name].side
      local now = side == "bottom" and api.nvim_win_get_height(win) or api.nvim_win_get_width(win)
      if now ~= set_to[side] and not pending then size[side == "bottom" and side or name], set_to[side] = now, now end
    end
    if name and M.all[name].resized then M.all[name].resized(win) end
  end
  vim.g.rice_columns = vim.o.columns .. "x" .. vim.o.lines
  M.draw()
end)

-- :q on the last piece of code quits, with everything around it
on("QuitPre", function()
  if not M.here() or not is_code(api.nvim_get_current_win()) or #code_windows() > 1 then return end
  local open = M.away()
  vim.schedule(function() if not M.active() then M.back(open) end end) -- still here: the quit was cancelled
end)
on("ExitPre", function()
  local unsaved = vim.iter(api.nvim_list_bufs()):any(function(b) return vim.bo[b].modified and vim.bo[b].buftype == "" and vim.bo[b].buflisted end)
  if not unsaved then require("rice.terminals").stop_all() end -- no question about each shell
end)
-- Sessions hold only the code
on("User", function() M.away() end, { pattern = "PersistenceSavePre" })
on("SessionLoadPost", function() vim.schedule(function() if not M.active() then M.start() end end) end)

return M
