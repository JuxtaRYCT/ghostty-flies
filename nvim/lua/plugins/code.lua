-- Understanding code: parsers, language servers, completion, formatting.
-- A server starts only when you open a file it is for.

-- Installed by :Tools, into Neovim's own folder. Nothing here touches your projects.
local tools = {
  "tsc", "eslint-lsp", "astro-language-server", "tailwindcss-language-server", "css-lsp", "html-lsp", "emmet-language-server", "json-lsp", "prettierd", "biome",
  "rust-analyzer", "gopls", "goimports", "basedpyright", "ruff", "kotlin-lsp", "lua-language-server", "bash-language-server", "shellcheck", "shfmt",
  "yaml-language-server", "tombi", "docker-language-server", "marksman",
  "js-debug-adapter", "codelldb", "debugpy", -- debuggers; the one for Go comes from Homebrew
}
local servers = { "tsc", "eslint", "astro", "tailwindcss", "cssls", "html", "emmet_language_server", "jsonls", "biome", "gopls", "basedpyright", "ruff", "kotlin_lsp", "lua_ls", "bashls", "yamlls", "tombi", "docker_language_server", "marksman" }
local parsers = {
  "astro", "bash", "c", "cpp", "css", "csv", "dart", "diff", "dockerfile", "git_config", "git_rebase", "gitcommit", "gitignore", "glsl", "go", "gomod", "gosum", "graphql", "html", "http",
  "ini", "java", "javascript", "jsdoc", "json", "kotlin", "lua", "luadoc", "make", "markdown", "markdown_inline", "prisma", "python", "query", "regex", "rust", "scss", "solidity", "sql",
  "swift", "toml", "tsx", "typescript", "vim", "vimdoc", "xml", "yaml", "zsh",
}

local function install()
  local registry = require("mason-registry")
  registry.refresh(function()
    local left = 0
    for _, name in ipairs(tools) do
      local ok, tool = pcall(registry.get_package, name)
      if not ok then vim.notify("Unknown tool: " .. name, vim.log.levels.WARN)
      elseif not tool:is_installed() then
        left = left + 1
        tool:install({}, vim.schedule_wrap(function(done, err)
          left = left - 1
          if not done then vim.notify(name .. " could not be installed: " .. tostring(err), vim.log.levels.ERROR) end
          if left == 0 then vim.notify("Language tools are ready") end
        end))
      end
    end
    vim.notify(left == 0 and "Language tools are ready" or ("Installing %d language tools …"):format(left))
  end)
end

-- Save formats a file only where the project asks for it, so other people's files stay as they are.
local styles = { "biome.json", "biome.jsonc", ".prettierrc", ".prettierrc.json", ".prettierrc.js", ".prettierrc.cjs", ".prettierrc.mjs", ".prettierrc.yaml", ".prettierrc.yml", ".prettierrc.toml", "prettier.config.js", "prettier.config.mjs", "prettier.config.cjs", "prettier.config.ts" }
local function wants_format(buf)
  local kind = vim.bo[buf].filetype
  if kind == "go" or kind == "rust" then return true end -- these have one style for everybody
  if kind == "lua" then return vim.fs.root(buf, { "stylua.toml", ".stylua.toml" }) ~= nil end
  if kind == "python" then
    if vim.fs.root(buf, { "ruff.toml", ".ruff.toml" }) then return true end
    local root = vim.fs.root(buf, "pyproject.toml")
    return root ~= nil and table.concat(vim.fn.readfile(root .. "/pyproject.toml"), "\n"):find("[tool.ruff", 1, true) ~= nil
  end
  if vim.fs.root(buf, styles) then return true end
  local root = vim.fs.root(buf, "package.json")
  return root ~= nil and table.concat(vim.fn.readfile(root .. "/package.json"), "\n"):find('"prettier"%s*:%s*[{"]%s*["@]') ~= nil
end
local web = function(buf) return { vim.fs.root(buf, { "biome.json", "biome.jsonc" }) and "biome" or "prettierd", lsp_format = "fallback" } end

return {
  { "nvim-treesitter/nvim-treesitter", branch = "main", lazy = false, build = ":TSUpdate", config = function()
    vim.treesitter.language.register("bash", "sh")
    vim.treesitter.language.register("graphql", "gql")
    vim.api.nvim_create_user_command("Tools", function()
      require("lazy").load({ plugins = { "mason.nvim" } })
      require("nvim-treesitter").install(parsers)
      install()
    end, { desc = "Install or complete parsers and language tools" })
  end },
  { "nvim-treesitter/nvim-treesitter-textobjects", branch = "main", event = "VeryLazy", opts = { select = { lookahead = true }, move = { set_jumps = true } }, config = function(_, opts)
    require("nvim-treesitter-textobjects").setup(opts)
    for key, what in pairs({ f = { "@function.outer", "function" }, a = { "@parameter.inner", "argument" } }) do
      vim.keymap.set({ "n", "x", "o" }, "]" .. key, function() require("nvim-treesitter-textobjects.move").goto_next_start(what[1], "textobjects") end, { desc = "Next " .. what[2] })
      vim.keymap.set({ "n", "x", "o" }, "[" .. key, function() require("nvim-treesitter-textobjects.move").goto_previous_start(what[1], "textobjects") end, { desc = "Previous " .. what[2] })
    end
    vim.keymap.set("n", "<leader>c>", function() require("nvim-treesitter-textobjects.swap").swap_next("@parameter.inner") end, { desc = "Move argument right" })
    vim.keymap.set("n", "<leader>c<", function() require("nvim-treesitter-textobjects.swap").swap_previous("@parameter.inner") end, { desc = "Move argument left" })
  end },

  { "mason-org/mason.nvim", cmd = { "Mason", "MasonInstall" }, opts = { ui = { border = "rounded", backdrop = 100, width = 0.8, height = 0.8, icons = { package_installed = "●", package_pending = "◐", package_uninstalled = "○" } } } },
  { "neovim/nvim-lspconfig", event = { "BufReadPre", "BufNewFile" }, dependencies = { "mason-org/mason.nvim", "saghen/blink.cmp", "b0o/SchemaStore.nvim" }, config = function()
    vim.lsp.config("*", { capabilities = require("blink.cmp").get_lsp_capabilities() })
    vim.lsp.config("lua_ls", { settings = { Lua = { workspace = { checkThirdParty = false }, telemetry = { enable = false }, hint = { enable = true }, diagnostics = { globals = { "vim", "Snacks" } } } } })
    vim.lsp.config("jsonls", { settings = { json = { schemas = require("schemastore").json.schemas(), validate = { enable = true } } } })
    vim.lsp.config("yamlls", { settings = { yaml = { schemaStore = { enable = false, url = "" }, schemas = require("schemastore").yaml.schemas() }, redhat = { telemetry = { enabled = false } } } })
    vim.lsp.config("basedpyright", { settings = { basedpyright = { analysis = { typeCheckingMode = "standard", autoImportCompletions = true } } } })
    vim.lsp.config("gopls", { settings = { gopls = { staticcheck = true, gofumpt = false, hints = { assignVariableTypes = true, parameterNames = true, constantValues = true, rangeVariableTypes = true } } } })
    vim.lsp.config("emmet_language_server", { filetypes = { "html", "css", "scss", "astro", "javascriptreact", "typescriptreact" } })
    -- Astro needs a TypeScript older than 7: the project's own, or the one that came with the server
    vim.lsp.config("astro", { before_init = function(_, config)
      local own = config.root_dir and vim.fs.joinpath(config.root_dir, "node_modules/typescript/lib")
      local spare = vim.fn.stdpath("data") .. "/mason/packages/astro-language-server/node_modules/typescript/lib"
      config.init_options.typescript.tsdk = own and vim.uv.fs_stat(own .. "/tsserverlibrary.js") and own or spare
    end })
    vim.lsp.enable(vim.list_extend(vim.deepcopy(servers), require("rice.chosen").read().servers)) -- and those from the extensions panel

    vim.api.nvim_create_autocmd("LspAttach", { callback = function(ev)
      local map = function(key, to, desc, mode) vim.keymap.set(mode or "n", key, to, { buffer = ev.buf, desc = desc }) end
      local pick = function(name) return function() require("snacks").picker[name]() end end
      map("gd", pick("lsp_definitions"), "Definition")
      map("gD", vim.lsp.buf.declaration, "Declaration")
      map("gy", pick("lsp_type_definitions"), "Type")
      map("grr", pick("lsp_references"), "Where it is used")
      map("gri", pick("lsp_implementations"), "Implementations")
      map("<leader>ca", vim.lsp.buf.code_action, "Quick fix and more", { "n", "x" })
      map("<leader>cr", vim.lsp.buf.rename, "Rename everywhere")
      map("<leader>cd", vim.diagnostic.open_float, "Explain this problem")
      map("<leader>ci", pick("lsp_incoming_calls"), "Who calls this")
      map("<leader>co", pick("lsp_outgoing_calls"), "What this calls")
      map("<leader>cI", function() vim.lsp.buf.code_action({ context = { only = { "source.organizeImports" }, diagnostics = {} }, apply = true }) end, "Tidy imports")
      map("<leader>cF", function() vim.lsp.buf.code_action({ context = { only = { "source.fixAll" }, diagnostics = {} }, apply = true }) end, "Fix all it can")
    end })
  end },
  { "b0o/SchemaStore.nvim" }, -- knows package.json, tsconfig, GitHub workflows …
  -- Rust sets itself up: also gives it debugging, tests and macros
  { "mrcjkb/rustaceanvim", ft = "rust", dependencies = "mason-org/mason.nvim", init = function()
    vim.g.rustaceanvim = { server = { default_settings = { ["rust-analyzer"] = { cargo = { allFeatures = true }, check = { command = "clippy" } } } }, tools = { float_win_config = { border = "rounded" } } }
  end },

  { "saghen/blink.cmp", version = "1.*", event = { "InsertEnter", "CmdlineEnter" }, dependencies = "rafamadriz/friendly-snippets", opts = {
    -- enter or tab takes the suggestion, arrows choose, ctrl+e closes
    keymap = { preset = "enter", ["<Tab>"] = { "select_and_accept", "snippet_forward", "fallback" }, ["<S-Tab>"] = { "snippet_backward", "fallback" }, ["<C-u>"] = { "scroll_documentation_up", "fallback" }, ["<C-d>"] = { "scroll_documentation_down", "fallback" } },
    completion = {
      list = { selection = { preselect = true, auto_insert = false } },
      menu = { border = "rounded", draw = { treesitter = { "lsp" }, columns = function(ctx)
          if ctx.mode == "cmdline" then return { { "label" } } end
          return { { "kind_icon" }, { "label", "label_description", gap = 1 }, { "kind" } }
        end,
        components = { kind_icon = { text = function(ctx) return (require("mini.icons").get("lsp", ctx.kind)) .. " " end, highlight = function(ctx) return select(2, require("mini.icons").get("lsp", ctx.kind)) end } } } },
      documentation = { auto_show = true, auto_show_delay_ms = 200, window = { border = "rounded" } },
      ghost_text = { enabled = true },
      accept = { auto_brackets = { enabled = true } },
    },
    signature = { enabled = true, window = { border = "rounded", show_documentation = false } },
    cmdline = { keymap = { preset = "cmdline" }, completion = { menu = { auto_show = function() return vim.fn.getcmdtype() == ":" end }, ghost_text = { enabled = true } } },
    sources = { default = { "lsp", "path", "snippets", "buffer" } },
  } },

  { "stevearc/conform.nvim", event = "BufWritePre", cmd = "ConformInfo", dependencies = "mason-org/mason.nvim", keys = {
    { "<leader>cf", function() require("conform").format({ async = true, lsp_format = "fallback" }) end, mode = { "n", "x" }, desc = "Format" },
  }, opts = {
    formatters_by_ft = {
      javascript = web, javascriptreact = web, typescript = web, typescriptreact = web, json = web, jsonc = web, css = web, scss = web, html = web, yaml = web, markdown = web, graphql = web,
      astro = { lsp_format = "prefer" }, go = { "goimports" }, rust = { "rustfmt" }, python = { "ruff_organize_imports", "ruff_format" }, lua = { "stylua" }, sh = { "shfmt" }, bash = { "shfmt" }, toml = { "tombi" },
    },
    format_on_save = function(buf)
      if not vim.g.no_format and not vim.b[buf].no_format and wants_format(buf) then return { timeout_ms = 1500, lsp_format = "fallback" } end
    end,
  } },

  { "folke/trouble.nvim", cmd = "Trouble", opts = { focus = true, win = { size = 0.3 } }, keys = {
    { "<leader>pp", function() require("rice.dock").toggle("problems") end, desc = "In the project" },
    { "<leader>pf", "<cmd>Trouble diagnostics toggle filter.buf=0<cr>", desc = "In this file" },
    { "<leader>pt", function() require("snacks").picker.grep({ search = "\\b(TODO|FIXME|HACK|NOTE)\\b", live = false }) end, desc = "TODO notes" },
    { "<leader>pq", "<cmd>Trouble qflist toggle<cr>", desc = "Quickfix list" },
    { "<leader>cs", function() require("rice.dock").toggle("outline") end, desc = "Outline of this file" },
  } },
}
