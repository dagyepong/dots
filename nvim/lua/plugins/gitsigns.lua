return {
  {
    "lewis6991/gitsigns.nvim",
    opts = {
      signs = {
        add = { text = "▎" },
        change = { text = "▎" },
        delete = { text = "▁" },
        topdelete = { text = "▔" },
        changedelete = { text = "▎" },
        untracked = { text = "┆" },
      },
      on_attach = function(bufnr)
        local gs = require("gitsigns")
        local map = function(key, action, description)
          vim.keymap.set("n", key, action, {
            buffer = bufnr,
            desc = description,
          })
        end

        map("]h", gs.next_hunk, "Next Git hunk")
        map("[h", gs.prev_hunk, "Previous Git hunk")
        map("<leader>ghp", gs.preview_hunk, "Preview Git hunk")
        map("<leader>ghr", gs.reset_hunk, "Reset Git hunk")
        map("<leader>ghs", gs.stage_hunk, "Stage Git hunk")
      end,
    },
  },
}
