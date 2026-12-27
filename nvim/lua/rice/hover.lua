-- Rest the mouse on a word and what it is shows up, like the previews on ls and cd.
-- A problem under the mouse is shown first. Moving away closes it again.
local wait = 350 -- milliseconds
local timer = vim.uv.new_timer()
local shown, over -- the open window, and the word it belongs to

local function close()
  if shown and vim.api.nvim_win_is_valid(shown) then vim.api.nvim_win_close(shown, true) end
  shown, over = nil, nil
end

local function open(lines, kind)
  close()
  local _, win = vim.lsp.util.open_floating_preview(lines, kind, { relative = "mouse", focusable = true, max_width = 90, max_height = 20, close_events = { "CursorMoved", "InsertEnter", "BufLeave", "WinScrolled" } })
  shown = win
end

local function look()
  local at = vim.fn.getmousepos()
  if at.winid == 0 or at.line == 0 or vim.fn.mode() ~= "n" then return end
  local buf = vim.api.nvim_win_get_buf(at.winid)
  if vim.bo[buf].buftype ~= "" or vim.api.nvim_win_get_config(at.winid).relative ~= "" then return end
  local line = vim.api.nvim_buf_get_lines(buf, at.line - 1, at.line, false)[1] or ""
  if at.column < 1 or at.column > #line or line:sub(at.column, at.column):match("%s") then return end
  local row, col = at.line - 1, at.column - 1

  local found = vim.tbl_filter(function(d) return (d.lnum < row or d.col <= col) and (d.end_lnum > row or d.end_col > col) end, vim.diagnostic.get(buf, { lnum = row }))
  if found[1] then
    local text = {}
    for _, d in ipairs(found) do vim.list_extend(text, vim.split(("**%s** %s"):format(d.source or "", d.message), "\n")) end
    over = { buf, row, col }
    return open(text, "markdown")
  end
  local client = vim.lsp.get_clients({ bufnr = buf, method = "textDocument/hover" })[1]
  if not client then return end
  local position = { line = row, character = vim.str_utfindex(line, client.offset_encoding, col, false) }
  client:request("textDocument/hover", { textDocument = { uri = vim.uri_from_bufnr(buf) }, position = position }, function(_, result)
    local now = vim.fn.getmousepos()
    if not (result and result.contents) or now.line ~= at.line or now.column ~= at.column then return end
    local text = vim.lsp.util.convert_input_to_markdown_lines(result.contents)
    if #text == 0 or (#text == 1 and vim.trim(text[1]) == "") then return end
    over = { buf, row, col }
    open(text, "markdown")
  end, buf)
end

vim.keymap.set({ "n", "x", "i" }, "<MouseMove>", function()
  local at = vim.fn.getmousepos()
  local panels = package.loaded["rice.panels"]
  if panels then
    local strip = panels.hover(at)
    if package.loaded["rice.list"] and package.loaded["rice.list"].hover(at) or strip then timer:stop() return "" end
  end
  if shown and at.winid ~= shown then
    local line = over and vim.api.nvim_buf_is_valid(over[1]) and vim.api.nvim_buf_get_lines(over[1], over[2], over[2] + 1, false)[1] or ""
    local first, last = over and over[3] + 1 or 0, over and over[3] + 1 or 0
    while first > 1 and line:sub(first - 1, first - 1):match("[%w_]") do first = first - 1 end
    while line:sub(last + 1, last + 1):match("[%w_]") do last = last + 1 end
    if not over or at.line ~= over[2] + 1 or at.column < first or at.column > last then vim.schedule(close) end
  end
  timer:stop()
  if not shown and vim.fn.mode() == "n" then timer:start(wait, 0, vim.schedule_wrap(look)) end
  return "<MouseMove>" -- others (menus) may want it too
end, { expr = true })
