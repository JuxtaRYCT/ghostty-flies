-- Blue Hour: blue-black, cool text, pink accent, no orange. Same colors as
-- ghostty/themes/bluehour. The background stays see-through, so scenery and glass
-- show behind the code; space u b makes it solid.
vim.cmd("highlight clear")
vim.g.colors_name = "bluehour"
vim.o.background = "dark"

local c = {
  ink = "#0b1020", panel = "#121a30", line = "#151e37", raised = "#222c4a", edge = "#3b4a75",
  faint = "#56648c", comment = "#7785a6", soft = "#9aa7c7", text = "#dde4f5", white = "#f4f7ff",
  pink = "#ff6fb5", rose = "#ff9ccd", violet = "#b084f0", lilac = "#cdb2f7", blue = "#6ea8ff", sky = "#9cc4ff",
  cyan = "#67d4f0", green = "#7fd6a4", mint = "#a3e6bf", yellow = "#f2dc7e", red = "#ff6b6b", coral = "#ff9494",
  select = "#3a2a52", add = "#14302f", change = "#1a2850", delete = "#38203a", changed = "#2f4585",
}
local back = vim.g.rice_solid and c.ink or "NONE"

local function set(groups) for name, style in pairs(groups) do vim.api.nvim_set_hl(0, name, type(style) == "string" and { link = style } or style) end end

-- Editor
set({
  Normal = { fg = c.text, bg = back }, NormalNC = { fg = c.text, bg = back }, NormalFloat = { fg = c.text, bg = back },
  FloatBorder = { fg = c.edge, bg = back }, FloatTitle = { fg = c.pink, bold = true }, FloatFooter = { fg = c.comment },
  Cursor = { fg = c.ink, bg = "#ff6fb4" }, -- one shade off pink on purpose, see lua/rice/options.lua
  lCursor = "Cursor", TermCursor = { reverse = true }, MCursor = { fg = c.ink, bg = c.rose },
  CursorLine = { bg = c.line }, CursorColumn = { bg = c.line }, ColorColumn = { bg = c.line },
  LineNr = { fg = c.faint }, CursorLineNr = { fg = c.pink, bold = true }, SignColumn = {}, FoldColumn = { fg = c.faint }, CursorLineSign = {}, CursorLineFold = {},
  Folded = { bg = c.line }, NonText = { fg = c.faint }, Whitespace = { fg = c.edge }, SpecialKey = { fg = c.faint }, EndOfBuffer = { fg = c.ink }, Conceal = { fg = c.comment },
  Visual = { bg = c.select }, Search = { fg = c.white, bg = "#5a3a78" }, CurSearch = { fg = c.ink, bg = c.pink, bold = true }, IncSearch = "CurSearch", Substitute = { fg = c.ink, bg = c.rose },
  MatchParen = { fg = c.pink, bold = true, underline = true }, WinSeparator = { fg = c.raised }, Dimmed = { fg = c.comment },
  Pmenu = { fg = c.text, bg = back }, PmenuSel = { bg = c.select, bold = true }, PmenuBorder = "FloatBorder", PmenuSbar = {}, PmenuThumb = { bg = c.edge }, PmenuMatch = { fg = c.pink, bold = true }, PmenuKind = { fg = c.violet }, PmenuExtra = { fg = c.comment },
  StatusLine = { fg = c.text }, StatusLineNC = { fg = c.comment }, TabLine = { fg = c.soft }, TabLineFill = {}, TabLineSel = { fg = c.text, bold = true }, WinBar = { fg = c.soft }, WinBarNC = { fg = c.faint },
  Title = { fg = c.pink, bold = true }, Directory = { fg = c.blue }, Question = { fg = c.cyan }, MoreMsg = { fg = c.cyan }, ModeMsg = { fg = c.soft }, MsgArea = { fg = c.text }, ErrorMsg = { fg = c.red }, WarningMsg = { fg = c.yellow }, QuickFixLine = { bg = c.select }, WildMenu = "PmenuSel",
  SpellBad = { sp = c.red, undercurl = true }, SpellCap = { sp = c.yellow, undercurl = true }, SpellRare = { sp = c.violet, undercurl = true }, SpellLocal = { sp = c.cyan, undercurl = true },
  DiffAdd = { bg = c.add }, DiffChange = { bg = c.change }, DiffDelete = { fg = c.edge, bg = c.delete }, DiffText = { bg = c.changed }, Added = { fg = c.green }, Changed = { fg = c.blue }, Removed = { fg = c.red },
})

-- Code
set({
  Comment = { fg = c.comment, italic = true }, Constant = { fg = c.lilac }, String = { fg = c.green }, Character = "String", Number = { fg = c.lilac }, Boolean = { fg = c.lilac },
  Identifier = { fg = c.text }, Function = { fg = c.blue }, Statement = { fg = c.pink }, Keyword = { fg = c.pink }, Operator = { fg = c.soft }, Exception = "Keyword",
  PreProc = { fg = c.rose }, Type = { fg = c.cyan }, Special = { fg = c.violet }, Delimiter = { fg = c.soft }, Tag = { fg = c.pink }, SpecialComment = { fg = c.soft, italic = true },
  Underlined = { fg = c.sky, underline = true }, Error = { fg = c.red }, Todo = { fg = c.ink, bg = c.yellow, bold = true }, Bold = { bold = true }, Italic = { italic = true },

  ["@variable"] = { fg = c.text }, ["@variable.builtin"] = { fg = c.rose, italic = true }, ["@variable.parameter"] = { fg = c.rose }, ["@variable.member"] = { fg = c.sky }, ["@property"] = { fg = c.sky },
  ["@module"] = { fg = c.soft }, ["@label"] = { fg = c.violet }, ["@constant"] = { fg = c.lilac }, ["@constant.builtin"] = { fg = c.lilac, italic = true }, ["@constructor"] = { fg = c.cyan },
  ["@string.escape"] = { fg = c.rose }, ["@string.regexp"] = { fg = c.mint }, ["@string.special"] = { fg = c.mint }, ["@string.special.url"] = "Underlined", ["@character.special"] = { fg = c.rose },
  ["@type.builtin"] = { fg = c.cyan, italic = true }, ["@attribute"] = { fg = c.violet }, ["@function.builtin"] = { fg = c.sky, italic = true }, ["@function.macro"] = { fg = c.violet },
  ["@keyword.import"] = { fg = c.rose }, ["@keyword.operator"] = { fg = c.pink }, ["@keyword.return"] = { fg = c.pink, italic = true }, ["@punctuation.special"] = { fg = c.rose },
  ["@tag"] = { fg = c.cyan }, ["@tag.builtin"] = { fg = c.pink }, ["@tag.attribute"] = { fg = c.violet, italic = true }, ["@tag.delimiter"] = { fg = c.faint },
  ["@markup.heading"] = { fg = c.pink, bold = true }, ["@markup.strong"] = { fg = c.white, bold = true }, ["@markup.italic"] = { italic = true }, ["@markup.strikethrough"] = { fg = c.comment, strikethrough = true },
  ["@markup.link"] = { fg = c.sky }, ["@markup.link.url"] = "Underlined", ["@markup.raw"] = { fg = c.mint }, ["@markup.quote"] = { fg = c.soft, italic = true }, ["@markup.list"] = { fg = c.pink }, ["@diff.plus"] = "Added", ["@diff.minus"] = "Removed", ["@diff.delta"] = "Changed",

  ["@lsp.type.parameter"] = "@variable.parameter", ["@lsp.type.property"] = "@property", ["@lsp.type.namespace"] = "@module", ["@lsp.type.enumMember"] = "@constant", ["@lsp.type.interface"] = { fg = c.cyan, italic = true }, ["@lsp.type.typeParameter"] = { fg = c.cyan, italic = true },
  ["@lsp.type.macro"] = "@function.macro", ["@lsp.type.decorator"] = "@attribute", ["@lsp.type.lifetime"] = { fg = c.violet, italic = true }, ["@lsp.type.variable"] = {}, ["@lsp.type.comment"] = {}, ["@lsp.mod.deprecated"] = { strikethrough = true },
  ["@lsp.typemod.variable.defaultLibrary"] = "@variable.builtin", ["@lsp.typemod.function.defaultLibrary"] = "@function.builtin",
  LspReferenceText = { bg = c.raised }, LspReferenceRead = { bg = c.raised }, LspReferenceWrite = { bg = c.raised, underline = true, sp = c.pink }, LspSignatureActiveParameter = { fg = c.pink, bold = true }, LspInlayHint = { fg = c.faint, italic = true }, LspCodeLens = { fg = c.faint },
})

-- Problems
for name, color in pairs({ Error = c.red, Warn = c.yellow, Info = c.cyan, Hint = c.violet, Ok = c.green }) do
  set({ ["Diagnostic" .. name] = { fg = color }, ["DiagnosticSign" .. name] = { fg = color }, ["DiagnosticUnderline" .. name] = { sp = color, undercurl = true } })
end
set({ DiagnosticUnnecessary = { fg = c.comment }, DiagnosticDeprecated = { strikethrough = true, sp = c.comment } })

-- Plugins
set({
  GitSignsAdd = { fg = c.green }, GitSignsChange = { fg = c.blue }, GitSignsDelete = { fg = c.red }, GitSignsAddInline = { bg = "#1f5a4d" }, GitSignsChangeInline = { bg = c.changed }, GitSignsDeleteInline = { bg = "#6b3450" }, GitSignsAddLnInline = { bg = "#1f5a4d" }, GitSignsChangeLnInline = { bg = "#1f5a4d" }, GitSignsDeleteLnInline = { bg = "#6b3450" }, GitSignsCurrentLineBlame = { fg = c.faint, italic = true },
  BlinkCmpMenuBorder = "FloatBorder", BlinkCmpDocBorder = "FloatBorder", BlinkCmpSignatureHelpBorder = "FloatBorder", BlinkCmpLabelMatch = { fg = c.pink, bold = true }, BlinkCmpLabelDescription = { fg = c.comment }, BlinkCmpLabelDetail = { fg = c.comment }, BlinkCmpGhostText = { fg = c.faint, italic = true }, BlinkCmpKind = { fg = c.violet }, BlinkCmpSource = { fg = c.faint },
  SnacksPickerMatch = { fg = c.pink, bold = true }, SnacksPickerDir = { fg = c.comment }, SnacksPickerPrompt = { fg = c.pink }, SnacksPickerInputBorder = { fg = c.pink }, SnacksPickerTitle = "FloatTitle", SnacksPickerListCursorLine = { bg = c.select }, SnacksPickerPreviewCursorLine = { bg = c.line }, SnacksPickerTree = { fg = c.edge }, SnacksPickerPathHidden = { fg = c.soft }, SnacksPickerPathIgnored = { fg = c.faint }, SnacksPickerGitStatusUntracked = { fg = c.green }, SnacksPickerSelected = { fg = c.pink },
  SnacksIndent = { fg = "#1c2644" }, SnacksIndentScope = { fg = "#8a4a86" }, SnacksIndentChunk = { fg = "#8a4a86" }, SnacksInputBorder = { fg = c.pink }, SnacksInputTitle = "FloatTitle", SnacksInputIcon = { fg = c.pink },
  SnacksDashboardIcon = { fg = c.violet }, SnacksDashboardDesc = { fg = c.text }, SnacksDashboardKey = { fg = c.pink, bold = true }, SnacksDashboardTitle = { fg = c.blue, bold = true }, SnacksDashboardFile = { fg = c.text }, SnacksDashboardDir = { fg = c.comment }, SnacksDashboardFooter = { fg = c.faint }, SnacksDashboardSpecial = { fg = c.pink }, SnacksDashboardHeader = { fg = c.pink },
  WhichKey = { fg = c.pink, bold = true }, WhichKeyGroup = { fg = c.blue }, WhichKeyDesc = { fg = c.text }, WhichKeySeparator = { fg = c.edge }, WhichKeyValue = { fg = c.comment }, WhichKeyNormal = { bg = back }, WhichKeyBorder = "FloatBorder", WhichKeyTitle = "FloatTitle",
  FlashLabel = { fg = c.ink, bg = c.pink, bold = true }, FlashMatch = { fg = c.sky }, FlashCurrent = { fg = c.white }, FlashBackdrop = { fg = c.faint },
  DropBarCurrentContext = { bg = c.raised }, DropBarMenuCurrentContext = { bg = c.select }, DropBarMenuHoverEntry = { bg = c.raised }, DropBarMenuFloatBorder = "FloatBorder", DropBarIconUISeparator = { fg = c.edge }, DropBarKindDir = { fg = c.comment }, DropBarKindFile = { fg = c.text },
  TroubleNormal = {}, TroubleNormalNC = {}, TroubleCount = { fg = c.pink },
  RiceNoteTODO = { fg = c.ink, bg = c.blue, bold = true }, RiceNoteFIXME = { fg = c.ink, bg = c.red, bold = true }, RiceNoteHACK = { fg = c.ink, bg = c.yellow, bold = true }, RiceNoteNOTE = { fg = c.ink, bg = c.cyan, bold = true },
  RenderMarkdownCode = { bg = c.panel }, RenderMarkdownCodeInline = { fg = c.mint, bg = c.panel }, RenderMarkdownBullet = { fg = c.pink }, RenderMarkdownQuote = { fg = c.violet }, RenderMarkdownTableHead = { fg = c.edge }, RenderMarkdownTableRow = { fg = c.edge }, RenderMarkdownChecked = { fg = c.green }, RenderMarkdownUnchecked = { fg = c.comment },
  NeotestPassed = { fg = c.green }, NeotestFailed = { fg = c.red }, NeotestRunning = { fg = c.yellow }, NeotestSkipped = { fg = c.comment }, NeotestFile = { fg = c.blue }, NeotestDir = { fg = c.blue }, NeotestAdapterName = { fg = c.pink, bold = true }, NeotestFocused = { bold = true }, NeotestIndent = { fg = c.raised }, NeotestExpandMarker = { fg = c.faint }, NeotestWinSelect = { fg = c.pink },
  DapStopped = { bg = "#2c2a3c" }, DapStoppedSign = { fg = c.yellow }, DapBreakpointSign = { fg = c.pink }, NvimDapViewTab = { fg = c.soft, bg = c.raised }, NvimDapViewTabSelected = { fg = c.ink, bg = c.pink, bold = true },
  MiniIconsAzure = { fg = c.blue }, MiniIconsBlue = { fg = c.blue }, MiniIconsCyan = { fg = c.cyan }, MiniIconsGreen = { fg = c.green }, MiniIconsGrey = { fg = c.soft }, MiniIconsOrange = { fg = c.rose }, MiniIconsPurple = { fg = c.violet }, MiniIconsRed = { fg = c.red }, MiniIconsYellow = { fg = c.yellow },
  MiniSurround = "CurSearch", LazyButtonActive = { fg = c.ink, bg = c.pink, bold = true }, LazyH1 = { fg = c.ink, bg = c.pink, bold = true }, LazyButton = { bg = c.raised }, LazySpecial = { fg = c.pink }, MasonHeader = { fg = c.ink, bg = c.pink, bold = true }, MasonHighlight = { fg = c.blue }, MasonHighlightBlockBold = { fg = c.ink, bg = c.blue, bold = true }, MasonMutedBlock = { bg = c.raised },
})
for i, color in ipairs({ c.pink, c.blue, c.violet, c.cyan, c.green, c.rose }) do
  set({ ["@markup.heading." .. i .. ".markdown"] = { fg = color, bold = true }, ["RenderMarkdownH" .. i] = { fg = color, bold = true }, ["RenderMarkdownH" .. i .. "Bg"] = { bg = c.line } })
end
for name, color in pairs({ Error = c.red, Warn = c.yellow, Info = c.cyan, Debug = c.comment, Trace = c.violet }) do
  set({ ["SnacksNotifierBorder" .. name] = { fg = c.edge }, ["SnacksNotifierIcon" .. name] = { fg = color }, ["SnacksNotifierTitle" .. name] = { fg = color, bold = true }, ["SnacksNotifier" .. name] = { fg = c.text } })
end

local terminal = { "#1a2238", c.red, c.green, c.yellow, c.blue, c.pink, c.cyan, "#b9c4dc", c.comment, c.coral, c.mint, "#f8e9a6", c.sky, c.rose, "#9ae4f7", c.white }
for i, color in ipairs(terminal) do vim.g["terminal_color_" .. i - 1] = color end
vim.g.rice_colors = c
