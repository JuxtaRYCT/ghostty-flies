-- A buffer made of rows that can be clicked. Used by the git and extensions panels.
-- A row is a list of { text, highlight, action }; row.run is for the rest of it, and
-- row.right is a list of the same kind for the right edge.
local M = {}
M.__index = M
local ns, over_ns = vim.api.nvim_create_namespace("rice.list"), vim.api.nvim_create_namespace("rice.list.over")
local width_of = vim.fn.strdisplaywidth
M.by_buf = {}

function M.new(filetype, keys)
  local self = setmetatable({ rows = {}, spans = {} }, M)
  self.buf = vim.api.nvim_create_buf(false, true)
  vim.bo[self.buf].filetype = filetype
  vim.bo[self.buf].modifiable = false
  M.by_buf[self.buf] = self
  local map = function(key, run) vim.keymap.set("n", key, run, { buffer = self.buf, nowait = true, silent = true }) end
  map("<cr>", function() self:press(vim.fn.line("."), nil) end)
  map("<LeftRelease>", function()
    local at = vim.fn.getmousepos()
    if at.winid == vim.api.nvim_get_current_win() then self:press(at.line, at.column - 1) end
  end)
  map("<2-LeftMouse>", "<nop>")
  map("<esc>", function() require("rice.panels").code() end)
  for key, run in pairs(keys or {}) do map(key, function() run(self.rows[vim.fn.line(".")] or {}) end) end
  return self
end

function M.pill(text, run, strong) -- three parts of a row: a round button
  local cap, fill = strong and "RiceCapPink" or "RiceStripOverCap", strong and "RicePink" or "RiceStripOpen"
  return { "\u{e0b6}", cap, run }, { text, fill, run }, { "\u{e0b4}", cap, run }
end

function M.cut(text, width) -- shorten to fit
  if width_of(text) <= width then return text end
  while #text > 0 and width_of(text) > width - 1 do text = vim.fn.strcharpart(text, 0, vim.fn.strcharlen(text) - 1) end
  return text .. "…"
end

function M:press(line, col)
  local row = self.rows[line]
  if not row then return end
  if col then for _, s in ipairs(self.spans[line] or {}) do if col >= s[1] and col < s[2] then return s[3](row) end end end
  if row.run then row.run(row) end
end

function M:set(rows, width)
  self.rows, self.spans = rows, {}
  local lines, marks = {}, {}
  for i, row in ipairs(rows) do
    local right = 0
    for _, part in ipairs(row.right or {}) do right = right + width_of(part[1]) end
    local text, room = "", width - right - (right > 0 and 1 or 0)
    self.spans[i] = {}
    local function put(part)
      local from = #text
      text = text .. part[1]
      if part[2] then marks[#marks + 1] = { i - 1, from, #text, part[2] } end
      if part[3] then table.insert(self.spans[i], { from, #text, part[3] }) end
    end
    for _, part in ipairs(row) do
      local left = room - width_of(text)
      if left > 0 then put({ M.cut(part[1], left), part[2], part[3] }) end
    end
    if row.right then
      text = text .. (" "):rep(math.max(0, width - right - width_of(text)))
      for _, part in ipairs(row.right) do put(part) end
    end
    lines[i] = text
  end
  vim.bo[self.buf].modifiable = true
  vim.api.nvim_buf_set_lines(self.buf, 0, -1, false, lines)
  vim.bo[self.buf].modifiable = false
  vim.api.nvim_buf_clear_namespace(self.buf, ns, 0, -1)
  for _, m in ipairs(marks) do vim.api.nvim_buf_set_extmark(self.buf, ns, m[1], m[2], { end_col = m[3], hl_group = m[4], priority = 200 }) end
end

function M.hover(at) -- called for each move of the mouse; true if it is over such a list
  local buf = vim.api.nvim_win_is_valid(at.winid) and vim.api.nvim_win_get_buf(at.winid)
  local self = buf and M.by_buf[buf]
  if M.lit and (M.lit.buf ~= buf or M.lit.line ~= at.line) then
    if vim.api.nvim_buf_is_valid(M.lit.buf) then vim.api.nvim_buf_clear_namespace(M.lit.buf, over_ns, 0, -1) end
    M.lit = nil
  end
  if self and not M.lit and self.rows[at.line] and (self.rows[at.line].run or #(self.spans[at.line] or {}) > 0) then
    vim.api.nvim_buf_set_extmark(buf, over_ns, at.line - 1, 0, { line_hl_group = "RiceOver" })
    M.lit = { buf = buf, line = at.line }
  end
  return self ~= nil
end
return M
