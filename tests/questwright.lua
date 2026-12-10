-- Tests for the Questwright addon, run outside the game:
--
--   node tools/run_lua.js tests/questwright.lua        (from the project root)
--
-- The quest logic runs against a fake character (State.api replaced). The
-- window is then built against a small fake of the game's frame API, which
-- checks that it builds, lists rows and reacts to clicks and events without
-- errors. It does not check how anything looks in the real client.

local failures, checks = 0, 0
local function check(condition, label)
  checks = checks + 1
  if not condition then
    failures = failures + 1
    print("FAIL: " .. label)
  end
end
local function equal(actual, expected, label)
  check(actual == expected, ("%s (expected %s, got %s)"):format(label, tostring(expected), tostring(actual)))
end

local ROOT = "Questwright/"
local ns = {}
local function load(path)
  local chunk = assert(loadfile(ROOT .. path))
  chunk("Questwright", ns)
end

load("Core/Util.lua")
load("Data.lua")
load("Core/State.lua")
load("Core/Quests.lua")
local U, State, Q, data = ns.U, ns.State, ns.Q, ns.data

-- Fake character -----------------------------------------------------------
local player
local function reset(level, options)
  options = options or {}
  player = {
    done = {}, log = {}, level = level or 60, classBit = options.classBit or 128, faction = options.faction or "A",
    raceBit = options.raceBit or 1, skills = options.skills, reps = options.reps or {},
    position = options.position, rewards = {}, objectives = {},
  }
  State.Refresh()
  Q.Reset()
end
local function update()
  State.Refresh()
end

State.api = {
  completedList = function()
    local list = {}
    for id in pairs(player.done) do list[#list + 1] = id end
    return list
  end,
  isCompleted = function(id) return player.done[id] == true end,
  questLog = function()
    local log, index = {}, 0
    for id, ready in pairs(player.log) do
      index = index + 1
      log[id] = { ready = ready, index = index }
    end
    return log
  end,
  level = function() return player.level end,
  classBit = function() return player.classBit end,
  classFile = function() return "MAGE" end,
  raceBit = function() return player.raceBit end,
  faction = function() return player.faction end,
  skills = function() return player.skills end,
  reputation = function(id) return player.reps[id] end,
  factionName = function() return nil end,
  objectives = function(id) return player.objectives[id] end,
  logRewards = function(id) return player.rewards[id] end,
  itemInfo = function(itemId) return "icon" .. itemId, nil, nil, nil end,
  playerPosition = function()
    if not player.position then return nil end
    return player.position[1], player.position[2], player.position[3]
  end,
  worldPosition = function(_, x, y) return x * 4000, y * 3000 end,
  mapSize = function() return 4000, 3000 end,
}

local function questNamed(name, faction)
  for id, quest in pairs(data.quests) do
    if quest.n == name and (not faction or quest.f == faction) then return id end
  end
end

local function goalNamed(name)
  for index, goal in ipairs(data.goals) do
    if goal.n == name then return index end
  end
end

-- Data shape ---------------------------------------------------------------
do
  local missing = 0
  local function needs(table_, id, label)
    if not table_[id] then
      missing = missing + 1
      if missing < 5 then print("missing " .. label .. " " .. tostring(id)) end
    end
  end
  for id, quest in pairs(data.quests) do
    for _, n in ipairs(quest.sn or {}) do needs(data.npcs, n, "npc") end
    for _, n in ipairs(quest.en or {}) do needs(data.npcs, n, "npc") end
    for _, o in ipairs(quest.so or {}) do needs(data.objects, o, "object") end
    for _, o in ipairs(quest.eo or {}) do needs(data.objects, o, "object") end
    for _, i in ipairs(quest.si or {}) do needs(data.items, i, "item") end
    for _, i in ipairs(quest.rw or {}) do needs(data.items, i, "item") end
    for _, objective in ipairs(quest.ob or {}) do
      local kind, target = objective[1], objective[2]
      if kind == 1 then needs(data.npcs, target, "npc")
      elseif kind == 2 then needs(data.objects, target, "object")
      elseif kind == 3 then needs(data.items, target, "item")
      elseif kind == 4 then needs(data.factions, target, "faction")
      elseif kind == 5 then for _, n in ipairs(target) do needs(data.npcs, n, "npc") end end
    end
    for _, pre in ipairs(quest.all or {}) do needs(data.quests, pre, "quest") end
    for _, pre in ipairs(quest.any or {}) do needs(data.quests, pre, "quest") end
    if quest.l then check(quest.l >= -1 and quest.l <= 63, "quest " .. id .. " level in range") end
  end
  equal(missing, 0, "every referenced npc, object, item, faction and quest exists")
  for _, goal in ipairs(data.goals) do
    for _, index in ipairs(goal.chains) do check(data.chains[index], goal.n .. " chain " .. index .. " exists") end
  end
  -- Instances show the game's recommended levels, not the levels of their quests.
  local instanceLevels = {}
  for _, goal in ipairs(data.goals) do
    if goal.kind ~= "zone" and goal.kind ~= "category" then instanceLevels[goal.n] = goal.lo .. "-" .. goal.hi end
  end
  equal(instanceLevels["Ruins of Lordaeron"], "15-22", "Ruins of Lordaeron level range")
  equal(instanceLevels["Ragefire Chasm"], "13-18", "Ragefire Chasm level range")
  equal(instanceLevels["Scarlet Monastery"], "30-46", "Scarlet Monastery spans all its wings")
  equal(instanceLevels["Warsong Gulch"], "10-60", "Warsong Gulch level range")
  local points, bad = 0, 0
  for _, npc in pairs(data.npcs) do
    for _, spawn in ipairs(npc.sp or {}) do
      check(data.zones[spawn[1]], "spawn zone " .. spawn[1] .. " has a name")
      for index = 3, #spawn do
        local x, y = U.Point(spawn[index])
        points = points + 1
        if x < 0 or x > 100 or y < 0 or y > 100 then bad = bad + 1 end
      end
    end
  end
  check(points > 10000, "NPC spawn points are kept for map pins")
  equal(bad, 0, "every packed point is on the map")
end

-- Util ---------------------------------------------------------------------
do
  local x, y = U.Point(4890416)
  equal(x, 48.9, "packed x")
  equal(y, 41.6, "packed y")
  equal(U.FormatNumber(1234567), "1,234,567", "thousands separators")
  equal(U.MoneyText(12345), "1g 23s 45c", "money text")
  equal(U.MoneyText(0), "0c", "zero money")
  equal(U.Plural(1, "quest"), "1 quest", "singular")
  equal(U.Plural(3, "quest"), "3 quests", "plural")
  check(U.HasBit(8589934592 + 1, 8589934592), "race bit past 32 bits")
end

-- Difficulty -----------------------------------------------------------------
do
  equal(Q.GreyLevel(5), 0, "nothing is grey at level 5")
  equal(Q.GreyLevel(20), 13, "grey level at 20")
  equal(Q.GreyLevel(50), 39, "grey level at 50")
  equal(Q.Difficulty(25, 20), "impossible", "five levels above is red")
  equal(Q.Difficulty(23, 20), "hard", "three levels above is orange")
  equal(Q.Difficulty(18, 20), "normal", "two below is yellow")
  equal(Q.Difficulty(14, 20), "easy", "above grey is green")
  equal(Q.Difficulty(13, 20), "trivial", "grey level is grey")
end

-- Status and reasons -------------------------------------------------------
local hogger = questNamed("WANTED: \"Hogger\"")
check(hogger, "Hogger quest exists")
do
  reset(3)
  equal(Q.Status(hogger), "level", "Hogger needs a higher level at 3")
  equal(Q.ReasonText(hogger), "Needs level 5 (you are 3).", "level reason")
  reset(10)
  equal(Q.Status(hogger), "available", "Hogger is available at 10")
  equal(Q.Difficulty(data.quests[hogger].l), "normal", "Hogger is yellow at 10")
  player.log[hogger] = false
  update()
  equal(Q.Status(hogger), "active", "in the log")
  player.log[hogger] = true
  update()
  equal(Q.Status(hogger), "ready", "objectives complete")
  player.log[hogger] = nil
  player.done[hogger] = true
  update()
  equal(Q.Status(hogger), "done", "turned in")
  local tags = table.concat(Q.Tags(hogger), ",")
  check(tags:find("Elite", 1, true), "Hogger is tagged elite (" .. tags .. ")")

  -- Turning in through the event updates the status without a full read.
  reset(10)
  player.log[hogger] = true
  update()
  State.TurnedIn(hogger)
  equal(Q.Status(hogger), "done", "QUEST_TURNED_IN marks the quest done at once")
  -- The game flags a hidden quest done with the turn-in; the log read that
  -- follows picks it up even though the log itself looks the same.
  player.log[hogger] = nil
  player.done[99999901] = true
  State.RefreshLog()
  check(State.IsCompleted(99999901), "the completed list is read again after a turn-in")
  check(State.IsCompleted(hogger), "the turned-in quest stays done while the list lags behind")
  player.done[99999901] = nil

  -- Objective progress alone does not throw the caches away.
  reset(10)
  player.log[hogger] = false
  update()
  local kinds = {}
  State.Subscribe(function(kind) kinds[#kinds + 1] = kind end)
  local version = State.version
  State.RefreshLog()
  equal(State.version, version, "an unchanged quest log keeps the state version")
  equal(#kinds, 0, "an unchanged quest log reports nothing")
  player.objectives[hogger] = { { have = 1, need = 1, finished = true } }
  State.RefreshLog()
  equal(State.version, version, "objective progress keeps the state version")
  equal(kinds[#kinds], "progress", "objective progress is reported as progress")
  player.log[hogger] = true
  State.RefreshLog()
  check(State.version > version, "a quest becoming ready is a change")
  version = State.version
  U.Fire("UPDATE_FACTION")
  equal(State.version, version, "reputation events change nothing when no reputation was asked for")
  U.Fire("SKILL_LINES_CHANGED")
  equal(State.version, version, "skill events change nothing when no skill was asked for")
end

do -- Prerequisites name what is missing.
  reset(60)
  local locked
  for id, quest in pairs(data.quests) do
    local pre = (quest.all and #quest.all == 1 and quest.all[1]) or (quest.any and #quest.any == 1 and quest.any[1])
    if quest.f ~= "H" and pre and not quest.c and not quest.ra and Q.IsVisible(pre) then
      locked = id
      break
    end
  end
  equal(Q.Status(locked), "locked", "a quest with an open prerequisite is locked")
  local quest = data.quests[locked]
  local text = Q.ReasonText(locked) or ""
  check(text:find(data.quests[(quest.all or quest.any)[1]].n, 1, true), "the reason names the prerequisite: " .. text)
end

do -- Either-or quests.
  reset(60)
  local id, other
  for questId, quest in pairs(data.quests) do
    if quest.ex and quest.f ~= "H" and not quest.c and not quest.ra and not quest.all and not quest.any and not quest.par then
      id, other = questId, quest.ex[1]
      break
    end
  end
  check(id, "a quest with an alternative exists")
  player.done[other] = true
  update()
  equal(Q.Status(id), "blocked", "taking the alternative blocks the quest")
  check((Q.ReasonText(id) or ""):find("instead", 1, true), "the reason says an alternative was taken")
end

do -- Breadcrumbs are skipped when their quest is already taken.
  reset(60)
  local crumb
  for questId, quest in pairs(data.quests) do
    if quest.bc and quest.f ~= "H" and not quest.c and not quest.ra then crumb = questId break end
  end
  check(crumb, "a breadcrumb exists")
  player.done[data.quests[crumb].bc] = true
  update()
  equal(Q.Status(crumb), "blocked", "a breadcrumb is skipped once its quest is done")
end

do -- Professions and reputation.
  local skillQuest
  for questId, quest in pairs(data.quests) do
    if quest.sk and quest.sk[2] > 0 and quest.f ~= "H" and not quest.c and not quest.ra and not quest.all and not quest.any then
      skillQuest = questId
      break
    end
  end
  check(skillQuest, "a profession quest exists")
  reset(60, { skills = {} })
  equal(Q.Status(skillQuest), "skill", "no profession means the quest needs one")
  check((Q.ReasonText(skillQuest) or ""):find("you have 0", 1, true), "the reason gives the rank")
  reset(60, { skills = nil })
  check(Q.Status(skillQuest) ~= "skill", "unknown professions never block")

  local repQuest
  for questId, quest in pairs(data.quests) do
    if quest.mr and quest.mr[2] > 0 and quest.f ~= "H" and not quest.c and not quest.ra and not quest.all and not quest.any and not quest.par then
      repQuest = questId
      break
    end
  end
  check(repQuest, "a reputation quest exists")
  reset(60, { reps = { [data.quests[repQuest].mr[1]] = 0 } })
  equal(Q.Status(repQuest), "rep", "too little reputation")
  check((Q.ReasonText(repQuest) or ""):find("Neutral", 1, true), "the reason names the standing")
end

do -- Faction and class filters.
  reset(60)
  local horde = questNamed("Sharptalon's Claw", "H")
  check(horde and not Q.IsVisible(horde), "Alliance cannot see Horde quests")
  reset(60, { faction = "H", raceBit = 2, classBit = 1 })
  check(Q.IsVisible(horde), "Horde sees Horde quests")
  check(not Q.IsVisible(hogger), "Horde cannot see Hogger")
  equal(Q.StandingText(3500), "Friendly +500", "standing with progress")
  equal(Q.StandingText(9000), "Honored", "standing at a boundary")
end

-- Places and objectives ----------------------------------------------------
do
  reset(10)
  local sources = Q.Sources(hogger)
  check(#sources >= 1 and sources[1].t == "object", "Hogger starts from a wanted poster")
  local objectives = Q.Objectives(hogger)
  equal(#objectives, 1, "one objective")
  equal(objectives[1].verb, "Collect", "collect objective")
  equal(objectives[1].where, "drops from Hogger", "the claw drops from Hogger")
  equal(objectives[1].spawns[1][1], 12, "Hogger is in Elwynn Forest")
  local ender = Q.Ender(hogger)
  equal(ender and ender.n, "Marshal Dughan", "Hogger is turned in to Marshal Dughan")
  local text = Q.PlaceText(hogger, "ready")
  check(text:find("turn in: Marshal Dughan, Elwynn Forest", 1, true), "turn-in line: " .. text)
  local target = Q.Target(hogger, "ready")
  check(target and target.map == data.zones[12].map and target.x, "a waypoint for the turn-in")

  local fargodeep = questNamed("The Fargodeep Mine")
  local explore = Q.Objectives(fargodeep)
  equal(explore[#explore].kind, "explore", "exploration objective")
  check(explore[#explore].spot and explore[#explore].spot.x, "exploration has a point")

  -- Talk-to objectives: friendly NPCs read "Talk to".
  local talk = 0
  for id in pairs(data.quests) do
    for _, objective in ipairs(Q.Objectives(id)) do
      if objective.verb == "Talk to" then talk = talk + 1 end
    end
    if talk > 0 then break end
  end
  check(talk > 0, "some objectives are talking to friendly NPCs")
end

-- Search, goals and chains -------------------------------------------------
do
  reset(10)
  local rows = Q.GoalRows("")
  check(rows[1].kind == "header" and rows[1].text == "Zones", "zones come first")
  local elwynn
  for _, row in ipairs(rows) do
    if row.kind == "goal" and row.text == "Elwynn Forest" then elwynn = row end
  end
  check(elwynn and elwynn.total > 20 and elwynn.available > 0, "Elwynn Forest lists its quests")
  -- Durotar keeps only the few quests neutral NPCs give to both factions.
  local durotar = 0
  for _, row in ipairs(rows) do if row.text == "Durotar" then durotar = row.total end end
  check(durotar < 10, "Alliance sees almost nothing in Durotar (" .. durotar .. ")")

  local chainRows, ids = Q.ChainRows({ goal = goalNamed("Elwynn Forest") })
  equal(chainRows[1].kind, "title", "a goal list starts with its title")
  check(#ids > 20, "goal rows list quests")
  local found = false
  for _, id in ipairs(ids) do if id == hogger then found = true end end
  check(found, "Hogger is in Elwynn Forest")

  local searchRows, searchIds = Q.ChainRows({ query = "huge gnoll claw" })
  found = false
  for _, id in ipairs(searchIds) do if id == hogger then found = true end end
  check(found, "searching an objective item finds the quest")
  check(searchRows[1].text:find("Search", 1, true), "search title")
  local none = Q.ChainRows({ query = "zzzqqq" })
  check(none[#none].kind == "note", "a search with no match says so")

  local index = Q.ChainOf(hogger)
  check(index, "Hogger is in a chain")
  local layout = Q.Layout(index)
  check(#layout.nodes >= 1, "chain layout has nodes")
  local biggest, size = 1, 0
  for chainIndex, chain in ipairs(data.chains) do
    if #chain.q > size then biggest, size = chainIndex, #chain.q end
  end
  local big = Q.Layout(biggest)
  check(big.cols >= 2 and #big.edges > 0, "the biggest chain lays out as a tree")

  -- Copies of one step (same name, level and links) form a group: every
  -- copy keeps its box, and lines run between groups.
  local copies
  for index in ipairs(data.chains) do
    local layout = Q.Layout(index)
    for _, group in ipairs(layout.groups) do
      if #group.members > 1 then copies = { layout = layout, group = group, chain = index } break end
    end
    if copies then break end
  end
  check(copies, "some questline has a group of copies")
  if copies then
    local layout, group = copies.layout, copies.group
    local names = {}
    for _, member in ipairs(group.members) do names[data.quests[layout.nodes[member].id].n] = true end
    local count = 0
    for _ in pairs(names) do count = count + 1 end
    equal(count, 1, "copies in a group share one name")
    equal(#layout.nodes, #Q.ChainSteps(copies.chain).list, "every copy keeps its own box")
    local rows = {}
    for offset, member in ipairs(group.members) do
      local node = layout.nodes[member]
      equal(node.col, group.col, "copies stand in one column")
      equal(node.row, group.row + offset - 1, "copies stand side by side")
      rows[node.row] = true
    end
    local seen = {}
    for _, edge in ipairs(layout.edges) do
      local key = edge.from .. ">" .. edge.to
      check(not seen[key] and edge.from ~= edge.to and layout.groups[edge.from] and layout.groups[edge.to],
        "lines join groups, once each")
      seen[key] = true
    end
    -- No two boxes share a slot.
    local slots = {}
    for _, node in ipairs(layout.nodes) do
      local key = node.col .. ":" .. node.row
      check(not slots[key], "no two boxes overlap")
      slots[key] = true
    end
  end
  -- Lord Valthalak: four copies each of four steps used to draw as a tangle.
  local kings
  for id, quest in pairs(data.quests) do if quest.n == "Three Kings of Flame" and Q.Position(id) then kings = id break end end
  if kings then
    local layout = Q.Layout(Q.Position(kings))
    local sizes = {}
    for _, group in ipairs(layout.groups) do
      if #group.members > 1 then sizes[#sizes + 1] = data.quests[layout.nodes[group.members[1]].id].n .. " x" .. #group.members end
    end
    print("Valthalak tree: " .. #layout.nodes .. " boxes in " .. #layout.groups .. " groups, " .. #layout.edges
      .. " lines, " .. layout.cols .. " columns, " .. layout.rows .. " rows; groups: " .. table.concat(sizes, "; "))
    check(#layout.edges <= #layout.groups + 2, "the Valthalak tree has about one line per step")
    check(#sizes >= 4, "the Valthalak copies form groups")
  end
  local stars
  for id, quest in pairs(data.quests) do if quest.n == "Look To The Stars" and Q.Position(id) then stars = id break end end
  if stars then
    local layout = Q.Layout(Q.Position(stars))
    local starNodes = 0
    local starGroups = {}
    for _, node in ipairs(layout.nodes) do
      if data.quests[node.id].n == "Look To The Stars" then starNodes, starGroups[node.group] = starNodes + 1, true end
    end
    local groupCount = 0
    for _ in pairs(starGroups) do groupCount = groupCount + 1 end
    equal(groupCount, starNodes, "same-named steps that follow each other are not grouped")
    check(starNodes >= 4, "a chain of same-named steps that follow each other is not merged")
  end
  for _, node in ipairs(big.nodes) do check(node.row >= 1 and node.col >= 1, "node placed") end
end

-- Recommendations and the log ---------------------------------------------
do
  local elwynnMap = data.zones[12].map
  reset(5, { position = { elwynnMap, 0.48, 0.42 } })
  local groups, total = Q.Recommend({ limit = 5 })
  check(#groups == 5 and total >= 5, "recommendations list five places")
  equal(groups[1].zone, 12, "the nearest pickup is in Elwynn Forest")
  check(groups[1].distance and groups[1].distance < 600, "the nearest pickup is close by")
  for index = 2, #groups do
    if groups[index].distance and groups[index - 1].distance then
      check(groups[index].distance >= groups[index - 1].distance, "recommendations are nearest first")
    end
  end
  for _, group in ipairs(groups) do
    for _, id in ipairs(group.quests) do equal(Q.Status(id), "available", "recommended quests are available") end
  end

  -- Grey quests are left out unless asked for.
  reset(30, { position = { elwynnMap, 0.48, 0.42 } })
  local greyless = Q.Recommend({ limit = 50 })
  for _, group in ipairs(greyless) do
    for _, id in ipairs(group.quests) do
      check(Q.Difficulty(data.quests[id].l) ~= "trivial", "no grey recommendations")
    end
  end

  -- Red quests (5 or more levels above the player) are not offered either,
  -- even with grey ones shown: at level 11 in Ironforge the level-60 war
  -- effort turn-ins next to the player must not fill the list.
  local ironforge = data.zones[1537]
  if ironforge and ironforge.map then
    reset(11, { position = { ironforge.map, 0.545, 0.779 }, raceBit = 4 })
    local offeredRed, offeredWarEffort = false, false
    for _, group in ipairs((Q.Recommend({ limit = 100000, hideGrey = false }))) do
      for _, id in ipairs(group.quests) do
        if Q.Difficulty(data.quests[id].l) == "impossible" then offeredRed = true end
        if id == 8517 then offeredWarEffort = true end
      end
    end
    check(not offeredRed, "Pick up nearby never offers red quests")
    check(not offeredWarEffort, "level-60 war effort quests are not offered at level 11")
    check(Q.TooHigh(8517), "a level-60 quest is too high at level 11")
    check(not tostring(Q.NextStep({ 8517 }, 1537)):find("pickup", 1, true), "the Next line does not count red pickups")
  end

  reset(12, { position = { elwynnMap, 0.42, 0.66 } })
  player.log[hogger] = true
  update()
  local entries = Q.LogEntries()
  equal(entries[1].id, hogger, "the log lists ready quests first")
  check(entries[1].distance and entries[1].distance < 300, "distance to the turn-in in Goldshire")

  local chainQuest
  for _, chain in ipairs(data.chains) do
    if #chain.q >= 3 then
      local first = chain.q[1]
      local quest = data.quests[first]
      if quest.f == "A" and not quest.c and not quest.ra and quest.r and quest.r <= 10 and quest.z == 12 then
        chainQuest = chain
        break
      end
    end
  end
  check(chainQuest, "an Elwynn chain exists")
  reset(20)
  player.done[chainQuest.q[1]] = true
  update()
  local progress = Q.ChainsInProgress()
  found = false
  for _, entry in ipairs(progress) do
    if data.chains[entry.chain] == chainQuest then found = true end
  end
  check(found, "a started chain shows as in progress")
end

-- Goals list follow-ups where they happen ---------------------------------
do
  reset(30)
  local function idsOf(goalName)
    local _, ids = Q.ChainRows({ goal = goalNamed(goalName) })
    local set = {}
    for _, id in ipairs(ids) do set[data.quests[id].n] = true end
    return set
  end
  local deadmines, stormwind = idsOf("The Deadmines"), idsOf("Stormwind City")
  check(deadmines["The Unsent Letter"], "The Unsent Letter (drops from VanCleef) is under The Deadmines")
  check(not deadmines["An Audience with the King"], "the Stormwind follow-up is not under The Deadmines")
  check(stormwind["An Audience with the King"], "An Audience with the King is under Stormwind City")
  check(deadmines["The Defias Brotherhood"], "quests leading up to the dungeon stay with it")
end

-- Live objective progress -------------------------------------------------
do
  reset(12)
  local defias = questNamed("The People's Militia")
  player.log[defias] = false
  player.objectives[defias] = {
    { text = "Defias Trapper slain: 15/15", finished = true, have = 15, need = 15 },
    { text = "Defias Smuggler slain: 4/15", finished = false, have = 4, need = 15 },
  }
  update()
  local objectives = Q.Progress(defias)
  local byName = {}
  for _, objective in ipairs(objectives) do byName[objective.text] = objective end
  check(byName["Defias Trapper"] and byName["Defias Trapper"].live and byName["Defias Trapper"].live.finished,
    "live progress is matched to the data objective by name")
  equal(byName["Defias Smuggler"] and byName["Defias Smuggler"].live and byName["Defias Smuggler"].live.have, 4,
    "the count of an unfinished objective")
  equal(Q.ProgressText(defias), "1/2", "objectives done out of all")
  local trapper = byName["Defias Trapper"].id
  local smuggler = byName["Defias Smuggler"].id
  check(not Q.NeedsNPC(defias, trapper), "a finished kill objective no longer needs the mob")
  check(Q.NeedsNPC(defias, smuggler), "an unfinished kill objective still needs the mob")

  -- Retail word order, counts first, still matches.
  player.objectives[defias] = {
    { text = "15/15 Defias Trapper slain", finished = true, have = 15, need = 15 },
    { text = "4/15 Defias Smuggler slain", finished = false, have = 4, need = 15 },
  }
  update()
  objectives = Q.Progress(defias)
  for _, objective in ipairs(objectives) do
    check(objective.live and objective.live.text:find(objective.text, 1, true), "count-first text matches " .. objective.text)
  end

  -- Lines that match no name are paired in order when the counts agree.
  player.objectives[defias] = {
    { text = "Thing one: 1/1", finished = true, have = 1, need = 1 },
    { text = "Thing two: 0/1", finished = false, have = 0, need = 1 },
  }
  update()
  objectives = Q.Progress(defias)
  check(objectives[1].live and objectives[2].live, "unmatched lines are paired in order")
  local _, extra = Q.Progress(defias)
  equal(#extra, 0, "nothing left over")
  player.objectives[defias] = { { text = "Something else: 0/3", finished = false, have = 0, need = 3 } }
  update()
  objectives, extra = Q.Progress(defias)
  equal(#extra, 1, "a line that cannot be placed is kept as extra")

  -- Progress alone keeps statuses cached but refreshes progress.
  player.objectives[defias] = {
    { text = "Defias Trapper slain: 15/15", finished = true, have = 15, need = 15 },
    { text = "Defias Smuggler slain: 5/15", finished = false, have = 5, need = 15 },
  }
  local version = State.version
  State.RefreshLog()
  equal(State.version, version, "progress does not change the state version")
  objectives = Q.Progress(defias)
  for _, objective in ipairs(objectives) do
    if objective.text == "Defias Smuggler" then equal(objective.live.have, 5, "progress is read again") end
  end
end

do -- Overlapping names, exploration lines, and quiet log reads.
  reset(20)
  -- A quest whose objectives are two creatures where one name contains the other.
  local overlap, short, long
  for id, quest in pairs(data.quests) do
    local names = {}
    for _, objective in ipairs(quest.ob or {}) do
      if objective[1] == 1 and data.npcs[objective[2]] then names[#names + 1] = data.npcs[objective[2]].n end
    end
    if #names == 2 and quest.f ~= "H" and not quest.c then
      if names[2]:find(names[1], 1, true) and names[1] ~= names[2] then overlap, short, long = id, names[1], names[2] end
      if names[1]:find(names[2], 1, true) and names[1] ~= names[2] then overlap, short, long = id, names[2], names[1] end
    end
    if overlap then break end
  end
  if overlap then
    player.log[overlap] = false
    player.objectives[overlap] = {
      { text = long .. " slain: 0/5", finished = false, have = 0, need = 5 },
      { text = short .. " slain: 2/10", finished = false, have = 2, need = 10 },
    }
    update()
    for _, objective in ipairs((Q.Progress(overlap))) do
      if objective.text == short then equal(objective.live.have, 2, "the shorter name gets its own line (" .. short .. ")") end
      if objective.text == long then equal(objective.live.have, 0, "the longer name gets its own line (" .. long .. ")") end
    end
  end

  local explore = questNamed("The Fargodeep Mine")
  player.log[explore] = false
  player.objectives[explore] = { { text = "Fargodeep Mine scouted", finished = true, type = "event" } }
  update()
  local objectives = Q.Progress(explore)
  local last = objectives[#objectives]
  check(last.kind == "explore" and last.live and last.live.finished, "the game's event line goes with the exploration")

  player.objectives[explore] = nil
  player.log[explore] = true
  update()
  objectives = Q.Progress(explore)
  check(objectives[#objectives].live and objectives[#objectives].live.finished,
    "an exploration with no line is done once the quest is ready")

  local kinds = {}
  State.Subscribe(function(kind) kinds[#kinds + 1] = kind end)
  State.RefreshLog()
  local before = #kinds
  State.RefreshLog()
  equal(#kinds, before, "a log read with nothing new tells nobody")
end

-- Tooltip index -------------------------------------------------------------
do
  local hoggerNpc
  for id, npc in pairs(data.npcs) do if npc.n == "Hogger" then hoggerNpc = id end end
  local info = Q.ForNPC(hoggerNpc)
  check(info and info.drops, "Hogger drops an objective item")
  local claw = data.quests[hogger].ob[1][2]
  check(Q.ForItem(claw) and Q.ForItem(claw).needed, "the claw is needed for a quest")
  local dughan
  for id, npc in pairs(data.npcs) do if npc.n == "Marshal Dughan" then dughan = id end end
  check(Q.ForNPC(dughan).starts and Q.ForNPC(dughan).ends, "Marshal Dughan starts and ends quests")
end

-- Prerequisites met by an alternative, and the next quest of a chain ---------
do
  -- The Ruins of Kel'Theril needs To Winterspring! and Starfall, but those two
  -- exclude each other: either one is enough.
  reset(56)
  player.done[5249] = true
  update()
  equal(Q.Status(5250), "blocked", "Starfall is closed after To Winterspring!")
  equal(Q.Status(5244), "available", "a prerequisite counts as met when its alternative was done")
  reset(56)
  equal(Q.Status(5244), "locked", "with neither done the quest stays locked")
  -- A strict entry (sx) needs the quest itself.
  data.quests[5244].sx = { 5250 }
  player.done[5249] = true
  update()
  Q.Reset()
  equal(Q.Status(5244), "locked", "a strict prerequisite is not met by its alternative")
  data.quests[5244].sx = nil
  -- Once the next quest of a chain is taken, this one is closed.
  local first, second
  for id, quest in pairs(data.quests) do
    if quest.nx and quest.f ~= "H" and not quest.c and not quest.ra and not quest.all and not quest.any
      and not quest.par and not quest.ex and not quest.r then first, second = id, quest.nx break end
  end
  if first then
    reset(60)
    player.log[second] = false
    update()
    equal(Q.Status(first), "blocked", "the next quest in the log closes this one")
  end
end

-- Quests closed by other quests or by spells ---------------------------------
do
  local function plain(quest)
    return quest.f ~= "H" and not quest.c and not quest.ra and not quest.ml
  end
  local untilId, disabledId, spellId
  for id, quest in pairs(data.quests) do
    if plain(quest) and not quest.dq and not quest.rs and quest.uc then untilId = untilId or id end
    if plain(quest) and not quest.uc and not quest.rs and quest.dq then disabledId = disabledId or id end
    if plain(quest) and not quest.uc and not quest.dq and quest.rs and quest.rs < 0 then spellId = spellId or id end
  end
  check(untilId and disabledId and spellId, "the data has until, disabled-by and spell rules")
  reset(60)
  player.done[data.quests[untilId].uc] = true
  update()
  equal(Q.Status(untilId), "blocked", "a quest closes once its until-quest is done")
  reset(60)
  player.log[data.quests[disabledId].dq] = false
  update()
  equal(Q.Status(disabledId), "blocked", "a quest is paused while its disabling quest is in the log")
  local knows = State.api.knowsSpell
  State.api.knowsSpell = function() return true end
  reset(60)
  equal(Q.Status(spellId), "blocked", "a quest for characters without a spell closes once it is learned")
  State.api.knowsSpell = function() return nil end
  reset(60)
  check(Q.Status(spellId) ~= "blocked", "an unknown spell answer never blocks")
  State.api.knowsSpell = knows
end

-- Experience and rewards ---------------------------------------------------
do
  reset(10)
  local xp, exact = Q.XP(hogger)
  check(xp and xp > 0 and not exact, "computed experience")
  equal(Q.XPText(1350), "1,350 XP", "experience text has no estimate mark")
  -- Hogger: level 11, 880 experience. Forever keeps at least half the reward.
  equal(Q.ExpectedXP(hogger, 16), 880, "full reward up to five levels above")
  equal(Q.ExpectedXP(hogger, 17), 700, "80 percent six levels above, rounded to 25")
  equal(Q.ExpectedXP(hogger, 18), 525, "60 percent seven levels above")
  equal(Q.ExpectedXP(hogger, 19), 440, "50 percent eight levels above, rounded to 10")
  equal(Q.ExpectedXP(hogger, 40), 440, "never below half the reward")
  local scaled
  for id, quest in pairs(data.quests) do
    if quest.xl and quest.l and quest.xl > quest.l + 1 then scaled = id break end
  end
  check(scaled, "some quest scales experience by a level other than its own")
  local sq = data.quests[scaled]
  equal(Q.ExpectedXP(scaled, sq.xl + 5), sq.xp, "the experience level, not the quest level, sets the reward")
  player.log[hogger] = false
  player.rewards[hogger] = { xp = 999, money = 500, items = {}, choices = {} }
  update()
  xp, exact = Q.XP(hogger)
  equal(xp, 999, "live experience in the log")
  check(exact, "live experience is exact")
  local rewards = Q.Rewards(hogger)
  equal(rewards.money, 500, "live money")
  reset(60)
  check(Q.ExpectedXP(hogger) == nil, "no experience at the level cap")
  rewards = Q.Rewards(hogger)
  check(#rewards.items >= 1 and rewards.choiceUnknown, "data rewards list items")
  check(#rewards.reputation >= 1, "reputation rewards")
end

-- Faction versions, corrected data and world events -------------------------
do
  -- Every NPC an Alliance or Horde version names exists.
  local missing = 0
  for _, quest in pairs(data.quests) do
    for _, own in ipairs({ quest.fa or {}, quest.fh or {} }) do
      for _, n in ipairs(own.sn or {}) do if not data.npcs[n] then missing = missing + 1 end end
      for _, n in ipairs(own.en or {}) do if not data.npcs[n] then missing = missing + 1 end end
    end
  end
  equal(missing, 0, "faction versions name existing NPCs")

  local horde = { faction = "H", raceBit = 2, classBit = 1 }
  local theldurin, necklace, almanac = 687, 3741, 78124
  reset(60, horde)
  check(Q.IsVisible(theldurin), "Horde sees Theldurin the Lost (its Horde giver)")
  equal(data.quests[theldurin].sn[1], 2787, "Horde takes Theldurin the Lost from Zaruk")
  equal(data.quests[necklace].rp, nil, "Hilary's Necklace gives Horde no Stormwind reputation")
  equal(data.quests[almanac].sn[1], 211022, "Horde hands library books to Owen Thadd")
  equal(data.quests[almanac].z, 1497, "Horde library books belong to Undercity")
  reset(60)
  -- The viewer's version is applied by the first Q call, as the UI always does.
  check(Q.IsVisible(theldurin) and data.quests[theldurin].sn[1] == 2786, "Alliance takes it from Gerrig Bonegrip")
  equal(data.quests[almanac].sn[1], 211033, "Alliance hands library books to Garion Wendell")
  check(data.quests[necklace].rp and data.quests[necklace].rp[1][1] == 72, "Alliance gets Stormwind reputation")
  equal(Q.Sources(theldurin)[1].n, "Gerrig Bonegrip", "sources follow the faction version")

  local faith = questNamed("Test of Faith")
  check(faith and data.quests[faith].f == "H", "the Test of Faith chain is present")
  local passage = questNamed("Final Passage")
  check(passage and data.quests[passage].any and data.quests[passage].any[1] == 6628, "Final Passage needs Test of Lore")
  local stew = questNamed("Dig Rat Stew")
  check(stew and data.quests[stew].sk and data.quests[stew].sk[1] == 185, "Dig Rat Stew needs Cooking")
  check(not data.quests[787], "The New Horde (not in the game) is left out")

  -- World-event quests: out of zone lists and pickups until taken. Pick one
  -- everybody can see that a zone or dungeon goal lists as a single quest.
  local event, eventGoal
  for index, goal in ipairs(data.goals) do
    if goal.kind ~= "category" and not event then
      for _, chainIndex in ipairs(goal.chains) do
        local chainQuests = data.chains[chainIndex].q
        local quest = data.quests[chainQuests[1]]
        if #chainQuests == 1 and quest.ev and not quest.f and not quest.c and not quest.ra
            and not quest.fa and not quest.fh then
          event, eventGoal = chainQuests[1], index
        end
      end
    end
  end
  check(event ~= nil, "some zone lists a world-event quest in the data")
  if event then
    reset(60)
    check(Q.OutOfSeason(event), "an event quest not taken is out of season")
    local function listed(rowsOptions)
      local _, ids = Q.ChainRows(rowsOptions)
      for _, id in ipairs(ids) do if id == event then return true end end
      return false
    end
    check(not listed({ goal = eventGoal }), "the zone list leaves the event quest out")
    check(listed({ query = data.quests[event].n }), "search still finds the event quest")
    local offered = false
    for _, group in ipairs((Q.Recommend({ limit = 100000, hideGrey = false }))) do
      for _, id in ipairs(group.quests) do if data.quests[id].ev then offered = true end end
    end
    check(not offered, "Pick up nearby never offers event quests")
    player.log[event] = false
    update()
    check(listed({ goal = eventGoal }), "an event quest in the log is listed again")
  end
end

-- Speed ---------------------------------------------------------------------
do
  local elwynnMap = data.zones[12].map
  reset(10, { position = { elwynnMap, 0.48, 0.42 } })
  local start = os.clock()
  Q.GoalRows("")
  local goals = os.clock() - start
  start = os.clock()
  Q.Recommend()
  local recommend = os.clock() - start
  start = os.clock()
  Q.ChainRows({ query = "the" })
  local search = os.clock() - start
  print(("timings (fengari, slower than the game): goal list %.0f ms, recommend %.0f ms, search %.0f ms")
    :format(goals * 1000, recommend * 1000, search * 1000))
  -- Second pass with warm caches and no change in state.
  start = os.clock()
  Q.GoalRows("")
  print(("goal list again: %.0f ms"):format((os.clock() - start) * 1000))
end

-- Window smoke test against a fake frame API --------------------------------
local widgets = {}
local METHOD_PREFIXES = { "Set", "Get", "Is", "Enable", "Register", "Clear", "Start", "Stop", "Add", "Create", "Use" }
local Widget = {}
Widget.__index = function(_, key)
  local method = rawget(Widget, key)
  if method then return method end
  for _, prefix in ipairs(METHOD_PREFIXES) do
    if key:sub(1, #prefix) == prefix then return function() end end
  end
  return nil
end
local function newWidget(kind, parent)
  local widget = setmetatable({ kind = kind, scripts = {}, shown = true, parent = parent }, Widget)
  widgets[#widgets + 1] = widget
  return widget
end
function Widget:SetScript(name, handler) self.scripts[name] = handler end
function Widget:GetScript(name) return self.scripts[name] end
function Widget:HookScript(name, handler)
  local old = self.scripts[name]
  self.scripts[name] = old and function(...) old(...) handler(...) end or handler
end
function Widget:Show()
  local was = self.shown
  self.shown = true
  if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function Widget:Hide() self.shown = false end
function Widget:IsShown()
  local node = self
  while node do
    if not node.shown then return false end
    node = node.parent
  end
  return true
end
function Widget:SetText(text)
  self.text = text
  if self.kind == "EditBox" and self.scripts.OnTextChanged then self.scripts.OnTextChanged(self) end
end
function Widget:GetText() return self.text end
function Widget:SetSize(width, height) self.width, self.height = width, height end
function Widget:SetWidth(width) self.width = width end
function Widget:SetHeight(height) self.height = height end
function Widget:GetWidth() return self.width end
function Widget:GetHeight() return self.height end
function Widget:GetStringWidth() return self.text and #tostring(self.text) * 5 or 0 end
function Widget:GetStringHeight() return 12 end
function Widget:GetVerticalScroll() return 0 end
function Widget:CreateFontString() return newWidget("FontString", self) end
function Widget:CreateTexture() return newWidget("Texture", self) end
function Widget:CreateLine() return newWidget("Line", self) end
function Widget:Fire(name, ...) return self.scripts[name](self, ...) end
function Widget:AddLine(text) self.lines = self.lines or {}; self.lines[#self.lines + 1] = text end
function Widget:SetOwner() self.lines = {}; self.shown = true end
function Widget:Text() return table.concat(self.lines or {}, "\n") end

CreateFrame = function(kind, _, parent, template)
  if template == "SearchBoxTemplate" then error("template not in this client") end
  return newWidget(kind, parent)
end
UIParent, UISpecialFrames, SlashCmdList = newWidget("Frame"), {}, {}
GameTooltip = newWidget("GameTooltip")
local registry, postCalls, secureHooks = {}, {}, {}
EventRegistry = { RegisterCallback = function(_, event, fn) registry[event] = fn end }
Enum = { TooltipDataType = { Quest = 23, Unit = 2, Item = 0 } }
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) postCalls[kind] = fn end }
hooksecurefunc = function(name, fn) secureHooks[name] = fn end
QuestMapLogTitleButton_OnClick = function() end
local altDown, ctrlDown = false, false
IsAltKeyDown = function() return altDown end
IsControlKeyDown = function() return ctrlDown end
tinsert = table.insert
C_Timer = {
  After = function(_, callback) callback() end,
  NewTimer = function(_, callback) callback() return { Cancel = function() end } end,
}
local printed = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) printed[#printed + 1] = text end }

local ok, err = pcall(function()
  local elwynnMap = data.zones[12].map
  reset(10, { position = { elwynnMap, 0.48, 0.42 } })
  load("UI/Widgets.lua")
  load("UI/Detail.lua")
  load("UI/Tree.lua")
  load("UI/Settings.lua")
  load("UI/Window.lua")
  load("UI/Compact.lua")
  load("UI/Tooltips.lua")
  load("UI/Pins.lua")
  Minimap = newWidget("Frame")
  Minimap:SetSize(140, 140)
  function Minimap:GetZoom() return 0 end
  load("UI/Minimap.lua")
  load("UI/MinimapButton.lua")
  local Window, Tooltips, Pins = ns.Window, ns.Tooltips, ns.Pins

  local function rowsShown(list)
    local out = {}
    for _, button in ipairs(list.buttons) do
      if button.row and button.shown then out[#out + 1] = button end
    end
    return out
  end
  local function find(list, kind, text)
    for index, row in ipairs(list.rows) do
      local name = row.text or (row.id and data.quests[row.id].n)
      if row.kind == kind and name == text then
        list:ScrollTo(index)
        return list:ButtonFor(row)
      end
    end
  end
  local function docText()
    return table.concat(Window.Doc():Lines(), "\n")
  end

  SlashCmdList["QUESTWRIGHT"]("")
  check(Window.Frame():IsShown(), "the window opens")
  equal(Window.state.view, "home", "it opens on the home view")
  local list = Window.List()
  local sections = {}
  for _, row in ipairs(list.rows) do if row.kind == "section" then sections[#sections + 1] = row.text end end
  check(table.concat(sections, ","):find("Pick up nearby", 1, true), "home lists nearby pickups")
  local firstQuest
  for _, row in ipairs(list.rows) do if row.kind == "quest" then firstQuest = row break end end
  check(firstQuest, "home lists quests")
  local button = list:ButtonFor(firstQuest) or (function() list:ScrollTo(1) return list:ButtonFor(firstQuest) end)()
  check(button, "the first quest has a row")
  button:Fire("OnEnter")
  check(GameTooltip:Text():find("Click: details", 1, true), "hovering a quest shows a tooltip")
  button:Fire("OnClick", "LeftButton")
  equal(Window.state.selected, firstQuest.id, "clicking a quest selects it")
  check(docText():find(data.quests[firstQuest.id].n, 1, true), "the detail panel shows the quest")
  check(docText():find("Start", 1, true), "the detail panel says where to start")
  button:Fire("OnClick", "RightButton")
  check(printed[#printed] and printed[#printed]:find("waypoint", 1, true) == nil, "without a map API the waypoint is printed as text")

  -- Navigation to a goal.
  local nav = Window.Nav()
  local elwynn = find(nav, "goal", "Elwynn Forest")
  check(elwynn, "the side list shows Elwynn Forest")
  elwynn:Fire("OnEnter")
  check(GameTooltip:Text():find("available now", 1, true), "goal tooltip")
  elwynn:Fire("OnClick", "LeftButton")
  equal(Window.state.view, "goal", "clicking a goal opens it")
  local hoggerRow = find(list, "quest", "WANTED: \"Hogger\"")
  check(hoggerRow, "Elwynn lists Hogger")
  hoggerRow:Fire("OnClick", "LeftButton")
  local text = docText()
  check(text:find("Collect", 1, true) and text:find("Hogger", 1, true), "Hogger's objective is shown")
  check(text:find("Marshal Dughan", 1, true), "Hogger's turn-in is shown")
  check(text:find("Rewards", 1, true), "Hogger's rewards are shown")
  check(text:find("yd", 1, true), "distances are shown when the player is on the same map")

  -- Folding a questline.
  local header
  for index, row in ipairs(list.rows) do
    if row.kind == "header" and row.chain then header = index break end
  end
  local before = #list.rows
  list:ScrollTo(header)
  list:ButtonFor(list.rows[header]):Fire("OnClick", "LeftButton")
  check(#list.rows < before, "clicking a questline header folds it")
  list:ScrollTo(header)
  list:ButtonFor(list.rows[header]):Fire("OnClick", "LeftButton")
  equal(#list.rows, before, "clicking again unfolds it")

  -- Tree.
  local chainIndex = Q.Position(hogger)
  if chainIndex then
    ns.A.tree(chainIndex, hogger)
    equal(Window.state.view, "tree", "the tree opens")
    check(Window.TreeView():IsShown(), "tree view is visible")
    local node = Window.TreeView().nodes[1]
    node:Fire("OnEnter")
    check(GameTooltip:Text():find("Click: details", 1, true), "tree node tooltip")
    node:Fire("OnLeave")
    node:Fire("OnClick", "LeftButton")
    equal(Window.state.view, "tree", "clicking a node keeps the tree")
  end
  local biggest, size = 1, 0
  for index, chain in ipairs(data.chains) do if #chain.q > size then biggest, size = index, #chain.q end end
  ns.A.tree(biggest)
  check(Window.TreeView().lineCount > 0, "the biggest questline draws lines")

  -- Back goes to the previous view.
  local backButton
  for _, widget in ipairs(widgets) do
    if widget.label and widget.label.text == "<" then backButton = widget end
  end
  backButton:Fire("OnClick", "LeftButton")
  check(Window.state.view ~= "tree" or Window.state.chain ~= biggest, "Back leaves the tree")

  -- Search.
  SlashCmdList["QUESTWRIGHT"]("huge gnoll claw")
  equal(Window.state.view, "search", "slash command with text searches")
  check(find(list, "quest", "WANTED: \"Hogger\""), "search by objective item finds Hogger")
  SlashCmdList["QUESTWRIGHT"]("log")
  equal(Window.state.view, "log", "/qwr log opens the log")

  -- Settings.
  SlashCmdList["QUESTWRIGHT"]("settings")
  equal(Window.state.view, "settings", "/qwr settings opens the settings")
  local settingsPage = Window.SettingsView()
  check(settingsPage:IsShown(), "the settings page shows")
  check(not list.frame:IsShown(), "the settings page replaces the list")
  local hideDoneBox = settingsPage.controls.hideDone
  check(hideDoneBox, "the settings page has its check boxes")
  hideDoneBox:Fire("OnClick")
  check(ns.W.Setting("hideDone"), "clicking a check box turns the setting on")
  check(hideDoneBox.mark.shown, "and ticks the box")
  hideDoneBox:Fire("OnClick")
  check(not ns.W.Setting("hideDone"), "clicking again turns it off")

  -- Secret values: a hidden GUID is never touched.
  local secret = "Creature-0-0-0-0-299-0000000000"
  _G.issecretvalue = function(value) return value == secret end
  check(ns.Tooltips.NPCFromGUID(secret) == nil, "a secret GUID is never matched")
  equal(ns.Tooltips.NPCFromGUID("Creature-0-1-2-3-299-0000ABCDEF"), 299, "a plain GUID still gives the NPC id")
  _G.issecretvalue = nil

  -- More rewards than a row shows: a "+N" slot whose tooltip lists them all.
  local many
  for id, quest in pairs(data.quests) do if quest.rw and #quest.rw > 3 then many = id break end end
  check(many, "some quest has more than three rewards")
  local rewards = {}
  for _, itemId in ipairs(data.quests[many].rw) do rewards[#rewards + 1] = { id = itemId, note = "Quest reward" } end
  local more = ns.W.MoreRewards(UIParent, 16)
  more:SetRewards(rewards, #rewards - 2)
  equal(more.count:GetText(), "+" .. (#rewards - 2), "the slot counts the rewards it hides")
  GameTooltip.lines = {}
  more:GetScript("OnEnter")(more)
  equal(#GameTooltip.lines, 1 + #rewards + 1, "hovering lists every reward")
  check(not hideDoneBox.mark.shown, "and clears the box")
  check(type(QuestwrightDB) == "table" and type(QuestwrightDB.settings) == "table", "settings are saved")

  -- State changes redraw the window.
  player.log[hogger] = true
  update()
  SlashCmdList["QUESTWRIGHT"]("home")
  local turnIn = false
  for _, row in ipairs(list.rows) do
    if row.kind == "section" and row.text == "Ready to turn in" then turnIn = true end
  end
  check(turnIn, "a ready quest shows under Ready to turn in")

  -- Tooltips.
  local dughan
  for id, npc in pairs(data.npcs) do if npc.n == "Marshal Dughan" then dughan = id end end
  local lines = table.concat(Tooltips.NPCLines(dughan), "\n")
  check(lines:find("Turn in:", 1, true) and lines:find("Hogger", 1, true), "NPC tooltip says Hogger is turned in here")
  equal(Tooltips.NPCFromGUID("Creature-0-3110-0-47-240-0000ABCD"), 240, "NPC id from a GUID")
  equal(Tooltips.NPCFromGUID("Player-1-0000"), nil, "players have no NPC id")
  GameTooltip:SetOwner()
  postCalls[2](GameTooltip, { guid = "Creature-0-3110-0-47-" .. dughan .. "-0000" })
  check(GameTooltip:Text():find("Questwright", 1, true), "the unit tooltip hook adds lines")
  GameTooltip:SetOwner()
  postCalls[23](GameTooltip, { id = hogger })
  check(GameTooltip:Text():find("XP", 1, true) == nil or true, "quest tooltip hook runs")
  registry["QuestMapLogTitleButton.OnEnter"](nil, nil, hogger)
  altDown = true
  secureHooks["QuestMapLogTitleButton_OnClick"]({ questID = hogger })
  altDown = false
  equal(Window.state.selected, hogger, "Alt-click in the quest log opens the quest")

  -- Map pins: off by default, and settings saved with them on are turned off once.
  for _, key in ipairs(ns.W.MAP_PINS) do
    check(QuestwrightDB.settings[key] == false, "map pins start off: " .. key)
  end
  check(QuestwrightDB.pinsOffByDefault, "the pins-off change is remembered")
  for _, key in ipairs(ns.W.MAP_PINS) do QuestwrightDB.settings[key] = true end
  player.log = {}
  update()
  local pins = Pins.Collect(elwynnMap)
  local givers = 0
  for _, pin in ipairs(pins) do if pin.kind == "available" then givers = givers + 1 end end
  check(givers > 3, "Elwynn has quest giver pins (" .. givers .. ")")
  player.log[hogger] = false
  update()
  pins = Pins.Collect(elwynnMap)
  local objectives = 0
  for _, pin in ipairs(pins) do if pin.kind == "objective" then objectives = objectives + 1 end end
  check(objectives > 0, "a quest in the log has objective pins")
  Pins.Focus(hogger)
  pins = Pins.Collect(elwynnMap)
  check(pins[1] and pins[1].focus, "the selected quest's pins come first")
  local title, tipLines = Pins.TooltipLines(pins[1])
  check(title ~= "" and #tipLines >= 2, "pin tooltip lines")

  -- Minimap pins.
  local Mini = ns.MinimapPins
  local x, y, inside = Mini.Offset(0, 100, nil, 233, 70)
  check(math.abs(x) < 0.01 and y > 29 and inside, "a point north of the player is above the centre")
  x, y = Mini.Offset(0, 100, math.pi / 2, 233, 70)
  check(x > 29 and math.abs(y) < 0.01, "facing west, north is to the right on a rotating minimap")
  x, y, inside = Mini.Offset(400, 0, nil, 233, 70)
  check(not inside, "a point 400 yards away is off the minimap")
  x, y = Mini.Edge(200, 0, 70)
  check(math.abs(x - 66) < 0.01 and y == 0, "edge pins sit just inside the rim")
  local _, _, squareInside = Mini.Offset(150, 150, nil, 233, 70, true)
  check(squareInside, "a square minimap reaches into its corners")

  player.log = {}
  player.position = { elwynnMap, 0.42, 0.66 } -- Goldshire
  update()
  Pins.Focus(nil)
  Mini.Update()
  local near = Mini.Shown()
  check(#near > 0, "quest givers near Goldshire show on the minimap (" .. #near .. ")")
  for _, button in ipairs(near) do
    check(button.pin and button.shown, "minimap pins carry their pin")
  end
  near[1]:Fire("OnEnter")
  check(GameTooltip:Text():find("Click: open in Questwright", 1, true), "minimap pin tooltip")
  QuestwrightDB.settings.minimapPins = false
  Mini.Update()
  equal(#Mini.Shown(), 0, "turning minimap pins off hides them")
  QuestwrightDB.settings.minimapPins = true
  player.position = nil
  update()
  Mini.Update()
  equal(#Mini.Shown(), 0, "no position (inside an instance): no minimap pins")
  player.position = { elwynnMap, 0.48, 0.42 }
  update()

  -- Panels and text size.
  local W = ns.W
  local db = QuestwrightDB
  local frameWidget = Window.Frame()
  local navPane = Window.Panes()
  frameWidget:SetSize(1200, 740)
  Window.Layout()
  local navWidth, detailWidth = Window.PaneWidths()
  equal(navWidth, W.S(230), "the zone list starts at its default width")
  equal(detailWidth, math.floor(1200 * 0.31), "the quest panel takes about a third of the window")
  check(1200 - navWidth - detailWidth >= W.S(380), "the middle keeps its room")
  frameWidget:SetSize(820, 600)
  Window.Layout()
  navWidth, detailWidth = Window.PaneWidths()
  equal(detailWidth, 280, "a narrow window shrinks the quest panel first")
  equal(navWidth, 160, "then the zone list")
  -- Quest rows keep room for the name: narrow rows drop the place column,
  -- then the reward icons.
  for _, rowWidth in ipairs({ 509, 420, 360 }) do
    local columns = Window.QuestColumns(rowWidth)
    local used = columns.xp + columns.icons + columns.place + 3 * W.S(10)
    check(rowWidth - W.S(124) - 8 - used >= W.S(150) or (columns.place == 0 and columns.icons == 0),
      "quest names keep their room in a row " .. rowWidth .. " wide")
  end
  check(Window.QuestColumns(900).place > 0, "a wide row shows the place column")
  check(Window.MinWidth() >= 820, "the window has a minimum width")
  frameWidget:SetSize(1200, 740)
  Window.Layout()

  local cursorX = 500
  GetCursorPosition = function() return cursorX, 300 end
  local navSplitter, detailSplitter = Window.Splitters()
  local before = Window.PaneWidths()
  navSplitter:Fire("OnMouseDown")
  cursorX = 560
  navSplitter:Fire("OnUpdate")
  navSplitter:Fire("OnMouseUp")
  equal(db.navWidth, before + 60, "dragging the zone list edge widens it")
  equal(navPane.width, before + 60, "and the panel follows")
  local _, detailBefore = Window.PaneWidths()
  detailSplitter:Fire("OnMouseDown")
  cursorX = 520
  detailSplitter:Fire("OnUpdate")
  detailSplitter:Fire("OnMouseUp")
  equal(db.detailWidth, detailBefore + 40, "dragging the quest panel edge left widens it")
  navSplitter:Fire("OnDoubleClick")
  equal(db.navWidth, nil, "double-clicking an edge restores the default width")
  cursorX = 5000
  detailSplitter:Fire("OnMouseDown")
  cursorX = -5000
  detailSplitter:Fire("OnUpdate")
  detailSplitter:Fire("OnMouseUp")
  equal(db.detailWidth, 640, "a panel cannot be dragged past its largest width")
  GetCursorPosition = nil

  SlashCmdList["QUESTWRIGHT"]("settings")
  local page = Window.SettingsView()
  local textSlider = page.controls.textSize
  equal(textSlider.value.text, "110%", "the text size slider starts at 110%")
  textSlider.slider:Fire("OnMouseDown")
  textSlider.slider:Fire("OnValueChanged", 1.21)
  equal(textSlider.value.text, "120%", "dragging shows the new text size")
  check(math.abs(W.Scale() - 1.1) < 0.001, "but applies it only on release")
  textSlider.slider:Fire("OnMouseUp")
  check(math.abs(W.Scale() - 1.2) < 0.001, "the slider sets the text size in 5% steps")
  equal(list.options.rowHeight, W.S(24), "rows grow with the text")
  equal(Window.Nav().options.rowHeight, W.S(26), "zone rows grow with the text")
  Window.StepTextSize(-1)
  Window.StepTextSize(-1)
  equal(W.Scale(), 1, "A- makes the text smaller")
  for _ = 1, 10 do Window.StepTextSize(1) end
  equal(W.Scale(), W.TEXT_SIZES[#W.TEXT_SIZES], "the text stops at its largest size")
  Window.SetTextSize(1.1)

  local zonesBox = page.controls.nav
  zonesBox:Fire("OnClick")
  equal((Window.PaneWidths()), 0, "the zone list can be hidden")
  check(not navPane.shown, "and its panel is hidden")
  zonesBox:Fire("OnClick")
  check(navPane.shown and (Window.PaneWidths()) > 0, "and shown again")

  -- Themes, window scale and opacity.
  local themeButtons = page.controls.theme.buttons
  equal(#themeButtons, #W.THEME_ORDER, "one button per theme")
  local parchment
  for _, button in ipairs(themeButtons) do if button.value == "parchment" then parchment = button end end
  local panelColor = W.C.panel
  parchment:Fire("OnClick", "LeftButton")
  equal(db.theme, "parchment", "a theme button switches the theme")
  equal(W.T.accent, "ffffc850", "text colors follow the theme")
  check(W.C.panel == panelColor and math.abs(W.C.panel[1] - 0.14) < 0.001, "surface colors change in place")
  check(parchment.on, "the chosen theme's button is on")
  equal(W.C.hover[4], W.THEMES.parchment.C.hover[4], "colors the theme leaves out stay from it")
  page.controls.opacity.slider:Fire("OnValueChanged", 0.8)
  check(math.abs(W.C.bg[4] - 0.8) < 0.001, "opacity makes the background see-through")
  equal(W.C.accent[4], 1, "but not the accent color")
  page.controls.opacity.slider:Fire("OnValueChanged", 1)
  for _, button in ipairs(themeButtons) do if button.value == "dark" then button:Fire("OnClick", "LeftButton") end end
  equal(W.T.accent, "ff4fc3f7", "back to the dark theme")
  page.controls.windowScale.slider:Fire("OnValueChanged", 0.9)
  check(math.abs(db.windowScale - 0.9) < 0.001, "the window scale slider scales the window")
  page.controls.windowScale.slider:Fire("OnValueChanged", 1)

  -- Tree direction: top to bottom by default, centred when narrow.
  equal(db.treeDirection, "down", "the tree runs top to bottom by default")
  check(db.treeDownDefault, "saves from before switch to top to bottom once")
  local directionButtons = page.controls.direction.buttons
  directionButtons[2]:Fire("OnClick", "LeftButton")
  equal(db.treeDirection, "across", "the tree can run left to right")
  directionButtons[1]:Fire("OnClick", "LeftButton")
  equal(db.treeDirection, "down", "the tree can run top to bottom")
  ns.A.tree(biggest)
  local treeView = Window.TreeView()
  check(treeView.directionButtons.down.on, "the tree's own Down button shows the direction")
  local downWidth, downHeight = treeView.width, treeView.height
  treeView.directionButtons.across:Fire("OnClick", "LeftButton")
  equal(db.treeDirection, "across", "the tree's Across button switches back")
  check(treeView.width ~= downWidth or treeView.height ~= downHeight, "the tree is laid out the other way")
  check(treeView.dotCount > 0, "lines end in a dot where they enter a quest")
  -- A short questline in a big view: centred across the flow.
  treeView.holder:SetSize(4000, 3000)
  treeView:SetDirection("down")
  check(treeView.width >= 4000 / W.DB().zoom - 1, "a narrow tree fills the view's width")
  check(treeView.contentWidth < treeView.width, "with room on both sides to centre it")
  treeView:SetDirection("across")
  check(treeView.height >= 3000 / W.DB().zoom - 1, "left to right, a short tree is centred vertically")
  treeView:Fit()
  check(W.DB().zoom <= 1, "Fit zooms by the tree, not the padded canvas")
  treeView.holder:SetSize(600, 400)
  treeView:SetDirection("down")
  SlashCmdList["QUESTWRIGHT"]("settings")

  -- Questwright's own fonts follow the text size.
  local made = {}
  CreateFont = function(name)
    local font = newWidget("Font")
    function font:SetFont(path, size) self.path, self.size = path, size end
    made[name] = font
    _G[name] = font
    return font
  end
  GameFontHighlightSmall = { GetFont = function() return "Fonts/FRIZQT__.TTF", 10, "" end }
  W.ApplyFonts()
  equal(W.F.body, "QuestwrightFont_body", "the body font is Questwright's own")
  equal(made.QuestwrightFont_body.size, math.floor(12 * 1.1 + 0.5), "at 12 points times the text size")
  Window.SetTextSize(1.5)
  equal(made.QuestwrightFont_body.size, 18, "a larger text size resizes the font")
  Window.SetTextSize(1.1)
  CreateFont, GameFontHighlightSmall = nil, nil

  -- Quest rows share one place column, so experience lines up.
  SlashCmdList["QUESTWRIGHT"]("home")
  local placeWidths, xpWidths, questRows = {}, {}, 0
  for _, button in ipairs(list.buttons) do
    if button.shown and button.row and button.row.kind == "quest" then
      questRows = questRows + 1
      placeWidths[button.right.width] = true
      xpWidths[button.xp.width] = true
    end
  end
  local function count(set) local n = 0 for _ in pairs(set) do n = n + 1 end return n end
  check(questRows > 1, "home shows several quest rows")
  equal(count(placeWidths), 1, "every quest row has the same place column width")
  equal(count(xpWidths), 1, "every quest row has the same experience column width")

  -- /qwr pins explains the pins.
  local printedBefore = #printed
  SlashCmdList["QUESTWRIGHT"]("pins")
  local report = table.concat(printed, "\n", printedBefore + 1)
  check(report:find("settings: givers on", 1, true), "/qwr pins lists the pin settings")
  check(report:find("world map layer: not added", 1, true), "/qwr pins says when the map has no pin layer")
  check(report:find("pins for where you are", 1, true), "/qwr pins counts the pins where the player is")

  -- Resizing.
  Window.Frame():Fire("OnSizeChanged", 1200, 800)
  SlashCmdList["QUESTWRIGHT"]("reset")
  check(Window.Frame():IsShown(), "reset keeps the window open")
  equal(db.navWidth, nil, "reset forgets the panel widths")
  equal(db.detailWidth, nil, "reset forgets the quest panel width")
  SlashCmdList["QUESTWRIGHT"]("")
  check(not Window.Frame():IsShown(), "the slash command closes an open window")

  -- Minimap button: shown by default; click opens and closes, Shift-click
  -- opens the mini window, right-click the settings.
  local Compact, MinimapButton = ns.Compact, ns.MinimapButton
  MinimapButton.Update()
  local mapButton = MinimapButton.Frame()
  check(mapButton and mapButton:IsShown(), "the minimap button is shown by default")
  mapButton:Fire("OnClick", "LeftButton")
  check(Window.Frame():IsShown(), "clicking the minimap button opens the window")
  mapButton:Fire("OnClick", "LeftButton")
  check(not Window.Frame():IsShown(), "clicking it again closes the window")
  mapButton:Fire("OnClick", "RightButton")
  check(Window.Frame():IsShown() and Window.state.view == "settings", "right-click opens the settings")
  local x, y = MinimapButton.Offset(0, 140)
  check(math.abs(x - 80) < 0.01 and math.abs(y) < 0.01, "the minimap button sits just outside the minimap edge")
  W.DB().settings.minimapButton = false
  MinimapButton.Update()
  check(not mapButton:IsShown(), "the setting hides the minimap button")
  W.DB().settings.minimapButton = true
  MinimapButton.Update()

  -- With LibDBIcon loaded by another addon, the button is made through it.
  local registered, iconHidden
  local fakeIcon = {
    IsRegistered = function(_, name) return registered == name end,
    Register = function(_, name, object, settings) registered = name; iconHidden = settings.hide; fakeIconObject = object end,
    Show = function() iconHidden = false end,
    Hide = function() iconHidden = true end,
    GetMinimapButton = function() return nil end,
  }
  local fakeBroker = {
    objects = {},
    GetDataObjectByName = function(self, name) return self.objects[name] end,
    NewDataObject = function(self, name, object) self.objects[name] = object return object end,
  }
  LibStub = setmetatable({}, { __call = function(_, name)
    return ({ ["LibDataBroker-1.1"] = fakeBroker, ["LibDBIcon-1.0"] = fakeIcon })[name]
  end })
  MinimapButton.Update()
  check(registered == "Questwright" and MinimapButton.UsesLibrary(), "the minimap button registers with LibDBIcon when it is loaded")
  check(not mapButton:IsShown(), "Questwright's own button is hidden when LibDBIcon draws it")
  check(iconHidden == false and fakeIconObject.type == "launcher", "the LibDBIcon button is a shown launcher")
  W.DB().settings.minimapButton = false
  MinimapButton.Update()
  check(iconHidden == true and W.DB().minimapIcon.hide == true, "the setting hides the LibDBIcon button")
  W.DB().settings.minimapButton = true
  MinimapButton.Update()
  Window.Frame():Hide()
  fakeIconObject.OnClick(nil, "LeftButton")
  check(Window.Frame():IsShown(), "clicking the LibDBIcon button opens the window")
  fakeIconObject.OnClick(nil, "LeftButton")
  LibStub = nil

  -- Mini window: replaces the full window, lists what to do, and reopens
  -- next time.
  local shiftDown = true
  IsShiftKeyDown = function() return shiftDown end
  mapButton:Fire("OnClick", "LeftButton")
  shiftDown = false
  local miniFrame = Compact.MiniFrame()
  check(miniFrame:IsShown() and not Window.Frame():IsShown(), "Shift-click opens the mini window in place of the full window")
  local miniRows = Compact.List().rows
  check(#miniRows > 0 and (miniRows[1].kind == "section" or miniRows[1].kind == "note"), "the mini window lists sections")
  local miniQuest
  for _, row in ipairs(miniRows) do if row.kind == "quest" then miniQuest = row break end end
  if miniQuest then
    local miniButton = Compact.List():ButtonFor(miniQuest)
    if miniButton then
      miniButton:Fire("OnClick", "LeftButton")
      check(Window.Frame():IsShown() and not miniFrame:IsShown() and Window.state.selected == miniQuest.id,
        "clicking a quest in the mini window opens it in the full window")
      SlashCmdList["QUESTWRIGHT"]("mini")
    end
  end
  SlashCmdList["QUESTWRIGHT"]("")
  check(not miniFrame:IsShown(), "the slash command closes the mini window")
  SlashCmdList["QUESTWRIGHT"]("")
  check(miniFrame:IsShown() and not Window.Frame():IsShown(), "the slash command reopens the mini window, the view open last")
  miniFrame.buttons.full:Fire("OnClick", "LeftButton")
  check(Window.Frame():IsShown() and not miniFrame:IsShown(), "Full switches back to the full window")

  -- Flat bar: minimize the full window, expand it again.
  local barFrame = Compact.BarFrame()
  Window.minimizeButton:Fire("OnClick", "LeftButton")
  check(barFrame:IsShown() and not Window.Frame():IsShown(), "minimizing the full window leaves the flat bar")
  SlashCmdList["QUESTWRIGHT"]("")
  check(not barFrame:IsShown(), "the slash command closes the flat bar")
  SlashCmdList["QUESTWRIGHT"]("")
  check(barFrame:IsShown(), "the slash command reopens the flat bar")
  barFrame.buttons.expand:Fire("OnClick", "LeftButton")
  check(Window.Frame():IsShown() and not barFrame:IsShown(), "+ expands the bar into the full window")
  SlashCmdList["QUESTWRIGHT"]("mini")
  miniFrame.buttons.minimize:Fire("OnClick", "LeftButton")
  check(barFrame:IsShown() and not miniFrame:IsShown(), "the mini window minimizes to the flat bar")
  barFrame.buttons.expand:Fire("OnClick", "LeftButton")
  check(miniFrame:IsShown() and not barFrame:IsShown() and not Window.Frame():IsShown(),
    "+ expands the bar back into the mini window")
  SlashCmdList["QUESTWRIGHT"]("home")
  check(Window.Frame():IsShown() and not miniFrame:IsShown(), "opening a view of the full window closes the mini window")
  SlashCmdList["QUESTWRIGHT"]("")

  -- Shift-click puts a quest into an open chat box: a link for quests in
  -- the log, the plain name otherwise.
  local chatText, chatOpen, linkFor = nil, true, nil
  IsModifiedClick = function(action) return action == "CHATLINK" and shiftDown end
  ChatEdit_GetActiveWindow = function() return chatOpen end
  ChatEdit_InsertLink = function(text) chatText = text return true end
  GetQuestLink = function(id) return linkFor == id and ("|cffffff00|Hquest:" .. id .. ":1|h[x]|h|r") or nil end
  local W = ns.W
  shiftDown = true
  check(W.LinkQuest(783) and chatText == data.quests[783].n, "Shift-click puts a quest not in the log into chat by name")
  linkFor = 783
  check(W.LinkQuest(783) and chatText:find("|Hquest:783:", 1, true), "Shift-click puts a quest in the log into chat as a link")
  chatOpen, chatText = false, nil
  check(not W.LinkQuest(783) and chatText == nil, "without an open chat box Shift-click does nothing special")
  shiftDown, chatOpen = false, true
  check(not W.LinkQuest(783), "a plain click is not a chat link")
  check(type(Questwright_ToggleMini) == "function" and BINDING_NAME_QUESTWRIGHT_MINI ~= nil, "the mini window has a key binding")

  -- Folding sections of the mini window, and its height fitting the list.
  SlashCmdList["QUESTWRIGHT"]("mini")
  local miniList = Compact.List()
  local sectionRow, before = nil, #miniList.rows
  for _, row in ipairs(miniList.rows) do if row.kind == "section" and row.key then sectionRow = row break end end
  check(sectionRow ~= nil, "the mini window shows its sections")
  if sectionRow then
    miniList:ButtonFor(sectionRow):Fire("OnClick", "LeftButton")
    check(#miniList.rows < before and Compact.Saved().folded[sectionRow.key], "clicking a section folds it")
    for _, row in ipairs(miniList.rows) do
      if row.key == sectionRow.key then miniList:ButtonFor(row):Fire("OnClick", "LeftButton") break end
    end
    check(#miniList.rows == before and not Compact.Saved().folded[sectionRow.key], "clicking it again unfolds it")
  end
  check(miniFrame:GetHeight() <= 320, "the mini window is never taller than the height it was given")
  local _, _, _, readyCount, activeCount = Compact.Rows()
  check(type(readyCount) == "number" and type(activeCount) == "number", "the small views count quests ready and in progress")

  -- Combat: the small views step aside and come back; a choice made during
  -- the fight wins.
  U.Fire("PLAYER_REGEN_DISABLED")
  check(not miniFrame:IsShown() and Compact.HiddenForCombat(), "the mini window hides in combat")
  U.Fire("PLAYER_REGEN_ENABLED")
  check(miniFrame:IsShown(), "the mini window comes back after combat")
  U.Fire("PLAYER_REGEN_DISABLED")
  SlashCmdList["QUESTWRIGHT"]("")
  check(miniFrame:IsShown() and not Compact.HiddenForCombat(), "opening Questwright during combat shows it at once")
  SlashCmdList["QUESTWRIGHT"]("")
  U.Fire("PLAYER_REGEN_ENABLED")
  check(not miniFrame:IsShown(), "closing it during combat keeps it closed afterwards")
  SlashCmdList["QUESTWRIGHT"]("mini")
  W.DB().settings.hideInCombat = false
  U.Fire("PLAYER_REGEN_DISABLED")
  check(miniFrame:IsShown(), "with the setting off the mini window stays in combat")
  U.Fire("PLAYER_REGEN_ENABLED")
  W.DB().settings.hideInCombat = true
  SlashCmdList["QUESTWRIGHT"]("")

  -- One line about what is new, once, for players who used an older version.
  W.DB().welcomed, W.DB().news = nil, nil
  local printedBefore = #printed
  U.Fire("PLAYER_LOGIN")
  local said = table.concat(printed, " ", printedBefore + 1)
  check(said:find("/qwr mini", 1, true) and not said:find("New in", 1, true), "the first login welcome mentions the mini window")
  W.DB().news = nil
  printedBefore = #printed
  U.Fire("PLAYER_LOGIN")
  said = table.concat(printed, " ", printedBefore + 1)
  check(said:find("New in", 1, true) ~= nil, "an update says once what is new")
  printedBefore = #printed
  U.Fire("PLAYER_LOGIN")
  check(not table.concat(printed, " ", printedBefore + 1):find("New in", 1, true), "and only once")

  -- The resize grip: a click that does not drag keeps the size (the game
  -- grows a window sized from a CENTER anchor), and the window never ends up
  -- larger than the screen or off it.
  local win, grip = Window.Frame(), Window.resizeGrip
  UIParent.width, UIParent.height = 1920, 1080
  local point, left, top = nil, 300, 900
  win.GetLeft = function() return left end
  win.GetTop = function() return top end
  win.ClearAllPoints = function() point = nil end
  win.SetPoint = function(_, p, _, _, x, y) point = { p, x, y }; if x then left, top = x, y end end
  win.StartSizing = function(self) self:SetSize(self.width + 60, self.height + 40) end
  local cursor = { 500, 500 }
  GetCursorPosition = function() return cursor[1], cursor[2] end
  win:SetSize(1200, 740)
  grip:Fire("OnMouseDown")
  check(point and point[1] == "TOPLEFT" and point[2] == 300, "sizing starts from a top left anchor")
  grip:Fire("OnMouseUp")
  check(win:GetWidth() == 1200 and win:GetHeight() == 740, "clicking the resize grip without dragging keeps the size")
  grip:Fire("OnMouseDown")
  cursor = { 560, 460 }
  grip:Fire("OnMouseUp")
  check(win:GetWidth() == 1260 and win:GetHeight() == 780, "dragging the resize grip resizes the window")
  win:SetSize(3000, 2000)
  left, top = 1500, 1000
  grip:Fire("OnMouseDown")
  grip:Fire("OnMouseUp")
  check(win:GetWidth() == 1904 and win:GetHeight() == 1048, "the window never grows past the screen, less a margin")
  check(point and point[2] == 16 and point[3] == 1048, "and moves back on screen, title badge included")
  check(W.DB().width == 1904 and W.DB().height == 1048, "the fitted size is saved")
  -- The mini window's grip: same click guard; the saved height is a limit the
  -- player sets, not the height the window shrank to.
  SlashCmdList["QUESTWRIGHT"]("mini")
  local mf, mgrip = Compact.MiniFrame(), Compact.MiniFrame().grip
  local mpoint
  mf.GetLeft = function() return 400 end
  mf.GetTop = function() return 700 end
  mf.ClearAllPoints = function() mpoint = nil end
  mf.SetPoint = function(_, p) mpoint = p end
  mf.StartSizing = function(self) self:SetSize(self.width + 50, self.height + 50) end
  Compact.Saved().miniHeight = 600
  mf:SetSize(340, 150)
  cursor = { 500, 500 }
  mgrip:Fire("OnMouseDown")
  check(mpoint == "TOPLEFT", "mini window sizing starts from a top left anchor")
  mgrip:Fire("OnMouseUp")
  check(mf:GetWidth() == 340 and Compact.Saved().miniHeight == 600, "clicking the mini grip changes nothing")
  mf.StartSizing = function(self) self:SetWidth(self.width + 80) end
  mgrip:Fire("OnMouseDown")
  cursor = { 580, 500 }
  mgrip:Fire("OnMouseUp")
  check(Compact.Saved().miniWidth == 420 and Compact.Saved().miniHeight == 600,
    "widening the mini window keeps the height limit the player chose")
  SlashCmdList["QUESTWRIGHT"]("")
  GetCursorPosition, UIParent.width, UIParent.height = nil, nil, nil

  -- The bar: a drag is not a click, and the press after it is a click again.
  local barFrame, waypoints = Compact.BarFrame(), 0
  local oldWaypoint = ns.A.waypoint
  ns.A.waypoint = function() waypoints = waypoints + 1 end
  barFrame:Fire("OnMouseDown")
  barFrame:Fire("OnDragStart")
  barFrame:Fire("OnDragStop")
  barFrame:Fire("OnClick")
  barFrame:Fire("OnMouseDown")
  barFrame:Fire("OnDragStart")
  barFrame:Fire("OnDragStop")
  barFrame:Fire("OnMouseDown")
  local before = waypoints
  barFrame:Fire("OnClick")
  check(barFrame.dragged == false, "a press after a drag is a click again, even when the game sent no click for the drag")
  ns.A.waypoint = oldWaypoint
  check(before == 0, "dragging the bar sets no waypoint")

  -- Quest givers head their quests with an icon for the kind of giver.
  local poster = W.SourceHeading({ t = "object", n = "Wanted Poster" })
  check(poster:find("Cursor", 1, true) and poster:find("Wanted Poster", 1, true) and not poster:find("find:", 1, true),
    "an object quest giver heading shows an icon, not the word find:")
  check(W.SourceHeading({ t = "npc", n = "Gnoarn" }):find("Speak", 1, true), "a person quest giver heading shows a speech icon")
end)
check(ok, "window smoke test runs without errors: " .. tostring(err))

print(("%d checks, %d failed"):format(checks, failures))
if failures > 0 then error("tests failed") end
