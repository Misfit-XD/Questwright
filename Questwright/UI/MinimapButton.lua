-- A round button on the edge of the minimap: click to open or close
-- Questwright, Shift-click for the mini window, right-click for the
-- settings. Drag it to move it around the minimap. It can be hidden in the
-- settings.
--
-- When another addon has loaded LibDataBroker-1.1 and LibDBIcon-1.0 (many
-- do, Questie among them), the button is made through them, so minimap
-- button collectors and other addons that manage minimap buttons know it.
-- Otherwise Questwright draws the same kind of button itself.
local _, ns = ...
local W = ns.W

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local ICON = "Interface\\Icons\\INV_Misc_Book_09"
local DEFAULT_ANGLE = 200 -- degrees, counterclockwise from the right
local atan2 = math.atan2 or math.atan

if not (Minimap and CreateFrame) then
  function MinimapButton.Update() end
  return
end

local button
local library -- LibDBIcon-1.0, once the button is registered with it
local NAME = "Questwright"

local function number(value, fallback)
  return type(value) == "number" and value > 0 and value or fallback
end

--- Offset of the button from the minimap centre for an angle in degrees.
function MinimapButton.Offset(angle, minimapWidth)
  local radius = number(minimapWidth, 140) / 2 + 10
  local radians = math.rad(angle)
  return math.cos(radians) * radius, math.sin(radians) * radius
end

local function place()
  local angle = tonumber(W.DB().minimapAngle) or DEFAULT_ANGLE
  local x, y = MinimapButton.Offset(angle, Minimap:GetWidth())
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

-- While dragging: the angle from the minimap centre to the cursor.
local function follow()
  local centerX, centerY = Minimap:GetCenter()
  if not (centerX and GetCursorPosition) then return end
  local x, y = GetCursorPosition()
  local scale = number(Minimap:GetEffectiveScale(), 1)
  W.DB().minimapAngle = math.deg(atan2(y / scale - centerY, x / scale - centerX))
  place()
end

local function onClick(mouseButton)
  if mouseButton == "RightButton" then
    ns.Window.Toggle("settings")
  elseif IsShiftKeyDown and IsShiftKeyDown() then
    ns.Compact.ToggleMini()
  else
    ns.Window.Toggle("")
  end
end

local TIP = {
  { "Click: open or close", 0.85, 0.85, 0.85 },
  { "Shift-click: mini window", 0.85, 0.85, 0.85 },
  { "Right-click: settings", 0.85, 0.85, 0.85 },
  { "Drag: move this button", 0.6, 0.6, 0.6 },
}

-- LibDataBroker and LibDBIcon when another addon has loaded both.
local function libraries()
  local stub = ns.U.Global("LibStub")
  if type(stub) ~= "table" and type(stub) ~= "function" then return nil end
  local okBroker, broker = pcall(stub, "LibDataBroker-1.1", true)
  local okIcon, icon = pcall(stub, "LibDBIcon-1.0", true)
  if okBroker and broker and okIcon and icon then return broker, icon end
  return nil
end

-- Registers the button with LibDBIcon. Returns true when it did.
local function register()
  local broker, icon = libraries()
  if not (broker and icon) then return false end
  local db = W.DB()
  if type(db.minimapIcon) ~= "table" then
    db.minimapIcon = { minimapPos = tonumber(db.minimapAngle) or DEFAULT_ANGLE }
  end
  db.minimapIcon.hide = not W.Setting("minimapButton")
  local object = broker:GetDataObjectByName(NAME) or broker:NewDataObject(NAME, {
    type = "launcher",
    text = NAME,
    icon = ICON,
    OnClick = function(_, mouseButton) onClick(mouseButton) end,
    OnTooltipShow = function(tooltip)
      tooltip:AddLine(NAME, 1, 0.82, 0)
      for _, line in ipairs(TIP) do tooltip:AddLine(line[1], line[2], line[3], line[4]) end
    end,
  })
  if not object then return false end
  if not icon:IsRegistered(NAME) then icon:Register(NAME, object, db.minimapIcon) end
  library = icon
  if button then button:Hide() end
  return true
end

local function build()
  button = CreateFrame("Button", "QuestwrightMinimapButton", Minimap)
  button:SetSize(31, 31)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local background = button:CreateTexture(nil, "BACKGROUND")
  background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  background:SetSize(20, 20)
  background:SetPoint("TOPLEFT", 7, -5)
  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(ICON)
  icon:SetSize(17, 17)
  icon:SetPoint("TOPLEFT", 7, -6)
  icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")

  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")
  button:SetScript("OnClick", function(_, mouseButton) onClick(mouseButton) end)
  button:SetScript("OnDragStart", function(self)
    W.HideTip()
    self:SetScript("OnUpdate", follow)
  end)
  button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  button:SetScript("OnEnter", function(self)
    W.Tip(self, NAME, TIP, "ANCHOR_LEFT")
  end)
  button:SetScript("OnLeave", W.HideTip)
  place()
end

--- Shows or hides the button to match the setting.
function MinimapButton.Update()
  if library or register() then
    local shown = W.Setting("minimapButton") and true or false
    W.DB().minimapIcon.hide = not shown
    if shown then library:Show(NAME) else library:Hide(NAME) end
    return
  end
  if W.Setting("minimapButton") then
    if not button then build() end
    button:Show()
  elseif button then
    button:Hide()
  end
end

--- The button frame: LibDBIcon's when registered with it, else our own.
function MinimapButton.Frame()
  if library and library.GetMinimapButton then return library:GetMinimapButton(NAME) end
  return button
end

--- True when the button is managed by LibDBIcon.
function MinimapButton.UsesLibrary() return library ~= nil end

ns.U.On("PLAYER_LOGIN", MinimapButton.Update)
