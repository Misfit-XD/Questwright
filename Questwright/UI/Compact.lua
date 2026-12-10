-- The small views of Questwright, for keeping it open while playing:
--   * the mini window: turn-ins, quests in progress and pickups nearby in a
--     small resizable panel, with the Next line at the bottom;
--   * the flat bar: the full window or the mini window minimized to one
--     line (title and the Next line), expanded again with one click.
-- Which view was open last (full or mini, minimized or not) is saved, so
-- /qwr, the key bindings and the minimap button reopen it. Both small views
-- step aside during combat (a setting) and come back after it.
local _, ns = ...
local U, Q, W, State, data = ns.U, ns.Q, ns.W, ns.State, ns.data
local EMPTY = U.EMPTY

local Compact = {}
ns.Compact = Compact

local MINI_WIDTH, MINI_HEIGHT = 340, 320
local MINI_MIN_WIDTH, MINI_MIN_HEIGHT, MINI_MAX_WIDTH, MINI_MAX_HEIGHT = 260, 120, 700, 900
-- Space around the list: title above, Next line below, panel insets.
local MINI_TOP, MINI_BOTTOM, MINI_INSETS = 38, 46, 10
-- The bar grows with its text between these widths.
local BAR_MIN_WIDTH, BAR_MAX_WIDTH, BAR_HEIGHT = 240, 720, 30
local ROW_HEIGHT = 20 -- at text size 1
local NEARBY_PLACES = 4

local mini, bar, list, miniFooter, barText, barTitle, barMeasure
local miniTarget, barTarget
-- The small views hidden for a fight, to show again after it. Any open or
-- close by the player in the meantime clears it: their choice wins.
local combatHidden

--- Saved state of the small views, with defaults.
local function saved()
  local db = W.DB()
  local c = type(db.compact) == "table" and db.compact or {}
  db.compact = c
  c.mode = c.mode == "mini" and "mini" or "full"
  c.folded = type(c.folded) == "table" and c.folded or {}
  return c
end
Compact.Saved = saved

local function number(value, fallback)
  return type(value) == "number" and value > 0 and value or fallback
end

local function savePoint(frame, key)
  -- Anchor by the top left corner, so the mini window keeps its top in
  -- place when it shrinks to fit.
  local left, top = frame:GetLeft(), frame:GetTop()
  if type(left) == "number" and type(top) == "number" then
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  end
  local point, _, relativePoint, x, y = frame:GetPoint(1)
  if point then saved()[key] = { point, relativePoint, x, y } end
end

local function restorePoint(frame, key, fallbackX, fallbackY)
  local point = saved()[key]
  frame:ClearAllPoints()
  if type(point) == "table" and point[1] then
    frame:SetPoint(point[1], UIParent, point[2] or point[1], point[3] or 0, point[4] or 0)
  else
    frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", fallbackX, fallbackY)
  end
end

--- Puts frame's top left corner where other's top left corner is (both have
--- the window scale, so their coordinates match). Returns true when moved.
local function moveOnto(frame, other)
  local left, top = other:GetLeft(), other:GetTop()
  if not (type(left) == "number" and type(top) == "number") then return false end
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  return true
end

local function makeMovable(frame, handle, onStop)
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  handle:EnableMouse(true)
  handle:RegisterForDrag("LeftButton")
  handle:SetScript("OnDragStart", function() frame:StartMoving() end)
  handle:SetScript("OnDragStop", function()
    frame:StopMovingOrSizing()
    onStop()
  end)
end

--------------------------------------------------------------------------------
-- Mini window rows
--------------------------------------------------------------------------------

--- Rows of the mini window (folded sections leave out their rows), the
--- quest ids for the Next line, the zone the player is in, and how many
--- quests are ready to turn in and in progress.
function Compact.Rows()
  local rows, ids = {}, {}
  local folded = saved().folded
  local function section(key, text, right)
    rows[#rows + 1] = { kind = "section", key = key, text = text, right = right, collapsed = folded[key] or nil }
  end
  local ready, active = {}, {}
  for _, entry in ipairs(Q.LogEntries()) do
    if entry.status == "ready" then ready[#ready + 1] = entry else active[#active + 1] = entry end
  end
  local function quest(id, status, right, indent)
    rows[#rows + 1] = { kind = "quest", id = id, status = status, right = right or "", indent = indent }
    ids[#ids + 1] = id
  end
  if #ready > 0 then
    section("ready", "Ready to turn in", tostring(#ready))
    for _, entry in ipairs(ready) do
      -- Nearby turn-ins show how far; others, the zone they are in.
      local right = entry.distance and U.Color(W.T.accent, Q.DistanceText(entry.distance))
        or (entry.spot and Q.ZoneName(entry.spot.zone)) or ""
      quest(entry.id, "ready", right)
    end
  end
  if #active > 0 then
    section("active", "In progress", tostring(#active))
    for _, entry in ipairs(active) do quest(entry.id, "active", Q.ProgressText(entry.id)) end
  end
  local here = Q.PlayerSpot()
  local groups = Q.Recommend({ limit = NEARBY_PLACES, hideGrey = W.Setting("hideGrey"), here = here })
  if #groups > 0 then
    section("nearby", "Pick up nearby")
    for _, group in ipairs(groups) do
      rows[#rows + 1] = { kind = "group", text = Q.SourceText(group.source), source = group.source,
        right = group.distance and U.Color(W.T.accent, Q.DistanceText(group.distance)) or "",
        target = Q.TargetFor(group.spot, group.source.n) }
      for _, id in ipairs(group.quests) do quest(id, "available", "", 10) end
    end
  end
  if #rows == 0 then
    rows[1] = { kind = "note", text = "Nothing to do here right now. Open the full window to browse." }
  end
  -- Folded sections keep their heading only; the Next line still counts
  -- their quests.
  local shown, skipping = {}, false
  for _, row in ipairs(rows) do
    if row.kind == "section" then
      skipping = row.collapsed or false
      shown[#shown + 1] = row
    elseif not skipping then
      shown[#shown + 1] = row
    end
  end
  return shown, ids, here and here.zone, #ready, #active
end

local function makeRow(button)
  button.fold = W.FoldIcon(button)
  button.left = W.Line(button)
  button.right = W.Line(button, W.F.dim, "RIGHT")
  button.right:SetPoint("RIGHT", -4, 0)
  button.left:SetPoint("RIGHT", button.right, "LEFT", -6, 0)
end

local function drawRow(button, row, index)
  local left, right, indent, fill = "", row.right or "", 6, nil
  button.fold:Hide()
  if row.kind == "quest" then
    local quest = data.quests[row.id]
    -- The section says what to do, so the icon is enough here.
    left = W.StatusIcon(row.status) .. " " .. W.QuestName(quest.n, row.status)
    indent = 6 + (row.indent or 0)
    if index % 2 == 0 then fill = W.C.stripe end
  elseif row.kind == "section" then
    left, fill = U.Color(W.T.accent, row.text), W.C.section
    local size = W.S(12)
    button.fold:SetFolded(row.collapsed)
    button.fold:SetSize(size, size)
    button.fold:ClearAllPoints()
    button.fold:SetPoint("LEFT", W.S(5), 0)
    button.fold:Show()
    indent = 22
  elseif row.kind == "group" then
    left = row.source and W.SourceHeading(row.source) or U.Color(W.T.white, row.text)
  else
    left = U.Color(W.T.dim, row.text)
  end
  local width = number(button:GetWidth(), 300)
  button.right:SetText(right)
  button.right:SetWidth(math.max(1, math.min(number(button.right:GetStringWidth(), 1), width * 0.4)))
  button.left:ClearAllPoints()
  button.left:SetPoint("LEFT", W.S(indent), 0)
  button.left:SetPoint("RIGHT", button.right, "LEFT", -6, 0)
  button.left:SetText(left)
  if fill then
    W.Solid(button.fill, fill)
    button.fill:Show()
  else
    button.fill:Hide()
  end
  button:EnableMouse(row.kind == "quest" or row.kind == "group" or row.kind == "section")
end

local function rowTooltip(button)
  local row = button.row
  if row.kind == "quest" then
    local quest = data.quests[row.id]
    local lines = { { Q.STATUS_TEXT[row.status], 0.8, 0.8, 0.8 } }
    local progress = row.status == "active" and Q.ProgressText(row.id)
    if progress then lines[#lines + 1] = progress end
    lines[#lines + 1] = { "Click: open in the full window   Right-click: waypoint   Shift-click: chat", 0.31, 0.76, 0.97 }
    W.Tip(button, "[" .. (quest.l or "?") .. "] " .. quest.n, lines)
  elseif row.kind == "group" and row.target then
    W.Tip(button, row.source and Q.SourceText(row.source, true) or row.text, { { "Click: set a waypoint", 0.31, 0.76, 0.97 } })
  elseif row.kind == "section" then
    W.Tip(button, row.text, { { "Click: fold or unfold", 0.31, 0.76, 0.97 } })
  end
end

local function onRowClick(button, mouseButton)
  local row = button.row
  if row.kind == "quest" then
    if mouseButton ~= "RightButton" and W.LinkQuest(row.id) then return end
    if mouseButton == "RightButton" then
      ns.A.waypoint(Q.Target(row.id, row.status))
    else
      ns.Window.ShowQuest(row.id)
    end
  elseif row.kind == "group" and row.target then
    ns.A.waypoint(row.target)
  elseif row.kind == "section" and row.key then
    local folded = saved().folded
    folded[row.key] = not folded[row.key] or nil
    Compact.Refresh()
  end
end

--------------------------------------------------------------------------------
-- Refresh
--------------------------------------------------------------------------------

local function nextLine(ids, zone)
  if not ids or #ids == 0 then return "", nil end
  return Q.NextStep(ids, zone)
end

-- The mini window shrinks to fit a short list, up to the height the player
-- gave it.
local function fitHeight(rowCount)
  local chosen = math.max(MINI_MIN_HEIGHT, math.min(MINI_MAX_HEIGHT, tonumber(saved().miniHeight) or MINI_HEIGHT))
  local needed = MINI_TOP + MINI_BOTTOM + MINI_INSETS + rowCount * W.S(ROW_HEIGHT)
  local height = math.floor(math.max(MINI_MIN_HEIGHT, math.min(chosen, needed)) + 0.5)
  if math.abs(number(mini:GetHeight(), 0) - height) >= 1 then mini:SetHeight(height) end
end

-- Quests ready and in progress, as icons with counts.
local function counts(ready, active)
  local parts = {}
  if ready > 0 then parts[#parts + 1] = W.StatusIcon("ready") .. U.Color(W.T.good, " " .. ready) end
  if active > 0 then parts[#parts + 1] = W.StatusIcon("active") .. " " .. active end
  return #parts > 0 and (table.concat(parts, "  ") .. "   ") or ""
end

--- Redraws whichever small view is open.
function Compact.Refresh()
  local miniShown, barShown = mini and mini:IsShown(), bar and bar:IsShown()
  if not (miniShown or barShown) then return end
  local rows, ids, zone, ready, active = Compact.Rows()
  local text, target = nextLine(ids, zone)
  if miniShown then
    fitHeight(#rows)
    list:SetRows(rows, true)
    miniTarget = target
    miniFooter:SetText(target and (text .. U.Color(W.T.accent, "  (click: waypoint)")) or text)
  end
  if barShown then
    barTarget = target
    Compact.SetBarText(counts(ready, active) .. (text ~= "" and text or U.Color(W.T.dim, "Click + to expand")))
  end
end

local pending = false
local function refreshSoon()
  if pending or not ((mini and mini:IsShown()) or (bar and bar:IsShown())) then return end
  pending = true
  local function run()
    pending = false
    Compact.Refresh()
  end
  if C_Timer and C_Timer.After then C_Timer.After(0.2, run) else run() end
end
State.Subscribe(refreshSoon)
U.On("ZONE_CHANGED_NEW_AREA", refreshSoon)

-- Distances follow the player while a small view is open: every 3 seconds,
-- once the player has moved (or changed map).
local function followPlayer(frame)
  local elapsed, lastSpot = 0, nil
  frame:SetScript("OnUpdate", function(_, delta)
    elapsed = elapsed + (delta or 0)
    if elapsed < 3 then return end
    elapsed = 0
    local spot = Q.PlayerSpot()
    if lastSpot and spot and lastSpot.map == spot.map then
      if not (spot.x and lastSpot.x) then return end
      if math.abs(spot.x - lastSpot.x) + math.abs(spot.y - lastSpot.y) < 1.5 then return end
    elseif not spot and not lastSpot then
      return
    end
    lastSpot = spot
    Compact.Refresh()
  end)
end

--------------------------------------------------------------------------------
-- Building
--------------------------------------------------------------------------------

local function dress(frame)
  if not W.Backdrop(frame, "window", W.C.bg) then
    W.Fill(frame, W.C.bg)
    W.Border(frame)
  end
end

local function buildMini()
  local db = W.DB()
  local c = saved()
  mini = CreateFrame("Frame", "QuestwrightMiniFrame", UIParent)
  mini:SetScale(db.windowScale)
  mini:SetSize(math.max(MINI_MIN_WIDTH, math.min(MINI_MAX_WIDTH, tonumber(c.miniWidth) or MINI_WIDTH)),
    math.max(MINI_MIN_HEIGHT, math.min(MINI_MAX_HEIGHT, tonumber(c.miniHeight) or MINI_HEIGHT)))
  restorePoint(mini, "miniPoint", -220, -200)
  mini:SetFrameStrata("MEDIUM")
  mini:SetToplevel(true)
  mini:Hide()
  dress(mini)
  makeMovable(mini, mini, function() savePoint(mini, "miniPoint") end)

  local title = W.Text(mini, W.F.header)
  title:SetPoint("TOPLEFT", 14, -12)
  title:SetText(U.Color(W.T.gold, "Questwright"))

  local close = W.Button(mini, "x", 22, function() Compact.HideAll() end, "Close.", 20)
  close.tipTitle = "Close"
  close:SetPoint("TOPRIGHT", -10, -9)
  local full = W.Button(mini, "Full", 40, function() Compact.ToFull() end, "Open the full window.", 20)
  full.tipTitle = "Full window"
  full:SetPoint("RIGHT", close, "LEFT", -4, 0)
  local minimize = W.Button(mini, "_", 22, function() Compact.Minimize(mini, "mini") end,
    "Shrink to a flat bar. Click + on the bar to expand it again.", 20)
  minimize.tipTitle = "Minimize"
  minimize:SetPoint("RIGHT", full, "LEFT", -4, 0)
  mini.buttons = { close = close, full = full, minimize = minimize }

  local body = CreateFrame("Frame", nil, mini)
  body:SetPoint("TOPLEFT", 10, -38)
  body:SetPoint("BOTTOMRIGHT", -8, 46)
  W.Panel(body)
  list = W.List(body, { rowHeight = W.S(ROW_HEIGHT), make = makeRow, draw = drawRow, onClick = onRowClick,
    onEnter = rowTooltip, onLeave = W.HideTip })
  list.frame:SetPoint("TOPLEFT", 4, -4)
  list.frame:SetPoint("BOTTOMRIGHT", -2, 4)

  -- The Next line may take two lines here.
  miniFooter = W.Text(mini, W.F.body)
  miniFooter:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 4, -6)
  miniFooter:SetPoint("BOTTOMRIGHT", -26, 8)
  miniFooter:SetJustifyV("TOP")
  miniFooter:SetWordWrap(true)
  if miniFooter.SetMaxLines then miniFooter:SetMaxLines(2) end
  local footerButton = CreateFrame("Button", nil, mini)
  footerButton:SetPoint("TOPLEFT", miniFooter, "TOPLEFT", 0, 4)
  footerButton:SetPoint("BOTTOMRIGHT", miniFooter, "BOTTOMRIGHT", 0, -4)
  footerButton:SetScript("OnClick", function()
    if miniTarget then ns.A.waypoint(Q.Target(miniTarget)) end
  end)

  if mini.SetResizable then mini:SetResizable(true) end
  if mini.SetResizeBounds then mini:SetResizeBounds(MINI_MIN_WIDTH, MINI_MIN_HEIGHT, MINI_MAX_WIDTH, MINI_MAX_HEIGHT)
  elseif mini.SetMinResize then mini:SetMinResize(MINI_MIN_WIDTH, MINI_MIN_HEIGHT) end
  -- The saved height is the most the window may take; it shrinks below it
  -- to fit a short list. Only a change the player made moves the limit.
  local grip = W.SizeGrip(mini, function(before)
    local c = saved()
    local width, height = number(mini:GetWidth(), MINI_WIDTH), number(mini:GetHeight(), MINI_HEIGHT)
    if math.abs(width - number(before.width, width)) >= 1 then c.miniWidth = width end
    if math.abs(height - number(before.height, height)) >= 1 then c.miniHeight = height end
    savePoint(mini, "miniPoint")
    Compact.Refresh()
  end)
  grip:SetPoint("BOTTOMRIGHT", -6, 6)
  mini.grip = grip
  mini:HookScript("OnSizeChanged", function() if mini:IsShown() then list:Render() end end)
  mini:SetScript("OnShow", function()
    list:SetRowHeight(W.S(ROW_HEIGHT))
    Compact.Refresh()
  end)
  followPlayer(mini)
end

local function buildBar()
  local db = W.DB()
  bar = CreateFrame("Button", "QuestwrightBarFrame", UIParent)
  bar:SetScale(db.windowScale)
  bar:SetSize(BAR_MIN_WIDTH, BAR_HEIGHT)
  restorePoint(bar, "barPoint", -220, -200)
  bar:SetFrameStrata("MEDIUM")
  bar:SetToplevel(true)
  bar:Hide()
  -- The window's metal border is too thick for one line: the thin panel border fits.
  W.Panel(bar, W.C.bg)
  makeMovable(bar, bar, function() savePoint(bar, "barPoint") end)
  -- A drag is not a click: remember it for this press only.
  bar:SetScript("OnMouseDown", function(self) self.dragged = false end)
  bar:HookScript("OnDragStart", function(self) self.dragged = true end)

  local close = W.Button(bar, "x", 22, function() Compact.HideAll() end, "Close.", 20)
  close.tipTitle = "Close"
  close:SetPoint("RIGHT", -6, 0)
  local expand = W.Button(bar, "+", 22, function() Compact.Expand() end, "Expand the window again.", 20)
  expand.tipTitle = "Expand"
  expand:SetPoint("RIGHT", close, "LEFT", -4, 0)
  bar.buttons = { close = close, expand = expand }

  barTitle = W.Text(bar, W.F.heading)
  barTitle:SetPoint("LEFT", 10, 0)
  barTitle:SetText(U.Color(W.T.gold, "Questwright"))
  barText = W.Line(bar, W.F.body)
  barText:SetPoint("LEFT", barTitle, "RIGHT", 8, 0)
  -- Unanchored, so it measures the whole text for sizing the bar.
  barMeasure = W.Text(bar, W.F.body)
  barMeasure:Hide()
  barText:SetPoint("RIGHT", expand, "LEFT", -6, 0)

  -- A click (not a drag) on the bar sets a waypoint for the Next line.
  bar:RegisterForClicks("LeftButtonUp")
  bar:SetScript("OnClick", function(self)
    if self.dragged then self.dragged = false return end
    if barTarget then ns.A.waypoint(Q.Target(barTarget)) end
  end)
  bar:SetScript("OnEnter", function(self)
    W.Tip(self, "Questwright", { "Click: waypoint for the next step", "Drag: move", "+: expand   x: close" }, "ANCHOR_BOTTOM")
  end)
  bar:SetScript("OnLeave", W.HideTip)
  bar:SetScript("OnShow", function() Compact.Refresh() end)
  followPlayer(bar)
end

--- Sets the bar's text and widens the bar to fit it (up to a limit).
function Compact.SetBarText(text)
  barText:SetText(text)
  barMeasure:SetText(text)
  local textWidth = number(barMeasure:GetStringWidth(), 0)
  local titleWidth = number(barTitle:GetStringWidth(), 80)
  -- Title, gaps, the two buttons and the edges.
  local width = 10 + titleWidth + 8 + textWidth + 6 + 2 * W.S(22) + 4 + 10
  bar:SetWidth(math.max(BAR_MIN_WIDTH, math.min(BAR_MAX_WIDTH, math.floor(width + 0.5))))
end

local function ensure()
  W.EnsureStyle()
  if not mini then buildMini() end
  if not bar then buildBar() end
end

--------------------------------------------------------------------------------
-- Switching between views
--------------------------------------------------------------------------------

function Compact.MiniFrame() ensure() return mini end
function Compact.BarFrame() ensure() return bar end
function Compact.List() ensure() return list end

--- True when the mini window or the flat bar is open.
function Compact.Shown()
  return (mini and mini:IsShown() or bar and bar:IsShown()) and true or false
end

--- Closes the small views; what was open is still saved for next time.
function Compact.HideAll()
  combatHidden = nil
  if mini then mini:Hide() end
  if bar then bar:Hide() end
end

--- Called when the full window opens: it replaces the small views.
function Compact.FullShown()
  local c = saved()
  c.mode, c.minimized = "full", nil
  Compact.HideAll()
end

--- Opens the mini window (closing the full window).
function Compact.ShowMini()
  ensure()
  combatHidden = nil
  local c = saved()
  c.mode, c.minimized = "mini", nil
  local frame = ns.Window.Frame()
  if frame and frame:IsShown() then frame:Hide() end
  bar:Hide()
  mini:Show()
end

--- Opens the full window from the mini window, in its place.
function Compact.ToFull()
  local c = saved()
  c.mode, c.minimized = "full", nil
  ns.Window.Toggle("full", mini)
end

--- Shrinks frame (the full window, from = "full"; or the mini window,
--- from = "mini") to the flat bar in the same place.
function Compact.Minimize(frame, from)
  ensure()
  combatHidden = nil
  local c = saved()
  c.minimized, c.from = true, from
  if moveOnto(bar, frame) then savePoint(bar, "barPoint") end
  frame:Hide()
  if from == "mini" then mini:Hide() end
  bar:Show()
end

--- Expands the flat bar back into the view it was minimized from.
function Compact.Expand()
  ensure()
  combatHidden = nil
  local c = saved()
  c.minimized = nil
  bar:Hide()
  if c.from == "mini" then
    c.mode = "mini"
    if moveOnto(mini, bar) then savePoint(mini, "miniPoint") end
    mini:Show()
  else
    c.mode = "full"
    ns.Window.Toggle("full", bar)
  end
end

--- Reopens the small view that was open last. Returns false when the full
--- window is the one to open.
function Compact.Restore()
  combatHidden = nil
  local c = saved()
  if c.minimized then
    ensure()
    bar:Show()
    return true
  end
  if c.mode == "mini" then
    Compact.ShowMini()
    return true
  end
  return false
end

--- Opens or closes the mini window.
function Compact.ToggleMini()
  if mini and mini:IsShown() then mini:Hide() else Compact.ShowMini() end
end

--- New window scale (from the settings).
function Compact.ApplyScale(scale)
  if mini then mini:SetScale(scale) end
  if bar then bar:SetScale(scale) end
end

--------------------------------------------------------------------------------
-- Combat: both small views are plain frames, so hiding them in a fight is
-- allowed. The game's InCombatLockdown() lags at the start of a fight, so the
-- events decide.
--------------------------------------------------------------------------------

U.On("PLAYER_REGEN_DISABLED", function()
  if not W.Setting("hideInCombat") then return end
  local hidden = {}
  if mini and mini:IsShown() then hidden.mini = true mini:Hide() end
  if bar and bar:IsShown() then hidden.bar = true bar:Hide() end
  combatHidden = next(hidden) and hidden or nil
end)

U.On("PLAYER_REGEN_ENABLED", function()
  local hidden = combatHidden
  combatHidden = nil
  if not hidden then return end
  if hidden.mini and mini then mini:Show() end
  if hidden.bar and bar then bar:Show() end
end)

--- True while the small views are hidden for a fight.
function Compact.HiddenForCombat() return combatHidden ~= nil end

-- Key binding (Bindings.xml).
function Questwright_ToggleMini() Compact.ToggleMini() end
BINDING_NAME_QUESTWRIGHT_MINI = "Open or close the mini window"
