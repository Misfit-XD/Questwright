-- The settings page, shown in the middle of the window: theme, text size,
-- window scale and opacity, panels, the questline tree, lists, tooltips and
-- the (optional) map pins.
local _, ns = ...
local W = ns.W

local Settings = {}
ns.Settings = Settings

local MAX_WIDTH = 560 -- at text size 1

local function percent(value) return math.floor(value * 100 + 0.5) .. "%" end

-- Check boxes for plain on/off settings, by section.
local TOGGLES = {
  lists = {
    { "hideDone", "Hide finished quests and questlines" },
    { "hideGrey", "Hide grey quests", "Quests far below your level, which give little experience." },
  },
  tooltips = {
    { "tooltips", "Questline and experience in quest tooltips", "Quest log entries and quest links." },
    { "unitTooltips", "Quests on NPC and item tooltips", "Quests they start or end, and quests in your log that need them." },
  },
  pins = {
    { "pinsAvailable", "World map: quests to pick up" },
    { "pinsLog", "World map: objectives and turn-ins of quests in your log" },
    { "pinsFocus", "World map: the selected quest", "Also adds a Show on map button to the quest panel." },
    { "minimapPins", "Minimap: the same pins near you" },
  },
}

--- Builds the page inside parent. actions: setTheme(name), setTextSize(v),
--- setWindowScale(v), setOpacity(v), setNav(shown), resetPanels(),
--- resetWindow(), setDirection(d), changed() after any other setting.
function Settings.Create(parent, actions)
  local view = setmetatable({ items = {}, controls = {} }, { __index = Settings })
  local frame = CreateFrame("Frame", nil, parent)
  view.frame = frame
  frame:SetAllPoints()
  frame:Hide()
  local scroll = CreateFrame("ScrollFrame", nil, frame)
  scroll:SetPoint("TOPLEFT", 0, -4)
  scroll:SetPoint("BOTTOMRIGHT", -18, 4)
  view.scroll = scroll
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(1, 1)
  scroll:SetScrollChild(content)
  view.content = content
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(_, delta)
    local range = (scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange()) or 0
    scroll:SetVerticalScroll(math.max(0, math.min(range, (scroll:GetVerticalScroll() or 0) - delta * W.S(48))))
  end)
  scroll:SetScript("OnSizeChanged", function() if frame:IsShown() then view:Layout() end end)
  view.bar, view.updateBar = W.ScrollBar(scroll)

  local db = W.DB()
  local function heading(text) view:Add({ heading = text }) end
  local function control(id, widget, gap) view.controls[id] = widget; view:Add({ widget = widget, gap = gap }) end
  local function setting(key)
    return function() return W.Setting(key) end, function(value)
      db.settings[key] = value
      actions.changed()
    end
  end
  local function toggles(list)
    for _, entry in ipairs(list) do
      local get, set = setting(entry[1])
      control(entry[1], W.Checkbox(content, entry[2], get, set, entry[3]))
    end
  end

  heading("Appearance")
  local themes = {}
  for _, key in ipairs(W.THEME_ORDER) do themes[#themes + 1] = { key, W.THEMES[key].name } end
  control("theme", W.Choice(content, themes, function() return db.theme end, actions.setTheme), 14)
  control("textSize", W.Slider(content, { label = "Text size", min = W.TEXT_SIZES[1], max = W.TEXT_SIZES[#W.TEXT_SIZES],
    step = 0.05, get = function() return db.textScale end, set = actions.setTextSize, format = percent, onRelease = true }))
  control("windowScale", W.Slider(content, { label = "Window scale", min = W.WINDOW_SCALE[1], max = W.WINDOW_SCALE[2],
    step = 0.05, get = function() return db.windowScale end, set = actions.setWindowScale, format = percent,
    onRelease = true }))
  control("opacity", W.Slider(content, { label = "Background opacity", min = W.OPACITY[1], max = W.OPACITY[2],
    step = 0.05, get = function() return db.opacity end, set = actions.setOpacity, format = percent }))

  heading("Window")
  control("nav", W.Checkbox(content, "Show the browse list", function() return not db.navHidden end, actions.setNav,
    "Hide it for a wider middle. Also the Browse button at the top."))
  control("minimapButton", W.Checkbox(content, "Minimap button", function() return W.Setting("minimapButton") end,
    function(value)
      db.settings.minimapButton = value
      if ns.MinimapButton then ns.MinimapButton.Update() end
    end, "Click: open or close. Shift-click: mini window. Right-click: settings. Drag it to move it."))
  control("hideInCombat", W.Checkbox(content, "Hide the mini window and bar in combat",
    function() return W.Setting("hideInCombat") end, function(value) db.settings.hideInCombat = value end,
    "They come back when the fight ends. Opening one during a fight still shows it."))
  local resets = W.Choice(content, {
    { "panels", "Reset panel widths", "Back to the default widths of the browse list and the quest panel." },
    { "window", "Reset window", "Default size, place, panel widths and tree zoom." },
  }, function() return nil end, function(which)
    if which == "panels" then actions.resetPanels() else actions.resetWindow() end
  end)
  control("resets", resets)

  heading("Questline tree")
  control("direction", W.Choice(content, {
    { "down", "Down", "Earlier quests at the top." },
    { "across", "Across", "Earlier quests on the left." },
  }, function() return db.treeDirection end, actions.setDirection))

  heading("Lists")
  toggles(TOGGLES.lists)
  heading("Tooltips")
  toggles(TOGGLES.tooltips)
  heading("Map pins (off by default)")
  toggles(TOGGLES.pins)
  return view
end

function Settings:Add(item)
  self.items[#self.items + 1] = item
end

-- Heading font strings and rules, made as needed.
local function headingParts(view, index)
  view.headings = view.headings or {}
  local parts = view.headings[index]
  if not parts then
    parts = { text = W.Text(view.content, W.F.header), rule = view.content:CreateTexture(nil, "ARTWORK") }
    parts.rule:SetTexture(W.ART.divider)
    view.headings[index] = parts
  end
  return parts
end

--- Places every control for the current width and text size.
function Settings:Layout()
  local width = self.scroll:GetWidth()
  width = math.min(type(width) == "number" and width > 0 and width - W.S(12) or 400, W.S(MAX_WIDTH))
  local y, headings = W.S(4), 0
  for _, item in ipairs(self.items) do
    if item.heading then
      headings = headings + 1
      local parts = headingParts(self, headings)
      if headings > 1 then y = y + W.S(14) end
      parts.text:ClearAllPoints()
      parts.text:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
      parts.text:SetText(ns.U.Color(W.T.gold, item.heading))
      y = y + (parts.text:GetStringHeight() or W.S(14)) + W.S(1)
      parts.rule:ClearAllPoints()
      parts.rule:SetPoint("TOPLEFT", self.content, "TOPLEFT", -4, -y)
      parts.rule:SetSize(width + 8, 8)
      y = y + W.S(12)
    else
      local widget = item.widget
      widget:ClearAllPoints()
      widget:SetPoint("TOPLEFT", self.content, "TOPLEFT", W.S(4), -y)
      y = y + widget:Fit(width - W.S(4)) + W.S(item.gap or 10)
    end
  end
  self.content:SetSize(width, y)
  self.updateBar()
end

--- Shows current values (after something changed elsewhere).
function Settings:Update()
  for _, widget in pairs(self.controls) do widget:Update() end
end

function Settings:Show()
  self.frame:Show()
  self:Layout()
end
function Settings:Hide() self.frame:Hide() end
function Settings:IsShown() return self.frame:IsShown() end
