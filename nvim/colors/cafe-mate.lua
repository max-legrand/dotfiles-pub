vim.o.termguicolors = true
vim.o.background = "dark"
vim.cmd("highlight clear")
if vim.fn.exists("syntax_on") == 1 then
  vim.cmd("syntax reset")
end

-- Cafe-Mate: deep espresso browns, warm caramel & crema, with dried gourd/straw accents.
local bg = "#14100D"           -- deep espresso roast
local bg_alt = "#1F1915"       -- dark roast surface / cursor line
local bg_subtle = "#362B24"    -- dark cocoa border / subtle
local ui_select = "#3F3025"    -- warm walnut selection
local visual_bg = "#4A3728"    -- toasted cocoa visual selection

local fg = "#EAE0D5"           -- steamed oat / warm cream
local foam = "#F7F1EA"         -- bright milk foam
local caramel = "#CFA078"      -- primary coffee accent (keywords)
local latte = "#F0DFCE"        -- bright toasted latte (functions)
local cinnamon = "#B8967A"     -- roasted hazelnut / mocha (types)
local cocoa = "#CCA98B"        -- warm cocoa-tan (properties / modules)
local amber = "#D9A870"        -- toasted brown sugar (numbers / constants)
local crema = "#DFCBB8"        -- warm almond crema (strings)

local gourd = "#A8947E"        -- warm walnut taupe (diffs / ok)
local terracotta = "#B57260"   -- muted cocoa-sienna (errors / escapes / deletes)

local espresso = "#8C7563"     -- roasted bean (comments)
local ash = "#786557"          -- coffee grounds (line numbers / dim UI)
local operator = "#B39B86"     -- warm taupe (operators)
local punctuation = "#96806E"  -- muted mocha (punctuation)
local inlay = "#9E8672"        -- soft crema-brown (inlay hints)

local function hi(group, options)
  vim.api.nvim_set_hl(0, group, options)
end

-- Core UI (transparent background to blend with Rex/terminal)
hi("Normal", { fg = fg, bg = "NONE" })
hi("NormalNC", { fg = fg, bg = "NONE" })
hi("NormalFloat", { fg = fg, bg = bg_alt })
hi("FloatBorder", { fg = caramel, bg = bg_alt })
hi("LineNr", { fg = ash, bg = "NONE" })
hi("SignColumn", { fg = ash, bg = "NONE" })
hi("WinSeparator", { fg = bg_subtle, bg = "NONE" })
hi("VertSplit", { fg = bg_subtle, bg = "NONE" })
hi("StatusLineNC", { fg = ash, bg = "NONE" })
hi("Pmenu", { fg = fg, bg = bg_alt })
hi("PmenuSbar", { bg = bg_alt })
hi("PmenuThumb", { bg = "#5C493B" })
hi("NonText", { fg = bg_subtle })
hi("Whitespace", { fg = bg_subtle })

hi("Cursor", { fg = bg, bg = caramel })
hi("lCursor", { fg = bg, bg = caramel })
hi("CursorLine", { bg = bg_alt })
hi("CursorColumn", { bg = bg_alt })
hi("CursorLineNr", { fg = caramel, bg = bg_alt, bold = true })

hi("Visual", { fg = foam, bg = visual_bg })
hi("VisualNOS", { fg = foam, bg = visual_bg })

for _, group in ipairs({
  "PmenuSel",
  "StatusLine",
  "TabLineSel",
  "QuickFixLine",
}) do
  hi(group, { fg = foam, bg = ui_select, bold = true })
end

-- Standard syntax
hi("Comment", { fg = espresso, italic = true })
hi("Constant", { fg = amber })
hi("Boolean", { fg = amber })
hi("Number", { fg = amber })
hi("Float", { fg = amber })
hi("String", { fg = crema })
hi("Character", { fg = crema })
hi("Identifier", { fg = fg })
hi("Function", { fg = latte, bold = true })
hi("Statement", { fg = caramel, bold = true })
hi("Conditional", { fg = caramel, bold = true })
hi("Repeat", { fg = caramel, bold = true })
hi("Keyword", { fg = caramel, bold = true })
hi("Exception", { fg = caramel, bold = true })
hi("PreProc", { fg = caramel })
hi("Include", { fg = caramel, bold = true })
hi("Define", { fg = caramel, bold = true })
hi("Type", { fg = cinnamon, italic = true })
hi("Operator", { fg = operator })
hi("Delimiter", { fg = punctuation })
hi("Special", { fg = latte })
hi("SpecialChar", { fg = terracotta })
hi("SpecialKey", { fg = bg_subtle })
hi("Underlined", { fg = caramel, underline = true })

-- Tree-sitter syntax roles
hi("@comment", { link = "Comment" })
hi("@string", { link = "String" })
hi("@string.escape", { fg = terracotta })
hi("@string.regexp", { fg = terracotta })
hi("@string.special", { fg = amber })
hi("@character", { link = "Character" })
hi("@number", { link = "Number" })
hi("@number.float", { link = "Float" })
hi("@boolean", { link = "Boolean" })
hi("@constant", { link = "Constant" })
hi("@constant.builtin", { fg = amber })

hi("@variable", { fg = fg })
hi("@variable.parameter", { fg = fg })
hi("@variable.builtin", { fg = cinnamon })
hi("@variable.member", { fg = cocoa })
hi("@property", { fg = cocoa })
hi("@module", { fg = cocoa })

hi("@function", { fg = latte, bold = true })
hi("@function.call", { fg = latte })
hi("@function.method", { fg = latte, bold = true })
hi("@function.method.call", { fg = latte })
hi("@function.builtin", { fg = amber })
hi("@function.macro", { fg = amber })

for _, group in ipairs({
  "@keyword",
  "@keyword.function",
  "@keyword.return",
  "@keyword.conditional",
  "@keyword.repeat",
  "@keyword.operator",
  "@keyword.import",
  "@keyword.type",
  "@keyword.storage",
  "@keyword.modifier",
  "@type.qualifier",
}) do
  hi(group, { fg = caramel, bold = true })
end

hi("@type", { fg = cinnamon, italic = true })
hi("@type.builtin", { fg = cinnamon, italic = true })
hi("@type.definition", { fg = cinnamon, italic = true })
hi("@constructor", { fg = cinnamon })

hi("@operator", { fg = operator })
hi("@punctuation", { fg = punctuation })
hi("@punctuation.delimiter", { fg = punctuation })
hi("@punctuation.bracket", { fg = punctuation })
hi("@punctuation.special", { fg = caramel })

hi("@tag", { fg = caramel })
hi("@tag.attribute", { fg = cocoa })
hi("@tag.delimiter", { fg = punctuation })
hi("@markup.heading", { fg = caramel, bold = true })
hi("@markup.raw", { fg = crema })
hi("@markup.link", { fg = latte, underline = true })
hi("@markup.list", { fg = caramel })

-- LSP semantic token parity
local lsp_links = {
  property = "@property",
  field = "@property",
  keyword = "@keyword",
  modifier = "@keyword",
  ["function"] = "@function",
  method = "@function.method",
  type = "@type",
  struct = "@type",
  enum = "@type",
  interface = "@type",
  typeParameter = "@type",
  enumMember = "@constant",
  string = "@string",
  variable = "@variable",
  parameter = "@variable.parameter",
  namespace = "@module",
  builtin = "@function.builtin",
  number = "@number",
  operator = "@operator",
  comment = "@comment",
  keywordLiteral = "@constant.builtin",
  errorTag = "@constant",
}
for token, target in pairs(lsp_links) do
  hi("@lsp.type." .. token, { link = target })
end

hi("Directory", { fg = caramel, bold = true })
hi("OilDir", { fg = caramel, bold = true })
hi("OilDirIcon", { fg = caramel })
hi("OilFile", { fg = fg })
hi("OilLink", { fg = latte, italic = true })
hi("OilLinkTarget", { fg = espresso, italic = true })
hi("zigVarDecl", { fg = caramel, bold = true })

-- File explorer & statusline icons (mini.icons / oil / nvim.dir / snacks)
hi("MiniIconsAzure", { fg = latte })
hi("MiniIconsBlue", { fg = caramel })
hi("MiniIconsCyan", { fg = crema })
hi("MiniIconsGreen", { fg = gourd })
hi("MiniIconsGrey", { fg = espresso })
hi("MiniIconsOrange", { fg = amber })
hi("MiniIconsPurple", { fg = cinnamon })
hi("MiniIconsRed", { fg = terracotta })
hi("MiniIconsYellow", { fg = amber })

-- Snacks explorer / picker / floats
hi("SnacksBackdrop", { bg = "#2B221C", fg = caramel })
hi("SnacksPickerDir", { fg = espresso })
hi("SnacksPickerFile", { fg = fg })
hi("SnacksPickerMatch", { fg = amber, bold = true })
hi("SnacksPickerBorder", { fg = caramel, bg = bg_alt })

hi("Search", { fg = bg, bg = latte })
hi("IncSearch", { fg = bg, bg = caramel, bold = true })
hi("CurSearch", { fg = bg, bg = caramel, bold = true })
hi("MatchParen", { fg = foam, bg = "#5C4534", bold = true })

hi("LspReferenceTarget", { bg = "#3A2C22" })
hi("LspReferenceText", { bg = "#3A2C22" })
hi("LspReferenceRead", { bg = "#3A2C22" })
hi("LspReferenceWrite", { bg = "#3A2C22" })
hi("LspInlayHint", { fg = inlay })

local diag_colors = {
  Error = terracotta,
  Warn = amber,
  Info = cocoa,
  Hint = crema,
  Ok = gourd,
}
for severity, color in pairs(diag_colors) do
  hi("Diagnostic" .. severity, { fg = color })
  hi("DiagnosticFloating" .. severity, { fg = color })
  hi("DiagnosticSign" .. severity, { fg = color })
  hi("DiagnosticVirtualText" .. severity, { fg = color })
  hi("DiagnosticVirtualLines" .. severity, { fg = color })
  hi("DiagnosticUnderline" .. severity, { sp = color, undercurl = true })
end

hi("GitSignsCurrentLineBlame", { fg = espresso, blend = 60 })
hi("GitSignsAdd", { fg = gourd })
hi("GitSignsAddNr", { fg = espresso })
hi("GitSignsChange", { fg = amber })
hi("GitSignsDelete", { fg = terracotta })
hi("Added", { fg = gourd })
hi("Changed", { fg = amber })
hi("Removed", { fg = terracotta })
hi("DiffAdd", { fg = gourd })
hi("DiffChange", { fg = amber })
hi("DiffDelete", { fg = terracotta })

hi("WarningMsg", { fg = amber })
hi("MoreMsg", { fg = latte })
hi("Question", { fg = latte })

vim.g.colors_name = "cafe-mate"
