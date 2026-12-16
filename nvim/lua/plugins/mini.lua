-- Configs for mini.nvim
return {
  {
    "echasnovski/mini.indentscope",
    opts = {
      symbol = "▏",
      options = {
        try_as_border = true,
      },
    },
  },

  -- Uncomment this if you also want mini.surround with gs mappings.
  -- {
  --   "echasnovski/mini.surround",
  --   opts = {
  --     mappings = {
  --       add = "gsa",
  --       delete = "gsd",
  --       find = "gsf",
  --       find_left = "gsF",
  --       highlight = "gsh",
  --       replace = "gsr",
  --       update_n_lines = "gsn",
  --     },
  --   },
  -- },
}
