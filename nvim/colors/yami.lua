-- Yami: red phosphor terminal colorscheme

vim.cmd("highlight clear")
if vim.fn.exists("syntax_on") then
  vim.cmd("syntax reset")
end

vim.g.colors_name = "yami"
vim.o.termguicolors = true

local c = {
  bg = "#0a0505",
  panel = "#120808",
  fg = "#ff3333",
  accent = "#ff5c5c",
  dim = "#991f1f",
  white = "#ffecec",
  black = "#000000",
}

local groups = {
  Normal = { fg = c.fg, bg = c.bg },
  NormalFloat = { fg = c.fg, bg = c.panel },
  FloatBorder = { fg = c.dim, bg = c.panel },
  Cursor = { fg = c.bg, bg = c.accent },
  CursorLine = { bg = c.panel },
  LineNr = { fg = c.dim },
  CursorLineNr = { fg = c.accent, bold = true },
  Visual = { fg = c.white, bg = c.dim },
  Search = { fg = c.bg, bg = c.accent },
  IncSearch = { fg = c.bg, bg = c.white },
  StatusLine = { fg = c.accent, bg = c.panel },
  StatusLineNC = { fg = c.dim, bg = c.bg },
  VertSplit = { fg = c.dim },
  WinSeparator = { fg = c.dim },
  Pmenu = { fg = c.fg, bg = c.panel },
  PmenuSel = { fg = c.bg, bg = c.accent },
  Comment = { fg = c.dim, italic = true },
  Constant = { fg = c.accent },
  String = { fg = c.white },
  Identifier = { fg = c.fg },
  Function = { fg = c.accent, bold = true },
  Statement = { fg = c.accent },
  Keyword = { fg = c.accent, bold = true },
  Type = { fg = c.white },
  Special = { fg = c.accent },
  Error = { fg = c.white, bg = "#7a1010", bold = true },
  WarningMsg = { fg = c.accent, bold = true },
  Todo = { fg = c.bg, bg = c.accent, bold = true },
}

for group, opts in pairs(groups) do
  vim.api.nvim_set_hl(0, group, opts)
end

-- Common Tree-sitter captures
local captures = {
  ["@comment"] = "Comment",
  ["@string"] = "String",
  ["@number"] = "Constant",
  ["@function"] = "Function",
  ["@function.call"] = "Function",
  ["@keyword"] = "Keyword",
  ["@type"] = "Type",
  ["@variable"] = "Identifier",
  ["@constant"] = "Constant",
  ["@operator"] = "Statement",
}

for capture, group in pairs(captures) do
  vim.api.nvim_set_hl(0, capture, { link = group })
end
