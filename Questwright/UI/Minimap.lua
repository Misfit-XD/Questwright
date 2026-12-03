-- Minimap pins: the same pins as the world map (Pins.Collect) for the map
-- the player is on, placed by distance in yards from the player. Pins out of
-- range are hidden, except turn-ins and the selected quest, which stay on the
-- edge pointing the way. Works with a rotating minimap and square minimaps.
local _, ns = ...
local U, Q, W, State, Pins, data = ns.U, ns.Q, ns.W, ns.State, ns.Pins, ns.data

local Mini = {}
ns.MinimapPins = Mini

-- Minimap diameter in yards per zoom level (0 = zoomed out), indoors and
-- outdoors. The same values the HereBeDragons library uses.
Mini.DIAMETERS = {
  indoor = { [0] = 300, [1] = 240, [2] = 180, [3] = 120, [4] = 80, [5] = 50 },
  outdoor = { [0] = 466 + 2 / 3, [1] = 400, [2] = 333 + 1 / 3, [3] = 266 + 2 / 6, [4] = 200, [5] = 133 + 1 / 3 },
}

local UPDATE_EVERY = 0.1 -- seconds
local AVAILABLE_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"
local TURNIN_ICON = "Interface\\GossipFrame\\ActiveQuestIcon"
local INCOMPLETE_ICON = "Interface\\GossipFrame\\IncompleteQuestIcon"

--- Where a point sits on the minimap. dx is yards east of the player, dy
--- yards north. facing (radians, nil when the minimap does not rotate) turns
--- the view so the player's facing is up. Returns x, y in pixels from the
--- minimap centre (y up), whether it is inside, and the scale-free distance.
function Mini.Offset(dx, dy, facing, radiusYards, radiusPixels, square)
  if facing then
    local c, s = math.cos(facing), math.sin(facing)
    dx, dy = dx * c + dy * s, -dx * s + dy * c
  end
  local scale = radiusPixels / radiusYards
  local x, y = dx * scale, dy * scale
  local inside
  if square then
    inside = math.abs(x) <= radiusPixels - 2 and math.abs(y) <= radiusPixels - 2
  else
    inside = x * x + y * y <= (radiusPixels - 2) ^ 2
  end
  return x, y, inside
end

--- x, y moved onto the edge of the minimap (for pins out of range).
function Mini.Edge(x, y, radiusPixels, square)
  local length = math.sqrt(x * x + y * y)
  if length == 0 then return 0, 0 end
  if square then
    local biggest = math.max(math.abs(x), math.abs(y))
    return x / biggest * (radiusPixels - 4), y / biggest * (radiusPixels - 4)
  end
  return x / length * (radiusPixels - 4), y / length * (radiusPixels - 4)
end

-- Nothing to place pins on: an empty list for /qwr pins.
if not (Minimap and CreateFrame) then
  function Mini.Shown() return {} end
  return
end

local buttons, used = {}, 0
local driver = CreateFrame("Frame", nil, Minimap)

local function pinEnter(button)
  if not button.pin then return end
  local title, lines = Pins.TooltipLines(button.pin)
  W.Tip(button, title, lines, "ANCHOR_LEFT")
end

local function pinClick(button, mouseButton)
  local pin = button.pin
  local id = pin and pin.ids[1]
  if not id then return end
  if mouseButton == "RightButton" and button.map then
    ns.A.waypoint({ map = button.map, x = pin.x * 100, y = pin.y * 100, title = (pin.name or "") .. " (" .. data.quests[id].n .. ")" })
  elseif ns.Window then
    ns.Window.ShowQuest(id)
  end
end

local function getButton(index)
  local button = buttons[index]
  if button then return button end
  button = CreateFrame("Button", nil, Minimap)
  button:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 5)
  button.icon = button:CreateTexture(nil, "ARTWORK")
  button.icon:SetAllPoints()
  button.border = button:CreateTexture(nil, "BACKGROUND")
  button.border:SetPoint("TOPLEFT", -1, 1)
  button.border:SetPoint("BOTTOMRIGHT", 1, -1)
  W.Solid(button.border, { 0, 0, 0, 0.85 })
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:SetScript("OnEnter", pinEnter)
  button:SetScript("OnLeave", W.HideTip)
  button:SetScript("OnClick", pinClick)
  buttons[index] = button
  return button
end

local function style(button, pin, onEdge)
  local icon = button.icon
  icon:SetDesaturated(false)
  icon:SetVertexColor(1, 1, 1, 1)
  if pin.kind == "objective" then
    local size = pin.focus and 7 or 5
    button:SetSize(size, size)
    icon:SetTexture(W.WHITE)
    local color = pin.color or Pins.COLORS[1]
    icon:SetVertexColor(color[1], color[2], color[3], 1)
    button.border:Show()
  else
    local size = pin.focus and 16 or 12
    button:SetSize(size, size)
    if pin.kind == "turnin" then
      icon:SetTexture(pin.ready == false and INCOMPLETE_ICON or TURNIN_ICON)
    else
      icon:SetTexture(AVAILABLE_ICON)
      if pin.low then icon:SetDesaturated(true) end
    end
    button.border:Hide()
  end
  button:SetAlpha(onEdge and 0.6 or 1)
end

local function cvar(name)
  if C_CVar and C_CVar.GetCVar then return C_CVar.GetCVar(name) end
  local get = U.Global("GetCVar")
  return get and get(name)
end

local failedAt -- time of the last error from Pins.Collect, to back off

local function now()
  return GetTime and GetTime() or os.clock()
end

local function hideFrom(index)
  for i = index, #buttons do
    buttons[i]:Hide()
    buttons[i].pin = nil
  end
end

--- Places every pin for the player's current spot. Called a few times a
--- second while the minimap is shown.
function Mini.Update()
  used = 0
  if not W.Setting("minimapPins") then return hideFrom(1) end
  local map, px, py = State.api.playerPosition()
  if not (map and px) then return hideFrom(1) end
  local width, height = State.MapSize(map)
  if not width then return hideFrom(1) end
  if failedAt and now() - failedAt < 10 then return hideFrom(1) end
  local ok, pins = pcall(Pins.Collect, map)
  if not ok then
    -- Report once, then wait before trying again.
    if not failedAt and geterrorhandler then geterrorhandler()(pins) end
    failedAt = now()
    return hideFrom(1)
  end
  failedAt = nil

  local radiusYards = C_Minimap and C_Minimap.GetViewRadius and C_Minimap.GetViewRadius()
  if not (type(radiusYards) == "number" and radiusYards > 0) then
    -- Older clients: the minimap's own indoor mode shows as a zoom that
    -- differs from the outdoor zoom setting.
    local zoom = Minimap:GetZoom() or 0
    local outdoorZoom = tonumber(cvar("minimapZoom"))
    local indoors = outdoorZoom ~= nil and tonumber(cvar("minimapInsideZoom")) == zoom and outdoorZoom ~= zoom
    local diameters = indoors and Mini.DIAMETERS.indoor or Mini.DIAMETERS.outdoor
    radiusYards = (diameters[zoom] or diameters[0]) / 2
  end
  local radiusPixels = (Minimap:GetWidth() or 140) / 2
  local facing
  if cvar("rotateMinimap") == "1" then
    local getFacing = U.Global("GetPlayerFacing")
    facing = getFacing and getFacing()
  end
  local shape = U.Global("GetMinimapShape")
  local square = shape and shape() == "SQUARE"

  -- Pins inside, and for the edge the nearest per kind of the selected
  -- quest and per ready turn-in.
  local placed, edge = {}, {}
  for _, pin in ipairs(pins) do
    local dx = (pin.x - px) * width
    local dy = -(pin.y - py) * height
    local x, y, inside = Mini.Offset(dx, dy, facing, radiusYards, radiusPixels, square)
    if inside then
      placed[#placed + 1] = { pin = pin, x = x, y = y }
    elseif pin.focus or (pin.kind == "turnin" and pin.ready) then
      local key = (pin.focus and "focus:" or "ready:") .. pin.kind .. ":" .. pin.ids[1]
      local distance = dx * dx + dy * dy
      local best = edge[key]
      if not best or distance < best.distance then
        edge[key] = { pin = pin, x = x, y = y, distance = distance, edge = true }
      end
    end
  end
  for _, entry in pairs(edge) do
    entry.x, entry.y = Mini.Edge(entry.x, entry.y, radiusPixels, square)
    placed[#placed + 1] = entry
  end
  for _, entry in ipairs(placed) do
    used = used + 1
    local button = getButton(used)
    local changed = button.pin ~= entry.pin
    button.pin, button.map = entry.pin, map
    style(button, entry.pin, entry.edge)
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", entry.x, entry.y)
    button:Show()
    -- The pin under the mouse changed: show its own tooltip.
    if changed and button.IsMouseOver and button:IsMouseOver() then pinEnter(button) end
  end
  hideFrom(used + 1)
end

--- Pins currently shown (for tests).
function Mini.Shown()
  local out = {}
  for index = 1, used do out[index] = buttons[index] end
  return out
end

local elapsed = 0
driver:SetScript("OnUpdate", function(_, delta)
  elapsed = elapsed + (delta or 0)
  if elapsed < UPDATE_EVERY then return end
  elapsed = 0
  Mini.Update()
end)
