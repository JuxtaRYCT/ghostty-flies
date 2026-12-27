-- Extensions: what is installed, languages, and a store with every known Neovim plugin.
-- Nothing is downloaded before you say so, except the list of the store itself.
local M = {}
local List, chosen = require("rice.list"), require("rice.chosen")
local api, fn = vim.api, vim.fn
local change = chosen.change
local STORE = "https://github.com/alex-popov-tech/store.nvim.crawler/releases/latest/download/db_minified.json"
local cache = fn.stdpath("cache") .. "/rice-store.json"

-- ---- The panel ----
local panels = require("rice.panels")
local tab, filter, list = "installed", { installed = "", languages = "", store = "" }, nil
local busy, restart = {}, false -- names being worked on; a change that needs a restart
local store, store_state -- the list of plugins, and what to say while it is not there
local popup
local draw

local function width() local win = panels.windows("extensions")[1]; return win and api.nvim_win_get_width(win) or 38 end
local function matches(text) return text:lower():find(filter[tab]:lower(), 1, true) ~= nil end
local function colors()
  local c = vim.g.rice_colors
  api.nvim_set_hl(0, "RiceExtButton", { fg = c.pink })
  api.nvim_set_hl(0, "RiceExtName", { fg = c.text, bold = true })
  api.nvim_set_hl(0, "RiceExtOff", { fg = c.comment })
  api.nvim_set_hl(0, "RiceExtOn", { fg = c.green })
  api.nvim_set_hl(0, "RiceExtHead", { fg = c.blue, bold = true })
end
colors()
api.nvim_create_autocmd("ColorScheme", { callback = colors })

-- A window with text and buttons in the middle of the screen
local function dialog(title, lines, choices)
  if popup and api.nvim_win_is_valid(popup) then api.nvim_win_close(popup, true) end
  local back = api.nvim_get_current_win()
  local w = math.min(72, vim.o.columns - 8)
  local rows, keys = { {} }, {}
  for _, line in ipairs(lines) do
    local text, hl = type(line) == "table" and line[1] or line, type(line) == "table" and line[2] or nil
    repeat -- wrap by words
      local part = text
      if fn.strdisplaywidth(text) > w - 4 then
        part = fn.strcharpart(text, 0, w - 4)
        local at = part:match("^.*()%s")
        if at and at > 10 then part = part:sub(1, at - 1) end
      end
      rows[#rows + 1] = { { "  " .. part, hl } }
      text = vim.trim(text:sub(#part + 1))
    until text == ""
  end
  local row = { { "  " } }
  local box, win
  local function close() -- this one only: its question may have opened the next
    if popup ~= win then return end
    if win and api.nvim_win_is_valid(win) then api.nvim_win_close(win, true) end
    popup = nil
    if api.nvim_win_is_valid(back) then api.nvim_set_current_win(back) end
  end
  choices[#choices + 1] = { "Close", "q", function() end }
  for _, c in ipairs(choices) do
    local run = function() close(); c[3]() end
    vim.list_extend(row, { List.pill(c[1], run) })
    row[#row + 1] = { " " .. c[2] .. "   ", "RiceDim" }
    keys[c[2]] = run
  end
  vim.list_extend(rows, { {}, row, {} })
  keys["<esc>"] = close
  box = List.new("rice-dialog", keys)
  box:set(rows, w)
  popup = api.nvim_open_win(box.buf, true, { relative = "editor", width = w, height = #rows, row = math.floor((vim.o.lines - #rows) / 2) - 1, col = math.floor((vim.o.columns - w) / 2), style = "minimal", border = "rounded", title = " " .. title .. " ", title_pos = "left", zindex = 60 })
  win = popup
  vim.wo[popup].cursorline = false
  api.nvim_create_autocmd("BufLeave", { buffer = box.buf, once = true, callback = function() vim.schedule(close) end })
end
M.dialog = dialog

-- ---- Installed ----
local ESSENTIAL = { ["lazy.nvim"] = true, ["snacks.nvim"] = true, ["mini.icons"] = true, ["nvim-treesitter"] = true }
local function plugins() -- name → plugin, also the ones that are off
  local config, off = require("lazy.core.config"), {}
  for _, name in ipairs(chosen.read().off) do off[name] = true end
  local all, needed = {}, {}
  for name, p in pairs(vim.tbl_extend("keep", config.plugins, config.spec.disabled)) do
    all[#all + 1] = p
    for _, d in ipairs(p.dependencies or {}) do needed[type(d) == "string" and (config.plugins[d] and d or vim.fs.basename(d)) or d.name or ""] = name end
  end
  table.sort(all, function(a, b) return a.name:lower() < b.name:lower() end)
  return all, off, needed
end
local function added(p) return vim.iter(chosen.read().added):find(function(r) return vim.fs.basename(r) == p.name or r == p[1] end) end
local function set_plugin(p, on)
  change("off", p.name, not on)
  restart = true
  draw()
end
local function update(names)
  for _, n in ipairs(names) do busy[n] = "updating" end
  draw()
  require("lazy").update({ plugins = names, show = false }):wait(vim.schedule_wrap(function()
    for _, n in ipairs(names) do busy[n] = nil end
    restart = true
    vim.notify(#names == 1 and names[1] .. " is up to date" or #names .. " plugins are up to date")
    draw()
  end))
end
local function check()
  busy["*"] = "looking for updates"
  draw()
  require("lazy").check({ show = false }):wait(vim.schedule_wrap(function() busy["*"] = nil; draw() end))
end
local function uninstall(p)
  local repo = added(p)
  change("added", repo, false)
  change("off", p.name, false)
  if p._.installed and p.dir and vim.startswith(p.dir, require("lazy.core.config").options.root .. "/") then
    require("lazy.core.plugin").load() -- it is not wanted by anything now, so lazy.nvim cleans it
    require("lazy").clean({ plugins = vim.tbl_filter(function(c) return c.name == p.name end, require("lazy.core.config").to_clean), show = false })
  end
  restart = true
  vim.notify(p.name .. " is removed")
  draw()
end
local function plugin_details(p, on, needed)
  local lines = { { p.url and p.url:gsub("%.git$", "") or p.dir, "RiceDim" } }
  local known = store and store.by_name[(p.url or ""):match("github.com/(.-)%.git$") or p[1] or ""]
  if known and known.description then table.insert(lines, 1, known.description) end
  local loaded = p._.loaded
  lines[#lines + 1] = ""
  lines[#lines + 1] = loaded and loaded.time and ("Loaded in %.1f ms"):format(loaded.time / 1e6) or on and "Loads when it is needed" or "Switched off"
  if needed then lines[#lines + 1] = "Used by " .. needed end
  local choices = {}
  if p._.updates then choices[#choices + 1] = { "Update", "u", function() update({ p.name }) end, "RiceExtOn" } end
  if not ESSENTIAL[p.name] and not needed then choices[#choices + 1] = { on and "Switch off" or "Switch on", "o", function() set_plugin(p, not on) end } end
  if added(p) then choices[#choices + 1] = { "Remove", "d", function() uninstall(p) end, "RiceTextError" } end
  if p.url then choices[#choices + 1] = { "Web page", "w", function() vim.ui.open((p.url:gsub("%.git$", ""))) end } end
  dialog(p.name, lines, choices)
end
local function installed_rows(rows)
  local all, off, needed = plugins()
  local new, mine, rest, helpers = {}, {}, {}, {}
  for _, p in ipairs(all) do
    if matches(p.name) then
      local on = not off[p.name]
      local need = needed[p.name]
      local right = busy[p.name] and { { "… ", "RiceDim" } } or {}
      if p._.updates and not busy[p.name] then right = { { "\u{f06b0} ", "RiceExtOn", function() update({ p.name }) end } } end
      if ESSENTIAL[p.name] or need then right[#right + 1] = { "\u{f012c} ", "RiceExtOff" } else right[#right + 1] = { on and "\u{f0521} " or "\u{f0522} ", on and "RiceExtOn" or "RiceExtOff", function() set_plugin(p, not on) end } end
      local row = { { " " .. p.name, on and "RiceExtName" or "RiceExtOff" }, right = right, run = function() plugin_details(p, on, need) end }
      table.insert(p._.updates and new or added(p) and mine or need and helpers or rest, row)
    end
  end
  local function group(title, part, action) if #part > 0 then rows[#rows + 1] = { { " " .. title .. " ", "RiceExtHead" }, { tostring(#part), "RiceDim" }, right = action }; vim.list_extend(rows, part); rows[#rows + 1] = {} end end
  rows[#rows + 1] = busy["*"] and { { "  looking for updates …", "RiceDim" } } or { { " " }, List.pill("\u{f0450} Look for updates", check) }
  rows[#rows + 1] = {}
  group("Updates", new, { { " update all ", "RiceExtOn", function() update(vim.tbl_map(function(p) return p.name end, vim.tbl_filter(function(p) return p._.updates ~= nil end, all))) end } })
  group("From the store", mine)
  group("Part of this setup", rest)
  group("Needed by others", helpers)
end

-- ---- Languages: servers, formatters and debuggers from Mason ----
local function mason() require("lazy").load({ plugins = { "mason.nvim" } }); return require("mason-registry") end
local language_list
local function languages()
  if language_list then return language_list end
  language_list = {}
  for _, p in ipairs(mason().get_all_package_specs()) do
    language_list[#language_list + 1] = { name = p.name, about = p.description or "", kind = (p.categories or {})[1] or "", languages = table.concat(p.languages or {}, ", "), server = vim.tbl_get(p, "neovim", "lspconfig"), web = p.homepage }
  end
  table.sort(language_list, function(a, b) return a.name < b.name end)
  return language_list
end
local function tool(l, install)
  local pkg = mason().get_package(l.name)
  busy[l.name] = install and "installing" or "removing"
  draw()
  local done = vim.schedule_wrap(function(ok, err)
    busy[l.name] = nil
    if not ok then vim.notify(l.name .. ": " .. tostring(err), vim.log.levels.ERROR) draw() return end
    if l.server then
      change("servers", l.server, install)
      vim.lsp.enable(l.server, install)
    end
    local parser = install and l.languages:lower():match("^[%w_]+")
    if parser and vim.tbl_contains(require("nvim-treesitter").get_available(), parser) then require("nvim-treesitter").install({ parser }) end
    vim.notify(l.name .. (install and " is ready" or " is removed"))
    draw()
  end)
  if install then pkg:install({}, done) else pkg:uninstall({}, done) end
end
local function language_rows(rows)
  local have, more, registry = {}, {}, mason()
  for _, l in ipairs(languages()) do
    if matches(l.name .. " " .. l.languages .. " " .. l.kind) then
      local on = registry.is_installed(l.name)
      local go = function() tool(l, not on) end
      local ask = function() dialog(l.name, { l.about, "", { l.languages .. (l.kind ~= "" and "  ·  " .. l.kind or ""), "RiceDim" } }, { { on and "Remove" or "Install", on and "d" or "i", go, on and "RiceTextError" or "RiceExtOn" }, { "Web page", "w", function() vim.ui.open(l.web) end } }) end
      local row = { { " " .. l.name, on and "RiceExtName" or "RiceText" }, { "  " .. (l.languages ~= "" and l.languages or l.kind), "RiceDim" }, right = { busy[l.name] and { "… ", "RiceDim" } or on and { "\u{f012c} ", "RiceExtOn" } or { "\u{f01da} ", "RiceExtButton", go } }, run = ask }
      table.insert(on and have or more, row)
    end
  end
  if #have > 0 then rows[#rows + 1] = { { " Installed ", "RiceExtHead" }, { tostring(#have), "RiceDim" } }; vim.list_extend(rows, have); rows[#rows + 1] = {} end
  if #more > 0 then rows[#rows + 1] = { { " More ", "RiceExtHead" }, { tostring(#more), "RiceDim" } }; vim.list_extend(rows, more) end
end

-- ---- Store ----
local function load_store()
  if store or store_state == "loading" then return end
  store_state = "loading"
  local function parse()
    local ok, data = pcall(function() return vim.json.decode(table.concat(fn.readfile(cache), "\n"), { luanil = { object = true, array = true } }) end)
    if not ok or type(data.items) ~= "table" then store_state = "The list could not be read" return draw() end
    store = { items = {}, by_name = {} }
    for _, p in ipairs(data.items) do
      if p.source == "github" and type(p.full_name) == "string" and p.full_name:match("^[%w_.-]+/[%w_.-]+$") then
        local text = (p.description or ""):gsub("[%c]", " ")
        local item = { repo = p.full_name, name = p.name, description = text, stars = p.stars and p.stars.curr or 0, week = p.stars and p.stars.weekly or 0, updated = p.pretty and p.pretty.updated_at or "", find = (p.full_name .. " " .. text .. " " .. table.concat(p.tags or {}, " ")):lower() }
        store.items[#store.items + 1] = item
        store.by_name[p.full_name] = item
      end
    end
    table.sort(store.items, function(a, b) return a.stars > b.stars end)
    store_state = nil
    draw()
  end
  local age = vim.uv.fs_stat(cache)
  if age and os.time() - age.mtime.sec < 86400 then return vim.schedule(parse) end
  vim.system({ "curl", "-fsSL", "--max-time", "60", "-o", cache .. ".new", STORE }, {}, vim.schedule_wrap(function(out)
    if out.code == 0 then vim.uv.fs_rename(cache .. ".new", cache) end
    if out.code ~= 0 and not age then store_state = "No connection to the store" return draw() end
    parse()
  end))
end
local function have(item) return require("lazy.core.config").plugins[item.name] ~= nil end
local function install(item)
  busy[item.name] = "installing"
  change("added", item.repo, true)
  draw()
  require("lazy.core.plugin").load()
  require("lazy").install({ plugins = { item.name }, show = false }):wait(vim.schedule_wrap(function()
    busy[item.name] = nil
    local p = require("lazy.core.config").plugins[item.name]
    if not p or not p._.installed then
      change("added", item.repo, false)
      vim.notify(item.name .. " could not be downloaded", vim.log.levels.ERROR)
    else
      local ok, err = pcall(require("lazy").load, { plugins = { item.name } })
      vim.notify(ok and item.name .. " is installed" or item.name .. ": " .. tostring(err), ok and vim.log.levels.INFO or vim.log.levels.ERROR)
    end
    draw()
  end))
end
local function thousands(n) return n >= 1000 and ("%.1fk"):format(n / 1000) or tostring(n) end
local function store_details(item)
  local author = item.repo:match("^[^/]+")
  local choices = { { "Web page", "w", function() vim.ui.open("https://github.com/" .. item.repo) end } }
  if not have(item) then
    table.insert(choices, 1, { "Install", "i", function()
      dialog("Install " .. item.name .. "?", { "Plugins are programs: this one runs code by " .. author .. " in your editor, with access to your files. It has " .. thousands(item.stars) .. " stars and was changed " .. item.updated .. "." }, { { "Install", "y", function() install(item) end, "RiceExtOn" } })
    end, "RiceExtOn" })
  end
  dialog(item.name, { item.description ~= "" and item.description or "No description", "", { "by " .. author .. "  ·  \u{f04ce} " .. thousands(item.stars) .. (item.week > 0 and " (+" .. item.week .. " this week)" or "") .. "  ·  changed " .. item.updated, "RiceDim" } }, choices)
end
local function store_rows(rows)
  load_store()
  if not store then rows[#rows + 1] = { { " " .. (store_state == "loading" and "Getting the list …" or store_state), "RiceDim" } } return end
  local words, shown, total = vim.split(filter.store:lower(), "%s+", { trimempty = true }), 0, 0
  for _, item in ipairs(store.items) do
    if vim.iter(words):all(function(w) return item.find:find(w, 1, true) ~= nil end) then
      total = total + 1
      if shown < 80 then
        shown = shown + 1
        local ask = function() store_details(item) end
        rows[#rows + 1] = { { " " .. item.name, "RiceExtName" }, right = { { "\u{f04ce} " .. thousands(item.stars) .. " ", "RiceDim" }, busy[item.name] and { "… ", "RiceDim" } or have(item) and { "\u{f012c} ", "RiceExtOn" } or { "\u{f01da} ", "RiceExtButton", ask } }, run = ask }
        rows[#rows + 1] = { { "   " .. item.description, "RiceDim" }, run = ask }
      end
    end
  end
  table.insert(rows, 1, { { (" %d plugins"):format(total), "RiceDim" }, { total > shown and ", the " .. shown .. " with most stars" or "", "RiceDim" } })
end

-- ---- Drawing ----
local tabs = { { "installed", "Installed" }, { "languages", "Languages" }, { "store", "Store" } }
local function type_filter()
  local win = panels.windows("extensions")[1]
  if not win then return end
  local buf = api.nvim_create_buf(false, true)
  api.nvim_buf_set_lines(buf, 0, -1, false, { filter[tab] })
  vim.bo[buf].bufhidden = "wipe"
  vim.b[buf].completion = false
  local input = api.nvim_open_win(buf, true, { relative = "win", win = win, row = 2, col = 3, width = width() - 5, height = 1, style = "minimal" })
  vim.wo[input].winhighlight = "NormalFloat:RiceExtName"
  vim.cmd("startinsert!")
  api.nvim_create_autocmd({ "TextChangedI", "TextChanged" }, { buffer = buf, callback = function() filter[tab] = api.nvim_buf_get_lines(buf, 0, 1, false)[1] or ""; draw() end })
  local function done() vim.cmd.stopinsert(); if api.nvim_win_is_valid(input) then api.nvim_win_close(input, true) end panels.focus("extensions") end
  for _, key in ipairs({ "<cr>", "<esc>", "<Down>" }) do vim.keymap.set({ "i", "n" }, key, done, { buffer = buf }) end
  api.nvim_create_autocmd("WinLeave", { buffer = buf, once = true, callback = function() vim.schedule(function() if api.nvim_win_is_valid(input) then api.nvim_win_close(input, true) end end) end })
end
local function switch(name) tab = name; local win = panels.windows("extensions")[1]; draw(); if win then api.nvim_win_set_cursor(win, { 1, 0 }) end end
function draw()
  if not list or #panels.windows("extensions") == 0 then return end
  local top = { { " " } }
  for _, t in ipairs(tabs) do vim.list_extend(top, t[1] == tab and { List.pill(t[2], nil, true) } or { { " " .. t[2] .. " ", "RicePanelTab", function() switch(t[1]) end } }) end
  local rows = { top, {}, { { " \u{f0349} ", "RiceExtButton" }, { filter[tab] ~= "" and filter[tab] or "type / to search", filter[tab] ~= "" and "RiceExtName" or "RiceDim" }, right = filter[tab] ~= "" and { { "\u{f0156} ", "RiceDim", function() filter[tab] = ""; draw() end } } or nil, run = type_filter }, {} }
  if restart then vim.list_extend(rows, { { { " " }, List.pill("\u{f0709} Restart Neovim to finish", function() vim.cmd("restart") end) }, {} }) end
  local body = {}
  if tab == "installed" then installed_rows(body) elseif tab == "languages" then language_rows(body) else store_rows(body) end
  list:set(vim.list_extend(rows, body), width())
end

panels.add("extensions", { side = "left", icon = "\u{f0431}", title = "Extensions", keys = "cmd+shift+x", size = 40,
  open = function(focus)
    list = list or List.new("rice-extensions", {
      ["/"] = type_filter, ["1"] = function() switch("installed") end, ["2"] = function() switch("languages") end, ["3"] = function() switch("store") end,
      ["<tab>"] = function() switch(tab == "installed" and "languages" or tab == "languages" and "store" or "installed") end,
      q = function() panels.hide("extensions") end,
    })
    panels.window("extensions", list.buf, focus)
    draw()
  end,
  resized = function() draw() end,
})
return M
