-- The panels with a program inside: terminal, run and Claude Code.
local M = {}
local panels = require("rice.panels")
local api, fn = vim.api, vim.fn

-- The shell's own animations and mouse lists are made for tmux, not for a window in here
local ENV = { TERM_PROGRAM = "nvim", RICE_ANIMATE = "0" }

local function alive(t) return t and t.job and fn.jobwait({ t.job }, 0)[1] == -1 end
local function insert(win) -- a moment later, because insert mode in the code has to end first
  vim.schedule(function() if api.nvim_get_current_win() == win then vim.cmd.startinsert() end end)
end
local function start(win, buf, command, opts) -- in the window, so that the program knows its size
  local job
  api.nvim_win_call(win, function() job = fn.jobstart(command, vim.tbl_extend("force", { term = true, env = ENV }, opts or {})) end)
  vim.bo[buf].buflisted, vim.bo[buf].scrollback = false, 20000
  vim.keymap.set("n", "q", function() panels.hide(panels.of(api.nvim_get_current_win()) or "terminal") end, { buffer = buf, nowait = true })
  api.nvim_create_autocmd("BufEnter", { buffer = buf, callback = function() -- typing works right away
    local at = api.nvim_get_current_win()
    vim.schedule(function() if api.nvim_get_current_win() == at and api.nvim_get_current_buf() == buf and vim.bo[buf].channel > 0 and fn.jobwait({ vim.bo[buf].channel }, 0)[1] == -1 then vim.cmd.startinsert() end end)
  end })
  return job
end
local function show(name, buf) -- another buffer in a panel that is open
  local win = panels.windows(name)[1]
  if not win then return end
  vim.wo[win].winfixbuf = false
  api.nvim_win_set_buf(win, buf)
  vim.wo[win].winfixbuf = true
  return win
end

-- ---- Terminal: as many shells as you like ----
local shells, at = {}, 1
local function new_shell(win)
  local t = { buf = api.nvim_create_buf(false, true) }
  vim.wo[win].winfixbuf = false
  api.nvim_win_set_buf(win, t.buf)
  t.job = start(win, t.buf, { vim.o.shell }, { cwd = fn.getcwd(), on_exit = function()
    for i, s in ipairs(shells) do
      if s == t then
        table.remove(shells, i)
        at = math.max(1, math.min(at, #shells))
        if panels.shown.bottom == "terminal" then if shells[at] then show("terminal", shells[at].buf) else panels.hide("terminal") end end
      end
    end
    if api.nvim_buf_is_valid(t.buf) then api.nvim_buf_delete(t.buf, { force = true }) end
    panels.refresh_bars()
  end })
  shells[#shells + 1], at = t, #shells + 1
  vim.wo[win].winfixbuf = true
end
function _G.RiceShell(i)
  if panels.shown.bottom ~= "terminal" or not shells[i] then return end
  at = i
  api.nvim_set_current_win(show("terminal", shells[i].buf))
end
panels.add("terminal", { side = "bottom", icon = "\u{f018d}", title = "Terminal", keys = "cmd+j", size = function() return math.floor(vim.o.lines * 0.3) end,
  open = function(focus)
    local win = panels.window("terminal", shells[at] and shells[at].buf or api.nvim_create_buf(false, true), focus)
    if not shells[at] then new_shell(win) end
    insert(win)
  end,
  focus = function() local win = panels.windows("terminal")[1]; api.nvim_set_current_win(win); insert(win) end,
  extra = function()
    if #shells < 2 then return "" end
    local out = {}
    for i in ipairs(shells) do out[i] = ("%%%d@v:lua.RiceShell@%%#%s# %d %%X"):format(i, i == at and "RiceCapPink" or "RicePanelTab", i) end
    return " " .. table.concat(out)
  end,
  actions = { { icon = "\u{f0415}", title = "Another shell", run = function() new_shell(panels.windows("terminal")[1]); panels.focus("terminal"); panels.refresh_bars() end },
    { icon = "\u{f0a79}", title = "End this shell", run = function() if shells[at] then fn.jobstop(shells[at].job) end end } },
})

-- ---- Run: this file, or what the project offers ----
local run = {} -- buf, job, name, began, code
local memory = fn.stdpath("state") .. "/rice-run.json" -- what you ran last in each project
local chosen = {}
pcall(function() chosen = vim.json.decode(table.concat(fn.readfile(memory))) end)

local function choices()
  local root, out = fn.getcwd(), {}
  local has = function(name) return vim.uv.fs_stat(root .. "/" .. name) ~= nil end
  local add = function(name, command) out[#out + 1] = { name = name, command = command } end
  local file = vim.bo.buftype == "" and api.nvim_buf_get_name(0) or ""
  if file == "" then for _, w in ipairs(api.nvim_tabpage_list_wins(0)) do local b = api.nvim_win_get_buf(w); if vim.bo[b].buftype == "" and api.nvim_buf_get_name(b) ~= "" then file = api.nvim_buf_get_name(b) end end end
  local kind, short = file ~= "" and vim.filetype.match({ filename = file }) or "", fn.fnamemodify(file, ":t")
  if has("package.json") then
    local ok, package = pcall(function() return vim.json.decode(table.concat(fn.readfile(root .. "/package.json"), "\n")) end)
    local manager = (has("bun.lock") or has("bun.lockb")) and "bun" or has("pnpm-lock.yaml") and "pnpm" or has("yarn.lock") and "yarn" or "npm"
    local names = ok and type(package.scripts) == "table" and vim.tbl_keys(package.scripts) or {}
    local rank = { dev = 1, start = 2, build = 3, test = 4 }
    table.sort(names, function(a, b) return (rank[a] or 9) .. a < (rank[b] or 9) .. b end)
    for _, name in ipairs(names) do add(name, { manager, "run", name }) end
  end
  if has("Cargo.toml") then add("cargo run", { "cargo", "run" }); add("cargo test", { "cargo", "test" }); add("cargo build", { "cargo", "build", "--release" }) end
  if has("go.mod") then add("go run", { "go", "run", "." }); add("go test", { "go", "test", "./..." }) end
  if has("gradlew") then add("gradle build", { "./gradlew", "build" }); add("gradle install on device", { "./gradlew", "installDebug" }) end
  if has("Makefile") then
    for line in io.lines(root .. "/Makefile") do local target = line:match("^([%w_-]+)%s*:[^=]*$"); if target and #out < 30 then add("make " .. target, { "make", target }) end end
  end
  local python = has(".venv/bin/python") and root .. "/.venv/bin/python" or has("venv/bin/python") and root .. "/venv/bin/python" or "python3"
  local by_kind = { python = { python, file }, go = { "go", "run", file }, javascript = { "node", file }, typescript = { "node", file }, sh = { "bash", file }, bash = { "bash", file }, zsh = { "zsh", file }, lua = { "nvim", "-l", file } }
  if by_kind[kind] then add(short, by_kind[kind]) end
  return out
end
local function save_choice(c)
  chosen[fn.getcwd()] = c.name
  fn.writefile({ vim.json.encode(chosen) }, memory)
end
function M.run_name() return chosen[fn.getcwd()] end
function M.running() return alive(run) end

local function launch(c)
  if vim.bo.buftype == "" and vim.bo.modified and api.nvim_buf_get_name(0) ~= "" then vim.cmd("silent! update") end
  local old = run
  if alive(old) then fn.jobstop(old.job) end
  run = { name = c.name, command = c.command, began = vim.uv.now(), buf = api.nvim_create_buf(false, true) }
  local this = run
  panels.open("run", false)
  local win = show("run", this.buf)
  this.job = start(win, this.buf, c.command, { cwd = fn.getcwd(), on_exit = function(_, status)
    this.code, this.took = status, vim.uv.now() - this.began
    vim.schedule(function() panels.refresh_bars(); panels.draw(); vim.cmd.redrawtabline() end)
  end })
  if old.buf and api.nvim_buf_is_valid(old.buf) then api.nvim_buf_delete(old.buf, { force = true }) end
  api.nvim_win_call(win, function() vim.cmd("normal! G") end) -- follow the output
  panels.refresh_bars()
  panels.draw()
  vim.cmd.redrawtabline()
end
function M.run(pick)
  local list = choices()
  if #list == 0 then return vim.notify("Nothing to run here", vim.log.levels.WARN) end
  local last = chosen[fn.getcwd()]
  if not pick then
    for _, c in ipairs(list) do if c.name == last then return launch(c) end end
    if #list == 1 then save_choice(list[1]); return launch(list[1]) end
  end
  vim.ui.select(list, { prompt = "Run", format_item = function(c) return c.name end }, function(c) if c then save_choice(c); launch(c) end end)
end
function M.stop() if alive(run) then fn.jobstop(run.job) end end
panels.add("run", { side = "bottom", icon = "\u{f040a}", title = "Run", keys = "cmd+r", size = function() return math.floor(vim.o.lines * 0.3) end,
  open = function(focus)
    if not run.buf then
      local buf = api.nvim_create_buf(false, true)
      api.nvim_buf_set_lines(buf, 0, -1, false, { "", "  Nothing has run yet. cmd+r runs this project, or this file." })
      vim.bo[buf].modifiable = false
      run.buf = buf
    end
    panels.window("run", run.buf, focus)
  end,
  badge = function() if alive(run) then return "●", "RiceTextAdd" elseif (run.code or 0) > 0 then return "●", "RiceTextError" end end,
  extra = function()
    if not run.name then return "" end
    local state = alive(run) and "%#RiceTextAdd#● running" or run.code == 0 and "%#RiceTextAdd#\u{f012c} done" or run.code and run.code > 0 and "%#RiceTextError#\u{f0156} stopped with " .. run.code or ""
    return "  %#RicePanelTitle#" .. run.name:gsub("%%", "%%%%") .. "  " .. state .. (run.took and ("%%#RiceDim# after %.1f s"):format(run.took / 1000) or "")
  end,
  actions = { { icon = "\u{f04db}", color = "RiceTextError", title = "Stop", when = function() return alive(run) end, run = M.stop },
    { icon = "\u{f0709}", title = "Again", run = function() M.run() end }, { icon = "\u{f0279}", title = "Something else", run = function() M.run(true) end } },
})

-- ---- Claude Code: this table is the "terminal" of claudecode.nvim ----
local claude = {}
local provider = { setup = function() end, is_available = function() return true end }
function provider.get_active_bufnr() return claude.buf and api.nvim_buf_is_valid(claude.buf) and claude.buf or nil end
function provider.open(command, env, config, focus)
  if not alive(claude) then claude = { command = command, env = env, cwd = config and config.cwd } end
  panels.open("claude", focus ~= false)
end
function provider.close() if alive(claude) then fn.jobstop(claude.job) end end
function provider.simple_toggle(command, env, config) if panels.shown.right == "claude" then panels.hide("claude") else provider.open(command, env, config, true) end end
provider.focus_toggle = provider.simple_toggle
M.claude = provider

panels.add("claude", { side = "right", icon = "\u{f06a9}", title = "Claude Code", keys = "cmd+l", size = function() return math.max(50, math.min(96, math.floor(vim.o.columns * 0.36))) end,
  open = function(focus)
    if not alive(claude) and not claude.command then -- the plugin knows how to start it, and comes back to provider.open
      panels.shown.right = nil
      return vim.schedule(function() vim.cmd("ClaudeCodeOpen") end)
    end
    local fresh = not alive(claude)
    if fresh then claude.buf = api.nvim_create_buf(false, true) end
    local win = panels.window("claude", claude.buf, focus)
    if fresh then
      local this = claude
      this.job = start(win, this.buf, this.command, { cwd = this.cwd, env = vim.tbl_extend("force", { TERM_PROGRAM = "nvim" }, this.env or {}), on_exit = function()
        if claude == this then claude = {}; panels.hide("claude") end
        if api.nvim_buf_is_valid(this.buf) then api.nvim_buf_delete(this.buf, { force = true }) end
      end })
      vim.bo[this.buf].filetype = "claudecode"
      vim.keymap.set("t", "<esc>", "<esc>", { buffer = this.buf, nowait = true }) -- esc belongs to Claude
    end
    insert(win)
  end,
  focus = function() local win = panels.windows("claude")[1]; if win then api.nvim_set_current_win(win); insert(win) end end,
  badge = function() if alive(claude) then return "●", "RiceTextAdd" end end,
  actions = { { icon = "\u{f02da}", title = "Old conversations", run = function() provider.close(); vim.defer_fn(function() vim.cmd("ClaudeCode --resume") end, 300) end } },
})

-- ---- Any other program that stays alive while its panel is hidden ----
local programs = {}
function M.program(name, spec)
  spec.open = function(focus)
    local t = programs[name]
    if not alive(t) then
      if fn.executable(spec.command[1]) == 0 then
        local buf = api.nvim_create_buf(false, true)
        api.nvim_buf_set_lines(buf, 0, -1, false, { "", "  " .. spec.command[1] .. " is not installed.", "", "  See the README of the dotfiles." })
        return panels.window(name, buf, focus)
      end
      t = { buf = api.nvim_create_buf(false, true) }
      programs[name] = t
      local win = panels.window(name, t.buf, focus)
      local began = vim.uv.now()
      t.job = start(win, t.buf, spec.command, { cwd = fn.getcwd(), env = vim.tbl_extend("force", ENV, vim.g.rice_easy and { GITTER_ANIMATION = "off" } or {}), on_exit = function(_, code)
        if programs[name] == t then programs[name] = nil end
        if code ~= 0 and vim.uv.now() - began < 2000 and api.nvim_buf_is_valid(t.buf) then vim.bo[t.buf].bufhidden = "wipe"; return vim.cmd.stopinsert() end -- what went wrong stays there to read
        if panels.shown[spec.side] == name then panels.hide(name) end
        if api.nvim_buf_is_valid(t.buf) then api.nvim_buf_delete(t.buf, { force = true }) end
      end })
      vim.keymap.set("t", "<esc>", "<esc>", { buffer = t.buf, nowait = true })
      return focus and insert(win)
    end
    local win = panels.window(name, t.buf, focus)
    if focus then insert(win) end
  end
  spec.focus = function() local win = panels.windows(name)[1]; if win then api.nvim_set_current_win(win); insert(win) end end
  panels.add(name, spec)
end

function M.stop_all()
  for _, t in ipairs(vim.list_extend(vim.list_extend({ run, claude }, shells), vim.tbl_values(programs))) do if alive(t) then fn.jobstop(t.job) end end
end
return M
