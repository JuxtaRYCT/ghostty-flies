-- What you chose in the extensions panel, kept in nvim/extensions.json:
--   off      plugins that are switched off
--   added    plugins from the store, "owner/name"
--   servers  language servers switched on there
local M = {}
local fn = vim.fn
local file = fn.stdpath("config") .. "/extensions.json"

function M.read()
  local ok, s = pcall(function() return vim.json.decode(table.concat(fn.readfile(file), "\n")) end)
  s = ok and type(s) == "table" and s or {}
  return { off = s.off or {}, added = s.added or {}, servers = s.servers or {} }
end
local function write(s)
  local out = {}
  for _, key in ipairs({ "off", "added", "servers" }) do
    table.sort(s[key])
    out[#out + 1] = ('  "%s": [%s]'):format(key, table.concat(vim.tbl_map(function(v) return "\n    " .. vim.json.encode(v, { escape_slash = false }) end, s[key]), ",") .. (#s[key] > 0 and "\n  " or ""))
  end
  fn.writefile(vim.split("{\n" .. table.concat(out, ",\n") .. "\n}", "\n"), file)
end
function M.change(key, value, on)
  local s = M.read()
  s[key] = vim.tbl_filter(function(v) return v ~= value end, s[key])
  if on then table.insert(s[key], value) end
  write(s)
end

-- Plugins from the store start with their own default settings. Settings of your own:
-- a file in lua/plugins/ with { "owner/name", opts = { … } }.
function M.specs()
  return vim.tbl_map(function(repo)
    return { repo, event = "VeryLazy", config = function(plugin, opts)
      local main = require("lazy.core.loader").get_main(plugin)
      local found, module = pcall(require, main or "")
      if not found or type(module) ~= "table" or type(module.setup) ~= "function" then return end
      local ok, err = pcall(module.setup, opts)
      if not ok then vim.notify(plugin.name .. " did not start: " .. tostring(err), vim.log.levels.ERROR) end
    end }
  end, vim.tbl_filter(function(repo) return repo:match("^[%w_.-]+/[%w_.-]+$") ~= nil end, M.read().added))
end
return M
