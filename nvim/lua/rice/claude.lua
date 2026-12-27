-- Claude Code in a tmux pane beside Neovim. claudecode.nvim connects the two, so
-- Claude sees the open file and selection, and its edits come back as diffs.
-- Hiding parks the pane in a window of its own, so the conversation goes on. It also
-- stays when Neovim closes.
local M = {}
local pane -- tmux id of Claude's pane
local WIDTH = "42%"

local function tmux(...)
  local out = vim.system({ "tmux", ... }, { text = true }):wait()
  return out.code == 0 and vim.trim(out.stdout) or nil
end
local function window(of) return tmux("display-message", "-p", "-t", of, "#{window_id}") end
local function alive()
  if pane and not vim.list_contains(vim.split(tmux("list-panes", "-a", "-F", "#{pane_id}") or "", "\n"), pane) then pane = nil end
  return pane ~= nil
end
local function visible() return alive() and window(pane) == window(vim.env.TMUX_PANE) end

local function show(focus)
  if not visible() then tmux("join-pane", "-h", "-l", WIDTH, focus and "-t" or "-dt", vim.env.TMUX_PANE, "-s", pane) end
  if focus then tmux("select-pane", "-t", pane) end
end
local function hide() tmux("break-pane", "-d", "-n", "claude", "-s", pane) end

function M.setup() end
function M.is_available() return vim.env.TMUX ~= nil end
function M.get_active_bufnr() return nil end
function M.open(command, env, config, focus)
  focus = focus ~= false
  if alive() then return show(focus) end
  local args = { "split-window", "-h", "-l", WIDTH, "-t", vim.env.TMUX_PANE, "-P", "-F", "#{pane_id}", "-c", config and config.cwd or vim.fn.getcwd() }
  if not focus then table.insert(args, 2, "-d") end
  for name, value in pairs(env or {}) do vim.list_extend(args, { "-e", name .. "=" .. tostring(value) }) end
  args[#args + 1] = command
  pane = tmux(unpack(args))
  if not pane then vim.notify("Claude Code could not start", vim.log.levels.ERROR) end
end
function M.close() if alive() then tmux("kill-pane", "-t", pane); pane = nil end end
function M.simple_toggle(command, env, config) if visible() then hide() else M.open(command, env, config, true) end end
M.focus_toggle = M.simple_toggle

return M
