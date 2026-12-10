-- The quest detail panel: everything known about one quest, with links to
-- set waypoints, jump to related quests and open the chain tree.
local _, ns = ...
local U, Q, W, State, data = ns.U, ns.Q, ns.W, ns.State, ns.data
local EMPTY = U.EMPTY

local Detail = {}
ns.Detail = Detail

-- Window actions, filled in by Window.lua: select(id), tree(chain, id),
-- waypoint(target), map(id).
ns.A = ns.A or {}
local A = ns.A

local CHAIN_WINDOW = 14 -- chain steps listed around the selected quest

local function check(ok)
  return ok and U.Color(W.T.good, "+") or U.Color(W.T.bad, "x")
end

local function statusLine(id)
  local status = Q.Status(id)
  local info = W.STATUS[status]
  local text = U.Color(info.color, Q.STATUS_TEXT[status])
  local reason = Q.ReasonText(id)
  if reason then text = text .. U.Color(W.T.dim, " - " .. reason) end
  return text
end

-- Where a spawn list is, as text: "Elwynn Forest (48.9, 41.6), 120 yd",
-- and the waypoint for it. Uses the nearest point when the player is on
-- the same map.
local function whereOf(spawns, here, title)
  local spot, distance = Q.Nearest(spawns, here)
  spot = spot or Q.SpotOf(spawns)
  if not spot then return nil end
  local text = Q.SpotText(spot)
  if distance then text = text .. U.Color(W.T.accent, "  " .. Q.DistanceText(distance)) end
  -- Other zones with spawns (several NPCs can share one zone).
  local zones, others = { [spot.zone] = true }, 0
  for _, entry in ipairs(spawns) do
    if not zones[entry[1]] then
      zones[entry[1]], others = true, others + 1
    end
  end
  if others > 0 then text = text .. U.Color(W.T.faint, "  +" .. U.Plural(others, "other zone")) end
  return text, Q.TargetFor(spot, title), spot
end

local function waypointTip(target)
  return function()
    if not target then return nil end
    return target.title, { { "Click: set a waypoint", 0.31, 0.76, 0.97 } }
  end
end

-- Nil without a target, so a line with no known place is not drawn as a link.
local function setWaypoint(target)
  if not target then return nil end
  return function() A.waypoint(target) end
end

local function questLink(doc, id, prefix, indent)
  local quest = data.quests[id]
  local status = Q.Status(id)
  local text = (prefix or "") .. W.StatusTag(id, status) .. " " .. W.LevelText(quest.l) .. " "
    .. W.QuestName(quest.n, status)
  doc:Link(text, function() A.select(id) end, function()
    local lines = { { Q.STATUS_TEXT[status], 0.8, 0.8, 0.8 } }
    local reason = Q.ReasonText(id)
    if reason then lines[#lines + 1] = reason end
    lines[#lines + 1] = { "Click: show this quest", 0.31, 0.76, 0.97 }
    return quest.n, lines
  end, indent)
end

-- "4/10" from a live objective, or "done".
local function countText(live)
  if live.finished then return U.Color(W.T.good, "done") end
  if live.need and live.need > 0 then return U.Color(W.T.white, (live.have or 0) .. "/" .. live.need) end
  return U.Color(W.T.dim, "not yet")
end

local function addObjectives(doc, id, here)
  local quest = data.quests[id]
  local objectives, extra = Q.Progress(id)
  if #objectives == 0 and #extra == 0 and not quest.o then return end
  local progress = Q.ProgressText(id)
  doc:Heading("Objectives" .. (progress and ("  " .. progress) or ""))
  if quest.o then doc:Text(quest.o, W.F.body, 0, 6) end
  for _, objective in ipairs(objectives) do
    local live = objective.live
    local finished = live and live.finished
    local label = (finished and U.Color(W.T.good, "+ ") or "") .. objective.verb .. " "
      .. U.Color(finished and W.T.dim or W.T.gold, objective.text)
    if live then label = label .. "  " .. countText(live) end
    if not finished then
      if objective.level then label = label .. U.Color(W.T.dim, "  lvl " .. objective.level) end
      if objective.elite then label = label .. U.Color(W.T.warn, " elite") end
      if objective.where then label = label .. U.Color(W.T.dim, "  (" .. objective.where .. ")") end
    end
    local where, target
    if objective.kind ~= "rep" and not finished then where, target = whereOf(objective.spawns, here, objective.text) end
    local text = label .. (where and ("\n   " .. U.Color(W.T.dim, where)) or "")
    doc:Link(text, setWaypoint(target), waypointTip(target), 6)
  end
  for _, line in ipairs(extra) do
    local color = line.finished and W.T.good or W.T.white
    doc:Text(U.Color(color, (line.finished and "+ " or "- ") .. line.text), W.F.body, 6)
  end
end

local function addPlaces(doc, id, here)
  local sources = Q.Sources(id)
  if #sources > 0 then
    doc:Heading(#sources > 1 and "Start (any of these)" or "Start")
    for _, source in ipairs(sources) do
      local where, target = whereOf(source.spawns, here, source.n)
      local name = Q.SourceText(source, true)
      if source.sub then name = name .. U.Color(W.T.dim, " <" .. source.sub .. ">") end
      doc:Link(name .. (where and ("\n   " .. U.Color(W.T.dim, where)) or ""), setWaypoint(target), waypointTip(target), 6)
    end
  end
  local quest = data.quests[id]
  if quest.gi and data.items[quest.gi] then
    doc:Text(U.Color(W.T.dim, "You are given: ") .. data.items[quest.gi].n, W.F.body, 6)
  end
  local ender = Q.Ender(id)
  if ender then
    doc:Heading("Turn in")
    local where, target = whereOf(ender.spawns, here, ender.n)
    local name = ender.n .. (ender.sub and U.Color(W.T.dim, " <" .. ender.sub .. ">") or "")
    doc:Link(name .. (where and ("\n   " .. U.Color(W.T.dim, where)) or ""), setWaypoint(target), waypointTip(target), 6)
  end
end

local function addRequirements(doc, id)
  local quest, player, lines = data.quests[id], State.Player(), {}
  local level = State.Level()
  if quest.r and quest.r > 1 then
    lines[#lines + 1] = check(level >= quest.r) .. " Level " .. quest.r
  end
  if quest.ml then lines[#lines + 1] = check(level <= quest.ml) .. " Up to level " .. quest.ml end
  if quest.c then
    local names = {}
    for bit, name in pairs(Q.CLASS_NAMES) do
      if U.HasBit(quest.c, bit) then names[#names + 1] = name end
    end
    table.sort(names)
    lines[#lines + 1] = check(not player.class or U.HasBit(quest.c, player.class)) .. " Class: " .. table.concat(names, ", ")
  end
  if quest.sk then
    local rank = State.Skill(quest.sk[1])
    local name = Q.SKILL_NAMES[quest.sk[1]] or "Profession"
    lines[#lines + 1] = (rank and check(rank >= quest.sk[2]) or U.Color(W.T.dim, "?")) .. " " .. name .. " " .. quest.sk[2]
      .. (rank and U.Color(W.T.dim, " (you: " .. rank .. ")") or "")
  end
  if quest.mr then
    local value = State.Reputation(quest.mr[1])
    lines[#lines + 1] = (value and check(value >= quest.mr[2]) or U.Color(W.T.dim, "?")) .. " "
      .. Q.StandingText(quest.mr[2]) .. " with " .. Q.FactionName(quest.mr[1])
  end
  if quest.xr then
    lines[#lines + 1] = U.Color(W.T.dim, "-") .. " Below " .. Q.StandingText(quest.xr[2]) .. " with " .. Q.FactionName(quest.xr[1])
  end
  local pre = {}
  for _, other in ipairs(quest.all or EMPTY) do pre[#pre + 1] = { other, "all" } end
  for _, other in ipairs(quest.any or EMPTY) do pre[#pre + 1] = { other, #quest.any > 1 and "any" or "all" } end
  if quest.par then pre[#pre + 1] = { quest.par, "parent" } end
  local anything = #lines > 0
  for _, entry in ipairs(pre) do anything = anything or Q.IsVisible(entry[1]) end
  for _, other in ipairs(quest.ex or EMPTY) do anything = anything or Q.IsVisible(other) end
  if not anything then return end
  doc:Heading("Requirements")
  for _, line in ipairs(lines) do doc:Text(line, W.F.body, 6) end
  local anyShown = false
  for _, entry in ipairs(pre) do
    if Q.IsVisible(entry[1]) then
      local prefix = ""
      if entry[2] == "any" then
        prefix = anyShown and U.Color(W.T.dim, "or ") or U.Color(W.T.dim, "one of: ")
        anyShown = true
      elseif entry[2] == "parent" then
        prefix = U.Color(W.T.dim, "while in log: ")
      end
      questLink(doc, entry[1], prefix, 6)
    end
  end
  for _, other in ipairs(quest.ex or EMPTY) do
    if Q.IsVisible(other) then questLink(doc, other, U.Color(W.T.warn, "not with: "), 6) end
  end
end

local function addRewards(doc, id)
  local rewards = Q.Rewards(id)
  local hasItems = #rewards.items > 0 or #rewards.choices > 0
  if not (rewards.xp or rewards.money or hasItems or #rewards.reputation > 0) then return end
  doc:Heading("Rewards")
  local top = {}
  if rewards.xp then top[#top + 1] = U.Color(W.T.xp, Q.XPText(rewards.xp)) end
  if rewards.money then top[#top + 1] = W.Money(rewards.money) end
  if #top > 0 then doc:Text(table.concat(top, "    "), W.F.body, 6) end
  local icons = {}
  local note = rewards.choiceUnknown and "Quest reward (may be a choice)" or "Quest reward"
  for _, item in ipairs(rewards.items) do
    icons[#icons + 1] = { id = item.id, icon = item.icon, count = item.count, note = note }
  end
  if #icons > 0 then
    if rewards.live then doc:Text(U.Color(W.T.dim, "You receive:"), W.F.body, 6) end
    doc:Icons(icons)
  end
  if #rewards.choices > 0 then
    doc:Text(U.Color(W.T.dim, "Choose one:"), W.F.body, 6)
    local choices = {}
    for _, item in ipairs(rewards.choices) do
      choices[#choices + 1] = { id = item.id, icon = item.icon, count = item.count, note = "Quest reward: choose one" }
    end
    doc:Icons(choices)
  end
  for _, rep in ipairs(rewards.reputation) do
    local sign = rep.value >= 0 and "+" or ""
    doc:Text(U.Color(rep.value >= 0 and W.T.good or W.T.bad, sign .. rep.value) .. " " .. rep.name, W.F.body, 6)
  end
end

local function addChain(doc, id)
  local chainIndex, step, total, nextIds = Q.Position(id)
  local _, elsewhere = Q.Unlocks(id)
  local breadcrumb = data.quests[id].bc
  if not chainIndex and #elsewhere == 0 and not (breadcrumb and Q.IsVisible(breadcrumb)) then return end
  doc:Heading("Questline")
  if chainIndex then
    local chain = data.chains[chainIndex]
    local done = 0
    local steps = Q.ChainSteps(chainIndex).list
    for _, other in ipairs(steps) do
      if Q.Status(other) == "done" then done = done + 1 end
    end
    local xpLeft, xpTotal = Q.ChainXP(steps)
    local summary = step and ("Step %d of %d - %d done"):format(step, total, done)
      or ("%d steps - %d done"):format(total, done)
    if xpTotal > 0 then summary = summary .. "  " .. U.Color(W.T.xp, Q.ChainXPText(xpLeft, xpTotal)) end
    doc:Link(U.Color(W.T.gold, chain.n) .. "\n" .. U.Color(W.T.dim, summary), function() A.tree(chainIndex, id) end,
      function() return chain.n, { { "Click: show the whole questline as a tree", 0.31, 0.76, 0.97 } } end)
    local first = math.max(1, math.min((step or 1) - math.floor(CHAIN_WINDOW / 2), #steps - CHAIN_WINDOW + 1))
    local last = math.min(#steps, first + CHAIN_WINDOW - 1)
    if first > 1 then doc:Text(U.Color(W.T.faint, "   ... " .. (first - 1) .. " earlier"), W.F.body, 6) end
    for index = first, last do
      local other = steps[index]
      local marker = other == id and U.Color(W.T.gold, "> ") or "   "
      questLink(doc, other, marker .. U.Color(W.T.faint, index .. ". "), 0)
    end
    if last < #steps then doc:Text(U.Color(W.T.faint, "   ... " .. (#steps - last) .. " more"), W.F.body, 6) end
    if nextIds and #nextIds > 0 and Q.Status(id) ~= "done" then
      local names = {}
      for _, other in ipairs(nextIds) do names[#names + 1] = data.quests[other].n end
      doc:Text(U.Color(W.T.dim, "Leads to: ") .. table.concat(names, ", "), W.F.body, 6)
    end
  end
  local breadcrumb = data.quests[id].bc
  if breadcrumb and Q.IsVisible(breadcrumb) then
    questLink(doc, breadcrumb, U.Color(W.T.dim, "Breadcrumb to: "), 6)
  end
  if #elsewhere > 0 then
    doc:Text(U.Color(W.T.dim, "Also unlocks, in other questlines:"), W.F.body, 0)
    for index, other in ipairs(elsewhere) do
      if index > 6 then
        doc:Text(U.Color(W.T.faint, "   +" .. (#elsewhere - 6) .. " more"), W.F.body, 6)
        break
      end
      questLink(doc, other, "", 6)
    end
  end
end

--- Draws quest id into doc.
function Detail.Render(doc, id, keepScroll)
  doc:Begin(keepScroll)
  local quest = id and data.quests[id]
  if not quest then
    doc:Text(U.Color(W.T.gold, "Questwright"), W.F.header)
    doc:Text(U.Color(W.T.dim, "Click a quest to see what it asks for, where to go, what it needs and what it gives."), W.F.body, 0, 10)
    doc:Text(U.Color(W.T.dim, "Right-click a quest: waypoint.  Ctrl-click: questline tree."), W.F.body, 0, 6)
    doc:Text(U.Color(W.T.dim, "In the game's quest log, Alt-click a quest to open it here. Type /qwr help for commands."), W.F.body)
    doc:Finish()
    return
  end
  local here = Q.PlayerSpot()
  doc:Text(W.LevelText(quest.l) .. "  " .. U.Color(Q.DifficultyColor(id) or W.T.gold, quest.n), W.F.header, 0, 2)
  local tags = Q.Tags(id)
  local meta = {}
  if quest.r then meta[#meta + 1] = "needs level " .. quest.r end
  if quest.z and Q.ZoneName(quest.z) then meta[#meta + 1] = Q.ZoneName(quest.z) end
  for _, tag in ipairs(tags) do meta[#meta + 1] = U.Color(W.T.warn, tag) end
  if #meta > 0 then doc:Text(U.Color(W.T.dim, table.concat(meta, "  -  ")), W.F.body) end
  doc:Text(statusLine(id), W.F.body, 0, 6)

  local status = Q.Status(id)
  local target = Q.Target(id, status)
  local buttons = {}
  if target then buttons[#buttons + 1] = { "Waypoint", function() A.waypoint(target) end } end
  if W.Setting("pinsFocus") then buttons[#buttons + 1] = { "Show on map", function() A.map(id) end } end
  local chainIndex = Q.Position(id)
  if chainIndex then buttons[#buttons + 1] = { "Tree", function() A.tree(chainIndex, id) end } end
  doc:Buttons(buttons)

  addObjectives(doc, id, here)
  addPlaces(doc, id, here)
  addRequirements(doc, id)
  addRewards(doc, id)
  addChain(doc, id)
  doc:Gap(4)
  doc:Text(U.Color(W.T.faint, "Quest " .. id), W.F.dim)
  doc:Finish()
end
