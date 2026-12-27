return {
  -- Jump anywhere on screen: s and two letters
  { "folke/flash.nvim", opts = { modes = { char = { enabled = false } }, prompt = { enabled = false } }, keys = {
    { "s", function() require("flash").jump() end, mode = { "n", "x", "o" }, desc = "Jump to letters" },
    { "S", function() require("flash").treesitter() end, mode = { "n", "o" }, desc = "Select a piece of code" },
    { "r", function() require("flash").remote() end, mode = "o", desc = "Do it over there" },
  } },
  { "nvim-mini/mini.pairs", event = "InsertEnter", opts = { modes = { command = false }, skip_next = [=[[%w%%%'%[%"%.%`%$]]=] } },
  -- gsa add, gsd delete, gsr replace: quotes, brackets, tags
  { "nvim-mini/mini.surround", keys = { { "gsa", mode = { "n", "x" }, desc = "Add around" }, { "gsd", desc = "Delete around" }, { "gsr", desc = "Replace around" }, { "gsf", desc = "Find around" } },
    opts = { mappings = { add = "gsa", delete = "gsd", replace = "gsr", find = "gsf", find_left = "gsF", highlight = "gsh" } } },
  -- More things to select: ia argument, if function, iq quotes, ib brackets, it tag
  { "nvim-mini/mini.ai", event = "VeryLazy", dependencies = "nvim-treesitter/nvim-treesitter-textobjects", opts = function()
    local code = require("mini.ai").gen_spec.treesitter
    return { n_lines = 300, custom_textobjects = {
      f = code({ a = "@function.outer", i = "@function.inner" }), c = code({ a = "@class.outer", i = "@class.inner" }),
      o = code({ a = { "@block.outer", "@conditional.outer", "@loop.outer" }, i = { "@block.inner", "@conditional.inner", "@loop.inner" } }),
    } }
  end },
  { "windwp/nvim-ts-autotag", event = "InsertEnter", config = function() -- closes and renames tags in pairs
    require("nvim-ts-autotag").setup({})
    local attach = function() require("nvim-ts-autotag.internal").attach(vim.api.nvim_get_current_buf()) end
    vim.api.nvim_create_autocmd("InsertEnter", { callback = attach })
    attach()
  end },
  { "folke/ts-comments.nvim", event = "VeryLazy", opts = {} }, -- the right comment signs inside JSX

  -- Search and replace in the whole project, with a preview
  { "MagicDuck/grug-far.nvim", cmd = "GrugFar", opts = { headerMaxWidth = 80 }, keys = {
    { "<leader>rr", function() require("grug-far").open() end, desc = "In the whole project" },
    { "<leader>rw", function() require("grug-far").open({ prefills = { search = vim.fn.expand("<cword>") } }) end, desc = "This word, in the whole project" },
    { "<leader>rf", function() require("grug-far").open({ prefills = { paths = vim.fn.expand("%") } }) end, desc = "In this file" },
    { "<leader>rr", function() require("grug-far").with_visual_selection() end, mode = "x", desc = "The selection, in the whole project" },
  } },

  -- Remembers open files for each folder
  { "folke/persistence.nvim", event = "BufReadPre", opts = {}, keys = {
    { "<leader>qs", function() require("persistence").load() end, desc = "Where you left off here" },
    { "<leader>qS", function() require("persistence").select() end, desc = "Where you left off elsewhere" },
    { "<leader>qd", function() require("persistence").stop() end, desc = "Don't remember this time" },
  } },
}
