-- Claude Code beside the code. It sees the open file and selection, and its edits
-- open as a diff: save (cmd+s) accepts, space a n rejects.
return {
  { "coder/claudecode.nvim", dependencies = "folke/snacks.nvim",
    cmd = { "ClaudeCode", "ClaudeCodeFocus", "ClaudeCodeSend", "ClaudeCodeAdd", "ClaudeCodeTreeAdd", "ClaudeCodeStatus", "ClaudeCodeOpen", "ClaudeCodeClose", "ClaudeCodeDiffAccept", "ClaudeCodeDiffDeny" },
    opts = function()
      return { terminal = { provider = vim.env.TMUX and require("rice.claude") or "snacks", split_width_percentage = 0.42 }, diff_opts = { open_in_new_tab = true } }
    end,
    keys = {
      { "<leader>aa", "<cmd>ClaudeCode<cr>", desc = "Show or hide" },
      { "<leader>ac", "<cmd>ClaudeCode --continue<cr>", desc = "Continue the last conversation" },
      { "<leader>ar", "<cmd>ClaudeCode --resume<cr>", desc = "Pick an old conversation" },
      { "<leader>af", "<cmd>ClaudeCodeAdd %<cr>", desc = "Give it this file" },
      { "<leader>as", "<cmd>ClaudeCodeSend<cr>", mode = "x", desc = "Give it the selection" },
      { "<leader>as", "<cmd>ClaudeCodeTreeAdd<cr>", ft = "snacks_picker_list", desc = "Give it this file" },
      { "<leader>ay", "<cmd>ClaudeCodeDiffAccept<cr>", desc = "Accept its change" },
      { "<leader>an", "<cmd>ClaudeCodeDiffDeny<cr>", desc = "Reject its change" },
    } },
}
