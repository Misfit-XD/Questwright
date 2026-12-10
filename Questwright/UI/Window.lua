-- The Questwright window. Left: zones, dungeons, raids and other goals with
-- progress. Middle: the home dashboard, a goal's questlines, a search, the
-- quest log, a questline tree or the settings. Right: the selected quest.
local _, ns = ...
local U, Q, W, State, Detail, Tree, data = ns.U, ns.Q, ns.W, ns.State, ns.Detail, ns.Tree, ns.data
local A = ns.A
local EMPTY = U.EMPTY

local DEFAULT_WIDTH, DEFAULT_HEIGHT = 1200, 740
local MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT = 820, 460, 2600, 1600
-- Side panes: the zone list has a default width; the quest panel takes a
-- share of the window. Both can be dragged wider or narrower, and the middle
-- always keeps at least CENTER_MIN (at text size 1).
local NAV_DEFAULT, NAV_MIN, NAV_MAX = 230, 160, 400
local DETAIL_SHARE, DETAIL_MIN, DETAIL_MAX = 0.31, 280, 640
local CENTER_MIN = 380
local SPLIT = 8 -- width of the drag handles between panes
-- The button bar starts below the title banner on the top edge.
local BAR_TOP = 30
-- Sizes at text size 1; W.S grows them with the text.
local ROW_HEIGHT, NAV_ROW_HEIGHT, REWARD_SIZE = 24, 26, 18

local Window = {}
ns.Window = Window

-- view: home | goal | search | log | tree | settings
local state = { view = "home", goal = nil, query = "", selected = nil, chain = nil, history = {} }
Window.state = state

local frame, searchBox, nav, list, tree, doc, footer, centerTitle, centerInfo
local bar, navFrame, detailFrame, center, body, navSplit, detailSplit, versionText, titleText, settingsView
local toggles = {}
local footerTarget
local refresh, layout

-- Row measurements for the current text size (see measureRows).
local metrics = { version = 0 }
local function measureRows()
  metrics.version = metrics.version + 1
  metrics.tag, metrics.levelX, metrics.level = W.S(74), W.S(84), W.S(24)
  metrics.icon = W.S(REWARD_SIZE)
end

--------------------------------------------------------------------------------
-- Actions shared with the detail panel and the tree
--------------------------------------------------------------------------------

function A.waypoint(target)
  if not target then
    U.Print("No map position is known for this.")
    return
  end
  local x, y = target.x / 100, target.y / 100
  local where = (Q.ZoneForMap(target.map) and Q.ZoneName(Q.ZoneForMap(target.map)) or "") .. " " .. U.Coords(target.x, target.y)
  local tomTom = U.Global("TomTom") -- optional waypoint addon
  if tomTom and tomTom.AddWaypoint then
    tomTom:AddWaypoint(target.map, x, y, { title = target.title, from = "Questwright" })
    U.Print("Waypoint set: " .. target.title .. " - " .. where)
    return
  end
  if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates
      and (not C_Map.CanSetUserWaypointOnMap or C_Map.CanSetUserWaypointOnMap(target.map)) then
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(target.map, x, y))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    U.Print("Waypoint set: " .. target.title .. " - " .. where)
    return
  end
  U.Print(target.title .. " - " .. where)
end

function A.map(id)
  if ns.Pins then ns.Pins.Focus(id) end
  local _, spot = Q.Place(id, Q.Status(id))
  local zone = spot and data.zones[spot.zone]
  local map = zone and (zone.map or (zone.dungeon and Q.Entrance(zone)))
  if not map then
    local zones = Q.ObjectiveZones(id)
    zone = zones[1] and data.zones[zones[1]]
    map = zone and zone.map
  end
  if not map then return end
  -- Changing the world map in combat taints it for the rest of the session.
  if InCombatLockdown and InCombatLockdown() then return end
  local mapApi = U.Global("C_Map")
  local open = (mapApi and mapApi.OpenWorldMap) or U.Global("OpenWorldMap")
  if not (open and pcall(open, map)) and WorldMapFrame then
    if not WorldMapFrame:IsShown() and ToggleWorldMap then pcall(ToggleWorldMap) end
    if WorldMapFrame.SetMapID then pcall(WorldMapFrame.SetMapID, WorldMapFrame, map) end
  end
end

local function pushHistory()
  local last = state.history[#state.history]
  local entry = { view = state.view, goal = state.goal, query = state.query, chain = state.chain }
  if last and last.view == entry.view and last.goal == entry.goal and last.query == entry.query and last.chain == entry.chain then return end
  state.history[#state.history + 1] = entry
  if #state.history > 30 then table.remove(state.history, 1) end
end

-- Pending search: cancelled whenever the view changes some other way.
local searchTimer
local function cancelSearch()
  if searchTimer and searchTimer.Cancel then searchTimer:Cancel() end
  searchTimer = nil
end

local function show(view, fields)
  fields = fields or EMPTY
  if state.view ~= view or fields.goal ~= state.goal or fields.chain ~= state.chain then pushHistory() end
  if view ~= "search" then cancelSearch() end
  state.view = view
  for key, value in pairs(fields) do state[key] = value end
  -- pairs skips nil values, so these two are set either way.
  state.focus, state.fresh = fields.focus, fields.fresh
  if view ~= "search" and state.query ~= "" and searchBox then
    state.query = ""
    searchBox:SetText("")
  end
  W.DB().last = { view = view ~= "search" and view or "home", goal = state.goal }
  refresh(true)
end
Window.Show = show

function A.select(id, fromTree)
  state.selected = id
  if not fromTree and state.view == "tree" and Q.ChainOf(id) ~= state.chain then
    -- A quest from another questline: open its tree.
    local chain = Q.Position(id)
    if chain then
      show("tree", { chain = chain, focus = id, fresh = true })
      return
    end
  end
  if state.view == "tree" then
    state.focus = id
    refresh(false)
    return
  end
  -- Only the selection changed: mark the row and show the quest.
  list:Render()
  Detail.Render(doc, id, false)
  if ns.Pins then ns.Pins.Refresh() end
end

function A.tree(chainIndex, focus)
  state.selected = focus or state.selected
  show("tree", { chain = chainIndex, focus = focus, fresh = true })
end

local function goBack()
  cancelSearch()
  local entry = table.remove(state.history)
  if not entry then
    if state.view ~= "home" then state.view = "home" refresh(true) end
    return
  end
  state.view, state.goal, state.chain = entry.view, entry.goal, entry.chain
  state.query = entry.query or ""
  if searchBox and searchBox:GetText() ~= state.query then
    state.ignoreSearch = true
    searchBox:SetText(state.query)
    state.ignoreSearch = false
  end
  state.fresh = state.view == "tree"
  refresh(true)
end

-- Goal index of the zone or instance the player is in, or nil.
local function currentGoal()
  if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
  local map = C_Map.GetBestMapForUnit("player")
  for _ = 1, 4 do
    if not map then return nil end
    local goal = Q.GoalForMap(map)
    if goal then return goal end
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    map = info and info.parentMapID
    if map == 0 then map = nil end
  end
  return nil
end

local function goHere()
  local goal = currentGoal()
  if goal then show("goal", { goal = goal }) else U.Print("No quest list for this zone.") end
end

--------------------------------------------------------------------------------
-- Reward icons on rows
--------------------------------------------------------------------------------

local iconCache = {}
-- Reward items with icons, worked out once per quest. A row shows three.
local function rewardIcons(id)
  local icons = iconCache[id]
  if icons and icons.version == State.version then return icons end
  icons = { version = State.version }
  local live = State.InLog(id) and State.api.logRewards(id)
  if live then
    for _, item in ipairs(live.items or EMPTY) do icons[#icons + 1] = { id = item.id, icon = item.icon, note = "Quest reward" } end
    for _, item in ipairs(live.choices or EMPTY) do icons[#icons + 1] = { id = item.id, icon = item.icon, note = "Quest reward: choose one" } end
  end
  if #icons == 0 then
    local rewards = data.quests[id].rw or EMPTY
    for _, itemId in ipairs(rewards) do
      icons[#icons + 1] = { id = itemId, icon = (State.api.itemInfo(itemId)),
        note = #rewards > 1 and "Quest reward (may be a choice)" or "Quest reward" }
    end
  end
  iconCache[id] = icons
  return icons
end

local ROW_ICONS = 3

-- Places the reward icons left of anchor. With more rewards than slots, the
-- last slot becomes "+N", and hovering it lists them all.
local function placeIcons(button, icons, anchor)
  button.icons = button.icons or {}
  local overflow = #icons > ROW_ICONS
  local shown = overflow and ROW_ICONS - 1 or #icons
  local leftmost
  if overflow then
    local more = button.moreIcon
    if not more then
      more = W.MoreRewards(button, metrics.icon)
      more.onClick = function(_, mouseButton) if button:GetScript("OnClick") then button:GetScript("OnClick")(button, mouseButton) end end
      button.moreIcon = more
    end
    more:SetRewards(icons, #icons - shown)
    more:SetSize(metrics.icon, metrics.icon)
    more:ClearAllPoints()
    more:SetPoint("RIGHT", anchor, "LEFT", -8, 0)
    more:Show()
    leftmost = more
  elseif button.moreIcon then
    button.moreIcon:Hide()
  end
  for index = shown, 1, -1 do
    local icon = button.icons[index]
    if not icon then
      icon = W.ItemIcon(button, metrics.icon)
      icon.onClick = function(_, mouseButton) if button:GetScript("OnClick") then button:GetScript("OnClick")(button, mouseButton) end end
      button.icons[index] = icon
    end
    local item = icons[index]
    icon:SetItem(item.id, item.icon, nil, item.note)
    icon:SetSize(metrics.icon, metrics.icon)
    icon:ClearAllPoints()
    if leftmost then icon:SetPoint("RIGHT", leftmost, "LEFT", -3, 0) else icon:SetPoint("RIGHT", anchor, "LEFT", -8, 0) end
    icon:Show()
    leftmost = icon
  end
  for index = shown + 1, #button.icons do button.icons[index]:Hide() end
  return leftmost
end

--------------------------------------------------------------------------------
-- Rows of the middle list
--------------------------------------------------------------------------------

local function makeRow(button)
  button.tag = W.Line(button)
  button.level = W.Line(button, nil, "RIGHT")
  button.right = W.Line(button, W.F.dim, "RIGHT")
  button.right:SetPoint("RIGHT", -4, 0)
  button.xp = W.Line(button, nil, "RIGHT")
  button.left = W.Line(button)
  button.fold = W.FoldIcon(button)
  button.mark = button:CreateTexture(nil, "ARTWORK")
  button.mark:SetPoint("TOPLEFT")
  button.mark:SetPoint("BOTTOMLEFT")
  button.mark:SetWidth(2)
  W.Solid(button.mark, W.C.accent)
  local treeButton = W.Button(button, "Tree", 44, function()
    if button.row and button.row.chain then A.tree(button.row.chain) end
  end, "Show this questline as a tree.", 20)
  treeButton:SetPoint("RIGHT", -4, 0)
  button.treeButton = treeButton
end

local FILL = {
  title = { 1, 0.82, 0, 0.12 }, header = W.C.header, section = W.C.section,
}

-- Widths of the right-hand columns of quest rows for a row width: one set
-- for every row, so the columns line up down the list. The quest name keeps
-- at least NAME_MIN; narrow rows drop the place column first, then the
-- reward icons.
local NAME_MIN = 150
local columnCache = {}
local function questColumns(rowWidth)
  local key = metrics.version .. ":" .. math.floor(rowWidth)
  local columns = columnCache[key]
  if columns then return columns end
  local gap = W.S(10)
  columns = {
    xp = W.S(66),
    icons = 3 * (metrics.icon + 3),
    place = math.max(W.S(110), math.min(W.S(340), math.floor(rowWidth * 0.30))),
  }
  local free = rowWidth - W.S(124) - 8 - W.S(NAME_MIN)
  local function need() return columns.xp + gap + columns.icons + gap + columns.place + gap end
  if free < need() then columns.place = 0 end
  if free < need() then columns.icons = 0 end
  columnCache = { [key] = columns }
  return columns
end

-- Places the fixed columns of a row for the current text size.
-- shift: how far the whole row is indented (quests under their quest giver).
local function fitRow(button, shift)
  if button.metrics == metrics.version and button.shift == shift then return end
  button.metrics, button.shift = metrics.version, shift
  button.tag:ClearAllPoints()
  button.tag:SetPoint("LEFT", W.S(10 + shift), 0)
  button.tag:SetWidth(metrics.tag)
  button.level:ClearAllPoints()
  button.level:SetPoint("LEFT", metrics.levelX + W.S(shift), 0)
  button.level:SetWidth(metrics.level)
end

local function drawRow(button, row, index)
  local kind = row.kind
  -- indent is in pixels at text size 1.
  local left, right, indent, fill, xp = "", row.right or "", 10, nil, ""
  local icons = EMPTY
  fitRow(button, kind == "quest" and row.indent or 0)
  button.tag:SetText("")
  button.level:SetText("")
  button.fold:Hide()
  local selected = row.id and row.id == state.selected and kind == "quest"
  if kind == "quest" then
    local quest = data.quests[row.id]
    if row.xp then
      local color = (row.status == "done" or row.status == "blocked") and W.T.faint or W.T.xp
      xp = U.Color(color, Q.XPText(row.xp))
    end
    if not row.right then row.right = Q.PlaceText(row.id, row.status, state.focusZone) end
    right = row.right
    icons = rewardIcons(row.id)
    button.tag:SetText(W.StatusTag(row.id, row.status))
    button.level:SetText(W.LevelText(quest.l))
    left = (row.step and U.Color(W.T.faint, row.step .. ". ") or "") .. W.QuestName(quest.n, row.status)
    if Q.HasEliteTarget(row.id) and row.status ~= "done" then left = left .. U.Color(W.T.warn, " (elite)") end
    indent = 112 + (row.indent or 0)
    if index % 2 == 0 then fill = W.C.stripe end
  elseif kind == "goal" then
    left = U.Color(W.T.gold, row.text)
    indent = 16
  elseif kind == "title" then
    left, fill = U.Color(W.T.gold, row.text), FILL.title
  elseif kind == "section" then
    left, fill = U.Color(W.T.accent, row.text), FILL.section
  elseif kind == "group" then
    left = row.source and W.SourceHeading(row.source) or U.Color(W.T.white, row.text)
  elseif kind == "header" then
    local complete = row.total and row.done == row.total
    left = complete and U.Color("ff80c080", row.text) or U.Color(W.T.gold, row.text)
    if row.key then
      -- Fold box like the quest log headers.
      local size = W.S(14)
      button.fold:SetFolded(row.collapsed)
      button.fold:SetSize(size, size)
      button.fold:ClearAllPoints()
      button.fold:SetPoint("LEFT", W.S(8), 0)
      button.fold:Show()
      indent = 28
    end
    local parts = {}
    if row.xpTotal then parts[#parts + 1] = U.Color(W.T.xp, Q.ChainXPText(row.xpLeft or 0, row.xpTotal)) end
    if row.partial then parts[#parts + 1] = U.Color(W.T.faint, "part") end
    if row.total then parts[#parts + 1] = row.done .. "/" .. row.total end
    if #parts > 0 then right = table.concat(parts, "   ") end
    fill = FILL.header
  else
    left = U.Color(W.T.dim, row.text)
  end

  local hasTree = kind == "header" and row.chain ~= nil
  if hasTree then button.treeButton:Show() else button.treeButton:Hide() end
  button.right:ClearAllPoints()
  button.right:SetPoint("RIGHT", hasTree and -((button.treeButton:GetWidth() or 44) + 10) or -8, 0)
  button.right:SetText(right)
  local rowWidth = button:GetWidth()
  rowWidth = type(rowWidth) == "number" and rowWidth > 0 and rowWidth or 600
  button.xp:ClearAllPoints()
  local nameEnd
  if kind == "quest" then
    -- Quest rows are a table: name | experience | reward icons | place.
    local columns = questColumns(rowWidth)
    button.right:SetJustifyH("LEFT")
    button.right:SetWidth(math.max(1, columns.place))
    if columns.place == 0 then button.right:SetText("") end
    placeIcons(button, columns.icons > 0 and icons or EMPTY, button.right)
    button.xp:SetWidth(columns.xp)
    button.xp:SetPoint("RIGHT", button.right, "LEFT", -(W.S(10) + columns.icons), 0)
    nameEnd = button.xp
  else
    -- Other rows: the right text may take up to half the row.
    button.right:SetJustifyH("RIGHT")
    local rightWidth = math.min(button.right:GetStringWidth() or 0, rowWidth * 0.5)
    button.right:SetWidth(rightWidth > 0 and rightWidth or 1)
    placeIcons(button, EMPTY, button.right)
    button.xp:SetWidth(1)
    button.xp:SetPoint("RIGHT", button.right, "LEFT", -10, 0)
    nameEnd = button.right
  end
  button.xp:SetText(xp)
  button.left:ClearAllPoints()
  button.left:SetPoint("LEFT", W.S(indent), 0)
  button.left:SetPoint("RIGHT", nameEnd, "LEFT", -10, 0)
  button.left:SetText(left)
  if selected then
    W.Solid(button.fill, W.C.selected)
    button.fill:Show()
    button.mark:Show()
  elseif fill then
    W.Solid(button.fill, fill)
    button.fill:Show()
    button.mark:Hide()
  else
    button.fill:Hide()
    button.mark:Hide()
  end
  local clickable = kind == "quest" or kind == "goal" or kind == "group"
    or (kind == "header" and (row.key ~= nil or row.chain ~= nil)) or row.chain ~= nil
  button:EnableMouse(clickable)
end

local function rowTooltip(button)
  local row = button.row
  if row.kind == "quest" then
    local id = row.id
    local quest = data.quests[id]
    local lines = { { Q.STATUS_TEXT[row.status], 0.8, 0.8, 0.8 } }
    local reason = Q.ReasonText(id)
    if reason then lines[#lines + 1] = reason end
    for _, line in ipairs(Q.PickupLines(id)) do lines[#lines + 1] = { line, 0.7, 0.7, 0.7, true } end
    lines[#lines + 1] = { "Click: details   Right-click: waypoint   Ctrl-click: tree   Shift-click: chat", 0.31, 0.76, 0.97 }
    W.Tip(button, "[" .. (quest.l or "?") .. "] " .. quest.n, lines)
  elseif row.kind == "group" and row.target then
    W.Tip(button, row.source and Q.SourceText(row.source, true) or row.text, { { "Click: set a waypoint", 0.31, 0.76, 0.97 } })
  elseif row.kind == "header" and row.chain then
    local lines = {}
    if row.partial then
      lines[1] = { "Part of a longer questline: only its steps for this place are listed. The tree shows all of it.", 0.8, 0.8, 0.8, true }
    end
    lines[#lines + 1] = { row.key and "Click: fold or unfold" or "Click: show the questline as a tree", 0.31, 0.76, 0.97 }
    W.Tip(button, row.text, lines)
  end
end

local function onRowClick(button, mouseButton)
  local row = button.row
  if row.kind == "quest" then
    if mouseButton ~= "RightButton" and W.LinkQuest(row.id) then return end
    if mouseButton == "RightButton" then
      A.waypoint(Q.Target(row.id, row.status, state.focusZone))
    elseif IsControlKeyDown and IsControlKeyDown() then
      local chain = Q.Position(row.id)
      if chain then A.tree(chain, row.id) else A.select(row.id) end
    else
      A.select(row.id)
    end
  elseif row.kind == "goal" then
    show("goal", { goal = row.goal })
  elseif row.kind == "group" then
    if row.target then A.waypoint(row.target) end
  elseif row.kind == "header" and row.key then
    local collapsed = W.DB().collapsed
    collapsed[row.key] = not collapsed[row.key] or nil
    refresh(false)
  elseif row.chain then
    A.tree(row.chain, row.id)
  end
end

--------------------------------------------------------------------------------
-- Views
--------------------------------------------------------------------------------

local function homeRows()
  local rows, ids = {}, {}
  local here = Q.PlayerSpot()
  local zone = here and here.zone

  local log = Q.LogEntries()
  local ready, active = {}, {}
  for _, entry in ipairs(log) do
    if entry.status == "ready" then ready[#ready + 1] = entry else active[#active + 1] = entry end
  end
  if #ready > 0 then
    rows[#rows + 1] = { kind = "section", text = "Ready to turn in", right = tostring(#ready) }
    for _, entry in ipairs(ready) do
      local right = entry.source and (entry.source.n .. ", " .. Q.SpotText(entry.spot)) or ""
      if entry.distance then right = right .. "  " .. U.Color(W.T.accent, Q.DistanceText(entry.distance)) end
      local xp, exact = Q.XP(entry.id, "ready")
      rows[#rows + 1] = { kind = "quest", id = entry.id, status = "ready", right = right, xp = xp, exact = exact }
      ids[#ids + 1] = entry.id
    end
  end

  local groups, total = Q.Recommend({ limit = 10, hideGrey = W.Setting("hideGrey"), here = here })
  rows[#rows + 1] = { kind = "section", text = "Pick up nearby",
    right = total > #groups and (#groups .. " of " .. total .. " places") or "" }
  if #groups == 0 then
    rows[#rows + 1] = { kind = "note", text = "Nothing to pick up near you at your level. Pick a zone (Browse button) or search." }
  end
  for _, group in ipairs(groups) do
    local where = Q.SpotText(group.spot)
    if group.distance then where = where .. "  " .. U.Color(W.T.accent, Q.DistanceText(group.distance)) end
    rows[#rows + 1] = { kind = "group", text = Q.SourceText(group.source), source = group.source, right = where,
      target = Q.TargetFor(group.spot, group.source.n) }
    for _, id in ipairs(group.quests) do
      local xp, exact = Q.XP(id, "available")
      rows[#rows + 1] = { kind = "quest", id = id, status = "available", right = "", xp = xp, exact = exact, indent = 18 }
      ids[#ids + 1] = id
    end
  end

  local chains = Q.ChainsInProgress(8)
  if #chains > 0 then
    rows[#rows + 1] = { kind = "section", text = "Continue your questlines" }
    for _, entry in ipairs(chains) do
      local chain = data.chains[entry.chain]
      local right = entry.done .. "/" .. entry.total
      if entry.next then
        right = "next: " .. data.quests[entry.next].n .. "   " .. right
      elseif entry.active then
        right = "in your log   " .. right
      end
      rows[#rows + 1] = { kind = "header", text = chain.n, chain = entry.chain, id = entry.next, right = right }
    end
  end

  if #active > 0 then
    rows[#rows + 1] = { kind = "section", text = "In progress", right = tostring(#active) }
    for _, entry in ipairs(active) do
      local right = entry.zone and Q.ZoneName(entry.zone) or ""
      local progress = Q.ProgressText(entry.id)
      if progress then right = U.Color(W.T.white, progress) .. "   " .. right end
      local xp, exact = Q.XP(entry.id, "active")
      rows[#rows + 1] = { kind = "quest", id = entry.id, status = "active", right = right, xp = xp, exact = exact }
      ids[#ids + 1] = entry.id
    end
  end
  state.focusZone = zone
  return rows, ids
end

local function logRows()
  local rows, ids = {}, {}
  local entries = Q.LogEntries()
  rows[1] = { kind = "title", text = "Quest log", right = #entries .. " quests" }
  for _, entry in ipairs(entries) do
    local right
    if entry.status == "ready" then
      right = "turn in: " .. (entry.source and (entry.source.n .. ", " .. Q.SpotText(entry.spot)) or "?")
      if entry.distance then right = right .. "  " .. U.Color(W.T.accent, Q.DistanceText(entry.distance)) end
    else
      right = entry.zone and Q.ZoneName(entry.zone) or ""
      local progress = Q.ProgressText(entry.id)
      if progress then right = U.Color(W.T.white, progress) .. "   " .. right end
    end
    local xp, exact = Q.XP(entry.id, entry.status)
    rows[#rows + 1] = { kind = "quest", id = entry.id, status = entry.status, right = right, xp = xp, exact = exact }
    ids[#ids + 1] = entry.id
  end
  if #entries == 0 then rows[#rows + 1] = { kind = "note", text = "Your quest log is empty." } end
  return rows, ids
end

local function navRows()
  local rows = Q.GoalRows(state.view == "search" and state.query or "")
  local collapsed, out, skipping = W.DB().navCollapsed, {}, false
  local here = currentGoal()
  for _, row in ipairs(rows) do
    if row.kind == "header" then
      skipping = collapsed[row.text] and true or false
      row.collapsed = skipping
      out[#out + 1] = row
    elseif not skipping then
      row.here = row.goal == here
      out[#out + 1] = row
    end
  end
  return out
end

local function makeNavRow(button)
  button.left = W.Line(button)
  button.right = W.Line(button, W.F.dim, "RIGHT")
  button.right:SetPoint("RIGHT", -6, 2)
  button.fold = W.FoldIcon(button)
  local back, front, set = W.Progress(button, 2)
  back:SetPoint("BOTTOMLEFT", 12, 3)
  front:SetPoint("BOTTOMLEFT", 12, 3)
  button.back, button.front, button.setProgress = back, front, set
end

local function drawNavRow(button, row)
  local header = row.kind == "header"
  button.left:ClearAllPoints()
  button.left:SetPoint("LEFT", header and W.S(28) or 12, header and 0 or 2)
  button.left:SetPoint("RIGHT", button.right, "LEFT", -6, 0)
  if header then
    local size = W.S(14)
    button.fold:SetFolded(row.collapsed)
    button.fold:SetSize(size, size)
    button.fold:ClearAllPoints()
    button.fold:SetPoint("LEFT", W.S(8), 0)
    button.fold:Show()
  else
    button.fold:Hide()
  end
  if header then
    button.left:SetText(U.Color(W.T.gold, row.text))
    button.right:SetText(U.Color(W.T.faint, tostring(row.count)))
    button.back:Hide()
    button.front:Hide()
    W.Solid(button.fill, W.C.header)
    button.fill:Show()
    return
  end
  local name = row.text
  if row.here then name = name .. U.Color(W.T.accent, "  *") end
  button.left:SetText(state.view == "goal" and state.goal == row.goal and U.Color(W.T.gold, name) or U.Color(W.T.white, name))
  local right = row.level and U.Color(W.T.dim, row.level) or ""
  if row.ready > 0 then right = U.Color(W.T.good, row.ready .. "!") .. "  " .. right
  elseif row.available > 0 then right = U.Color(W.T.accent, tostring(row.available)) .. "  " .. right end
  button.right:SetText(right)
  button.back:Show()
  local width = button:GetWidth()
  button.setProgress(row.done / math.max(1, row.total), (type(width) == "number" and width > 30 and width or 200) - 24)
  if state.view == "goal" and state.goal == row.goal then
    W.Solid(button.fill, W.C.selected)
    button.fill:Show()
  else
    button.fill:Hide()
  end
end

local function navTooltip(button)
  local row = button.row
  if row.kind ~= "goal" then return end
  local goal = data.goals[row.goal]
  W.Tip(button, goal.n, {
    row.level and ("Levels " .. row.level) or Q.KIND_TITLES[goal.kind],
    { row.done .. " of " .. row.total .. " quests done", 0.8, 0.8, 0.8 },
    { row.available .. " available now" .. (row.ready > 0 and (", " .. row.ready .. " ready to turn in") or ""), 0.31, 0.76, 0.97 },
  })
end

local function onNavClick(button)
  local row = button.row
  if row.kind == "header" then
    local collapsed = W.DB().navCollapsed
    collapsed[row.text] = not collapsed[row.text] or nil
    nav:SetRows(navRows(), true)
  elseif row.kind == "goal" then
    show("goal", { goal = row.goal })
  end
end

--------------------------------------------------------------------------------
-- Refresh
--------------------------------------------------------------------------------

local function setFooter(ids)
  local text, target = "", nil
  if ids and #ids > 0 then text, target = Q.NextStep(ids, state.focusZone) end
  footerTarget = target
  footer:SetText(target and (text .. U.Color(W.T.accent, "  (click for a waypoint)")) or text)
end

local VIEW_TITLES = { home = "Home", log = "Quest log", settings = "Settings" }

refresh = function(resetScroll)
  if not (frame and frame:IsShown()) then return end
  local settings = W.DB().settings
  toggles.done:SetOn(settings.hideDone)
  toggles.grey:SetOn(settings.hideGrey)
  for name, button in pairs(toggles.views) do button:SetOn(state.view == name) end
  nav:SetRows(navRows(), true)

  local rows, ids
  if state.view == "settings" then
    list.frame:Hide()
    tree:Hide()
    settingsView:Show()
    settingsView:Update()
    centerTitle:SetText(U.Color(W.T.gold, "Settings"))
    centerInfo:SetText(U.Color(W.T.dim, "saved for all your characters"))
  elseif state.view == "tree" and state.chain and data.chains[state.chain] then
    settingsView:Hide()
    list.frame:Hide()
    tree:Show()
    tree:Draw(state.chain, state.focus or state.selected, state.fresh)
    state.fresh = false
    centerTitle:SetText("")
    centerInfo:SetText("")
    ids = Q.ChainSteps(state.chain).list
  else
    if state.view == "tree" then state.view = "home" end
    settingsView:Hide()
    tree:Hide()
    list.frame:Show()
    local goal = state.view == "goal" and data.goals[state.goal or 0]
    state.focusZone = goal and goal.kind ~= "category" and goal.z or nil
    if state.view == "home" then
      rows, ids = homeRows()
    elseif state.view == "log" then
      rows, ids = logRows()
    elseif goal then
      rows, ids = Q.ChainRows({ goal = state.goal, hideDone = settings.hideDone, hideGrey = settings.hideGrey,
        collapsed = W.DB().collapsed })
    else
      rows, ids = Q.ChainRows({ query = state.query, hideDone = settings.hideDone, collapsed = W.DB().collapsed })
    end
    -- The middle header already names the goal or search.
    if rows and rows[1] and rows[1].kind == "title" and (goal or state.view == "search") then table.remove(rows, 1) end
    list:SetRows(rows, not resetScroll)
    if goal then
      local done, total, available, ready = Q.GoalCounts(goal)
      centerTitle:SetText(U.Color(W.T.gold, goal.n) .. (Q.LevelRange(goal) and U.Color(W.T.dim, "  levels " .. Q.LevelRange(goal)) or ""))
      centerInfo:SetText(("%d/%d done   %s available   %s"):format(done, total, U.Color(W.T.accent, tostring(available)),
        ready > 0 and U.Color(W.T.good, ready .. " ready to turn in") or ""))
    elseif state.view == "search" then
      centerTitle:SetText(U.Color(W.T.gold, "Search: ") .. state.query)
      centerInfo:SetText(U.Plural(#ids, "quest"))
    else
      centerTitle:SetText(U.Color(W.T.gold, VIEW_TITLES[state.view] or ""))
      local player = State.Player()
      centerInfo:SetText(state.view == "home" and U.Color(W.T.dim, "Level " .. State.Level()
        .. (player.faction and (player.faction == "A" and "  Alliance" or "  Horde") or "")) or "")
    end
  end
  setFooter(state.view ~= "settings" and ids or nil)
  Detail.Render(doc, state.selected, not resetScroll)
  if ns.Pins then ns.Pins.Refresh() end
end
Window.Refresh = refresh

-- State changes arrive in bursts; redraw once shortly after the first.
local pending = false
local function refreshSoon()
  if pending or not (frame and frame:IsShown()) then return end
  pending = true
  local function run()
    pending = false
    refresh(false)
  end
  if C_Timer and C_Timer.After then C_Timer.After(0.2, run) else run() end
end
State.Subscribe(function(kind)
  if kind == "progress" then
    -- Objective counts moved: the detail panel and the log lists show them.
    if not (frame and frame:IsShown()) then return end
    if state.view == "log" or state.view == "home" then
      refreshSoon()
    elseif state.selected and State.InLog(state.selected) then
      Detail.Render(doc, state.selected, true)
    end
    return
  end
  refreshSoon()
end)
U.On("ZONE_CHANGED_NEW_AREA", refreshSoon)

--------------------------------------------------------------------------------
-- Building the window
--------------------------------------------------------------------------------

local function savePlace()
  local db = W.DB()
  db.width, db.height = frame:GetWidth(), frame:GetHeight()
  local point, _, relativePoint, x, y = frame:GetPoint(1)
  if point then db.point = { point, relativePoint, x, y } end
end

local function clamp(value, low, high) return math.max(low, math.min(high, value)) end

local function makeSearch(parent)
  local ok, box = pcall(CreateFrame, "EditBox", "QuestwrightSearchBox", parent, "SearchBoxTemplate")
  local templated = ok and box
  if not templated then
    box = CreateFrame("EditBox", "QuestwrightSearchBox", parent)
    box:SetTextInsets(8, 8, 0, 0)
    W.Fill(box, { 0, 0, 0, 0.5 })
    W.Border(box)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  end
  box:SetAutoFocus(false)
  if box.SetFontObject then box:SetFontObject(W.F.edit) end
  box:HookScript("OnTextChanged", function(self)
    if state.ignoreSearch then return end
    local text = self:GetText() or ""
    cancelSearch()
    if text == state.query then return end
    local function run()
      searchTimer = nil
      if text == "" then
        if state.view == "search" then show("home") end
        return
      end
      if state.view ~= "search" then pushHistory() end
      state.view, state.query = "search", text
      refresh(true)
    end
    if C_Timer and C_Timer.NewTimer then searchTimer = C_Timer.NewTimer(0.18, run) else run() end
  end)
  box:HookScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return box
end

--------------------------------------------------------------------------------
-- Layout: pane widths, bars and row heights for the window size and text size
--------------------------------------------------------------------------------

local function number(value, fallback)
  return type(value) == "number" and value > 0 and value or fallback
end

--- Widths of the zone list (0 when hidden) and the quest panel for the
--- current window width. Saved widths are kept unless the middle would get
--- too narrow; then the quest panel gives way first, then the zone list.
function Window.PaneWidths()
  local db = W.DB()
  local total = number(frame and frame:GetWidth(), DEFAULT_WIDTH)
  local navWidth = db.navHidden and 0 or clamp(tonumber(db.navWidth) or W.S(NAV_DEFAULT), NAV_MIN, NAV_MAX)
  local detailWidth = clamp(tonumber(db.detailWidth) or math.floor(total * DETAIL_SHARE), DETAIL_MIN, DETAIL_MAX)
  local function spare() return total - 2 * W.EDGE - navWidth - detailWidth - W.S(CENTER_MIN) - 2 * SPLIT end
  if spare() < 0 then detailWidth = math.max(DETAIL_MIN, detailWidth + spare()) end
  if spare() < 0 and navWidth > 0 then navWidth = math.max(NAV_MIN, navWidth + spare()) end
  return navWidth, detailWidth
end

layout = function()
  if not frame then return end
  local edge = W.EDGE
  local barHeight = W.S(36)
  local top, bottom = BAR_TOP + barHeight + 4, W.S(28) + edge
  bar:SetHeight(barHeight)
  searchBox:SetHeight(W.S(24))
  local navWidth, detailWidth = Window.PaneWidths()

  navFrame:ClearAllPoints()
  navFrame:SetPoint("TOPLEFT", edge, -top)
  navFrame:SetPoint("BOTTOMLEFT", edge, bottom)
  if navWidth > 0 then
    navFrame:SetWidth(navWidth)
    navFrame:Show()
    navSplit:Show()
  else
    navFrame:Hide()
    navSplit:Hide()
  end
  toggles.nav:SetOn(navWidth > 0)

  detailFrame:ClearAllPoints()
  detailFrame:SetPoint("TOPRIGHT", -edge, -top)
  detailFrame:SetPoint("BOTTOMRIGHT", -edge, bottom)
  detailFrame:SetWidth(detailWidth)

  local gap = W.S(12)
  center:ClearAllPoints()
  center:SetPoint("TOPLEFT", frame, "TOPLEFT", edge + navWidth + gap, -(top + 8))
  center:SetPoint("BOTTOMRIGHT", detailFrame, "BOTTOMLEFT", -gap, 2)
  body:ClearAllPoints()
  body:SetPoint("TOPLEFT", 0, -W.S(30))
  body:SetPoint("BOTTOMRIGHT")

  -- Footer: version under the zone list, next step under the middle.
  local footerY = (bottom + edge) / 2 - 1
  versionText:ClearAllPoints()
  versionText:SetPoint("LEFT", frame, "BOTTOMLEFT", edge + 8, footerY)
  local versionWidth = number(versionText:GetStringWidth(), 90)
  footer:ClearAllPoints()
  footer:SetPoint("LEFT", frame, "BOTTOMLEFT", edge + math.max(navWidth + gap, versionWidth + 24), footerY)
  footer:SetPoint("RIGHT", frame, "BOTTOMRIGHT", -(edge + 24), footerY)

  measureRows()
  list:SetRowHeight(W.S(ROW_HEIGHT))
  nav:SetRowHeight(W.S(NAV_ROW_HEIGHT))
end
Window.Layout = function() layout() end

--- A drag handle on a pane edge. width() gives the pane's width now;
--- set(width or nil) saves a new width (nil: back to the default).
--- direction is 1 when dragging right makes the pane wider.
local function makeSplitter(width, set, direction)
  local split = CreateFrame("Button", nil, frame)
  split:SetWidth(SPLIT)
  split:SetFrameLevel((frame:GetFrameLevel() or 1) + 20)
  local glow = split:CreateTexture(nil, "HIGHLIGHT")
  glow:SetAllPoints()
  W.Solid(glow, W.C.accent, 0.35)
  split:RegisterForClicks("LeftButtonUp")
  local drag
  split:SetScript("OnMouseDown", function()
    if not GetCursorPosition then return end
    local x = GetCursorPosition()
    drag = { x = x, start = width(), scale = number(frame:GetEffectiveScale(), 1) }
  end)
  split:SetScript("OnUpdate", function()
    if not drag then return end
    local x = GetCursorPosition()
    set(drag.start + (x - drag.x) / drag.scale * direction)
    layout()
  end)
  split:SetScript("OnMouseUp", function() drag = nil end)
  split:SetScript("OnHide", function() drag = nil end)
  split:SetScript("OnDoubleClick", function()
    drag = nil
    set(nil)
    layout()
  end)
  split:SetScript("OnEnter", function(self)
    W.Tip(self, "Resize", { "Drag to make this panel wider or narrower.", "Double-click: default width." }, "ANCHOR_CURSOR")
  end)
  split:SetScript("OnLeave", W.HideTip)
  return split
end

--- The narrowest the window may be at the current text size: room for the
--- zone list and quest panel at their narrowest and a usable middle.
function Window.MinWidth()
  return math.max(MIN_WIDTH, 2 * W.EDGE + NAV_MIN + DETAIL_MIN + W.S(CENTER_MIN) + 2 * SPLIT + 2 * W.S(12))
end

--- Applies the minimum and maximum window size (the minimum grows with the
--- text size) and widens the window when it is now too narrow.
function Window.UpdateResizeBounds()
  local minWidth = Window.MinWidth()
  local maxWidth, maxHeight = Window.ScreenSize()
  if frame.SetResizeBounds then
    frame:SetResizeBounds(minWidth, MIN_HEIGHT, math.max(minWidth, maxWidth), math.max(MIN_HEIGHT, maxHeight))
  elseif frame.SetMinResize then
    frame:SetMinResize(minWidth, MIN_HEIGHT)
    if frame.SetMaxResize then frame:SetMaxResize(math.max(minWidth, maxWidth), math.max(MIN_HEIGHT, maxHeight)) end
  end
  local width = frame:GetWidth()
  if type(width) == "number" and width > 0 and width < minWidth then frame:SetWidth(minWidth) end
end

-- Room kept free around the window when it is fitted to the screen. The top
-- also keeps clear of the title badge, which sticks out above the frame.
local SCREEN_MARGIN, TITLE_ROOM = 8, 24

local function screen()
  local scale = number(frame and frame:GetScale(), 1)
  return number(UIParent:GetWidth(), MAX_WIDTH) / scale, number(UIParent:GetHeight(), MAX_HEIGHT) / scale
end

--- The largest the window may be: the screen at the window's own scale, less
--- a small margin and room for the title badge.
function Window.ScreenSize()
  local width, height = screen()
  return math.min(MAX_WIDTH, width - 2 * SCREEN_MARGIN), math.min(MAX_HEIGHT, height - TITLE_ROOM - SCREEN_MARGIN)
end

--- Shrinks the window to fit the screen and moves it back on screen.
function Window.FitToScreen()
  local maxWidth, maxHeight = Window.ScreenSize()
  local width, height = number(frame:GetWidth(), DEFAULT_WIDTH), number(frame:GetHeight(), DEFAULT_HEIGHT)
  if width > maxWidth or height > maxHeight then
    width = math.max(Window.MinWidth(), math.min(width, maxWidth))
    height = math.max(MIN_HEIGHT, math.min(height, maxHeight))
    frame:SetSize(width, height)
  end
  local left, top = frame:GetLeft(), frame:GetTop()
  if type(left) ~= "number" or type(top) ~= "number" then return end
  local screenWidth, screenHeight = screen()
  local x = math.max(0, math.min(left, screenWidth - width))
  local y = math.min(screenHeight - TITLE_ROOM, math.max(top, height))
  if x ~= left or y ~= top then
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
  end
end

--- Sets the text size (one of W.TEXT_SIZES) and redraws everything.
function Window.SetTextSize(value)
  local db = W.DB()
  db.textScale = clamp(value, W.TEXT_SIZES[1], W.TEXT_SIZES[#W.TEXT_SIZES])
  W.ApplyFonts()
  W.ResizeButtons()
  Window.UpdateResizeBounds()
  layout()
  doc.lastWidth = nil
  if settingsView:IsShown() then settingsView:Layout() end
  refresh(false)
end

--- One step larger (1) or smaller (-1) text.
function Window.StepTextSize(direction)
  local current, index = W.Scale(), 1
  for i, size in ipairs(W.TEXT_SIZES) do
    if math.abs(size - current) < math.abs(W.TEXT_SIZES[index] - current) then index = i end
  end
  index = clamp(index + direction, 1, #W.TEXT_SIZES)
  Window.SetTextSize(W.TEXT_SIZES[index])
end

local function toggleNav()
  local db = W.DB()
  db.navHidden = not db.navHidden or nil
  layout()
  if settingsView:IsShown() then settingsView:Update() end
end

local function paintTitle()
  titleText:SetText(U.Color(W.T.gold, "Questwright"))
  versionText:SetText(U.Color(W.T.faint, "Questwright " .. (Window.VERSION or "")))
end

--- Switches the color theme (a key of W.THEMES) and redraws.
function Window.SetTheme(name)
  W.ApplyTheme(name)
  paintTitle()
  if settingsView:IsShown() then settingsView:Layout() end
  refresh(false)
end

--- Scales the whole window (W.WINDOW_SCALE range).
function Window.SetWindowScale(value)
  local db = W.DB()
  db.windowScale = clamp(value, W.WINDOW_SCALE[1], W.WINDOW_SCALE[2])
  frame:SetScale(db.windowScale)
  if ns.Compact then ns.Compact.ApplyScale(db.windowScale) end
  -- Keep the whole window on screen at the new scale.
  Window.UpdateResizeBounds()
  Window.FitToScreen()
  savePlace()
end

--- Background opacity of the window (W.OPACITY range).
function Window.SetOpacity(value)
  local db = W.DB()
  db.opacity = clamp(value, W.OPACITY[1], W.OPACITY[2])
  W.ApplyTheme(db.theme)
end

-- Default size, place, panel widths and tree zoom.
local function resetWindow()
  local db = W.DB()
  db.width, db.height, db.point, db.zoom = nil, nil, nil, 1
  db.navWidth, db.detailWidth, db.navHidden = nil, nil, nil
  frame:ClearAllPoints()
  frame:SetPoint("CENTER")
  -- The default size, but never more than most of the screen, as on first open.
  local screenWidth, screenHeight = screen()
  frame:SetSize(math.max(Window.MinWidth(), math.min(DEFAULT_WIDTH, screenWidth * 0.85)),
    math.max(MIN_HEIGHT, math.min(DEFAULT_HEIGHT, screenHeight * 0.8)))
  Window.UpdateResizeBounds()
  Window.FitToScreen()
  layout()
end

local settingsActions = {
  setTheme = function(name) Window.SetTheme(name) end,
  setTextSize = function(value) Window.SetTextSize(value) end,
  setWindowScale = function(value) Window.SetWindowScale(value) end,
  setOpacity = function(value) Window.SetOpacity(value) end,
  setNav = function(shown)
    W.DB().navHidden = not shown or nil
    layout()
  end,
  resetPanels = function()
    local db = W.DB()
    db.navWidth, db.detailWidth = nil, nil
    layout()
  end,
  resetWindow = function()
    resetWindow()
    refresh(false)
  end,
  setDirection = function(direction) W.DB().treeDirection = direction end,
  changed = function() refresh(false) end,
}

-- build() is split in parts: WoW runs Lua 5.1, where one function may use
-- at most 60 upvalues (local variables of the enclosing file).
local function buildTitleBar(db)
  -- Title bar: drag to move.
  bar = CreateFrame("Frame", nil, frame)
  bar:SetPoint("TOPLEFT", W.EDGE, -BAR_TOP)
  bar:SetPoint("TOPRIGHT", -W.EDGE, -BAR_TOP)
  W.Fill(bar, W.C.bar)
  -- The bar and the window itself (title banner, border) drag the window.
  for _, handle in ipairs({ bar, frame }) do
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() frame:StartMoving() end)
    handle:SetScript("OnDragStop", function()
      frame:StopMovingOrSizing()
      savePlace()
    end)
  end
  W.CloseButton(frame, function() frame:Hide() end)
  local minimize = W.Button(frame, "_", 24, function() ns.Compact.Minimize(frame, "full") end,
    "Shrink to a flat bar. Click + on the bar to expand it again.", 20)
  minimize.tipTitle = "Minimize"
  minimize:SetPoint("TOPRIGHT", -36, -9)
  Window.minimizeButton = minimize
  local settingsButton = W.Button(bar, "Settings", 64, function()
    if state.view == "settings" then goBack() else show("settings") end
  end, "Theme, text size, window, tree, lists, tooltips and map pins.")
  settingsButton:SetPoint("RIGHT", -6, 0)
  local miniButton = W.Button(bar, "Mini", 44, function() ns.Compact.ShowMini() end,
    "Switch to the mini window: turn-ins, quests in progress and pickups nearby in a small panel.")
  miniButton.tipTitle = "Mini window"
  miniButton:SetPoint("RIGHT", settingsButton, "LEFT", -4, 0)
  local larger = W.Button(bar, "A+", 28, function() Window.StepTextSize(1) end, "Larger text.")
  larger:SetPoint("RIGHT", miniButton, "LEFT", -10, 0)
  local smaller = W.Button(bar, "A-", 28, function() Window.StepTextSize(-1) end, "Smaller text.")
  smaller:SetPoint("RIGHT", larger, "LEFT", -4, 0)
  toggles.grey = W.Button(bar, "Hide grey", 64, function()
    db.settings.hideGrey = not db.settings.hideGrey
    refresh(false)
  end, "Lit: quests far below your level are hidden in quest lists and nearby pickups.")
  toggles.grey:SetPoint("RIGHT", smaller, "LEFT", -10, 0)
  toggles.done = W.Button(bar, "Hide done", 64, function()
    db.settings.hideDone = not db.settings.hideDone
    refresh(false)
  end, "Lit: finished quests and questlines are hidden in quest lists and searches.")
  toggles.done:SetPoint("RIGHT", toggles.grey, "LEFT", -4, 0)

  toggles.nav = W.Button(bar, "Browse", 58, toggleNav,
    "Show or hide the browse list: zones, dungeons, raids, battlegrounds, and class, profession and event quests.")
  toggles.nav:SetPoint("LEFT", 6, 0)
  local back = W.Button(bar, "<", 26, goBack, "Go back to the previous view.")
  back.tipTitle = "Back"
  back:SetPoint("LEFT", toggles.nav, "RIGHT", 10, 0)
  toggles.views = {}
  toggles.views.home = W.Button(bar, "Home", 52, function() show("home") end, "What to do now: turn-ins, nearby pickups and questlines in progress.")
  toggles.views.home:SetPoint("LEFT", back, "RIGHT", 4, 0)
  toggles.views.log = W.Button(bar, "Log", 44, function() show("log") end, "Your quest log, ready quests first.")
  toggles.views.log:SetPoint("LEFT", toggles.views.home, "RIGHT", 4, 0)
  local hereButton = W.Button(bar, "Here", 46, goHere, "Quests of the zone or dungeon you are in.")
  hereButton:SetPoint("LEFT", toggles.views.log, "RIGHT", 4, 0)
  toggles.views.settings = settingsButton

  searchBox = makeSearch(bar)
  searchBox:SetPoint("LEFT", hereButton, "RIGHT", 14, 0)
  searchBox:SetPoint("RIGHT", toggles.done, "LEFT", -14, 0)
end

local function buildPanes(db)
  -- Left: goals.
  navFrame = CreateFrame("Frame", nil, frame)
  W.Panel(navFrame)
  nav = W.List(navFrame, { rowHeight = W.S(NAV_ROW_HEIGHT), make = makeNavRow, draw = drawNavRow,
    onClick = onNavClick, onEnter = navTooltip, onLeave = W.HideTip })
  nav.frame:SetPoint("TOPLEFT", 4, -6)
  nav.frame:SetPoint("BOTTOMRIGHT", -4, 6)

  -- Right: quest details.
  detailFrame = CreateFrame("Frame", nil, frame)
  W.Panel(detailFrame)
  doc = W.Doc(detailFrame)
  doc.scroll:SetPoint("TOPLEFT", 16, -14)
  doc.scroll:SetPoint("BOTTOMRIGHT", -24, 10)
  doc.redraw = function() if frame:IsShown() then Detail.Render(doc, state.selected, true) end end

  -- Drag handles on the inner edges of both panels.
  navSplit = makeSplitter(function() return number(navFrame:GetWidth(), W.S(NAV_DEFAULT)) end, function(width)
    db.navWidth = width and clamp(math.floor(width + 0.5), NAV_MIN, NAV_MAX) or nil
  end, 1)
  navSplit:SetPoint("TOPLEFT", navFrame, "TOPRIGHT", -SPLIT / 2, 0)
  navSplit:SetPoint("BOTTOMLEFT", navFrame, "BOTTOMRIGHT", -SPLIT / 2, 0)
  detailSplit = makeSplitter(function() return number(detailFrame:GetWidth(), DETAIL_MIN) end, function(width)
    db.detailWidth = width and clamp(math.floor(width + 0.5), DETAIL_MIN, DETAIL_MAX) or nil
  end, -1)
  detailSplit:SetPoint("TOPRIGHT", detailFrame, "TOPLEFT", SPLIT / 2, 0)
  detailSplit:SetPoint("BOTTOMRIGHT", detailFrame, "BOTTOMLEFT", SPLIT / 2, 0)

  -- Middle: list or tree.
  center = CreateFrame("Frame", nil, frame)
  centerInfo = W.Text(center, W.F.dim, "RIGHT")
  centerInfo:SetPoint("TOPRIGHT", -4, -4)
  centerInfo:SetWordWrap(false)
  centerTitle = W.Text(center, W.F.header)
  centerTitle:SetPoint("TOPLEFT", 4, -2)
  centerTitle:SetPoint("RIGHT", centerInfo, "LEFT", -12, 0)
  centerTitle:SetWordWrap(false)
  body = CreateFrame("Frame", nil, center)
  list = W.List(body, { rowHeight = W.S(ROW_HEIGHT), make = makeRow, draw = drawRow, onClick = onRowClick,
    onEnter = rowTooltip, onLeave = W.HideTip })
  list.frame:SetAllPoints(body)
  tree = Tree.Create(center)
  settingsView = ns.Settings.Create(body, settingsActions)

  -- Footer: where to go next.
  footer = W.Text(frame, W.F.body)
  footer:SetWordWrap(false)
  local footerButton = CreateFrame("Button", nil, frame)
  footerButton:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 4)
  footerButton:SetPoint("BOTTOMRIGHT", footer, "BOTTOMRIGHT", 0, -4)
  footerButton:SetScript("OnClick", function()
    if footerTarget then A.waypoint(Q.Target(footerTarget, nil, state.focusZone)) end
  end)
  versionText = W.Text(frame, W.F.dim)
  paintTitle()
end

local function build()
  local db = W.DB()
  W.EnsureStyle()
  measureRows()
  frame = CreateFrame("Frame", "QuestwrightFrame", UIParent)
  frame:SetScale(db.windowScale)
  -- First open: the default size, but never more than most of the screen.
  local screenWidth = number(UIParent:GetWidth(), MAX_WIDTH)
  local screenHeight = number(UIParent:GetHeight(), MAX_HEIGHT)
  frame:SetSize(clamp(tonumber(db.width) or math.min(DEFAULT_WIDTH, screenWidth * 0.85), Window.MinWidth(), MAX_WIDTH),
    clamp(tonumber(db.height) or math.min(DEFAULT_HEIGHT, screenHeight * 0.8), MIN_HEIGHT, MAX_HEIGHT))
  if type(db.point) == "table" and db.point[1] then
    frame:SetPoint(db.point[1], UIParent, db.point[2] or db.point[1], db.point[3] or 0, db.point[4] or 0)
  else
    frame:SetPoint("CENTER")
  end
  Window.FitToScreen()
  frame:SetFrameStrata("HIGH")
  frame:SetToplevel(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:SetClampedToScreen(true)
  frame:Hide()
  tinsert(UISpecialFrames, "QuestwrightFrame") -- Escape closes the window
  titleText = W.Chrome(frame)

  if frame.SetResizable then frame:SetResizable(true) end
  Window.UpdateResizeBounds()
  -- The grip keeps the window on screen after every resize.
  local grip = W.SizeGrip(frame, function()
    Window.FitToScreen()
    savePlace()
  end)
  grip:SetPoint("BOTTOMRIGHT", -7, 7)
  grip:SetFrameLevel((frame:GetFrameLevel() or 1) + 20)
  Window.resizeGrip = grip

  buildTitleBar(db)
  buildPanes(db)

  layout()

  frame:SetScript("OnShow", function()
    if ns.Compact then ns.Compact.FullShown() end
    refresh(true)
  end)
  -- HookScript: the window border (a backdrop) also listens for size changes.
  frame:HookScript("OnSizeChanged", function()
    if frame:IsShown() then
      layout()
      list:Render()
      nav:Render()
    end
  end)

  -- Distances on the home view follow the player.
  local elapsed, lastSpot = 0, nil
  frame:SetScript("OnUpdate", function(_, delta)
    elapsed = elapsed + (delta or 0)
    if elapsed < 3 or state.view ~= "home" then return end
    elapsed = 0
    local spot = Q.PlayerSpot()
    if lastSpot and spot and lastSpot.map == spot.map then
      -- No position (inside instances): nothing to update until the map changes.
      if not (spot.x and lastSpot.x) then return end
      if math.abs(spot.x - lastSpot.x) + math.abs(spot.y - lastSpot.y) < 1.5 then return end
    elseif not spot and not lastSpot then
      return
    end
    lastSpot = spot
    refresh(false)
  end)

  local last = db.last
  if type(last) == "table" and (last.view == "goal" and data.goals[last.goal or 0] or last.view == "log") then
    state.view, state.goal = last.view, last.goal
  end
end

--------------------------------------------------------------------------------
-- Opening
--------------------------------------------------------------------------------

-- The version comes from the .toc, so there is one place to change it.
do
  local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or U.Global("GetAddOnMetadata")
  local ok, version = pcall(getMetadata or error, "Questwright", "Version")
  Window.VERSION = ok and version or ""
end

function Window.Frame() return frame end
function Window.List() return list end
function Window.Nav() return nav end
function Window.Doc() return doc end
function Window.TreeView() return tree end
function Window.SettingsView() return settingsView end
function Window.Splitters() return navSplit, detailSplit end
function Window.Panes() return navFrame, detailFrame end
Window.QuestColumns = function(rowWidth) return questColumns(rowWidth) end

--- Opens the window on one quest: its details, and its questline.
function Window.ShowQuest(id)
  if not data.quests[id] then return false end
  if not frame then build() end
  state.selected = id
  local chain = Q.Position(id)
  if chain then
    pushHistory()
    state.view, state.chain, state.focus, state.fresh = "tree", chain, id, true
  end
  -- Showing the window draws it; draw here only when it was already open.
  if frame:IsShown() then refresh(true) else frame:Show() end
  return true
end

--- Prints what the map and minimap pins are doing, for when none show.
function Window.PinReport()
  local Pins, settings = ns.Pins, W.DB().settings
  local function onOff(key) return settings[key] and "on" or "off" end
  U.Print(("settings: givers %s, quest log %s, selected quest %s, minimap %s"):format(
    onOff("pinsAvailable"), onOff("pinsLog"), onOff("pinsFocus"), onOff("minimapPins")))
  if not Pins then return U.Print("map pins are not loaded.") end
  local status = Pins.status
  U.Print("world map layer: " .. (status.registered and "added" or "not added (this client has no map canvas)"))
  if status.map then
    U.Print(("last world map drawn: map %d, %d pins"):format(status.map, status.drawn))
  else
    U.Print("the world map has not been opened since the last reload.")
  end
  if status.error then U.Print("last map error: " .. status.error) end
  local map = State.api.playerPosition()
  if map then
    local ok, pins = pcall(Pins.Collect, map)
    U.Print(ok and ("pins for where you are (map " .. map .. "): " .. #pins) or ("pins for where you are failed: " .. tostring(pins)))
  else
    U.Print("no map position here (inside an instance?): no pins.")
  end
  if ns.MinimapPins then U.Print("minimap pins shown now: " .. #ns.MinimapPins.Shown()) end
end

local HELP = {
  "/qwr - open or close the window",
  "/qwr <text> - search quests, NPCs, items and places",
  "/qwr here - quests for the zone or dungeon you are in",
  "/qwr home - what to do now",
  "/qwr log - your quest log",
  "/qwr mini - the mini window (the minimap button: Shift-click)",
  "/qwr settings - theme, text size, lists, tooltips and map pins",
  "/qwr reset - default window size, place, panel widths and tree zoom",
  "/qwr pins - why map or minimap pins are (not) showing",
  "In the game's quest log: Alt-click a quest to open it here.",
}

-- Other words players type for the settings.
local SETTINGS_WORDS = { settings = true, options = true, config = true, setup = true }

--- Opens the window on a view, drawing it once.
local function open(view, fields)
  if frame:IsShown() then return show(view, fields) end
  if view ~= "search" and state.query ~= "" and searchBox then
    cancelSearch()
    state.query = ""
    searchBox:SetText("")
  end
  state.view = view
  for key, value in pairs(fields or EMPTY) do state[key] = value end
  frame:Show() -- OnShow draws it
end

--- Opens or closes Questwright. command: "" toggles whichever view was open
--- last (full window, mini window or flat bar); "full" and "mini" open that
--- view; anything else is a slash command. anchor: a frame whose top left
--- corner the full window opens at (the flat bar it is expanded from).
function Window.Toggle(command, anchor)
  if not frame then build() end
  local Compact = ns.Compact
  command = command or ""
  local word = command:lower()
  if word == "help" then
    for _, line in ipairs(HELP) do U.Print(line) end
  elseif word == "pins" then
    Window.PinReport()
  elseif word == "here" then
    local goal = currentGoal()
    if goal then open("goal", { goal = goal }) else goHere() end
  elseif word == "mini" then
    Compact.ShowMini()
  elseif word == "full" then
    local left, top = anchor and anchor:GetLeft(), anchor and anchor:GetTop()
    Compact.HideAll()
    if type(left) == "number" and type(top) == "number" then
      frame:ClearAllPoints()
      frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
      Window.FitToScreen()
      savePlace()
    end
    frame:Show()
  elseif word == "log" or word == "home" then
    open(word)
  elseif SETTINGS_WORDS[word] then
    open("settings")
  elseif command == "reset" then
    resetWindow()
    frame:Show()
    refresh(true)
  elseif command ~= "" then
    frame:Show()
    searchBox:SetText(command)
  elseif frame:IsShown() or Compact.Shown() then
    frame:Hide()
    Compact.HideAll()
  elseif not Compact.Restore() then
    frame:Show()
  end
end

-- A new resolution or UI scale changes how much of the window fits.
local function screenChanged()
  if not frame then return end
  Window.UpdateResizeBounds()
  Window.FitToScreen()
  savePlace()
end
U.On("DISPLAY_SIZE_CHANGED", screenChanged)
U.On("UI_SCALE_CHANGED", screenChanged)

-- One line on the very first login, so new players know how to open it,
-- and one line once after an update that adds something to find.
local NEWS = "1.0.3"
U.On("PLAYER_LOGIN", function()
  local db = W.DB()
  if not db.welcomed then
    db.welcomed, db.news = true, NEWS
    U.Print("Type /qwr or click the book on the minimap to open Questwright. /qwr mini opens a small window to keep up"
      .. " while you play; /qwr help lists the commands. Alt-click a quest in your quest log to open it here.")
    return
  end
  if db.news ~= NEWS then
    db.news = NEWS
    U.Print("New in " .. NEWS .. ": exact quest experience with questline totals, every reward on hover,"
      .. " and corrected dungeon and zone levels and dungeon entrances.")
  end
end)

SLASH_QUESTWRIGHT1 = "/qwr"
SLASH_QUESTWRIGHT2 = "/questwright"
SlashCmdList["QUESTWRIGHT"] = function(message)
  Window.Toggle(message and message:gsub("^%s+", ""):gsub("%s+$", "") or "")
end

-- Minimap addon menu and key binding.
function Questwright_OnAddonCompartmentClick() Window.Toggle("") end
function Questwright_Toggle() Window.Toggle("") end
BINDING_HEADER_QUESTWRIGHT = "Questwright"
BINDING_NAME_QUESTWRIGHT_TOGGLE = "Open or close Questwright"
