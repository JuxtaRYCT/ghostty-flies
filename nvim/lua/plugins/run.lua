-- Running code: debugger and tests. Both load on their first key.
local dap = function(name, ...) local args = { ... }; return function() require("dap")[name](unpack(args)) end end
local test = function(run) return function() run(require("neotest")) end end

return {
  { "mfussenegger/nvim-dap", dependencies = {
    "mason-org/mason.nvim",
    { "igorlfs/nvim-dap-view", opts = { auto_toggle = false, winbar = { show = false, controls = { enabled = false }, default_section = "scopes", sections = { "scopes", "watches", "breakpoints", "threads", "exceptions", "repl", "console" } }, windows = { size = function() return require("rice.panels").height() end }, virtual_text = { enabled = true } } },
    { "leoluz/nvim-dap-go", opts = {} },
    { "mfussenegger/nvim-dap-python", config = function() require("dap-python").setup("debugpy-adapter") end },
  }, keys = {
    { "<F5>", dap("continue"), desc = "Debug: start or continue" }, { "<F9>", dap("toggle_breakpoint"), desc = "Debug: stop here" },
    { "<F10>", dap("step_over"), desc = "Debug: next line" }, { "<F11>", dap("step_into"), desc = "Debug: go inside" }, { "<F12>", dap("step_out"), desc = "Debug: go out" },
    { "<leader>dd", dap("continue"), desc = "Start or continue (F5)" }, { "<leader>db", dap("toggle_breakpoint"), desc = "Stop here (F9)" },
    { "<leader>dB", function() vim.ui.input({ prompt = "Stop here when" }, function(when) if when then require("dap").set_breakpoint(when) end end) end, desc = "Stop here when …" },
    { "<leader>dn", dap("step_over"), desc = "Next line (F10)" }, { "<leader>di", dap("step_into"), desc = "Go inside (F11)" }, { "<leader>do", dap("step_out"), desc = "Go out (F12)" },
    { "<leader>dc", dap("run_to_cursor"), desc = "Run to the cursor" }, { "<leader>dl", dap("run_last"), desc = "Last one again" }, { "<leader>dq", dap("terminate"), desc = "Stop" },
    { "<leader>dv", function() require("rice.dock").toggle("debug") end, desc = "Show or hide its panel" }, { "<leader>dw", "<cmd>DapViewWatch<cr>", mode = { "n", "x" }, desc = "Watch this value" },
    { "<leader>dh", function() require("dap.ui.widgets").hover(nil, { border = "rounded" }) end, desc = "Value under the cursor" },
  }, config = function()
    local d = require("dap")
    require("rice.dock") -- the debug panel comes when the program stops, and goes when it ends
    d.listeners.after.event_stopped.rice = vim.schedule_wrap(function() RiceDebug("stopped") end)
    d.listeners.after.event_initialized.rice = vim.schedule_wrap(function() RiceDebug("running") end)
    d.listeners.after.event_terminated.rice = vim.schedule_wrap(function() RiceDebug("over") end)
    d.listeners.after.event_exited.rice = d.listeners.after.event_terminated.rice
    for name, look in pairs({ DapBreakpoint = { "●", "DapBreakpointSign" }, DapBreakpointCondition = { "◆", "DapBreakpointSign" }, DapLogPoint = { "◇", "DapBreakpointSign" }, DapBreakpointRejected = { "○", "Comment" }, DapStopped = { "󰁔", "DapStoppedSign", "DapStopped" } }) do
      vim.fn.sign_define(name, { text = look[1], texthl = look[2], linehl = look[3] or "", numhl = "" })
    end
    for _, kind in ipairs({ "pwa-node", "pwa-chrome" }) do
      d.adapters[kind] = { type = "server", host = "localhost", port = "${port}", executable = { command = "js-debug-adapter", args = { "${port}" } } }
    end
    for _, language in ipairs({ "javascript", "typescript", "javascriptreact", "typescriptreact" }) do
      d.configurations[language] = {
        { type = "pwa-node", request = "launch", name = "This file in Node", program = "${file}", cwd = "${workspaceFolder}", sourceMaps = true, skipFiles = { "<node_internals>/**", "**/node_modules/**" } },
        { type = "pwa-node", request = "launch", name = "npm run …", runtimeExecutable = "npm", runtimeArgs = function() return { "run", vim.fn.input("npm run ", "dev") } end, cwd = "${workspaceFolder}", console = "integratedTerminal", skipFiles = { "<node_internals>/**" } },
        { type = "pwa-node", request = "attach", name = "A running Node process", processId = function() return require("dap.utils").pick_process({ filter = "node" }) end, cwd = "${workspaceFolder}" },
        { type = "pwa-chrome", request = "launch", name = "Web page in Chrome", url = function() return vim.fn.input("Address: ", "http://localhost:3000") end, webRoot = "${workspaceFolder}" },
      }
    end
  end },

  { "nvim-neotest/neotest", dependencies = { "nvim-lua/plenary.nvim", "nvim-neotest/nvim-nio", "marilari88/neotest-vitest", "nvim-neotest/neotest-jest", "fredrikaverpil/neotest-golang", "nvim-neotest/neotest-python", "mrcjkb/rustaceanvim" }, keys = {
    { "<leader>tt", test(function(t) t.run.run() end), desc = "This test" },
    { "<leader>tf", test(function(t) t.run.run(vim.fn.expand("%")) end), desc = "This file" },
    { "<leader>ta", test(function(t) t.run.run(vim.uv.cwd()) end), desc = "All tests" },
    { "<leader>tl", test(function(t) t.run.run_last() end), desc = "Last one again" },
    { "<leader>td", test(function(t) t.run.run({ strategy = "dap" }) end), desc = "This test in the debugger" },
    { "<leader>ts", function() require("rice.dock").toggle("tests") end, desc = "Panel with all tests" },
    { "<leader>to", test(function(t) t.output.open({ enter = true, auto_close = true }) end), desc = "Output of this test" },
    { "<leader>tw", test(function(t) t.watch.toggle(vim.fn.expand("%")) end), desc = "Run this file on every save" },
    { "<leader>tq", test(function(t) t.run.stop() end), desc = "Stop" },
  }, config = function()
    require("rice.dock")
    local mine = function(i) return function() -- the panel has them ready; otherwise panels.lua moves a new one
      local win = (RiceTestWindows or {})[i]
      if win and vim.api.nvim_win_is_valid(win) then return win end
      return vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), true, { split = "below", win = -1, height = 12 })
    end end
    require("neotest").setup({
      summary = { open = mine(1), animated = false }, output_panel = { open = mine(2) },
      consumers = { rice = function(client) -- a failed test brings the tests panel
        client.listeners.results = function(_, results, partial)
          if partial then return end
          local failed = 0
          for id, r in pairs(results) do if r.status == "failed" and id:find("::", 1, true) then failed = failed + 1 end end
          vim.schedule(function() RiceTests(failed) end)
        end
        return {}
      end },
      adapters = { require("neotest-vitest"), require("neotest-jest")({}), require("neotest-golang")({}), require("neotest-python")({}), require("rustaceanvim.neotest") },
      icons = { passed = "●", failed = "󰅙", running = "◐", skipped = "○", unknown = "○", running_animated = { "◐", "◓", "◑", "◒" } },
      floating = { border = "rounded" }, output = { open_on_run = false }, quickfix = { enabled = false }, status = { virtual_text = true, signs = true },
    })
  end },
}
