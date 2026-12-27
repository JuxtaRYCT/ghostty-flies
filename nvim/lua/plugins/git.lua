return {
  -- Changes beside the line numbers
  { "lewis6991/gitsigns.nvim", event = { "BufReadPost", "BufNewFile" }, opts = {
    signs = { add = { text = "▎" }, change = { text = "▎" }, delete = { text = "▁" }, topdelete = { text = "▔" }, changedelete = { text = "▎" }, untracked = { text = "▎" } },
    signs_staged_enable = false, preview_config = { border = "rounded" },
    current_line_blame_opts = { delay = 300 }, current_line_blame_formatter = "    <author>, <author_time:%R> · <summary>",
    on_attach = function(buf)
      local gs = require("gitsigns")
      local map = function(mode, key, to, desc) vim.keymap.set(mode, key, to, { buffer = buf, desc = desc }) end
      map("n", "]c", function() if vim.wo.diff then vim.cmd.normal({ "]c", bang = true }) else gs.nav_hunk("next") end end, "Next change")
      map("n", "[c", function() if vim.wo.diff then vim.cmd.normal({ "[c", bang = true }) else gs.nav_hunk("prev") end end, "Previous change")
      map("n", "<leader>gp", gs.preview_hunk_inline, "Show the change here")
      map({ "n", "x" }, "<leader>ga", ":Gitsigns stage_hunk<cr>", "Stage or unstage this change")
      map({ "n", "x" }, "<leader>gr", ":Gitsigns reset_hunk<cr>", "Undo this change")
      map("n", "<leader>gA", gs.stage_buffer, "Stage the whole file")
      map("n", "<leader>gb", function() gs.blame_line({ full = true }) end, "Who wrote this line")
      map("n", "<leader>ug", gs.toggle_current_line_blame, "Author beside each line on or off")
      map({ "o", "x" }, "ih", gs.select_hunk, "Change")
    end,
  } },
  -- Side by side, like VS Code
  { "esmuellert/codediff.nvim", cmd = "CodeDiff", keys = {
    { "<leader>gd", "<cmd>CodeDiff<cr>", desc = "Review all changes" },
    { "<leader>gD", "<cmd>CodeDiff file HEAD<cr>", desc = "Compare this file with the last commit" },
    { "<leader>gH", "<cmd>CodeDiff history %<cr>", desc = "This file through time" },
  } },
}
