-- Look and building blocks for the window: themes, saved settings, fonts,
-- buttons, a virtual list and a scrolling document panel. The game's own art
-- and templates are used where the client has them, with plain frames and
-- textures as the fallback.
local _, ns = ...
local U, Q = ns.U, ns.Q

local W = {}
ns.W = W

W.WHITE = "Interface\\Buttons\\WHITE8x8"
W.QUESTION_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

-- The game's own art, so the window looks like part of the game. Every piece
-- sits on a plain color fill: if a client lacks a file, the window still
-- reads as the flat look.
W.ART = {
  windowBg = "Interface\\FrameGeneral\\UI-Background-Rock",
  windowEdge = "Interface\\DialogFrame\\UI-DialogBox-Border",
  header = "Interface\\DialogFrame\\UI-DialogBox-Header",
  panelBg = "Interface\\Tooltips\\UI-Tooltip-Background",
  panelEdge = "Interface\\Tooltips\\UI-Tooltip-Border",
  rowHighlight = "Interface\\QuestFrame\\UI-QuestTitleHighlight",
  plus = "Interface\\Buttons\\UI-PlusButton-Up",
  minus = "Interface\\Buttons\\UI-MinusButton-Up",
  checkBox = "Interface\\Buttons\\UI-CheckBox-Up",
  checkMark = "Interface\\Buttons\\UI-CheckBox-Check",
  checkHighlight = "Interface\\Buttons\\UI-CheckBox-Highlight",
  sliderBg = "Interface\\Buttons\\UI-SliderBar-Background",
  sliderEdge = "Interface\\Buttons\\UI-SliderBar-Border",
  sliderThumb = "Interface\\Buttons\\UI-SliderBar-Button-Horizontal",
  scrollKnob = "Interface\\Buttons\\UI-ScrollBar-Knob",
  statusBar = "Interface\\TargetingFrame\\UI-StatusBar",
  divider = "Interface\\Common\\UI-TooltipDivider-Transparent",
  iconBorder = "Interface\\Buttons\\UI-Quickslot2",
}

-- Backdrops: the window frame and the inset panels inside it.
W.BACKDROPS = {
  window = { bgFile = W.ART.windowBg, edgeFile = W.ART.windowEdge, tile = true, tileSize = 256, edgeSize = 32,
    insets = { left = 11, right = 11, top = 11, bottom = 11 } },
  panel = { bgFile = W.ART.panelBg, edgeFile = W.ART.panelEdge, tile = true, tileSize = 16, edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 } },
  slider = { bgFile = W.ART.sliderBg, edgeFile = W.ART.sliderEdge, tile = true, tileSize = 8, edgeSize = 8,
    insets = { left = 3, right = 3, top = 6, bottom = 6 } },
}
-- How far window content stays inside the window border.
W.EDGE = 12

--------------------------------------------------------------------------------
-- Themes
--------------------------------------------------------------------------------

-- Each theme: surface colors (r, g, b, a) and text colors ("ffrrggbb").
-- Keys missing from a theme come from the dark theme.
W.THEMES = {
  azeroth = {
    name = "Azeroth",
    C = {
      bg = { 0.55, 0.55, 0.55, 1 }, panel = { 0.05, 0.045, 0.04, 0.88 }, bar = { 0, 0, 0, 0.25 },
      sunken = { 0, 0, 0, 0.45 }, node = { 0.07, 0.065, 0.06, 0.95 },
      border = { 0.55, 0.47, 0.32, 1 }, hover = { 1, 0.82, 0, 0.10 }, selected = { 1, 0.82, 0, 0.16 },
      stripe = { 1, 1, 1, 0.025 }, header = { 1, 0.82, 0, 0.07 }, section = { 1, 0.82, 0, 0.12 },
      accent = { 1, 0.82, 0, 1 }, button = { 0.30, 0.04, 0.03, 1 }, buttonHover = { 0.45, 0.07, 0.05, 1 },
      on = { 0.55, 0.40, 0.05, 1 },
    },
    T = { accent = "ffffd100", dim = "ffa09a8e", faint = "ff6e685e" },
  },
  dark = {
    name = "Dark",
    C = {
      bg = { 0.030, 0.034, 0.044, 1 }, panel = { 0.050, 0.056, 0.071, 1 }, bar = { 0.070, 0.077, 0.096, 1 },
      sunken = { 0, 0, 0, 0.30 }, node = { 0.085, 0.094, 0.116, 1 },
      border = { 0.17, 0.19, 0.24, 1 }, hover = { 1, 1, 1, 0.06 }, selected = { 0.31, 0.76, 0.97, 0.18 },
      stripe = { 1, 1, 1, 0.025 }, header = { 1, 1, 1, 0.07 }, section = { 0.31, 0.76, 0.97, 0.10 },
      accent = { 0.31, 0.76, 0.97, 1 }, button = { 0.11, 0.125, 0.16, 1 }, buttonHover = { 0.17, 0.19, 0.25, 1 },
      on = { 0.13, 0.40, 0.55, 1 },
    },
    T = {
      accent = "ff4fc3f7", gold = "ffffd100", dim = "ff8a8f98", faint = "ff5d626b", white = "ffffffff",
      xp = "ffa595ff", good = "ff5fd35f", bad = "ffff6060", warn = "ffffa040", money = "ffffffff",
    },
  },
  midnight = {
    name = "Midnight",
    C = {
      bg = { 0.035, 0.05, 0.09, 1 }, panel = { 0.055, 0.08, 0.135, 1 }, bar = { 0.07, 0.105, 0.18, 1 },
      sunken = { 0, 0.01, 0.04, 0.4 }, node = { 0.08, 0.115, 0.19, 1 },
      border = { 0.17, 0.25, 0.40, 1 }, selected = { 0.45, 0.68, 1, 0.20 }, section = { 0.45, 0.68, 1, 0.12 },
      accent = { 0.45, 0.68, 1, 1 }, button = { 0.10, 0.15, 0.25, 1 }, buttonHover = { 0.15, 0.22, 0.36, 1 },
      on = { 0.18, 0.34, 0.62, 1 },
    },
    T = { accent = "ff73adff", dim = "ff8592ad", faint = "ff56617a" },
  },
  parchment = {
    name = "Parchment",
    C = {
      bg = { 0.10, 0.075, 0.05, 1 }, panel = { 0.14, 0.105, 0.07, 1 }, bar = { 0.19, 0.14, 0.085, 1 },
      sunken = { 0.04, 0.025, 0.01, 0.35 }, node = { 0.17, 0.13, 0.085, 1 },
      border = { 0.42, 0.32, 0.17, 1 }, hover = { 1, 0.9, 0.6, 0.07 }, selected = { 1, 0.78, 0.3, 0.18 },
      stripe = { 1, 0.9, 0.6, 0.03 }, header = { 1, 0.85, 0.5, 0.08 }, section = { 1, 0.78, 0.3, 0.12 },
      accent = { 1, 0.78, 0.30, 1 }, button = { 0.23, 0.17, 0.10, 1 }, buttonHover = { 0.32, 0.24, 0.13, 1 },
      on = { 0.50, 0.35, 0.10, 1 },
    },
    T = { accent = "ffffc850", dim = "ffa8987a", faint = "ff716247", white = "fffff4e0" },
  },
  contrast = {
    name = "High contrast",
    C = {
      bg = { 0, 0, 0, 1 }, panel = { 0.04, 0.04, 0.04, 1 }, bar = { 0.09, 0.09, 0.09, 1 },
      sunken = { 0, 0, 0, 0.6 }, node = { 0.07, 0.07, 0.07, 1 },
      border = { 0.6, 0.6, 0.6, 1 }, hover = { 1, 1, 1, 0.14 }, selected = { 0.3, 0.85, 1, 0.30 },
      stripe = { 1, 1, 1, 0.05 }, header = { 1, 1, 1, 0.12 }, section = { 0.3, 0.85, 1, 0.18 },
      accent = { 0.3, 0.85, 1, 1 }, button = { 0.14, 0.14, 0.14, 1 }, buttonHover = { 0.26, 0.26, 0.26, 1 },
      on = { 0.05, 0.45, 0.62, 1 },
    },
    T = { accent = "ff4dd9ff", dim = "ffc4c9d1", faint = "ff9aa0a8" },
  },
}
W.THEME_ORDER = { "azeroth", "dark", "midnight", "parchment", "contrast" }

-- The colors in use. Themes change these tables in place, so anything holding
-- a reference (W.C.panel, say) sees the new color.
W.C, W.T = {}, {}
for key, color in pairs(W.THEMES.dark.C) do W.C[key] = { color[1], color[2], color[3], color[4] } end
for key, color in pairs(W.THEMES.dark.T) do W.T[key] = color end

-- Window surfaces that follow the opacity setting.
local SURFACES = { bg = true, panel = true, bar = true }

-- Textures colored from a palette table, so a theme change can repaint them.
local painted = setmetatable({}, { __mode = "k" })
-- Frames with a backdrop: their fill and border colors, for the same reason.
local backdrops = setmetatable({}, { __mode = "k" })

local function paintBackdrop(frame, paint)
  local fill, edge = paint[1], paint[2]
  if fill and frame.SetBackdropColor then frame:SetBackdropColor(fill[1], fill[2], fill[3], fill[4] or 1) end
  if edge and frame.SetBackdropBorderColor then frame:SetBackdropBorderColor(edge[1], edge[2], edge[3], edge[4] or 1) end
end

--- Gives frame one of W.BACKDROPS, tinted fill (and border) colors. Colors
--- are palette tables, so theme changes repaint them. Returns false when the
--- client cannot draw backdrops.
function W.Backdrop(frame, style, fill, edge)
  if not frame.SetBackdrop then
    local mixin, template = U.Global("Mixin"), U.Global("BackdropTemplateMixin")
    if not (mixin and template) then return false end
    mixin(frame, template)
    if frame.OnBackdropSizeChanged then frame:HookScript("OnSizeChanged", frame.OnBackdropSizeChanged) end
  end
  local ok = pcall(frame.SetBackdrop, frame, W.BACKDROPS[style])
  if not ok then return false end
  backdrops[frame] = { fill, edge }
  paintBackdrop(frame, backdrops[frame])
  return true
end

--- New fill or border colors for a frame given a backdrop by W.Backdrop.
function W.TintBackdrop(frame, fill, edge)
  local paint = backdrops[frame]
  if not paint then return end
  paint[1], paint[2] = fill or paint[1], edge or paint[2]
  paintBackdrop(frame, paint)
end

-- Per status: short tag, color, tree box color, whether there is something
-- to do now, and the game icon shown before the tag (an inline texture:
-- path, then an optional "r:g:b" tint).
local GOSSIP = "Interface\\GossipFrame\\"
local CHECK = "Interface\\RAIDFRAME\\ReadyCheck-"
W.STATUS = {
  done = { tag = "done", color = "ff7c8088", rgb = { 0.20, 0.21, 0.23 }, icon = { CHECK .. "Ready", "150:150:150" } },
  ready = { tag = "turn in", color = "ff5fd35f", rgb = { 0.10, 0.42, 0.14 }, now = true, icon = { GOSSIP .. "ActiveQuestIcon" } },
  active = { tag = "in log", color = "ffffd100", rgb = { 0.45, 0.36, 0.04 }, now = true,
    icon = { GOSSIP .. "ActiveQuestIcon", "150:150:150" } },
  available = { tag = "get", color = "ff4fc3f7", rgb = { 0.07, 0.33, 0.50 }, now = true, icon = { GOSSIP .. "AvailableQuestIcon" } },
  level = { tag = "level", color = "ffffa040", rgb = { 0.40, 0.22, 0.07 }, icon = { CHECK .. "Waiting" } },
  skill = { tag = "skill", color = "ffffa040", rgb = { 0.40, 0.22, 0.07 }, icon = { CHECK .. "Waiting" } },
  rep = { tag = "rep", color = "ffffa040", rgb = { 0.40, 0.22, 0.07 }, icon = { CHECK .. "Waiting" } },
  locked = { tag = "locked", color = "ffff6060", rgb = { 0.34, 0.10, 0.10 }, icon = { CHECK .. "NotReady" } },
  blocked = { tag = "skip", color = "ff7c8088", rgb = { 0.18, 0.18, 0.19 }, icon = { CHECK .. "NotReady", "130:130:130" } },
}

--- The status icon as inline text, sized to the text.
function W.StatusIcon(status)
  local info = W.STATUS[status] or W.STATUS.available
  local size = W.S(13)
  local tint = info.icon[2] and (":0:0:64:64:0:64:0:64:" .. info.icon[2]) or ""
  return "|T" .. info.icon[1] .. ":" .. size .. ":" .. size .. tint .. "|t"
end

local SOURCE_ICONS = {
  npc = "Interface\\Cursor\\Speak",
  object = "Interface\\Cursor\\Interact",
  item = "Interface\\Cursor\\Pickup",
}

--- A quest giver as a list heading: an icon for the kind of giver (someone to
--- talk to, something to find in the world, something to loot) and its name.
function W.SourceHeading(source)
  local size = W.S(15)
  local icon = SOURCE_ICONS[source.t] or SOURCE_ICONS.npc
  return "|T" .. icon .. ":" .. size .. ":" .. size .. "|t " .. U.Color(W.T.gold, Q.SourceText(source, false, true))
end

--------------------------------------------------------------------------------
-- Saved settings
--------------------------------------------------------------------------------

-- Map and minimap pins are off by default: Questwright is about questlines,
-- and map addons already mark quests. The pins still work when turned on.
W.MAP_PINS = { "pinsAvailable", "pinsLog", "pinsFocus", "minimapPins" }
W.DEFAULTS = {
  hideDone = false, hideGrey = true, pinsAvailable = false, pinsLog = false, pinsFocus = false,
  tooltips = true, unitTooltips = true, minimapPins = false, minimapButton = true, hideInCombat = true,
}

-- Text sizes the A- / A+ buttons step through; the slider goes between the
-- first and the last in 5% steps.
W.TEXT_SIZES = { 0.9, 1, 1.1, 1.2, 1.35, 1.5 }
-- Tree view zoom range.
W.ZOOM = { 0.4, 1.5 }
W.DEFAULT_TEXT_SIZE = 1.1
-- Ranges of the window scale and background opacity sliders.
W.WINDOW_SCALE = { 0.7, 1.4 }
W.OPACITY = { 0.5, 1 }

local db
--- QuestwrightDB, with defaults filled in on first use.
function W.DB()
  if db then return db end
  QuestwrightDB = type(QuestwrightDB) == "table" and QuestwrightDB or {}
  db = QuestwrightDB
  db.collapsed = type(db.collapsed) == "table" and db.collapsed or {}
  db.navCollapsed = type(db.navCollapsed) == "table" and db.navCollapsed or {}
  db.settings = type(db.settings) == "table" and db.settings or {}
  -- Settings saved before 0.4.0 had the pins on: turn them off once.
  if not db.pinsOffByDefault then
    for _, key in ipairs(W.MAP_PINS) do db.settings[key] = false end
    db.pinsOffByDefault = true
  end
  for key, value in pairs(W.DEFAULTS) do
    if db.settings[key] == nil then db.settings[key] = value end
  end
  db.zoom = math.max(W.ZOOM[1], math.min(W.ZOOM[2], tonumber(db.zoom) or 1))
  db.textScale = math.max(W.TEXT_SIZES[1], math.min(W.TEXT_SIZES[#W.TEXT_SIZES],
    tonumber(db.textScale) or W.DEFAULT_TEXT_SIZE))
  db.windowScale = math.max(W.WINDOW_SCALE[1], math.min(W.WINDOW_SCALE[2], tonumber(db.windowScale) or 1))
  db.opacity = math.max(W.OPACITY[1], math.min(W.OPACITY[2], tonumber(db.opacity) or 1))
  -- The game-art look became the default in 0.6.0: earlier saves switch once.
  if not db.nativeDefault then
    db.theme, db.nativeDefault = "azeroth", true
  end
  db.theme = W.THEMES[db.theme] and db.theme or "azeroth"
  -- Top to bottom became the default in 0.5.1: earlier saves switch once.
  if not db.treeDownDefault then
    db.treeDirection, db.treeDownDefault = "down", true
  end
  db.treeDirection = db.treeDirection == "across" and "across" or "down"
  return db
end

--- Applies the saved text size and theme the first time any Questwright
--- view is built, whichever opens first (window, mini window, bar or a
--- tooltip line). Text made before this would keep the game's fonts.
function W.EnsureStyle()
  if W.styled then return end
  W.styled = true
  W.ApplyFonts()
  W.ApplyTheme(W.DB().theme)
end

--- One setting by name.
function W.Setting(key)
  return W.DB().settings[key]
end

--- Switches to a theme (a key of W.THEMES) at the saved opacity and repaints
--- every surface. Text colors apply on the next redraw.
function W.ApplyTheme(name)
  local db = W.DB()
  local theme = W.THEMES[name] or W.THEMES.azeroth
  db.theme = W.THEMES[name] and name or "azeroth"
  for key, base in pairs(W.THEMES.dark.C) do
    local color = theme.C[key] or base
    local target = W.C[key]
    target[1], target[2], target[3] = color[1], color[2], color[3]
    target[4] = SURFACES[key] and color[4] * db.opacity or color[4]
  end
  for key, base in pairs(W.THEMES.dark.T) do W.T[key] = theme.T[key] or base end
  for texture, paint in pairs(painted) do W.Solid(texture, paint[1], paint[2]) end
  for frame, paint in pairs(backdrops) do paintBackdrop(frame, paint) end
end

--------------------------------------------------------------------------------
-- Text size
--------------------------------------------------------------------------------

--- The text size factor (1 = the base sizes below).
function W.Scale()
  return W.DB().textScale
end

--- A size in pixels grown with the text size, so spacing keeps up with it.
function W.S(pixels)
  return math.floor(pixels * W.Scale() + 0.5)
end

-- Questwright's own fonts: the game's look (font, color, shadow) at sizes that
-- follow the text size setting. The game's small fonts are hard to read on
-- large screens. Each entry: the game font it copies and its size at 1.
local FONTS = {
  body = { "GameFontHighlightSmall", 12 },
  dim = { "GameFontDisableSmall", 11 },
  heading = { "GameFontNormalSmall", 12 },
  header = { "GameFontNormal", 14 },
  title = { "GameFontNormalLarge", 18 },
  number = { "NumberFontNormalSmall", 11 },
  edit = { "ChatFontNormal", 13 },
}

-- Font object name per role. Until W.ApplyFonts runs (and in clients that
-- cannot make fonts) these are the game's own fonts.
W.F = {}
for role, spec in pairs(FONTS) do W.F[role] = spec[1] end

--- Makes or resizes the fonts for the current text size. Every text using
--- them follows at once.
function W.ApplyFonts()
  local create = U.Global("CreateFont")
  if not create then return end
  local scale = W.Scale()
  for role, spec in pairs(FONTS) do
    local base = U.Global(spec[1])
    if base and base.GetFont then
      local name = "QuestwrightFont_" .. role
      local font = U.Global(name) or create(name)
      if font.CopyFontObject then font:CopyFontObject(base) end
      local path, _, flags = base:GetFont()
      if path then
        font:SetFont(path, math.floor(spec[2] * scale + 0.5), flags or "")
        W.F[role] = name
      end
    end
  end
end

local sized = {} -- buttons that follow the text size

--- Sizes a flat button for the current text size: at least its base width,
--- wide enough for its label.
function W.SizeButton(button)
  local label = button.label:GetStringWidth() or 0
  button:SetSize(math.max(W.S(button.baseWidth), label + W.S(16)), W.S(button.baseHeight))
end

--- Resizes every flat button after a text size change.
function W.ResizeButtons()
  for _, button in ipairs(sized) do W.SizeButton(button) end
end

--------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------

function W.Solid(texture, color, alpha)
  local paint = painted[texture]
  if paint then
    paint[1], paint[2] = color, alpha
  else
    painted[texture] = { color, alpha }
  end
  if texture.SetColorTexture then
    texture:SetColorTexture(color[1], color[2], color[3], alpha or color[4] or 1)
  else
    texture:SetTexture(W.WHITE)
    texture:SetVertexColor(color[1], color[2], color[3], alpha or color[4] or 1)
  end
end

--- A filled background texture covering a frame.
function W.Fill(frame, color, layer)
  local texture = frame:CreateTexture(nil, layer or "BACKGROUND")
  texture:SetAllPoints()
  W.Solid(texture, color)
  return texture
end

--- A one-pixel border around a frame.
function W.Border(frame, color)
  local edges = {}
  for index, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
    local line = frame:CreateTexture(nil, "BORDER")
    W.Solid(line, color or W.C.border)
    if side == "TOP" or side == "BOTTOM" then
      line:SetPoint(side .. "LEFT")
      line:SetPoint(side .. "RIGHT")
      line:SetHeight(1)
    else
      line:SetPoint("TOP" .. side)
      line:SetPoint("BOTTOM" .. side)
      line:SetWidth(1)
    end
    edges[index] = line
  end
  return edges
end

function W.Text(parent, template, justify)
  local text = parent:CreateFontString(nil, "OVERLAY", template or W.F.body)
  text:SetJustifyH(justify or "LEFT")
  return text
end

--- Text that always stays on one line: too long a value is cut short with
--- "..." instead of wrapping onto a second line over the next row.
function W.Line(parent, template, justify)
  local text = W.Text(parent, template, justify)
  text:SetWordWrap(false)
  if text.SetNonSpaceWrap then text:SetNonSpaceWrap(false) end
  if text.SetMaxLines then text:SetMaxLines(1) end
  return text
end

--- Shows text in a tooltip anchored to owner. lines: strings or
--- { text, r, g, b, wrap }.
function W.Tip(owner, title, lines, anchor)
  GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
  GameTooltip:AddLine(title, 1, 0.82, 0)
  for _, line in ipairs(lines or U.EMPTY) do
    if type(line) == "table" then
      GameTooltip:AddLine(line[1], line[2] or 0.85, line[3] or 0.85, line[4] or 0.85, line[5])
    else
      GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true)
    end
  end
  GameTooltip:Show()
end

function W.HideTip()
  GameTooltip:Hide()
end

-- The game's red panel button when the client has it; otherwise nil.
local function panelButton(parent)
  local ok, button = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
  if not (ok and button) then return nil end
  button:SetText(" ")
  local label = button.GetFontString and button:GetFontString()
  if not label then return nil end
  button.label, button.templated = label, true
  if button.SetNormalFontObject then
    button:SetNormalFontObject(W.F.heading)
    button:SetHighlightFontObject(W.F.body)
    if button.SetDisabledFontObject then button:SetDisabledFontObject(W.F.dim) end
  end
  return button
end

local function paintButton(button, hover)
  if button.templated then
    if button.on then button:LockHighlight() else button:UnlockHighlight() end
    if button.SetNormalFontObject then button:SetNormalFontObject(button.on and W.F.body or W.F.heading) end
    return
  end
  W.Solid(button.bg, button.on and W.C.on or (hover and W.C.buttonHover or W.C.button))
end

--- A button with text: the game's red panel button, or a flat one.
--- onClick(button, mouseButton). width and height are at text size 1; the
--- button grows with the text size and its label. tip: a line or lines for
--- its tooltip, titled with the label (or button.tipTitle).
function W.Button(parent, text, width, onClick, tip, height)
  local button = panelButton(parent)
  if not button then
    button = CreateFrame("Button", nil, parent)
    button.bg = W.Fill(button, W.C.button)
    W.Border(button)
    button.label = W.Text(button, W.F.body, "CENTER")
    button.label:SetPoint("CENTER")
  end
  button.baseWidth, button.baseHeight = width or 80, height or 24
  button.label:SetText(text)
  W.SizeButton(button)
  sized[#sized + 1] = button
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:SetScript("OnClick", function(self, mouseButton) if onClick then onClick(self, mouseButton) end end)
  button:SetScript("OnEnter", function(self)
    paintButton(self, true)
    if tip then W.Tip(self, self.tipTitle or text, type(tip) == "table" and tip or { tip }, "ANCHOR_BOTTOM") end
  end)
  button:SetScript("OnLeave", function(self)
    paintButton(self, false)
    W.HideTip()
  end)
  function button:SetLabel(value)
    self.label:SetText(value)
    W.SizeButton(self)
  end
  function button:SetOn(on)
    self.on = on and true or false
    paintButton(self, false)
  end
  return button
end

--- The game's close button (a red X) in the top right corner of frame.
function W.CloseButton(frame, onClick)
  local ok, button = pcall(CreateFrame, "Button", nil, frame, "UIPanelCloseButton")
  if not (ok and button) then
    button = W.Button(frame, "x", 26, onClick, "Close (Escape)")
    button:SetPoint("TOPRIGHT", -W.EDGE, -W.EDGE)
    return button
  end
  button:SetPoint("TOPRIGHT", -4, -4)
  button:SetScript("OnClick", onClick)
  return button
end

--- Dresses frame as a game window: stone background, metal border and a
--- title banner on the top edge. Returns the title text.
function W.Chrome(frame)
  if not W.Backdrop(frame, "window", W.C.bg) then
    W.Fill(frame, W.C.bg)
    W.Border(frame)
  end
  local header = frame:CreateTexture(nil, "OVERLAY")
  header:SetTexture(W.ART.header)
  header:SetSize(300, 64)
  header:SetPoint("TOP", 0, 13)
  local title = W.Text(frame, W.F.header, "CENTER")
  title:SetPoint("TOP", header, "TOP", 0, -14)
  -- The title sits above the banner.
  if title.SetDrawLayer then title:SetDrawLayer("OVERLAY", 7) end
  frame.header = header
  return title
end

--- An inset panel: dark fill and the thin tooltip border.
function W.Panel(frame, fill, edge)
  if W.Backdrop(frame, "panel", fill or W.C.panel, edge or W.C.border) then return end
  W.Fill(frame, fill or W.C.panel)
end

--- A check box with a label: get() -> bool, set(bool). note: dim text
--- under the label (optional).
function W.Checkbox(parent, text, get, set, note)
  local box = CreateFrame("Button", nil, parent)
  box.square = box:CreateTexture(nil, "BORDER")
  box.square:SetPoint("LEFT")
  box.square:SetTexture(W.ART.checkBox)
  box.mark = box:CreateTexture(nil, "OVERLAY")
  box.mark:SetAllPoints(box.square)
  box.mark:SetTexture(W.ART.checkMark)
  box.label = W.Text(box)
  box.label:SetText(text)
  box.note = W.Text(box, W.F.dim)
  box.note:SetText(note or "")
  box.note:SetWordWrap(true)
  box.hover = box:CreateTexture(nil, "HIGHLIGHT")
  box.hover:SetAllPoints(box.square)
  box.hover:SetTexture(W.ART.checkHighlight)
  if box.hover.SetBlendMode then box.hover:SetBlendMode("ADD") end
  box:SetScript("OnClick", function(self)
    set(not get())
    self:Update()
  end)
  function box:Update()
    if get() then self.mark:Show() else self.mark:Hide() end
  end
  --- Lays the box out at width; returns its height.
  function box:Fit(width)
    local size = W.S(24)
    self.square:SetSize(size, size)
    self.label:ClearAllPoints()
    self.label:SetPoint("TOPLEFT", size + W.S(6), -W.S(6))
    self.label:SetPoint("RIGHT", 0, 0)
    local height = W.S(26)
    if note then
      self.note:ClearAllPoints()
      self.note:SetPoint("TOPLEFT", self.label, "BOTTOMLEFT", 0, -W.S(3))
      self.note:SetWidth(math.max(40, width - size - W.S(10)))
      height = height + (self.note:GetStringHeight() or W.S(12)) + W.S(2)
    end
    self.square:ClearAllPoints()
    self.square:SetPoint("TOPLEFT", -W.S(3), 0)
    self:SetSize(width, height)
    self:Update()
    return height
  end
  return box
end

--- A row of buttons of which one is on: options = { {value, label, tip} },
--- get() -> value, set(value).
function W.Choice(parent, options, get, set)
  local row = CreateFrame("Frame", nil, parent)
  row.buttons = {}
  for index, option in ipairs(options) do
    local button = W.Button(row, option[2], 60, function()
      set(option[1])
      row:Update()
    end, option[3])
    button.value = option[1]
    row.buttons[index] = button
  end
  function row:Update()
    local current = get()
    for _, button in ipairs(self.buttons) do button:SetOn(button.value == current) end
  end
  --- Lays the buttons out, wrapping at width; returns the height.
  function row:Fit(width)
    local x, y, height = 0, 0, W.S(24)
    for _, button in ipairs(self.buttons) do
      local buttonWidth = button:GetWidth() or W.S(60)
      if x > 0 and x + buttonWidth > width then x, y = 0, y + height + W.S(6) end
      button:ClearAllPoints()
      button:SetPoint("TOPLEFT", x, -y)
      x = x + buttonWidth + W.S(6)
    end
    self:SetSize(width, y + height)
    self:Update()
    return y + height
  end
  return row
end

--- A horizontal slider with a label and its value: spec = { label, min,
--- max, step, get(), set(value), format(value), onRelease }. set runs only
--- when the value moves by a step. With onRelease, a drag applies when the
--- mouse button is let go: for settings that resize the slider itself.
function W.Slider(parent, spec)
  local holder = CreateFrame("Frame", nil, parent)
  holder.label = W.Text(holder)
  holder.label:SetText(spec.label)
  holder.value = W.Text(holder, nil, "RIGHT")
  local slider = CreateFrame("Slider", nil, holder)
  holder.slider = slider
  slider:SetOrientation("HORIZONTAL")
  slider:EnableMouse(true)
  slider:SetMinMaxValues(spec.min, spec.max)
  slider:SetValueStep(spec.step)
  if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
  -- The game's slider groove; a plain line when backdrops are missing.
  holder.track = slider:CreateTexture(nil, "BACKGROUND")
  holder.track:SetPoint("LEFT")
  holder.track:SetPoint("RIGHT")
  W.Solid(holder.track, W.C.border)
  if W.Backdrop(slider, "slider") then holder.track:Hide() end
  holder.thumb = slider:CreateTexture(nil, "ARTWORK")
  holder.thumb:SetTexture(W.ART.sliderThumb)
  slider:SetThumbTexture(holder.thumb)
  local function snap(value)
    return math.floor((value - spec.min) / spec.step + 0.5) * spec.step + spec.min
  end
  local function apply(value)
    if value and math.abs(value - spec.get()) >= spec.step / 2 then spec.set(value) end
  end
  slider:SetScript("OnValueChanged", function(_, value)
    if holder.setting or not value then return end
    value = snap(value)
    holder.value:SetText(spec.format(value))
    if spec.onRelease and holder.dragging then holder.pending = value else apply(value) end
  end)
  slider:SetScript("OnMouseDown", function() holder.dragging = true end)
  slider:SetScript("OnMouseUp", function()
    holder.dragging = false
    local value = holder.pending
    holder.pending = nil
    apply(value)
  end)
  slider:EnableMouseWheel(true)
  slider:SetScript("OnMouseWheel", function(_, delta)
    slider:SetValue(math.max(spec.min, math.min(spec.max, snap(spec.get()) + delta * spec.step)))
  end)
  function holder:Update()
    self.setting = true
    slider:SetValue(spec.get())
    self.setting = false
    self.value:SetText(spec.format(spec.get()))
  end
  --- Lays the slider out at width; returns its height.
  function holder:Fit(width)
    self.label:ClearAllPoints()
    self.label:SetPoint("TOPLEFT", 0, 0)
    self.value:ClearAllPoints()
    self.value:SetPoint("TOPRIGHT", 0, 0)
    local top = W.S(20)
    slider:ClearAllPoints()
    slider:SetPoint("TOPLEFT", 0, -top)
    slider:SetPoint("TOPRIGHT", 0, -top)
    slider:SetHeight(17)
    holder.track:SetHeight(W.S(4))
    holder.thumb:SetSize(32, 32)
    self:SetSize(width, top + W.S(20))
    self:Update()
    return top + W.S(20)
  end
  holder.spec = spec
  return holder
end

--- An item icon that shows the item tooltip, links on shift-click and
--- previews on ctrl-click.
local function iconEnter(icon)
  if not icon.itemId then return end
  GameTooltip:SetOwner(icon, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then GameTooltip:SetItemByID(icon.itemId)
  else GameTooltip:SetHyperlink("item:" .. icon.itemId) end
  if icon.note then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(icon.note, 0.31, 0.76, 0.97)
  end
  GameTooltip:Show()
end

local function iconClick(icon, mouseButton)
  local link = icon.itemId and select(4, ns.State.api.itemInfo(icon.itemId))
  local handle = U.Global("HandleModifiedItemClick")
  if link and handle and handle(link) then return end
  if icon.onClick then icon.onClick(icon, mouseButton) end
end

function W.ItemIcon(parent, size)
  local icon = CreateFrame("Button", nil, parent)
  icon:SetSize(size, size)
  icon.texture = icon:CreateTexture(nil, "ARTWORK")
  icon.texture:SetAllPoints()
  if icon.texture.SetTexCoord then icon.texture:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
  icon.border = icon:CreateTexture(nil, "OVERLAY")
  icon.border:SetTexture(W.ART.iconBorder)
  -- The slot border reaches past the icon by a share of its size, so it is
  -- placed again whenever the icon is resized.
  local setSize = icon.SetSize
  function icon:SetSize(width, height)
    setSize(self, width, height)
    local out = width * 0.28
    self.border:ClearAllPoints()
    self.border:SetPoint("TOPLEFT", -out, out)
    self.border:SetPoint("BOTTOMRIGHT", out, -out)
  end
  icon:SetSize(size, size)
  icon.count = W.Text(icon, W.F.number, "RIGHT")
  icon.count:SetPoint("BOTTOMRIGHT", 1, 0)
  icon:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  icon:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  icon:SetScript("OnEnter", iconEnter)
  icon:SetScript("OnLeave", W.HideTip)
  icon:SetScript("OnClick", iconClick)
  function icon:SetItem(itemId, texture, count, note)
    self.itemId, self.note = itemId, note
    self.texture:SetTexture(texture or W.QUESTION_ICON)
    self.count:SetText(count and count > 1 and tostring(count) or "")
  end
  return icon
end

--- A slot that stands for more rewards than a row has room for: "+3" on a
--- dark square. Hovering it lists every reward of the quest.
--- icons: { {id, icon, note} }.
function W.MoreRewards(parent, size)
  local more = W.ItemIcon(parent, size)
  W.Solid(more.texture, { 0.05, 0.05, 0.05, 0.75 })
  more.count:ClearAllPoints()
  more.count:SetPoint("CENTER", 0, 0)
  more.count:SetJustifyH("CENTER")
  more:SetScript("OnEnter", function(self)
    local lines = {}
    for _, item in ipairs(self.rewards or U.EMPTY) do
      local _, name, quality = ns.State.api.itemInfo(item.id)
      local known = ns.data and ns.data.items and ns.data.items[item.id]
      name = name or (known and known.n) or ("item " .. item.id)
      local colors = U.Global("ITEM_QUALITY_COLORS")
      local color = quality and colors and colors[quality]
      local texture = item.icon or W.QUESTION_ICON
      lines[#lines + 1] = { "|T" .. texture .. ":16:16|t " .. name,
        color and color.r or 0.85, color and color.g or 0.85, color and color.b or 0.85 }
    end
    local note = self.rewards and self.rewards[1] and self.rewards[1].note
    if note then lines[#lines + 1] = { note, 0.31, 0.76, 0.97 } end
    W.Tip(self, U.Plural(#(self.rewards or U.EMPTY), "reward"), lines)
  end)
  more:SetScript("OnClick", function(self, mouseButton) if self.onClick then self.onClick(self, mouseButton) end end)
  function more:SetRewards(rewards, hidden)
    self.rewards = rewards
    self.count:SetText("+" .. hidden)
  end
  return more
end

-- The game's scroll knob on a vertical slider.
local function scrollKnob(slider)
  slider:SetOrientation("VERTICAL")
  slider:EnableMouse(true)
  slider:SetWidth(12)
  W.Fill(slider, { 0, 0, 0, 0.35 })
  local thumb = slider:CreateTexture(nil, "ARTWORK")
  thumb:SetSize(18, 24)
  thumb:SetTexture(W.ART.scrollKnob)
  if thumb.SetTexCoord then thumb:SetTexCoord(0.20, 0.80, 0.125, 0.875) end
  slider:SetThumbTexture(thumb)
  slider:SetValueStep(1)
end

--- A scroll bar to the right of a scroll frame, shown only when there is
--- more to see than fits. The mouse wheel keeps working as before.
function W.ScrollBar(scroll, gap)
  local bar = CreateFrame("Slider", nil, scroll:GetParent())
  scrollKnob(bar)
  bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", gap or 4, 0)
  bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", gap or 4, 0)
  bar:SetMinMaxValues(0, 0)
  bar:Hide()
  bar:SetScript("OnValueChanged", function(_, value)
    if bar.setting or not value then return end
    scroll:SetVerticalScroll(value)
  end)
  local function update()
    local range = (scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange()) or 0
    if type(range) ~= "number" then range = 0 end
    bar.setting = true
    bar:SetMinMaxValues(0, math.max(0, range))
    bar:SetValue(scroll:GetVerticalScroll() or 0)
    bar.setting = false
    if range > 1 then bar:Show() else bar:Hide() end
  end
  scroll:HookScript("OnVerticalScroll", update)
  scroll:HookScript("OnScrollRangeChanged", update)
  return bar, update
end

--- The quest log's glow on a row under the mouse.
function W.RowHighlight(button)
  local hover = button:CreateTexture(nil, "HIGHLIGHT")
  hover:SetAllPoints()
  hover:SetTexture(W.ART.rowHighlight)
  if hover.SetBlendMode then hover:SetBlendMode("ADD") end
  hover:SetAlpha(0.6)
  return hover
end

--- A small plus or minus box (folded or open), like the quest log headers.
function W.FoldIcon(parent)
  local icon = parent:CreateTexture(nil, "ARTWORK")
  function icon:SetFolded(folded)
    self:SetTexture(folded and W.ART.plus or W.ART.minus)
  end
  return icon
end

--------------------------------------------------------------------------------
-- Virtual list: a fixed pool of row buttons showing a window onto rows.
--------------------------------------------------------------------------------

local List = {}
List.__index = List

--- options: rowHeight, make(button) to add widgets to a new row button,
--- draw(button, row, index), onClick(button, mouseButton),
--- onEnter(button), onLeave(button).
function W.List(parent, options)
  local list = setmetatable({ rows = {}, offset = 0, buttons = {}, options = options }, List)
  local holder = CreateFrame("Frame", nil, parent)
  list.frame = holder
  holder:EnableMouseWheel(true)
  holder:SetScript("OnMouseWheel", function(_, delta)
    list.offset = list.offset - delta * 3
    list:Render()
  end)
  holder:SetScript("OnSizeChanged", function() list:Render() end)

  local slider = CreateFrame("Slider", nil, holder)
  scrollKnob(slider)
  slider:SetPoint("TOPRIGHT", 0, 0)
  slider:SetPoint("BOTTOMRIGHT", 0, 0)
  slider:SetMinMaxValues(0, 0)
  slider:SetValue(0)
  slider:SetScript("OnValueChanged", function(_, value)
    if list.setting or not value then return end
    list.offset = math.floor(value + 0.5)
    list:Render()
  end)
  list.slider = slider
  return list
end

function List:VisibleCount()
  local height = self.frame:GetHeight()
  if type(height) ~= "number" or height <= 0 then height = 400 end
  return math.max(1, math.floor(height / self.options.rowHeight))
end

local function placeButton(list, button, index)
  local height = list.options.rowHeight
  button:SetHeight(height)
  button:ClearAllPoints()
  button:SetPoint("TOPLEFT", 0, -(index - 1) * height)
  button:SetPoint("RIGHT", list.frame, "RIGHT", -16, 0)
end

--- New row height (after a text size change): moves the rows and redraws.
function List:SetRowHeight(height)
  if height == self.options.rowHeight then return end
  self.options.rowHeight = height
  for index, button in ipairs(self.buttons) do placeButton(self, button, index) end
  self:Render()
end

function List:Button(index)
  local button = self.buttons[index]
  if button then return button end
  local options = self.options
  button = CreateFrame("Button", nil, self.frame)
  placeButton(self, button, index)
  button.fill = button:CreateTexture(nil, "BACKGROUND")
  button.fill:SetAllPoints()
  button.hover = W.RowHighlight(button)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:SetScript("OnClick", function(self, mouseButton)
    if self.row and options.onClick then options.onClick(self, mouseButton) end
  end)
  button:SetScript("OnEnter", function(self) if self.row and options.onEnter then options.onEnter(self) end end)
  button:SetScript("OnLeave", function(self) if options.onLeave then options.onLeave(self) end end)
  options.make(button)
  self.buttons[index] = button
  return button
end

function List:SetRows(rows, keepOffset)
  self.rows = rows
  if not keepOffset then self.offset = 0 end
  self:Render()
end

function List:Render()
  local rows, count = self.rows, self:VisibleCount()
  local maxOffset = math.max(0, #rows - count)
  self.offset = math.max(0, math.min(self.offset, maxOffset))
  for index = 1, count do
    local row = rows[self.offset + index]
    local button = self:Button(index)
    button.row = row
    if row then
      self.options.draw(button, row, self.offset + index)
      button:Show()
    else
      button:Hide()
    end
  end
  for index = count + 1, #self.buttons do
    self.buttons[index].row = nil
    self.buttons[index]:Hide()
  end
  self.setting = true
  self.slider:SetMinMaxValues(0, maxOffset)
  self.slider:SetValue(self.offset)
  self.setting = false
  if maxOffset > 0 then self.slider:Show() else self.slider:Hide() end
end

--- Scrolls so that row index is in view (near the top).
function List:ScrollTo(index)
  self.offset = math.max(0, index - 2)
  self:Render()
end

--- The shown button for a row, or nil.
function List:ButtonFor(row)
  for _, button in ipairs(self.buttons) do
    if button.row == row and button:IsShown() then return button end
  end
end

--------------------------------------------------------------------------------
-- Document panel: a scrolling column of text lines, clickable lines, icon
-- rows and buttons, rebuilt from pools on every Begin/Finish.
--------------------------------------------------------------------------------

local Doc = {}
Doc.__index = Doc

function W.Doc(parent)
  local doc = setmetatable({ texts = {}, links = {}, icons = {}, buttons = {}, bars = {} }, Doc)
  local scroll = CreateFrame("ScrollFrame", nil, parent)
  doc.scroll = scroll
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(1, 1)
  scroll:SetScrollChild(content)
  doc.content = content
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(_, delta)
    local range = (scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange()) or 0
    local value = (scroll:GetVerticalScroll() or 0) - delta * W.S(48)
    scroll:SetVerticalScroll(math.max(0, math.min(range, value)))
  end)
  doc.bar, doc.updateBar = W.ScrollBar(scroll)
  -- Text wraps to the width, so only a new width needs a redraw.
  scroll:SetScript("OnSizeChanged", function(_, width)
    if doc.redraw and width and width ~= doc.lastWidth then
      doc.lastWidth = width
      doc.redraw()
    end
  end)
  return doc
end

function Doc:Width()
  local width = self.scroll:GetWidth()
  if type(width) ~= "number" or width <= 0 then width = 300 end
  return width - 8
end

function Doc:Begin(keepScroll)
  self.y, self.used = 0, { texts = 0, links = 0, icons = 0, buttons = 0, bars = 0 }
  self.lines = {}
  self.content:SetWidth(self:Width())
  if not keepScroll then self.scroll:SetVerticalScroll(0) end
end

local function take(doc, pool, make)
  doc.used[pool] = doc.used[pool] + 1
  local item = doc[pool][doc.used[pool]]
  if not item then
    item = make()
    doc[pool][doc.used[pool]] = item
  end
  item:ClearAllPoints()
  item:Show()
  return item
end

local function textHeight(text, fallback)
  local height = text.GetStringHeight and text:GetStringHeight()
  if type(height) ~= "number" or height <= 0 then return fallback end
  return height
end

--- A wrapped text line. template is a font object name. indent and gap are
--- pixels at text size 1 (they grow with the text).
function Doc:Text(value, template, indent, gap)
  local text = take(self, "texts", function() return W.Text(self.content) end)
  indent = W.S(indent or 0)
  text:SetFontObject(template or W.F.body)
  text:SetWordWrap(true)
  text:SetJustifyH("LEFT")
  if text.SetSpacing then text:SetSpacing(W.S(2)) end
  text:SetPoint("TOPLEFT", self.content, "TOPLEFT", indent, -self.y)
  text:SetWidth(self:Width() - indent)
  text:SetText(value)
  self.lines[#self.lines + 1] = value
  self.y = self.y + textHeight(text, W.S(13)) + W.S(gap or 4)
  return text
end

function Doc:Gap(pixels)
  self.y = self.y + W.S(pixels or 8)
end

--- A section heading with a thin rule.
function Doc:Heading(value)
  self:Gap(12)
  self:Text(U.Color(W.T.gold, value), W.F.header, 0, 1)
  local bar = take(self, "bars", function()
    local texture = self.content:CreateTexture(nil, "ARTWORK")
    texture:SetTexture(W.ART.divider)
    return texture
  end)
  bar:SetPoint("TOPLEFT", self.content, "TOPLEFT", -4, -self.y)
  bar:SetSize(self:Width() + 8, 8)
  self.y = self.y + W.S(9)
end

--- A clickable text line: onClick(mouseButton), tip() -> title, lines.
function Doc:Link(value, onClick, tip, indent)
  local link = take(self, "links", function()
    local button = CreateFrame("Button", nil, self.content)
    button.text = W.Text(button)
    button.text:SetPoint("TOPLEFT")
    button.text:SetWordWrap(true)
    button.hover = W.RowHighlight(button)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:SetScript("OnClick", function(b, mouseButton) if b.onClick then b.onClick(mouseButton) end end)
    button:SetScript("OnEnter", function(b)
      if b.tip then
        local title, lines = b.tip()
        if title then W.Tip(b, title, lines, "ANCHOR_LEFT") end
      end
    end)
    button:SetScript("OnLeave", W.HideTip)
    return button
  end)
  indent = W.S(indent or 0)
  local width = self:Width() - indent
  if link.text.SetSpacing then link.text:SetSpacing(W.S(2)) end
  link.text:SetWidth(width)
  link.text:SetText(value)
  local height = textHeight(link.text, W.S(13))
  link:SetPoint("TOPLEFT", self.content, "TOPLEFT", indent, -self.y)
  link:SetSize(width, height)
  link.onClick, link.tip = onClick, tip
  -- Only lines that do something light up under the mouse.
  if onClick then link.hover:Show() else link.hover:Hide() end
  self.lines[#self.lines + 1] = value
  self.y = self.y + height + W.S(4)
  return link
end

--- A row of item icons: items = { {id, icon, count, note} }.
function Doc:Icons(items, size, onClick)
  if #items == 0 then return end
  size = W.S(size or 30)
  local x, perRow = 0, math.max(1, math.floor(self:Width() / (size + 4)))
  for index, item in ipairs(items) do
    local icon = take(self, "icons", function() return W.ItemIcon(self.content, size) end)
    icon:SetSize(size, size)
    icon:SetItem(item.id, item.icon, item.count, item.note)
    icon.onClick = onClick
    icon:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -self.y)
    x = x + size + 4
    if index % perRow == 0 and index < #items then
      x = 0
      self.y = self.y + size + 4
    end
  end
  self.y = self.y + size + W.S(8)
end

--- A row of buttons: list = { {text, onClick, tip}, ... }.
function Doc:Buttons(list)
  if #list == 0 then return end
  local x = 0
  for _, spec in ipairs(list) do
    local button = take(self, "buttons", function()
      local made = W.Button(self.content, "", 64, function(b, mouseButton) if b.action then b.action(mouseButton) end end)
      return made
    end)
    button:SetLabel(spec[1])
    local width = button:GetWidth() or W.S(80)
    -- Wrap to a new line when the panel is too narrow for the next button.
    if x > 0 and x + width > self:Width() then
      x = 0
      self.y = self.y + W.S(30)
    end
    button.action = spec[2]
    button:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -self.y)
    x = x + width + W.S(6)
  end
  self.lines[#self.lines + 1] = "[buttons]"
  self.y = self.y + W.S(32)
end

function Doc:Finish()
  for pool, count in pairs(self.used) do
    for index = count + 1, #self[pool] do self[pool][index]:Hide() end
  end
  self.content:SetHeight(math.max(1, self.y))
  -- Content that got shorter while scrolled down would leave blank space:
  -- pull the scroll back into range.
  local scroll = self.scroll
  if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
  local range = scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange()
  local offset = scroll:GetVerticalScroll()
  if type(range) == "number" and type(offset) == "number" and offset > range then
    scroll:SetVerticalScroll(math.max(0, range))
  end
  if self.updateBar then self.updateBar() end
end

--- Every line of text currently shown (for tests).
function Doc:Lines()
  return self.lines or U.EMPTY
end

--------------------------------------------------------------------------------
-- Text pieces used in several places
--------------------------------------------------------------------------------

--- "[11]" in the quest's difficulty color.
function W.LevelText(level)
  if not level or level <= 0 then return "" end
  return U.Color(Q.DIFFICULTY_COLORS[Q.Difficulty(level)], tostring(level))
end

--- "[get]" in the status color; "[lvl 12]" for a level wait.
function W.StatusTag(id, status)
  local info = W.STATUS[status] or W.STATUS.available
  local tag = info.tag
  if status == "level" then
    local quest = Q.Quest(id)
    tag = "lvl " .. (quest and quest.r or "?")
  end
  return W.StatusIcon(status) .. " " .. U.Color(info.color, tag)
end

--- A resize grip in the bottom right corner of frame. Sizing from that corner
--- only works right while the frame is anchored by its top left corner;
--- anchored any other way (CENTER, TOPRIGHT), the game grows the frame on
--- every click. So the grip re-anchors first and undoes a click that did not
--- drag. onDone(before) runs after every use, with the size before it
--- ({ width, height }).
function W.SizeGrip(frame, onDone)
  local grip = CreateFrame("Button", nil, frame)
  grip:SetSize(16, 16)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  local sizing
  grip:SetScript("OnMouseDown", function()
    local left, top = frame:GetLeft(), frame:GetTop()
    if type(left) == "number" and type(top) == "number" then
      frame:ClearAllPoints()
      frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
    local x, y
    if GetCursorPosition then x, y = GetCursorPosition() end
    sizing = { width = frame:GetWidth(), height = frame:GetHeight(), x = x, y = y }
    frame:StartSizing("BOTTOMRIGHT")
  end)
  grip:SetScript("OnMouseUp", function()
    frame:StopMovingOrSizing()
    local before = sizing or { width = frame:GetWidth(), height = frame:GetHeight() }
    sizing = nil
    local x, y
    if GetCursorPosition then x, y = GetCursorPosition() end
    if before.x and x and math.abs(x - before.x) + math.abs(y - before.y) < 3 then
      frame:SetSize(before.width, before.height)
    end
    onDone(before)
  end)
  return grip
end

--- Shift-click on a quest (the game's "chat link" modifier) with a chat box
--- open puts the quest into it, the way the game's quest log does. A quest in
--- the log goes in as a link; any other quest as its plain name, because the
--- server may refuse quest links made by hand. Returns true when it did.
function W.LinkQuest(id)
  local modified = U.Global("IsModifiedClick")
  if not (modified and modified("CHATLINK")) then return false end
  local util = U.Global("ChatFrameUtil")
  local insert = (util and util.InsertLink) or U.Global("ChatEdit_InsertLink")
  local active = (util and util.GetActiveWindow) or U.Global("ChatEdit_GetActiveWindow")
  local quest = Q.Quest(id)
  if not (quest and insert and active and active()) then return false end
  local questLog = U.Global("C_QuestLog")
  local getLink = (questLog and questLog.GetQuestLink) or U.Global("GetQuestLink")
  local link = getLink and U.SafeCall(getLink, id)
  return insert(type(link) == "string" and link ~= "" and link or quest.n) and true or false
end

--- A quest name: grey once done or skipped.
function W.QuestName(name, status)
  if status == "done" or status == "blocked" then return U.Color(W.T.dim, name) end
  return name
end

--- Copper as coin text with icons when the client can draw them.
function W.Money(copper)
  if C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString then
    return C_CurrencyInfo.GetCoinTextureString(copper)
  end
  return U.MoneyText(copper)
end

--- A thin progress bar texture pair on a frame: returns set(fraction).
function W.Progress(frame, height)
  local back = frame:CreateTexture(nil, "ARTWORK")
  back:SetHeight(height or 2)
  W.Solid(back, { 0, 0, 0, 0.5 })
  local front = frame:CreateTexture(nil, "OVERLAY")
  front:SetHeight(height or 2)
  front:SetTexture(W.ART.statusBar)
  front:SetVertexColor(0.25, 0.75, 0.25, 1)
  return back, front, function(fraction, width)
    fraction = math.max(0, math.min(1, fraction or 0))
    width = width or 100
    back:SetWidth(width)
    if fraction <= 0 then front:Hide() else
      front:Show()
      front:SetWidth(math.max(1, width * fraction))
    end
  end
end
