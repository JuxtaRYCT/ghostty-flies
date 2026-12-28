local still = require("rice.still")

return {
  -- One plugin for many things: start screen, finder, file tree, smooth scrolling, terminal, git window
  { "folke/snacks.nvim", lazy = false, priority = 900, opts = function()
    local start = require("rice.start")
    local quick = { duration = { step = 8, total = 130 }, easing = "outCubic" }
    vim.g.snacks_animate = not still()
    local tall = function(section) return function() return vim.o.lines >= 44 and section or nil end end -- room for the lists as well
    return {
      bigfile = {}, quickfile = {}, input = {}, words = { debounce = 150 },
      scroll = { animate = quick, animate_repeat = { delay = 80, duration = { step = 4, total = 40 }, easing = "linear" }, filter = function(buf)
        return not still() and vim.g.snacks_scroll ~= false and vim.b[buf].snacks_scroll ~= false and vim.bo[buf].buftype ~= "terminal"
      end },
      indent = { indent = { char = "▏" }, scope = { char = "▏" }, animate = { duration = { step = 10, total = 160 } }, filter = function(buf) return vim.bo[buf].buftype == "" and vim.bo[buf].filetype ~= "markdown" end },
      statuscolumn = { left = { "sign" }, right = { "fold", "git" }, folds = { open = false } },
      notifier = { style = "compact", timeout = 2500, margin = { top = 1, right = 1 } },
      lazygit = { win = { position = "float", width = 0.9, height = 0.9, border = "rounded" }, config = { disableStartupPopups = true, update = { method = "never" }, gui = { nerdFontsVersion = "3", border = "rounded" } }, theme = { activeBorderColor = { fg = "Statement", bold = true }, inactiveBorderColor = { fg = "FloatBorder" }, selectedLineBgColor = { bg = "Visual" }, optionsTextColor = { fg = "Function" }, searchingActiveBorderColor = { fg = "Statement", bold = true }, defaultFgColor = { fg = "Normal" }, unstagedChangesColor = { fg = "DiagnosticError" }, cherryPickedCommitBgColor = { fg = "Special" }, cherryPickedCommitFgColor = { fg = "Function" }, [241] = { fg = "Special" } } },
      zen = { toggles = { dim = false }, win = { width = 110 } },
      explorer = { replace_netrw = false },
      picker = {
        prompt = "❯ ",
        matcher = { frecency = true, cwd_bonus = true },
        formatters = { file = { filename_first = true } },
        layout = { cycle = true, preset = function() return vim.o.columns >= 120 and "rice" or "vertical" end },
        layouts = { rice = { layout = { box = "horizontal", width = 0.86, min_width = 118, height = 0.82, backdrop = false,
          { box = "vertical", width = 0.44,
            { win = "input", height = 1, border = "rounded", title = " {title} {live} {flags} ", title_pos = "left" },
            { win = "list", border = "rounded", title = " results ", title_pos = "left" } },
          { win = "preview", title = " {preview} ", border = "rounded", width = 0.56 } } } },
        sources = {
          files = { hidden = true }, smart = { hidden = true }, grep = { hidden = true },
          explorer = { hidden = true, layout = { preset = "sidebar", preview = false, hidden = { "input" }, auto_hide = { "input" }, layout = { width = 34, min_width = 20, backdrop = false } },
            actions = { rice_click = function(picker) -- one click opens
              local at = vim.fn.getmousepos()
              if at.line > 0 and at.winid == picker.list.win.win then picker:action("confirm") end
            end },
            win = { list = { keys = { ["<LeftRelease>"] = "rice_click", ["<2-LeftMouse>"] = false, ["q"] = { function() require("rice.dock").hide("files") end } } } } },
          projects = { dev = { "~/Desktop", "~/Desktop/Projects" }, patterns = { ".git", "package.json", "Cargo.toml", "go.mod" } },
        },
        -- esc closes at once, and the mouse works as in the terminal's lists
        win = { input = { keys = { ["<Esc>"] = { "close", mode = { "n", "i" } }, ["<D-p>"] = { "close", mode = { "n", "i" } } } } },
      },
      styles = { notification = { wo = { winblend = 0 } }, input = { relative = "cursor", row = -3, col = 0 } },
      dashboard = {
        width = 58,
        preset = { keys = {
          { icon = "󰙅 ", key = "e", desc = "Start in this folder", action = function() start.here() end },
          { icon = "󰈞 ", key = "f", desc = "Open file", action = ":lua Snacks.picker.smart()" },
          { icon = "󰍉 ", key = "/", desc = "Search in all files", action = ":lua Snacks.picker.grep()" },
          { icon = "󰉋 ", key = "p", desc = "Projects", action = ":lua Snacks.picker.projects()" },
          { icon = "󰦛 ", key = "s", desc = "Where you left off here", section = "session" },
          { icon = "󰊢 ", key = "g", desc = "Git", action = ":lua require('rice.dock').open('gitter')", enabled = function() return Snacks.git.get_root() ~= nil end },
          { icon = "󰝒 ", key = "n", desc = "New file", action = ":ene | startinsert" },
          { icon = "󰒓 ", key = ",", desc = "Settings", action = ":lua Snacks.picker.files({ cwd = vim.fn.stdpath('config'), follow = true })" },
          { icon = "󰗼 ", key = "q", desc = "Quit", action = ":qa" },
        } },
        formats = { key = function(item) return { { item.key, hl = "key" } } end },
        sections = {
          function() return start.header() end,
          { section = "keys", padding = 1 },
          tall({ title = "Recent here", section = "recent_files", cwd = true, limit = 4, indent = 2, padding = 1 }),
          tall({ title = "Projects", section = "projects", dirs = start.projects, limit = 4, indent = 2 }),
        },
      },
    }
  end },

  -- Menu of keys: press space and wait a moment
  { "folke/which-key.nvim", event = "VeryLazy", opts = {
    preset = "helix", delay = 250, win = { border = "rounded" }, icons = { mappings = false, separator = "", group = "+" }, show_help = false,
    spec = {
      { "<leader>a", group = "Claude Code" }, { "<leader>c", group = "code" }, { "<leader>d", group = "debugger" }, { "<leader>f", group = "find files" }, { "<leader>o", group = "panels" },
      { "<leader>g", group = "git" }, { "<leader>q", group = "session, plugins, quit" }, { "<leader>r", group = "replace" }, { "<leader>s", group = "search" },
      { "<leader>t", group = "tests" }, { "<leader>u", group = "look and switches" }, { "<leader>w", group = "windows" }, { "<leader>p", group = "problems" },
      { "g", group = "go to" }, { "gr", group = "code actions" }, { "gs", group = "surround" }, { "[", group = "previous" }, { "]", group = "next" }, { "z", group = "folds" },
    },
  } },

  -- Icons, in the colors of the theme
  { "nvim-mini/mini.icons", opts = {}, init = function()
    package.preload["nvim-web-devicons"] = function() require("mini.icons").mock_nvim_web_devicons(); return package.loaded["nvim-web-devicons"] end
  end },

  -- Where you are in the file, above the code: click to look around
  { "Bekaboo/dropbar.nvim", event = { "BufReadPost", "BufNewFile" }, opts = {
    icons = { ui = { bar = { separator = " 󰅂 ", extends = "…" } } },
    bar = { padding = { left = 1, right = 1 }, hover = true },
    menu = { win_configs = { border = "rounded" } },
  }, keys = { { "<leader>.", function() require("dropbar.api").pick() end, desc = "Look around from here" } } },

  -- Problems at the end of the line, in rounded pills
  { "rachartier/tiny-inline-diagnostic.nvim", event = "LspAttach", opts = {
    preset = "modern", signs = { left = "\u{e0b6}", right = "\u{e0b4}", arrow = "   ", diag = "●" },
    options = { show_source = { if_many = true }, show_all_diags_on_cursorline = true }, -- only on the line you are on
  }, config = function(_, opts)
    require("tiny-inline-diagnostic").setup(opts)
    vim.diagnostic.config({ virtual_text = false, severity_sort = true, update_in_insert = false, float = { border = "rounded" }, signs = { text = { "󰅙", "󰀦", "󰋼", "󰌵" } } })
  end },

  -- Markdown with real headings, tables and check boxes while you read it
  { "MeanderingProgrammer/render-markdown.nvim", ft = "markdown", opts = {
    heading = { icons = { "󰎤 ", "󰎧 ", "󰎪 ", "󰎭 ", "󰎱 ", "󰎳 " }, sign = false, width = "block", right_pad = 2 }, code = { sign = false, width = "block", right_pad = 2, border = "thin" },
    overrides = { buftype = { nofile = { code = { language = false, border = "hide", left_pad = 0, right_pad = 0 } } } },
    completions = { lsp = { enabled = true } }, pipe_table = { preset = "round" },
  } },

  -- Color codes and TODO notes in color
  { "nvim-mini/mini.hipatterns", event = { "BufReadPost", "BufNewFile" }, opts = function()
    local hi, words = require("mini.hipatterns"), {}
    for _, name in ipairs({ "TODO", "FIXME", "HACK", "NOTE" }) do
      words[name:lower()] = { pattern = "%f[%w]()" .. name .. "()%f[%W]", group = "RiceNote" .. name }
    end
    words.hex = hi.gen_highlighter.hex_color({ style = "inline", inline_text = "󱓻 " })
    return { highlighters = words }
  end },
}
