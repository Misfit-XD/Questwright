-- World map pins: quest givers you can take quests from now (!), where to
-- turn in (?), where objectives are (small squares, one color per quest), and
-- everything about the quest selected in the window (larger, outlined).
--
-- Pins.Collect works out the pins for one map without touching frames; the
-- data provider at the bottom draws them when the client has the map canvas.
local _, ns = ...
local U, Q, W, State, data = ns.U, ns.Q, ns.W, ns.State, ns.data
local EMPTY = U.EMPTY

local Pins = { focus = nil }
ns.Pins = Pins

local TEMPLATE = "QuestwrightMapPinTemplate"
local MAX_OBJECTIVE_PINS = 240
local MAX_GIVER_PINS = 200

-- One color per quest in the log, for objective squares.
Pins.COLORS = {
  { 1.00, 0.82, 0.00 }, { 0.31, 0.76, 0.97 }, { 0.37, 0.83, 0.37 }, { 1.00, 0.45, 0.45 },
  { 0.75, 0.55, 1.00 }, { 1.00, 0.63, 0.25 }, { 0.40, 0.95, 0.85 }, { 1.00, 0.55, 0.85 },
}

--- Marks a quest as the selected one on the map (nil to clear).
function Pins.Focus(id)
  Pins.focus = id
  Pins.Refresh()
end

-- Map of each zone id, cached.
local function mapOf(zoneId)
  local zone = data.zones[zoneId]
  return zone and not zone.dungeon and zone.map or nil
end

-- Adds a pin per point of the spawn entries that lie on map.
local function eachPoint(spawns, map, fn)
  for _, entry in ipairs(spawns or EMPTY) do
    if mapOf(entry[1]) == map then
      for index = 3, #entry do
        local x, y = U.Point(entry[index])
        fn(x / 100, y / 100, entry[1])
      end
    end
  end
end

-- Pins per map, thrown away when anything they depend on changes. The world
-- map and the minimap can show different maps at the same time.
local cache = { stamp = false, byMap = {} }

--- Pins for a map: { { x, y (0..1), kind = "available" | "turnin" |
--- "objective", ids = {quest ids}, title, color, focus, low, name } }.
function Pins.Collect(map)
  local settings = W.DB().settings
  local stamp = table.concat({ State.version, State.progress, tostring(Pins.focus), tostring(settings.pinsAvailable),
    tostring(settings.pinsLog), tostring(settings.pinsFocus), tostring(settings.hideGrey) }, ":")
  if cache.stamp ~= stamp then cache = { stamp = stamp, byMap = {} } end
  local known = cache.byMap[map]
  if known then return known end
  local pins, byPlace = {}, {}

  local function place(kind, x, y, id, name, extra)
    local placeKey = kind .. ":" .. math.floor(x * 1000) .. ":" .. math.floor(y * 1000)
    local pin = byPlace[placeKey]
    if pin then
      for _, other in ipairs(pin.ids) do if other == id then return pin end end
      pin.ids[#pin.ids + 1] = id
      return pin
    end
    pin = { x = x, y = y, kind = kind, ids = { id }, name = name }
    for field, value in pairs(extra or EMPTY) do pin[field] = value end
    byPlace[placeKey] = pin
    pins[#pins + 1] = pin
    return pin
  end

  -- The selected quest first, so its pins win where places overlap.
  local focus = settings.pinsFocus and Pins.focus and data.quests[Pins.focus] and Pins.focus
  if focus then
    local status = Q.Status(focus)
    if not Q.InLog(status) and status ~= "done" then
      for _, source in ipairs(Q.Sources(focus)) do
        eachPoint(source.spawns, map, function(x, y) place("available", x, y, focus, source.n, { focus = true }) end)
      end
    end
    for _, objective in ipairs((Q.Progress(focus))) do
      if not (objective.live and objective.live.finished) then
        eachPoint(objective.spawns, map, function(x, y)
          place("objective", x, y, focus, objective.text, { focus = true, color = { 1, 0.82, 0 } })
        end)
      end
    end
    local ender = Q.Ender(focus)
    if ender then eachPoint(ender.spawns, map, function(x, y) place("turnin", x, y, focus, ender.n, { focus = true }) end) end
  end

  if settings.pinsLog then
    local objectivePins = 0
    for order, id in ipairs(State.LogIds()) do
      if data.quests[id] and id ~= focus then
        local status = Q.Status(id)
        local ender = Q.Ender(id)
        if status == "ready" and ender then
          eachPoint(ender.spawns, map, function(x, y) place("turnin", x, y, id, ender.n, { ready = true }) end)
        else
          local color = Pins.COLORS[(order - 1) % #Pins.COLORS + 1]
          for _, objective in ipairs((Q.Progress(id))) do
            -- Finished objectives need no pins.
            if not (objective.live and objective.live.finished) then
            eachPoint(objective.spawns, map, function(x, y)
              if objectivePins < MAX_OBJECTIVE_PINS then
                objectivePins = objectivePins + 1
                place("objective", x, y, id, objective.text, { color = color })
              end
            end)
            end
          end
          if ender then eachPoint(ender.spawns, map, function(x, y) place("turnin", x, y, id, ender.n, { ready = false }) end) end
        end
      end
    end
  end

  if settings.pinsAvailable then
    local level, givers = State.Level(), 0
    local zoneIds = {}
    for zoneId, zone in pairs(data.zones) do
      if zone.map == map and not zone.dungeon then zoneIds[zoneId] = true end
    end
    -- Every candidate first, closest to the character's level first, so the
    -- cap keeps the quests that matter instead of whatever pairs gives.
    local candidates = {}
    for id, quest in pairs(data.quests) do
      if Q.IsVisible(id) and id ~= focus and not quest.rep and not quest.ev and Q.Status(id) == "available" then
        local difficulty = Q.Difficulty(quest.l, level)
        if difficulty ~= "impossible" and not (settings.hideGrey and difficulty == "trivial") then -- see Q.TooHigh
          candidates[#candidates + 1] = { id = id, gap = math.abs((quest.l or level) - level), low = difficulty == "trivial" }
        end
      end
    end
    table.sort(candidates, function(a, b)
      if a.gap ~= b.gap then return a.gap < b.gap end
      return a.id < b.id
    end)
    for _, candidate in ipairs(candidates) do
      if givers >= MAX_GIVER_PINS then break end
      for _, source in ipairs(Q.Sources(candidate.id)) do
        if source.t ~= "item" then
          for _, entry in ipairs(source.spawns) do
            if zoneIds[entry[1]] and entry[3] then
              local x, y = U.Point(entry[3])
              local pin = place("available", x / 100, y / 100, candidate.id, source.n, { low = candidate.low })
              if #pin.ids == 1 then givers = givers + 1 end
              if not candidate.low then pin.low = false end
            end
          end
        end
      end
    end
  end

  cache.byMap[map] = pins
  return pins
end

--- One pin's tooltip lines: title, { lines }.
function Pins.TooltipLines(pin)
  local lines = {}
  for index, id in ipairs(pin.ids) do
    if index > 8 then
      lines[#lines + 1] = { "+" .. (#pin.ids - 8) .. " more", 0.6, 0.6, 0.6 }
      break
    end
    local quest = data.quests[id]
    local status = Q.Status(id)
    lines[#lines + 1] = { U.Color(Q.DifficultyColor(id) or W.T.gold, "[" .. (quest.l or "?") .. "] " .. quest.n)
      .. "  " .. U.Color(W.STATUS[status].color, Q.STATUS_TEXT[status]), 1, 1, 1 }
  end
  lines[#lines + 1] = { "Click: open in Questwright   Right-click: waypoint", 0.31, 0.76, 0.97 }
  local title = pin.name or ""
  if pin.kind == "turnin" then title = "Turn in: " .. title
  elseif pin.kind == "objective" then title = "Objective: " .. title end
  return title, lines
end

--------------------------------------------------------------------------------
-- Drawing, on clients with the map canvas
--------------------------------------------------------------------------------

local provider

-- What happened last time the world map drew pins (for /qwr pins).
Pins.status = { registered = false, map = nil, drawn = 0, error = nil }

-- Map pins are not redrawn in combat (the map canvas calls functions that
-- are restricted then); a redraw asked for in combat runs right after it.
local waitingForCombat = false
function Pins.Refresh()
  if not (provider and WorldMapFrame and WorldMapFrame:IsShown()) then return end
  if InCombatLockdown and InCombatLockdown() then
    waitingForCombat = true
    return
  end
  -- Nothing changed for the map on screen: keep the pins (redrawing them
  -- would close a pin tooltip under the mouse).
  local drawn = provider.drawn
  local map = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
  if drawn and map and drawn.map == map then
    local ok, pins = pcall(Pins.Collect, map)
    if ok and pins == drawn.pins then return end
  end
  provider:RefreshAllData()
end
U.On("PLAYER_REGEN_ENABLED", function()
  if waitingForCombat then
    waitingForCombat = false
    Pins.Refresh()
  end
end)

-- The pin template in Pins.xml names this mixin: it exists from load on, and
-- gets the map canvas pin behaviour once the world map is there.
QuestwrightMapPinMixin = QuestwrightMapPinMixin or {}

local AVAILABLE_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"
local TURNIN_ICON = "Interface\\GossipFrame\\ActiveQuestIcon"
local INCOMPLETE_ICON = "Interface\\GossipFrame\\IncompleteQuestIcon"

-- Reports a drawing error once per distinct message, so a broken pin shows
-- up even when the game hides Lua errors, without repeating every redraw.
local reported = {}
local function report(message)
  Pins.status.error = tostring(message)
  if reported[Pins.status.error] then return end
  reported[Pins.status.error] = true
  U.Print("map pins failed: " .. Pins.status.error)
end

--- Adds the pin layer to the world map. The map's own code can load after
--- Questwright, so this is tried at load and again when it arrives. Returns
--- true once the layer is on the map.
function Pins.Register()
  if provider then return true end
  if not (CreateFromMixins and MapCanvasPinMixin and MapCanvasDataProviderMixin and WorldMapFrame
      and WorldMapFrame.AddDataProvider) then
    return false
  end
  for key, value in pairs(MapCanvasPinMixin) do
    if QuestwrightMapPinMixin[key] == nil then QuestwrightMapPinMixin[key] = value end
  end

  function QuestwrightMapPinMixin:OnLoad()
    if self.UseFrameLevelType then pcall(self.UseFrameLevelType, self, "PIN_FRAME_LEVEL_AREA_POI") end
    if self.SetScalingLimits then self:SetScalingLimits(1, 1, 1.25) end
  end

  function QuestwrightMapPinMixin:OnAcquired(pin)
    self.pin = pin
    self:SetPosition(pin.x, pin.y)
    local icon, border = self.Icon, self.Border
    icon:SetDesaturated(false)
    icon:SetVertexColor(1, 1, 1, 1)
    if pin.kind == "objective" then
      local size = pin.focus and 9 or 7
      self:SetSize(size + 2, size + 2)
      icon:ClearAllPoints()
      icon:SetPoint("CENTER")
      icon:SetSize(size, size)
      icon:SetTexture(W.WHITE)
      local color = pin.color or Pins.COLORS[1]
      icon:SetVertexColor(color[1], color[2], color[3], 0.9)
      border:Show()
    else
      local size = pin.focus and 22 or 16
      self:SetSize(size, size)
      icon:ClearAllPoints()
      icon:SetAllPoints()
      if pin.kind == "turnin" then
        icon:SetTexture(pin.ready == false and INCOMPLETE_ICON or TURNIN_ICON)
      else
        icon:SetTexture(AVAILABLE_ICON)
        if pin.low then icon:SetDesaturated(true) end
      end
      border:Hide()
    end
  end

  function QuestwrightMapPinMixin:OnMouseEnter()
    local title, lines = Pins.TooltipLines(self.pin)
    W.Tip(self, title, lines)
  end

  function QuestwrightMapPinMixin:OnMouseLeave()
    W.HideTip()
  end

  -- Right-clicks would pass through to the map (zoom out) by default.
  function QuestwrightMapPinMixin:ShouldMouseButtonBePassthrough()
    return false
  end

  function QuestwrightMapPinMixin:OnMouseUp(button, upInside)
    if upInside == false then return end
    local id = self.pin and self.pin.ids[1]
    if not id then return end
    if button == "RightButton" then
      local target = self:GetMap() and { map = self:GetMap():GetMapID(), x = self.pin.x * 100, y = self.pin.y * 100,
        title = (self.pin.name or "") .. " (" .. data.quests[id].n .. ")" }
      if target then ns.A.waypoint(target) end
    elseif ns.Window then
      ns.Window.ShowQuest(id)
    end
  end

  provider = CreateFromMixins(MapCanvasDataProviderMixin)
  function provider:RemoveAllData()
    self.drawn = nil
    self:GetMap():RemoveAllPinsByTemplate(TEMPLATE)
  end
  function provider:RefreshAllData()
    self:RemoveAllData()
    local map = self:GetMap():GetMapID()
    Pins.status.map, Pins.status.drawn = map, 0
    if not map then return end
    local ok, pins = pcall(Pins.Collect, map)
    if not ok then return report(pins) end
    local canvas = self:GetMap()
    for _, pin in ipairs(pins) do
      local drawn, err = pcall(canvas.AcquirePin, canvas, TEMPLATE, pin)
      if not drawn then return report(err) end
      Pins.status.drawn = Pins.status.drawn + 1
    end
    -- Remembered only once every pin is on the map, so a failed draw is
    -- tried again on the next refresh.
    self.drawn = { map = map, pins = pins }
  end
  WorldMapFrame:AddDataProvider(provider)
  State.Subscribe(U.Debounce(0.5, Pins.Refresh))
  Pins.status.registered = true
  return true
end

if not Pins.Register() then
  U.On("ADDON_LOADED", function() Pins.Register() end)
  U.On("PLAYER_LOGIN", function() Pins.Register() end)
end
