-- What is in each panel. panels.lua puts them on the screen.
local panels = require("rice.panels")
local terminals = require("rice.terminals")
local api, fn = vim.api, vim.fn
local add = panels.add

-- ---- Left ----
local function tree() return require("snacks").picker.get({ source = "explorer" })[1] end
local function tree_action(name) return function() local p = tree(); if p then p:focus("list"); p:action(name) end end end
local tree_menu = { -- right click
  { "Open", "confirm" }, { "New file or folder/", "explorer_add" }, { "Rename", "explorer_rename" }, { "Duplicate", "explorer_copy" }, { "Move the marked ones here", "explorer_move" },
  { "Copy path", "explorer_yank" }, { "Search in here", "picker_grep" }, { "Show in Finder", "explorer_open" }, { "Move to trash", "explorer_del" },
}
_G.RiceTree = function(i) tree_action(tree_menu[i][2])() end
for i, entry in ipairs(tree_menu) do vim.cmd(("nnoremenu <silent> RiceTree.%s <cmd>lua RiceTree(%d)<cr>"):format(entry[1]:gsub(" ", "\\ "):gsub("%.", "\\."), i)) end
add("files", { side = "left", icon = "\u{f0645}", title = "Files", keys = "cmd+b", size = 34,
  match = function(_, kind) return kind == "snacks_layout_box" end,
  open = function(focus)
    if tree() then tree():close() end
    local function show() require("snacks").picker.explorer({ enter = focus, win = { list = { wo = { winbar = "%!v:lua.require'rice.panels'.bar('files',1)" } } } }) end
    if not pcall(show) then vim.defer_fn(show, 250) end -- another Neovim was writing down its files just then
  end,
  close = function() local p = tree(); if p then p:close() end end,
  focus = function() local p = tree(); if p then p:focus("list") end end,
  focused = function() local p = tree(); return p ~= nil and p:is_focused() end,
  menu = function(at)
    local p = tree()
    if not p or at.winid ~= p.list.win.win or at.line == 0 then return false end
    vim.schedule(function() p:focus("list"); p.list:move(p.list:row2idx(at.line), true); vim.schedule(function() vim.cmd("popup RiceTree") end) end)
    return true
  end,
  actions = { { icon = "\u{f0752}", title = "New file", run = tree_action("explorer_add") }, { icon = "\u{f0aa6}", title = "Close all folders", run = tree_action("explorer_close_all") } },
})

-- gitter (a program of its own) shows git in two places: what you
-- changed on the left, branches and history below.
terminals.program("git", { side = "left", icon = "\u{f0718}", title = "Changes", keys = "cmd+shift+g", size = 40, command = { "gitter", "--embed", "changes" },
  badge = function() local n = vim.g.rice_changes or 0; if n > 0 then return n, "RiceTextChange" end end })

add("search", { side = "left", icon = "\u{f0349}", title = "Find and replace", keys = "space r r", size = 46,
  match = function(_, kind) return kind == "grug-far" end,
  open = function(focus)
    local grug, before = require("grug-far"), api.nvim_get_current_win()
    if grug.has_instance("panel") then grug.get_instance("panel"):open() else grug.open({ instanceName = "panel", windowCreationCommand = "topleft 46vsplit", staticTitle = "Find and replace", startInInsertMode = focus }) end
    if not focus then api.nvim_set_current_win(before) end
  end,
  close = function() local grug = require("grug-far"); if grug.has_instance("panel") then grug.get_instance("panel"):hide() end end,
})

require("rice.extensions")

-- ---- Right ----
local function trouble(mode) return function(win) return vim.w[win].trouble and vim.w[win].trouble.mode == mode or false end end
add("outline", { side = "right", icon = "\u{f13d2}", title = "Outline", keys = "space c s", size = 36, match = trouble("symbols"), waits = true,
  open = function(focus) panels.adopt("outline", require("trouble").open({ mode = "symbols", focus = focus, open_no_results = true, win = { position = "right", size = 36 } })) end,
  close = function() require("trouble").close({ mode = "symbols" }) end,
})
panels.order.right = { "outline", "claude" }

-- ---- Below ----
panels.order.bottom = {} -- the order on screen: terminal, problems, run, tests, debug, gitter
local function below(name) table.insert(panels.order.bottom, name) end
below("terminal")
add("problems", { side = "bottom", icon = "\u{f0026}", title = "Problems", keys = "space p p", match = trouble("diagnostics"), waits = true,
  open = function(focus) panels.adopt("problems", require("trouble").open({ mode = "diagnostics", focus = focus, open_no_results = true, win = { position = "bottom" } })) end,
  close = function() require("trouble").close({ mode = "diagnostics" }) end,
  badge = function()
    local n = vim.diagnostic.count()
    if (n[1] or 0) > 0 then return n[1], "RiceTextError" elseif (n[2] or 0) > 0 then return n[2], "RiceTextWarn" end
  end,
})
below("run")

local failed = 0
local function neotest(what, name, ...) local args = { ... }; return function() require("neotest")[what][name](unpack(args)) end end
add("tests", { side = "bottom", icon = "\u{f0668}", title = "Tests", keys = "space t s",
  open = function(focus)
    local test = require("neotest")
    local list = panels.window("tests", api.nvim_create_buf(false, true), focus)
    local output = api.nvim_open_win(api.nvim_create_buf(false, true), false, { split = "right", win = list })
    vim.w[output].rice_panel = "tests"
    _G.RiceTestWindows = { list, output } -- neotest fills them a moment later, see plugins/run.lua
    test.summary.open()
    test.output_panel.open()
  end,
  match = function(_, kind) return kind == "neotest-summary" or kind == "neotest-output-panel" end,
  close = function() local test = require("neotest"); test.summary.close(); test.output_panel.close() end,
  arranged = function(wins) if #wins > 1 then api.nvim_win_set_width(wins[1], math.floor(vim.o.columns * 0.3)) end end,
  badge = function() if failed > 0 then return failed, "RiceTextError" end end,
  actions = { { icon = "\u{f040a}", color = "RiceTextAdd", title = "All tests", run = function() require("neotest").run.run(vim.uv.cwd()) end }, { icon = "\u{f0709}", title = "Last one again", run = neotest("run", "run_last") },
    { icon = "\u{f04db}", color = "RiceTextError", title = "Stop", run = neotest("run", "stop") } },
})
function _G.RiceTests(count) -- called by plugins/run.lua after each run
  failed = count
  if count > 0 and panels.shown.bottom ~= "tests" and panels.active() then panels.open("tests", false) end
  panels.draw()
end

local views = { { "scopes", "Values" }, { "watches", "Watched" }, { "breakpoints", "Breakpoints" }, { "threads", "Threads" }, { "repl", "Ask" }, { "console", "Output" } }
function _G.RiceDebugView(i) require("dap-view.options.winbar").wrapped_action(views[i][1]); panels.refresh_bars() end
local function step(name) return function() require("dap")[name]() end end
local function session() return package.loaded.dap and require("dap").session() ~= nil end
add("debug", { side = "bottom", icon = "\u{f00e4}", title = "Debug", keys = "F5",
  match = function(win, kind) return vim.w[win].dapview_win == true or vim.w[win].dapview_win_term == true or kind == "dap-view" end,
  open = function(focus) require("dap-view").open(); if focus then vim.schedule(function() panels.focus("debug") end) end end,
  arranged = function(wins) require("dap-view.state").og_height = api.nvim_win_get_height(wins[1]) end,
  close = function() require("dap-view").close() end,
  extra = function(part)
    if part ~= 1 then return "" end
    local current, out = require("dap-view.state").current_section, {}
    for i, v in ipairs(views) do out[i] = ("%%%d@v:lua.RiceDebugView@%%#%s# %s %%X"):format(i, v[1] == current and "RiceCapPink" or "RicePanelTab", v[2]) end
    return " " .. table.concat(out)
  end,
  badge = function() if session() then return "●", "RiceTextAdd" end end,
  actions = { { icon = "\u{f040a}", color = "RiceTextAdd", title = "Start or continue", run = step("continue") }, { icon = "\u{f01b7}", title = "Next line", run = step("step_over") }, { icon = "\u{f01b9}", title = "Go inside", run = step("step_into") },
    { icon = "\u{f01b8}", title = "Go out", run = step("step_out") }, { icon = "\u{f04db}", color = "RiceTextError", title = "Stop", run = step("terminate"), when = session } },
})
local opened, instead -- the debugger brought its panel itself, and what was there before
function _G.RiceDebug(state) -- called by plugins/run.lua
  if state == "stopped" and panels.shown.bottom ~= "debug" and panels.active() then
    opened, instead = true, panels.shown.bottom
    panels.open("debug", false)
  elseif state == "over" and opened then
    opened = false
    if panels.shown.bottom == "debug" then if instead then panels.open(instead, false) else panels.hide("debug") end end
  end
  panels.draw()
end

terminals.program("gitter", { side = "bottom", icon = "\u{f062c}", title = "Gitter", keys = "space g g", command = { "gitter", "--embed", "graph" } })
panels.order.bottom = { "terminal", "problems", "run", "tests", "debug", "gitter" }

-- What gitter asks of the editor: open a file, compare it with the last commit
function _G.GitterOpen(path, line)
  panels.code()
  vim.cmd.stopinsert()
  vim.cmd.edit(fn.fnameescape(path))
  pcall(api.nvim_win_set_cursor, 0, { line or 1, 0 })
  vim.cmd("normal! zz")
end
function _G.GitterDiff(path)
  _G.GitterOpen(path)
  vim.cmd("CodeDiff file HEAD")
end
-- The history of a file, or who wrote it, in a window on top
function panels.gitter(...)
  local file = api.nvim_buf_get_name(0)
  if vim.bo.buftype ~= "" or file == "" then return vim.notify("Open a file first") end
  local command = { "gitter", "-C", vim.fs.dirname(file) }
  vim.list_extend(command, { ... })
  command[#command] = command[#command]:gsub("%%", vim.fs.basename(file)):gsub("#", tostring(api.nvim_win_get_cursor(0)[1]))
  require("snacks").terminal(command, { env = { GITTER_ANIMATION = vim.g.rice_easy and "off" or "on" }, win = { position = "float", width = 0.94, height = 0.9, border = "rounded" } })
end

-- ---- What the numbers on the icons need ----
api.nvim_create_autocmd("DiagnosticChanged", { callback = vim.schedule_wrap(panels.draw) })
local counting = false
local function count() -- changed files, counted when something was saved or gitter did something
  if counting or not panels.active() or vim.g.rice_easy then return end
  counting = true
  local ok = pcall(vim.system, { "git", "--no-optional-locks", "status", "--porcelain", "-unormal" }, { text = true, cwd = fn.getcwd() }, vim.schedule_wrap(function(out)
    counting = false
    vim.g.rice_changes = out.code == 0 and select(2, out.stdout:gsub("\n", "")) or 0
    panels.draw()
  end))
  if not ok then counting = false end
end
api.nvim_create_autocmd({ "BufWritePost", "FocusGained", "DirChanged", "TermLeave" }, { callback = vim.schedule_wrap(count) })
api.nvim_create_autocmd("User", { pattern = "GitterDone", callback = function()
  count()
  if package.loaded.gitsigns then require("gitsigns").refresh() end
end })
api.nvim_create_autocmd("User", { pattern = "RicePanels", callback = function() vim.defer_fn(count, 200) end })
return panels
