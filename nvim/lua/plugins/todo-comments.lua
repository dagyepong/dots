return {
  {
    "folke/todo-comments.nvim",
    opts = {
      signs = true,
      highlight = {
        keyword = "wide",
        after = "fg",
      },
      keywords = {
        FIX = { icon = " ", color = "error" },
        TODO = { icon = " ", color = "info" },
        NOTE = { icon = " ", color = "hint" },
        WARN = { icon = " ", color = "warning" },
      },
    },
    keys = {
      {
        "]t",
        function()
          require("todo-comments").jump_next()
        end,
        desc = "Next TODO comment",
      },
      {
        "[t",
        function()
          require("todo-comments").jump_prev()
        end,
        desc = "Previous TODO comment",
      },
      {
        "<leader>st",
        "<cmd>TodoTelescope<cr>",
        desc = "Search TODO comments",
      },
    },
  },
}
