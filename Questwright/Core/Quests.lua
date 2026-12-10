-- Quest knowledge: who can do a quest, its status and why, where it starts,
-- what it asks for, where that is, how chains fit together, and what to do
-- next. No frames here, so this file runs in tests with a fake State.api.
local _, ns = ...
local U, State, data = ns.U, ns.State, ns.data
local EMPTY = U.EMPTY

local Q = {}
ns.Q = Q

--------------------------------------------------------------------------------
-- Caches. Viewer caches hold results that depend only on who is looking
-- (class, faction, race); status caches are dropped whenever State changes.
--------------------------------------------------------------------------------

--------------------------------------------------------------------------------
-- Faction versions. Some quests, NPCs and objects differ for Alliance and
-- Horde (QuestieDB's faction corrections). Data keeps the shared fields and
-- adds fa / fh: only the fields that differ for that faction, false for a
-- field that faction does not have. ApplyFaction copies the viewer's table
-- over the entry (keeping the shared values to switch back), so the rest of
-- the code reads data.quests[id] as usual.
--------------------------------------------------------------------------------

local NONE = {}           -- marks a shared field that was nil
local versioned           -- entries with fa or fh
local appliedFaction = false
local npcIndex, itemIndex -- reverse index for tooltips (built from givers)

function Q.ApplyFaction(faction)
  faction = faction or "?"
  if faction == appliedFaction then return end
  if not versioned then
    versioned = {}
    for _, kind in ipairs({ "quests", "npcs", "objects" }) do
      for _, entry in pairs(data[kind] or EMPTY) do
        if entry.fa or entry.fh then versioned[#versioned + 1] = entry end
      end
    end
  end
  for _, entry in ipairs(versioned) do
    local shared = entry.shared
    if shared then
      for key, value in pairs(shared) do
        if value == NONE then entry[key] = nil else entry[key] = value end
      end
    else
      shared = {}
      entry.shared = shared
    end
    local own = (faction == "A" and entry.fa) or (faction == "H" and entry.fh) or nil
    for key, value in pairs(own or EMPTY) do
      if shared[key] == nil then
        local current = entry[key]
        if current == nil then shared[key] = NONE else shared[key] = current end
      end
      if value == false then entry[key] = nil else entry[key] = value end
    end
  end
  appliedFaction = faction
  npcIndex, itemIndex = nil, nil
end

local viewerCache = { key = false }
local function forViewer()
  local key = State.Player().key or "?"
  if viewerCache.key ~= key then
    Q.ApplyFaction(State.Player().faction)
    viewerCache = { key = key, followers = {}, steps = {}, layouts = {}, blobs = {}, visible = {},
      sources = {}, enders = {}, itemSpawns = {} }
  end
  return viewerCache
end

local statusCache = { version = -1 }
-- Status depends on the faction's version of the data, so the viewer is
-- settled first.
local function forState()
  forViewer()
  if statusCache.version ~= State.version then
    statusCache = { version = State.version, status = {}, reason = {}, xp = {}, goals = {} }
  end
  return statusCache
end

--- Drops every cache (tests use this after changing data or fakes).
function Q.Reset()
  viewerCache = { key = false }
  statusCache = { version = -1 }
  -- Data may have changed: find versioned entries again and reapply (each
  -- entry restores its shared values first).
  versioned, appliedFaction = nil, false
end

--------------------------------------------------------------------------------
-- Names and places
--------------------------------------------------------------------------------

function Q.Quest(id) return data.quests[id] end

function Q.ZoneName(zoneId)
  local zone = zoneId and data.zones[zoneId]
  return zone and zone.n or nil
end

-- Classes in quest class masks, by bit.
Q.CLASS_NAMES = {
  [1] = "Warrior", [2] = "Paladin", [4] = "Hunter", [8] = "Rogue", [16] = "Priest",
  [64] = "Shaman", [128] = "Mage", [256] = "Warlock", [1024] = "Druid",
}

Q.SKILL_NAMES = {
  [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [197] = "Tailoring",
  [202] = "Engineering", [333] = "Enchanting", [182] = "Herbalism", [186] = "Mining",
  [393] = "Skinning", [129] = "First Aid", [185] = "Cooking", [356] = "Fishing", [762] = "Riding",
}

-- Reputation values where each standing starts (Neutral = 0).
local STANDINGS = {
  { -42000, "Hated" }, { -6000, "Hostile" }, { -3000, "Unfriendly" }, { 0, "Neutral" },
  { 3000, "Friendly" }, { 9000, "Honored" }, { 21000, "Revered" }, { 42000, "Exalted" },
}

--- "Friendly", or "Friendly +500" for a value inside a standing.
function Q.StandingText(value)
  local name, base = "Hated", -42000
  for _, standing in ipairs(STANDINGS) do
    if value >= standing[1] then base, name = standing[1], standing[2] end
  end
  if value > base then return name .. " +" .. (value - base) end
  return name
end

function Q.FactionName(factionId)
  return State.api.factionName(factionId) or data.factions[factionId] or ("faction " .. factionId)
end

--- The entrance of a dungeon for this character: map, x, y.
function Q.Entrance(zone)
  local parent, x, y = zone.pz, zone.x, zone.y
  if zone.hpz and State.Player().faction == "H" then parent, x, y = zone.hpz, zone.hx, zone.hy end
  parent = parent and data.zones[parent]
  if not (parent and parent.map and x and y) then return nil end
  return parent.map, x, y
end

-- uiMap id -> zone id, for zones that are their own map.
local zoneOfMap
function Q.ZoneForMap(map)
  if not zoneOfMap then
    zoneOfMap = {}
    for zoneId, zone in pairs(data.zones) do
      if zone.map and not zone.dungeon then zoneOfMap[zone.map] = zoneId end
      for _, inside in ipairs(zone.maps or EMPTY) do zoneOfMap[inside] = zoneOfMap[inside] or zoneId end
    end
  end
  return map and zoneOfMap[map] or nil
end

--------------------------------------------------------------------------------
-- Who can do a quest
--------------------------------------------------------------------------------

--- False for quests of another class, the other faction or another race.
function Q.IsVisible(id)
  local quest = data.quests[id]
  if not quest then return false end
  local visible = forViewer().visible
  local known = visible[id]
  if known ~= nil then return known end
  local viewer = State.Player()
  known = true
  if quest.c and viewer.class and not U.HasBit(quest.c, viewer.class) then known = false
  elseif quest.f and viewer.faction and viewer.faction ~= quest.f then known = false
  elseif quest.ra and viewer.race and not U.HasBit(quest.ra, viewer.race) then known = false end
  visible[id] = known
  return known
end

--------------------------------------------------------------------------------
-- Status
--------------------------------------------------------------------------------

-- An "all" entry is met when it is done or, unless it is listed as strict
-- (sx), when one of the quests it excludes was done instead.
local function groupEntryMet(quest, pre)
  if State.IsCompleted(pre) then return true end
  for _, strict in ipairs(quest.sx or EMPTY) do
    if strict == pre then return false end
  end
  local other = data.quests[pre]
  for _, alternative in ipairs(other and other.ex or EMPTY) do
    if State.IsCompleted(alternative) then return true end
  end
  return false
end

-- Calls onMissing(pre) for each prerequisite not met: every "all" entry not
-- met, the "any" group when none of it is done, and a parent that is
-- neither in the log nor done. As in the game's data, a quest with an "any"
-- group ignores its "all" group. Stops when onMissing returns true.
local function eachMissing(quest, onMissing)
  if not quest.any then
    for _, pre in ipairs(quest.all or EMPTY) do
      if not groupEntryMet(quest, pre) and onMissing(pre) then return true end
    end
  end
  if quest.any then
    local satisfied = false
    for _, pre in ipairs(quest.any) do
      if State.IsCompleted(pre) then satisfied = true break end
    end
    if not satisfied then
      for _, pre in ipairs(quest.any) do
        if onMissing(pre) then return true end
      end
    end
  end
  -- A child quest is offered only while its parent is in the log.
  if quest.par and not State.InLog(quest.par) and onMissing(quest.par) then
    return true
  end
  return false
end

local function stop() return true end

--- Quests that still block this one (the whole "any" group when none of it
--- is done).
function Q.Missing(id)
  local missing = {}
  eachMissing(data.quests[id], function(pre) missing[#missing + 1] = pre end)
  return missing
end

local function takenOrDone(id)
  return State.IsCompleted(id) or State.InLog(id)
end

-- Status and the reason for it. Reasons: { kind, ... } (see Q.ReasonText).
local function computeStatus(id)
  local quest = data.quests[id]
  if State.IsCompleted(id) and not quest.rep then return "done" end
  if State.InLog(id) then return State.IsReady(id) and "ready" or "active" end
  for _, other in ipairs(quest.ex or EMPTY) do
    if takenOrDone(other) then return "blocked", { "chose", other } end
  end
  if quest.bc and takenOrDone(quest.bc) then return "blocked", { "skipped", quest.bc } end
  -- The next quest of a chain, once taken or done, closes this one.
  if quest.nx and takenOrDone(quest.nx) then return "blocked", { "skipped", quest.nx } end
  if quest.par and State.IsCompleted(quest.par) and not State.InLog(quest.par) then
    return "blocked", { "parentDone", quest.par }
  end
  if quest.uc and State.IsCompleted(quest.uc) then return "blocked", { "until", quest.uc } end
  if quest.dq and State.InLog(quest.dq) then return "blocked", { "disabled", quest.dq } end
  if quest.rs then
    local known = State.api.knowsSpell and State.api.knowsSpell(math.abs(quest.rs))
    if known ~= nil and known ~= (quest.rs > 0) then return "blocked", { quest.rs > 0 and "spell" or "spellKnown" } end
  end
  local level = State.Level()
  if quest.ml and level > quest.ml then return "blocked", { "maxLevel", quest.ml } end
  if quest.xr then
    local value = State.Reputation(quest.xr[1])
    if value and value >= quest.xr[2] then return "blocked", { "repHigh", quest.xr[1], quest.xr[2] } end
  end
  if eachMissing(quest, stop) then return "locked", { "quests" } end
  if quest.sw and not takenOrDone(quest.sw) then return "locked", { "startsWith", quest.sw } end
  if quest.sk then
    local rank = State.Skill(quest.sk[1])
    if rank and rank < quest.sk[2] then return "skill", { "skill", quest.sk[1], quest.sk[2], rank } end
  end
  if quest.mr then
    local value = State.Reputation(quest.mr[1])
    if value and value < quest.mr[2] then return "rep", { "rep", quest.mr[1], quest.mr[2], value } end
  end
  if quest.r and level < quest.r then return "level", { "level", quest.r } end
  if quest.rep and State.IsCompleted(id) then return "available", { "again" } end
  return "available"
end

--- One of: done, ready (objectives complete), active (in the log),
--- available, level (needs a higher level), locked (needs earlier quests),
--- skill (profession too low), rep (reputation too low), blocked (an
--- alternative was taken, the quest was skipped, or the character is past it).
function Q.Status(id)
  local cache = forState()
  local status = cache.status[id]
  if not status then
    local reason
    status, reason = computeStatus(id)
    cache.status[id] = status
    cache.reason[id] = reason or false
  end
  return status
end

--- The reason behind a status, as data: { kind, ... } or nil.
function Q.Reason(id)
  Q.Status(id)
  return forState().reason[id] or nil
end

function Q.InLog(status) return status == "active" or status == "ready" end

-- How each status reads, short.
Q.STATUS_TEXT = {
  done = "Done", ready = "Ready to turn in", active = "In your log", available = "Available",
  level = "Needs a higher level", locked = "Needs earlier quests", skill = "Needs a profession",
  rep = "Needs reputation", blocked = "Closed to you",
}

--- Why a quest has its status, as one sentence, or nil.
function Q.ReasonText(id)
  local status, reason = Q.Status(id), Q.Reason(id)
  if status == "locked" then
    local names = {}
    for _, pre in ipairs(Q.Missing(id)) do
      if Q.IsVisible(pre) then names[#names + 1] = data.quests[pre].n end
    end
    local quest = data.quests[id]
    local joiner = (quest.any and #quest.any > 1 and not (quest.all and #quest.all > 0)) and " or " or ", "
    if #names == 0 then return "Needs a quest your character cannot see." end
    return "Needs: " .. table.concat(names, joiner) .. "."
  end
  if not reason then return nil end
  local kind = reason[1]
  if kind == "level" then
    return ("Needs level %d (you are %d)."):format(reason[2], State.Level())
  elseif kind == "chose" then
    return "You took " .. data.quests[reason[2]].n .. " instead."
  elseif kind == "skipped" then
    return "Leads to " .. data.quests[reason[2]].n .. ", which you already have."
  elseif kind == "parentDone" then
    return "Only while " .. data.quests[reason[2]].n .. " is in your log."
  elseif kind == "until" then
    return "Closed once " .. data.quests[reason[2]].n .. " is done."
  elseif kind == "disabled" then
    return "Not offered while " .. data.quests[reason[2]].n .. " is in your log."
  elseif kind == "spell" then
    return "Needs a spell you have not learned."
  elseif kind == "spellKnown" then
    return "Only for characters who have not learned its spell yet."
  elseif kind == "startsWith" then
    return "Offered once you take " .. data.quests[reason[2]].n .. "."
  elseif kind == "maxLevel" then
    return ("Only up to level %d."):format(reason[2])
  elseif kind == "repHigh" then
    return "Only below " .. Q.StandingText(reason[3]) .. " with " .. Q.FactionName(reason[2]) .. "."
  elseif kind == "skill" then
    return ("Needs %s %d (you have %d)."):format(Q.SKILL_NAMES[reason[2]] or "a profession", reason[3], reason[4])
  elseif kind == "rep" then
    return "Needs " .. Q.StandingText(reason[3]) .. " with " .. Q.FactionName(reason[2])
      .. " (you are " .. Q.StandingText(reason[4]) .. ")."
  elseif kind == "again" then
    return "Repeatable: you can do it again."
  end
  return nil
end

--------------------------------------------------------------------------------
-- Difficulty: the Classic quest colors
--------------------------------------------------------------------------------

--- The highest quest level that gives a character no experience worth
--- having (grey quests), by the Classic rule.
function Q.GreyLevel(level)
  if level <= 5 then return 0 end
  if level <= 39 then return level - 5 - math.floor(level / 10) end
  return level - 1 - math.floor(level / 5)
end

Q.DIFFICULTY_COLORS = {
  impossible = "ffff2020", hard = "ffff8040", normal = "ffffd100", easy = "ff40c040", trivial = "ff808080",
}

--- impossible (red), hard (orange), normal (yellow), easy (green) or
--- trivial (grey), for a quest level and a character level.
function Q.Difficulty(questLevel, level)
  level = level or State.Level()
  if not questLevel or questLevel <= 0 then return "normal" end
  local diff = questLevel - level
  if diff >= 5 then return "impossible" end
  if diff >= 3 then return "hard" end
  if diff >= -2 then return "normal" end
  if questLevel > Q.GreyLevel(level) then return "easy" end
  return "trivial"
end

--- True for a quest 5 or more levels above the character (red). Such a
--- quest can often be picked up, but it is never offered as something to do
--- now: not in Pick up nearby, the Next line or the quest giver pins.
function Q.TooHigh(id, level)
  local quest = data.quests[id]
  return Q.Difficulty(quest and quest.l, level) == "impossible"
end

function Q.DifficultyColor(id, level)
  local quest = data.quests[id]
  return Q.DIFFICULTY_COLORS[Q.Difficulty(quest and quest.l, level)]
end

--- Short labels for what kind of quest this is: Elite, Dungeon, Raid, PvP,
--- Class, Profession, Repeatable, Daily, Weekly, Breadcrumb.
function Q.Tags(id)
  local quest, tags = data.quests[id], {}
  local zone = quest.z and data.zones[quest.z]
  local goalKind = zone and zone.dungeon and Q.GoalKindOfZone(quest.z)
  if goalKind == "raid" or (quest.qf and U.HasBit(quest.qf, 64)) then tags[#tags + 1] = "Raid"
  elseif goalKind == "battleground" then tags[#tags + 1] = "PvP"
  elseif goalKind == "dungeon" then tags[#tags + 1] = "Dungeon"
  elseif Q.HasEliteTarget(id) then tags[#tags + 1] = "Elite" end
  if quest.c then tags[#tags + 1] = "Class" end
  if quest.sk then tags[#tags + 1] = Q.SKILL_NAMES[quest.sk[1]] or "Profession" end
  if quest.qf and U.HasBit(quest.qf, 4096) then tags[#tags + 1] = "Daily"
  elseif quest.qf and U.HasBit(quest.qf, 32768) then tags[#tags + 1] = "Weekly"
  elseif quest.rep then tags[#tags + 1] = "Repeatable" end
  if quest.bc then tags[#tags + 1] = "Breadcrumb" end
  return tags
end

--- True when a creature the quest asks you to kill is elite.
function Q.HasEliteTarget(id)
  for _, objective in ipairs(data.quests[id].ob or EMPTY) do
    local kind, target = objective[1], objective[2]
    if kind == 1 then
      local npc = data.npcs[target]
      if npc and npc.e and npc.e > 0 and npc.e ~= 4 then return true end
    elseif kind == 3 then
      local item = data.items[target]
      for _, dropper in ipairs(item and item.d or EMPTY) do
        local npc = data.npcs[dropper]
        if npc and npc.e and npc.e > 0 and npc.e ~= 4 and #item.d == 1 then return true end
      end
    end
  end
  return false
end

local kindOfZone
function Q.GoalKindOfZone(zoneId)
  if not kindOfZone then
    kindOfZone = {}
    for _, goal in ipairs(data.goals) do kindOfZone[goal.z] = goal.kind end
  end
  return kindOfZone[zoneId]
end

--------------------------------------------------------------------------------
-- Where things are
--------------------------------------------------------------------------------
-- An entity's spawns are { {zone, count, packed point, ...}, ... }, most
-- spawns first. A spot is { zone = id, x = %, y = % } (x and y may be nil).

local function entity(kind, id)
  if kind == "npc" then return data.npcs[id] end
  if kind == "object" then return data.objects[id] end
  return data.items[id]
end

--- The first spot of a spawn list, preferring one in zone.
local function spotOf(spawns, zone)
  local chosen
  for _, entry in ipairs(spawns or EMPTY) do
    if zone and entry[1] == zone then chosen = entry break end
  end
  chosen = chosen or (spawns and spawns[1])
  if not chosen then return nil end
  local x, y
  if chosen[3] then x, y = U.Point(chosen[3]) end
  return { zone = chosen[1], x = x, y = y, count = chosen[2] }
end
Q.SpotOf = spotOf

-- Spawns of an item's sources merged per zone (counts added, points joined).
local function itemSpawns(item)
  local byZone, order = {}, {}
  local function add(spawns)
    for _, entry in ipairs(spawns or EMPTY) do
      local merged = byZone[entry[1]]
      if not merged then
        merged = { entry[1], 0 }
        byZone[entry[1]] = merged
        order[#order + 1] = merged
      end
      merged[2] = merged[2] + entry[2]
      for index = 3, #entry do
        if #merged < 18 then merged[#merged + 1] = entry[index] end
      end
    end
  end
  for _, npcId in ipairs(item.d or EMPTY) do add((data.npcs[npcId] or EMPTY).sp) end
  for _, objectId in ipairs(item.od or EMPTY) do add((data.objects[objectId] or EMPTY).sp) end
  table.sort(order, function(a, b) return a[2] > b[2] end)
  return order
end

--- Spawns for an entity of any kind: an item's are the spawns of the mobs
--- and containers it drops from.
function Q.Spawns(kind, id)
  local thing = entity(kind, id)
  if not thing then return EMPTY end
  if kind == "item" then
    -- Drop spawns follow the faction's version of the data, so they are
    -- kept per viewer.
    local cache = forViewer().itemSpawns
    local spawns = cache[id]
    if not spawns then
      spawns = itemSpawns(thing)
      cache[id] = spawns
    end
    return spawns
  end
  return thing.sp or EMPTY
end

-- A source is { t = "npc" | "object" | "item", id, n = name, sub = title,
-- from = the one mob it drops from, k = how many mobs and containers drop
-- it, spawns }.
local function makeSource(kind, id)
  local thing = entity(kind, id)
  if not thing then return nil end
  local source = { t = kind, id = id, n = thing.n, sub = thing.sub, spawns = Q.Spawns(kind, id) }
  if kind == "item" then
    local droppers = (thing.d and #thing.d or 0) + (thing.od and #thing.od or 0)
    if thing.dk then
      source.k = thing.dk
    elseif droppers == 1 then
      local single = (thing.d and data.npcs[thing.d[1]]) or (thing.od and data.objects[thing.od[1]])
      source.from = single and single.n
    elseif droppers > 1 then
      source.k = droppers
    end
  end
  return source
end

--- Every way to pick a quest up: NPCs, objects found in the world and items
--- that drop. Shared; do not change.
function Q.Sources(id)
  local sourceCache = forViewer().sources
  local list = sourceCache[id]
  if list then return list end
  list = {}
  local quest = data.quests[id]
  for _, n in ipairs(quest.sn or EMPTY) do list[#list + 1] = makeSource("npc", n) end
  for _, o in ipairs(quest.so or EMPTY) do list[#list + 1] = makeSource("object", o) end
  for _, i in ipairs(quest.si or EMPTY) do list[#list + 1] = makeSource("item", i) end
  sourceCache[id] = list
  return list
end

--- Where a quest is turned in (the first NPC or object), or nil.
function Q.Ender(id)
  local enderCache = forViewer().enders
  local ender = enderCache[id]
  if ender ~= nil then return ender or nil end
  local quest = data.quests[id]
  ender = (quest.en and makeSource("npc", quest.en[1])) or (quest.eo and makeSource("object", quest.eo[1])) or false
  enderCache[id] = ender
  return ender or nil
end

local SOURCE_WORDS = {
  npc = { short = "", long = "Talk to ", after = "" },
  object = { short = "find: ", long = "Find ", after = " (in the world)" },
  item = { short = "loot: ", long = "Loot ", after = "" },
}

--- "Marshal McBride", "find: Wanted Poster", "loot: An Unsent Letter
--- (Edwin VanCleef)"; long: "Talk to ...", "Find ... (in the world)",
--- "Loot X from Y"; bare: the name without the "find: " or "loot: " word,
--- for places that show the kind of source another way.
function Q.SourceText(source, long, bare)
  local words = SOURCE_WORDS[source.t] or SOURCE_WORDS.npc
  if bare then words = SOURCE_WORDS.npc end
  local from = ""
  if source.from then
    from = long and (" from " .. source.from) or (" (" .. source.from .. ")")
  elseif source.k then
    from = long and (" from " .. source.k .. " kinds of mob") or (" (" .. source.k .. " kinds of mob)")
  end
  return (long and words.long or words.short) .. source.n .. (long and words.after or "") .. from
end

-- Number of zones a quest can be picked up in, over every source.
local function pickupPlaces(id)
  local total = 0
  for _, source in ipairs(Q.Sources(id)) do total = total + #source.spawns end
  return total
end

--- Where the player goes next for a quest: the turn-in while it is in the
--- log, a pickup otherwise (one in zone first). Returns source, spot,
--- isTurnIn, number of other pickup places.
function Q.Place(id, status, zone)
  if Q.InLog(status or Q.Status(id)) then
    local ender = Q.Ender(id)
    return ender, ender and spotOf(ender.spawns, zone), true, 0
  end
  local sources = Q.Sources(id)
  if zone then
    for _, source in ipairs(sources) do
      for _, entry in ipairs(source.spawns) do
        if entry[1] == zone then return source, spotOf(source.spawns, zone), false, pickupPlaces(id) - 1 end
      end
    end
  end
  local first = sources[1]
  if not first then return nil, nil, false, 0 end
  return first, spotOf(first.spawns), false, pickupPlaces(id) - 1
end

--- "Elwynn Forest (48.9, 41.6)" or "Elwynn Forest".
function Q.SpotText(spot)
  if not spot then return "" end
  local name = Q.ZoneName(spot.zone) or "?"
  if spot.x then return name .. " (" .. U.Coords(spot.x, spot.y) .. ")" end
  return name
end

--- One line for lists: "Marshal McBride, Elwynn Forest",
--- "turn in: Marshal Dughan, Elwynn Forest", "+2 other places".
function Q.PlaceText(id, status, zone)
  local source, spot, turnIn, others = Q.Place(id, status, zone)
  if not source then return "" end
  local text = Q.SourceText(source)
  local zoneName = spot and Q.ZoneName(spot.zone)
  if zoneName then text = text .. ", " .. zoneName end
  if turnIn then text = "turn in: " .. text end
  if others > 0 then text = text .. " |cff4fc3f7+" .. U.Plural(others, "other place") .. "|r" end
  return text
end

--- Every way to pick a quest up, one line each: "Talk to X: Elwynn Forest".
function Q.PickupLines(id)
  local lines = {}
  for _, source in ipairs(Q.Sources(id)) do
    local names = {}
    for index, entry in ipairs(source.spawns) do
      if index > 3 then break end
      names[#names + 1] = Q.SpotText(spotOf({ entry }))
    end
    local extra = #source.spawns - math.min(#source.spawns, 3)
    local where = table.concat(names, ", ") .. (extra > 0 and (" +" .. extra .. " more") or "")
    lines[#lines + 1] = Q.SourceText(source, true) .. (where ~= "" and (": " .. where) or "")
  end
  return lines
end

--- A map point for a waypoint, or nil. Places inside a dungeon resolve to
--- its entrance. spot comes from Q.Place or Q.SpotOf.
function Q.TargetFor(spot, title)
  if not spot then return nil end
  local area = data.zones[spot.zone]
  if not area then return nil end
  if area.dungeon then
    local map, x, y = Q.Entrance(area)
    if not map then return nil end
    return { map = map, x = x, y = y, title = area.n .. " entrance" .. (title and (": " .. title) or "") }
  end
  if not (area.map and spot.x) then return nil end
  return { map = area.map, x = spot.x, y = spot.y, title = title or area.n }
end

--- The waypoint for where to go next for a quest, or nil.
function Q.Target(id, status, zone)
  local source, spot = Q.Place(id, status or Q.Status(id), zone)
  if not source then return nil end
  return Q.TargetFor(spot, source.n .. " (" .. data.quests[id].n .. ")")
end

--------------------------------------------------------------------------------
-- Objectives: what a quest asks for and where to do it
--------------------------------------------------------------------------------

local OBJECTIVE_VERBS = { [1] = "Kill", [2] = "Use", [3] = "Collect", [4] = "Reach", [5] = "Kill" }

-- Talk-to objectives are NPCs that are not hostile to the player.
local function friendly(npc)
  local side = State.Player().faction
  return npc and npc.fr and side and npc.fr:find(side, 1, true) ~= nil
end

--- What the quest asks for, from the data: { { verb, text, kind, ids =
--- {...} or id, spawns, level = "5-6", where = "drops from X" }, ... }.
--- kind is "npc", "object", "item", "rep" or "explore".
function Q.Objectives(id)
  local quest, out = data.quests[id], {}
  for _, objective in ipairs(quest.ob or EMPTY) do
    local kind, target, extra = objective[1], objective[2], objective[3]
    local entry = { verb = OBJECTIVE_VERBS[kind] }
    if kind == 1 then
      local npc = data.npcs[target]
      if npc then
        entry.kind, entry.id, entry.text = "npc", target, extra or npc.n
        entry.spawns = npc.sp or EMPTY
        if friendly(npc) then entry.verb = "Talk to" end
        if npc.l then entry.level = npc.h and (npc.l .. "-" .. npc.h) or tostring(npc.l) end
        if npc.e and npc.e > 0 and npc.e ~= 4 then entry.elite = true end
      end
    elseif kind == 2 then
      local object = data.objects[target]
      if object then entry.kind, entry.id, entry.text, entry.spawns = "object", target, extra or object.n, object.sp or EMPTY end
    elseif kind == 3 then
      local item = data.items[target]
      if item then
        entry.kind, entry.id, entry.text = "item", target, extra or item.n
        entry.spawns = Q.Spawns("item", target)
        local source = makeSource("item", target)
        if source and source.from then entry.where = "drops from " .. source.from
        elseif source and source.k then entry.where = "drops from " .. source.k .. " kinds of mob" end
        if item.v and not entry.where then
          local vendor = data.npcs[item.v[1]]
          entry.where = vendor and ("sold by " .. vendor.n) or nil
        end
      end
    elseif kind == 4 then
      entry.kind, entry.id = "rep", target
      entry.text = Q.StandingText(extra) .. " with " .. Q.FactionName(target)
      entry.spawns = EMPTY
    elseif kind == 5 then
      local first = data.npcs[target[1]]
      local merged = {}
      for _, npcId in ipairs(target) do
        for _, spawn in ipairs((data.npcs[npcId] or EMPTY).sp or EMPTY) do merged[#merged + 1] = spawn end
      end
      entry.kind, entry.ids, entry.spawns = "npc", target, merged
      entry.text = extra or (first and first.n) or "?"
    end
    if entry.kind then out[#out + 1] = entry end
  end
  if quest.tr then
    local spot = quest.tr[2] and { zone = quest.tr[2] }
    if spot and quest.tr[3] then spot.x, spot.y = U.Point(quest.tr[3]) end
    out[#out + 1] = { verb = "Explore", kind = "explore", text = quest.tr[1] or "Explore",
      spot = spot, spawns = spot and { { quest.tr[2], 1, quest.tr[3] } } or EMPTY }
  end
  return out
end

local function plain(text)
  return ((text or ""):lower():gsub("%d+%s*/%s*%d+", ""):gsub("[:%-]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

local progressCache = { stamp = -1, byId = {} }

-- How well a live line fits a data objective name: 3 exact (after removing
-- "slain"), 2 the line contains the name (longer names score first through
-- the caller's ordering), 1 the name contains the line, 0 no match.
local function fit(name, text)
  local bare = text:gsub(" slain$", ""):gsub("^slain ", "")
  if bare == name then return 3 end
  if text:find(name, 1, true) then return 2 end
  if bare ~= "" and name:find(bare, 1, true) then return 1 end
  return 0
end

--- The quest's objectives (as Q.Objectives) with the game's live progress
--- attached while it is in the log: objective.live = { text, finished,
--- have, need }. Lines are matched to data objectives by name, best fit
--- and longest name first; the rest are paired in order when the counts
--- agree. The game's area-trigger lines go with the exploration objective.
--- Second result: live lines that match nothing. Cached per quest until
--- the log or progress changes; do not change the results.
function Q.Progress(id)
  if progressCache.stamp ~= State.progress then progressCache = { stamp = State.progress, byId = {} } end
  local known = progressCache.byId[id]
  if known then return known[1], known[2] end
  local objectives = Q.Objectives(id)
  local extra = {}
  local inLog = State.InLog(id)
  local live = inLog and State.api.objectives(id)
  if live and #live > 0 then
    local used, lines = {}, {}
    for index, line in ipairs(live) do lines[index] = plain(line.text) end
    -- Exploration: the game marks it as an "event" line.
    for _, objective in ipairs(objectives) do
      if objective.kind == "explore" then
        for index, line in ipairs(live) do
          if not used[index] and line.type == "event" then
            objective.live, used[index] = line, true
            break
          end
        end
      end
    end
    -- Every name against every line; best fits first, longer names first.
    local pairs_ = {}
    for objectiveIndex, objective in ipairs(objectives) do
      local name = plain(objective.text)
      if name ~= "" and objective.kind ~= "explore" then
        for index in ipairs(live) do
          local score = fit(name, lines[index])
          if score > 0 then
            pairs_[#pairs_ + 1] = { score = score, length = #name, objective = objectiveIndex, line = index }
          end
        end
      end
    end
    table.sort(pairs_, function(a, b)
      if a.score ~= b.score then return a.score > b.score end
      if a.length ~= b.length then return a.length > b.length end
      if a.objective ~= b.objective then return a.objective < b.objective end
      return a.line < b.line
    end)
    for _, pair in ipairs(pairs_) do
      local objective = objectives[pair.objective]
      if not objective.live and not used[pair.line] then
        objective.live, used[pair.line] = live[pair.line], true
      end
    end
    local unmatched, rest = {}, {}
    for _, objective in ipairs(objectives) do
      if not objective.live and objective.kind ~= "explore" then unmatched[#unmatched + 1] = objective end
    end
    for index, line in ipairs(live) do
      if not used[index] then rest[#rest + 1] = line end
    end
    if #unmatched == #rest then
      for index, objective in ipairs(unmatched) do objective.live = rest[index] end
    else
      extra = rest
    end
  end
  -- An exploration objective without a line of its own is done once the
  -- quest is complete.
  if inLog then
    for _, objective in ipairs(objectives) do
      if objective.kind == "explore" and not objective.live and State.IsReady(id) then
        objective.live = { text = objective.text, finished = true }
      end
    end
  end
  progressCache.byId[id] = { objectives, extra }
  return objectives, extra
end

--- True when the quest still needs something from this NPC: an unfinished
--- objective to kill or talk to it, or to collect an item it drops.
function Q.NeedsNPC(id, npcId)
  for _, objective in ipairs((Q.Progress(id))) do
    if not (objective.live and objective.live.finished) then
      if objective.kind == "npc" then
        if objective.id == npcId then return true end
        for _, other in ipairs(objective.ids or EMPTY) do if other == npcId then return true end end
      elseif objective.kind == "item" then
        local item = data.items[objective.id]
        for _, dropper in ipairs(item and item.d or EMPTY) do if dropper == npcId then return true end end
      end
    end
  end
  return false
end

--- "2/3" objectives finished, or nil when the game gives no progress.
function Q.ProgressText(id)
  local live = State.InLog(id) and State.api.objectives(id)
  if not (live and #live > 0) then return nil end
  local done = 0
  for _, line in ipairs(live) do if line.finished then done = done + 1 end end
  return done .. "/" .. #live
end

--- Zone names where a quest's objectives are done, most spawns first.
function Q.ObjectiveZones(id)
  local counts, order = {}, {}
  for _, objective in ipairs(Q.Objectives(id)) do
    for _, spawn in ipairs(objective.spawns) do
      if not counts[spawn[1]] then order[#order + 1] = spawn[1] end
      counts[spawn[1]] = (counts[spawn[1]] or 0) + math.max(1, spawn[2])
    end
  end
  table.sort(order, function(a, b) return counts[a] > counts[b] end)
  return order
end

--------------------------------------------------------------------------------
-- Distances
--------------------------------------------------------------------------------

--- Where the player is: { map, zone, x, y } (x, y in percent, may be nil).
function Q.PlayerSpot()
  local map, x, y = State.api.playerPosition()
  if not map then return nil end
  return { map = map, zone = Q.ZoneForMap(map), x = x and x * 100, y = y and y * 100 }
end

--- Distance in yards from the player to a spot, or nil when they are not
--- on the same map or the client cannot tell. Without world positions the
--- distance is in map percent times 10, which still sorts correctly.
function Q.Distance(here, spot)
  if not (here and spot and spot.x and here.x) then return nil end
  local area = data.zones[spot.zone]
  if not (area and area.map == here.map) then return nil end
  local width, height = State.MapSize(here.map)
  if width then
    return math.sqrt(((here.x - spot.x) / 100 * width) ^ 2 + ((here.y - spot.y) / 100 * height) ^ 2)
  end
  return math.sqrt((here.x - spot.x) ^ 2 + (here.y - spot.y) ^ 2) * 10
end

--- The nearest point of a spawn list to the player: spot, distance.
function Q.Nearest(spawns, here)
  local best, bestDistance
  for _, entry in ipairs(spawns or EMPTY) do
    for index = 3, #entry do
      local x, y = U.Point(entry[index])
      local spot = { zone = entry[1], x = x, y = y }
      local distance = Q.Distance(here, spot)
      if distance and (not bestDistance or distance < bestDistance) then best, bestDistance = spot, distance end
    end
  end
  return best, bestDistance
end

--- "120 yd", "1.2 km"-style text is not used in WoW; yards only.
function Q.DistanceText(distance)
  if not distance then return "" end
  return U.FormatNumber(distance) .. " yd"
end

--------------------------------------------------------------------------------
-- Links between quests
--------------------------------------------------------------------------------

local chainIndexOf, followers, goalOfMap

--- Index of the chain a quest is in.
function Q.ChainOf(id)
  if not chainIndexOf then
    chainIndexOf = {}
    for index, chain in ipairs(data.chains) do
      for _, quest in ipairs(chain.q) do chainIndexOf[quest] = index end
    end
  end
  return chainIndexOf[id]
end

--- Visible quests that need the given quest. Shared; do not change.
function Q.Followers(id)
  if not followers then
    followers = {}
    local function add(pre, later)
      followers[pre] = followers[pre] or {}
      table.insert(followers[pre], later)
    end
    for later, quest in pairs(data.quests) do
      for _, pre in ipairs(quest.all or EMPTY) do add(pre, later) end
      for _, pre in ipairs(quest.any or EMPTY) do add(pre, later) end
      if quest.par then add(quest.par, later) end
    end
    for _, list in pairs(followers) do table.sort(list) end
  end
  local cache = forViewer().followers
  local found = cache[id]
  if not found then
    found = U.Filter(followers[id] or EMPTY, Q.IsVisible)
    cache[id] = found
  end
  return found
end

--- Followers in the quest's own chain, and those in other chains.
function Q.Unlocks(id)
  local own, same, other = Q.ChainOf(id), {}, {}
  for _, later in ipairs(Q.Followers(id)) do
    if Q.ChainOf(later) == own then same[#same + 1] = later else other[#other + 1] = later end
  end
  return same, other
end

--- Visible quests of a chain in order, { list, stepOf }. Shared.
function Q.ChainSteps(chainIndex)
  local cache = forViewer().steps
  local steps = cache[chainIndex]
  if not steps then
    steps = { list = {}, stepOf = {} }
    for _, id in ipairs(data.chains[chainIndex].q) do
      if Q.IsVisible(id) then
        steps.list[#steps.list + 1] = id
        steps.stepOf[id] = #steps.list
      end
    end
    cache[chainIndex] = steps
  end
  return steps
end

--- Where a quest sits in its chain: chainIndex, step (or nil), total,
--- nextIds. Nil for quests in no chain of two or more.
function Q.Position(id)
  local chainIndex = Q.ChainOf(id)
  if not chainIndex or #data.chains[chainIndex].q < 2 then return nil end
  local steps = Q.ChainSteps(chainIndex)
  local nextIds = Q.Unlocks(id)
  local follow = data.quests[id].nx
  if #nextIds == 0 and follow and Q.IsVisible(follow) then nextIds = { follow } end
  -- step is nil for a quest this character cannot do (another faction,
  -- class or race): it is not one of the steps shown.
  return chainIndex, steps.stepOf[id], #steps.list, nextIds
end

--- Index of the goal for a world map id: the instance when the map is
--- inside one, else the zone.
function Q.GoalForMap(mapId)
  if not goalOfMap then
    goalOfMap = {}
    for index, goal in ipairs(data.goals) do
      local zone = goal.kind ~= "category" and data.zones[goal.z]
      if zone and zone.dungeon then
        for _, map in ipairs(zone.maps or EMPTY) do goalOfMap[map] = index end
      end
    end
    for index, goal in ipairs(data.goals) do
      local zone = goal.kind ~= "category" and data.zones[goal.z]
      if zone and not zone.dungeon and zone.map and not goalOfMap[zone.map] then goalOfMap[zone.map] = index end
    end
  end
  return mapId and goalOfMap[mapId] or nil
end

--- The quests of a chain that a goal shows, as a set, or nil for all.
function Q.GoalPart(goal, chainIndex)
  local part = goal and goal.sub and goal.sub[chainIndex]
  if not part then return nil end
  goal.subSets = goal.subSets or {}
  local set = goal.subSets[chainIndex]
  if not set then
    set = {}
    for _, id in ipairs(part) do set[id] = true end
    goal.subSets[chainIndex] = set
  end
  return set
end

--------------------------------------------------------------------------------
-- Experience and rewards
--------------------------------------------------------------------------------

Q.MAX_LEVEL = 60

--- Experience by the Forever rule: full reward up to five levels above the
--- quest's experience level, then 80, 60 and 50 percent at most. The full
--- reward is the recorded value; a reduced one is rounded the way the game
--- rounds it: to 5 up to 100, to 10 up to 500, to 25 up to 1000 and to 50
--- above. Nil when unknown or at the cap.
function Q.ExpectedXP(id, level)
  local quest = data.quests[id]
  if not (quest and quest.xp) then return nil end
  level = level or State.Level()
  if level >= Q.MAX_LEVEL then return nil end
  local factor = 2 * ((quest.xl or quest.l or level) - level) + 20
  if factor >= 10 then return quest.xp end
  local xp = quest.xp * math.max(5, factor) / 10
  if xp <= 100 then return 5 * math.floor((xp + 2) / 5)
  elseif xp <= 500 then return 10 * math.floor((xp + 5) / 10)
  elseif xp <= 1000 then return 25 * math.floor((xp + 12) / 25) end
  return 50 * math.floor((xp + 25) / 50)
end

--- Experience for this character: the game's own number while the quest
--- is in the log (exact), else the estimate. Cached until State changes.
function Q.XP(id, status)
  local cache = forState().xp
  local known = cache[id]
  if known then return known[1], known[2] end
  local xp, exact
  if Q.InLog(status or Q.Status(id)) then
    local live = State.api.logRewards(id)
    if live and type(live.xp) == "number" and live.xp > 0 then xp, exact = live.xp, true end
  end
  if not xp then xp, exact = Q.ExpectedXP(id), false end
  cache[id] = { xp, exact }
  return xp, exact
end

--- "1,350 XP". The computed value follows the game's own rule, so it is
--- shown the same way as the number the quest log reports.
function Q.XPText(xp)
  if not xp then return "" end
  return U.FormatNumber(xp) .. " XP"
end

--- Experience of a questline for this character: what its open steps still
--- give, and what all its steps give together. Steps the character cannot
--- take are left out of both.
function Q.ChainXP(ids, statusOf)
  local left, total = 0, 0
  for _, id in ipairs(ids) do
    local status = statusOf and statusOf(id) or Q.Status(id)
    if status ~= "blocked" then
      -- A done step counts its full reward, not what it would give now.
      local xp = data.quests[id].xp
      if status ~= "done" then xp = Q.XP(id, status) end
      if xp then
        total = total + xp
        if status ~= "done" then left = left + xp end
      end
    end
  end
  return left, total
end

--- "2,100 of 3,400 XP left", "3,400 XP" when nothing is done yet, or "".
function Q.ChainXPText(left, total)
  if not total or total <= 0 then return "" end
  if left >= total then return Q.XPText(total) end
  if left <= 0 then return Q.XPText(total) .. " earned" end
  return U.FormatNumber(left) .. " of " .. Q.XPText(total) .. " left"
end

--- Rewards: { live, xp, exact, money, items = { {id, name, icon, quality,
--- count} }, choices, reputation = { {name, value} }, choiceUnknown }.
function Q.Rewards(id)
  local quest, api = data.quests[id], State.api
  local out = { items = {}, choices = {}, reputation = {} }
  local live = State.InLog(id) and api.logRewards(id)
  if live and ((live.xp or 0) > 0 or (live.money or 0) > 0 or #live.items > 0 or #live.choices > 0) then
    out.live, out.exact = true, true
    out.xp = live.xp and live.xp > 0 and live.xp or nil
    out.money = live.money and live.money > 0 and live.money or nil
    out.items, out.choices = live.items, live.choices
  else
    out.xp = Q.ExpectedXP(id)
    for _, itemId in ipairs(quest.rw or EMPTY) do
      local icon, name, quality = api.itemInfo(itemId)
      local known = data.items[itemId]
      out.items[#out.items + 1] = { id = itemId, name = name or (known and known.n) or ("item " .. itemId),
        icon = icon, quality = quality }
    end
    out.choiceUnknown = #out.items > 1
  end
  for _, entry in ipairs(quest.rp or EMPTY) do
    out.reputation[#out.reputation + 1] = { id = entry[1], name = Q.FactionName(entry[1]), value = entry[2] }
  end
  return out
end

--------------------------------------------------------------------------------
-- Search
--------------------------------------------------------------------------------

local function contains(text, query)
  return text ~= nil and text:lower():find(query, 1, true) ~= nil
end

local function addNames(parts, kind, ids)
  for _, entityId in ipairs(ids or EMPTY) do
    local thing = entity(kind, entityId)
    if thing then parts[#parts + 1] = thing.n end
  end
end

--- Searchable text of a quest: its name, and every NPC, object and item it
--- starts from, ends at or asks for.
function Q.SearchText(id)
  local quest, parts = data.quests[id], {}
  parts[1] = quest.n
  addNames(parts, "npc", quest.sn)
  addNames(parts, "object", quest.so)
  addNames(parts, "item", quest.si)
  addNames(parts, "npc", quest.en)
  addNames(parts, "object", quest.eo)
  for _, objective in ipairs(quest.ob or EMPTY) do
    local kind = objective[1]
    if kind == 1 then addNames(parts, "npc", { objective[2] })
    elseif kind == 2 then addNames(parts, "object", { objective[2] })
    elseif kind == 3 then addNames(parts, "item", { objective[2] })
    elseif kind == 5 then addNames(parts, "npc", objective[2]) end
  end
  return table.concat(parts, "\n")
end

local function chainBlob(chainIndex)
  local blobs = forViewer().blobs
  local blob = blobs[chainIndex]
  if blob then return blob end
  local parts = { data.chains[chainIndex].n }
  for _, id in ipairs(Q.ChainSteps(chainIndex).list) do parts[#parts + 1] = Q.SearchText(id) end
  blob = table.concat(parts, "\n"):lower()
  blobs[chainIndex] = blob
  return blob
end

local function chainMatches(chainIndex, query)
  return chainBlob(chainIndex):find(query, 1, true) ~= nil
end

--------------------------------------------------------------------------------
-- Goals
--------------------------------------------------------------------------------

Q.KIND_TITLES = {
  dungeon = "Dungeons", raid = "Raids", battleground = "Battlegrounds", zone = "Zones",
  category = "Classes, professions and events",
}
Q.KIND_ORDER = { "zone", "dungeon", "raid", "battleground", "category" }

--- True for a world-event quest (quest.ev) the character has not taken or
--- done: it is only offered during its event, so zone and dungeon lists,
--- "Pick up nearby", map pins and counts leave it out. Search and its
--- event category still show it.
function Q.OutOfSeason(id)
  local quest = data.quests[id]
  if not (quest and quest.ev) then return false end
  local status = Q.Status(id)
  return not (status == "done" or Q.InLog(status))
end

-- Whether a goal leaves out-of-season event quests out (all but categories).
local function seasonal(goal)
  return goal ~= nil and goal.kind ~= "category"
end

--- Progress of a goal: done, total, available now, ready to turn in.
--- Cached until State changes.
function Q.GoalCounts(goal)
  local cache = forState().goals
  local known = cache[goal]
  if known then return known[1], known[2], known[3], known[4] end
  local done, total, available, ready = 0, 0, 0, 0
  for _, chainIndex in ipairs(goal.chains) do
    local part = Q.GoalPart(goal, chainIndex)
    for _, id in ipairs(Q.ChainSteps(chainIndex).list) do
      if (not part or part[id]) and not (seasonal(goal) and Q.OutOfSeason(id)) then
        local status = Q.Status(id)
        total = total + 1
        if status == "done" then done = done + 1
        elseif status == "available" then available = available + 1
        elseif status == "ready" then ready = ready + 1 end
      end
    end
  end
  cache[goal] = { done, total, available, ready }
  return done, total, available, ready
end

--- "11-20" or "15".
function Q.LevelRange(goal)
  if not goal.lo then return nil end
  return goal.lo == goal.hi and tostring(goal.lo) or (goal.lo .. "-" .. goal.hi)
end

--- Goals grouped by kind, for the side list. With a query, only names that
--- contain it. Rows: { kind = "header", text } and { kind = "goal", goal =
--- index, text, level, done, total, available, ready }. Goals with nothing
--- for this character are left out.
function Q.GoalRows(query, kinds)
  query = U.Normalize(query)
  local rows, byKind = {}, {}
  for index, goal in ipairs(data.goals) do
    if (not kinds or kinds[goal.kind]) and (query == "" or contains(goal.n, query)) then
      local done, total, available, ready = Q.GoalCounts(goal)
      if total > 0 then
        byKind[goal.kind] = byKind[goal.kind] or {}
        table.insert(byKind[goal.kind], { kind = "goal", goal = index, text = goal.n, level = Q.LevelRange(goal),
          lo = goal.lo, done = done, total = total, available = available, ready = ready })
      end
    end
  end
  for _, kind in ipairs(Q.KIND_ORDER) do
    if byKind[kind] then
      rows[#rows + 1] = { kind = "header", text = Q.KIND_TITLES[kind], count = #byKind[kind] }
      for _, row in ipairs(byKind[kind]) do rows[#rows + 1] = row end
    end
  end
  return rows
end

--------------------------------------------------------------------------------
-- Quest lists
--------------------------------------------------------------------------------

-- Chains with something to do now come first, finished chains last.
local RANK = { ready = 1, active = 2, available = 3, level = 4, skill = 4, rep = 4, locked = 4, blocked = 5, done = 5 }

--- Rows for a goal, a search or a given list of chains.
--- Row kinds: title, header (a chain), quest, note.
--- options: goal (index), query, chains (indexes, with title), hideDone,
--- hideGrey, collapsed (set of chain keys).
--- Returns rows and the quest ids shown (including folded ones).
function Q.ChainRows(options)
  local query = U.Normalize(options.query)
  local rows, wanted, goal, title = {}, {}, nil, nil
  if options.goal then
    goal = data.goals[options.goal]
    title = { kind = "title", text = goal.n, goal = options.goal }
    for _, chainIndex in ipairs(goal.chains) do
      if query == "" or chainMatches(chainIndex, query) then wanted[chainIndex] = true end
    end
  elseif options.chains then
    title = { kind = "title", text = options.title or "Quests" }
    for _, chainIndex in ipairs(options.chains) do
      if query == "" or chainMatches(chainIndex, query) then wanted[chainIndex] = true end
    end
  elseif #query >= 2 then
    title = { kind = "title", text = "Search: " .. query }
    for chainIndex in ipairs(data.chains) do
      if chainMatches(chainIndex, query) then wanted[chainIndex] = true end
    end
  end
  if title then rows[1] = title end

  local level = State.Level()
  local multi, singles, hidden = {}, {}, 0
  for chainIndex, chain in ipairs(data.chains) do
    if wanted[chainIndex] then
      local shown, done, rank, xpLeft, xpTotal = {}, 0, 5, 0, 0
      local part = Q.GoalPart(goal, chainIndex)
      for step, id in ipairs(Q.ChainSteps(chainIndex).list) do
        if (not part or part[id]) and not (seasonal(goal) and Q.OutOfSeason(id)) then
          local status = Q.Status(id)
          local xp, exact = Q.XP(id, status)
          shown[#shown + 1] = { id = id, step = step, status = status, xp = xp, exact = exact }
          if status == "done" then
            done = done + 1
          elseif xp and status ~= "blocked" then
            xpLeft = xpLeft + xp
          end
          if status ~= "blocked" then
            local full = status == "done" and data.quests[id].xp or xp
            if full then xpTotal = xpTotal + full end
          end
          if RANK[status] < rank then rank = RANK[status] end
        end
      end
      if #shown > 0 then
        local entry = { index = chainIndex, chain = chain, shown = shown, done = done, rank = rank,
          partial = part ~= nil, xpLeft = xpLeft, xpTotal = xpTotal }
        local grey = options.hideGrey and rank >= 3 and Q.Difficulty(data.quests[shown[#shown].id].l, level) == "trivial"
        if (options.hideDone and done == #shown) or grey then
          hidden = hidden + #shown
        elseif #chain.q == 1 then
          singles[#singles + 1] = entry
        else
          multi[#multi + 1] = entry
        end
      end
    end
  end
  local function byRank(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    return a.index < b.index
  end
  table.sort(multi, byRank)
  table.sort(singles, byRank)

  local ids = {}
  local function questRow(item, numbered, chainIndex)
    local quest = data.quests[item.id]
    ids[#ids + 1] = item.id
    if options.hideDone and item.status == "done" then
      hidden = hidden + 1
      return
    end
    rows[#rows + 1] = { kind = "quest", id = item.id, status = item.status, step = numbered and item.step or nil,
      text = quest.n, level = quest.l, xp = item.xp, exact = item.exact, chain = chainIndex }
  end

  local collapsed = options.collapsed or EMPTY
  for _, entry in ipairs(multi) do
    local key = entry.chain.q[1]
    rows[#rows + 1] = { kind = "header", chain = entry.index, key = key, collapsed = collapsed[key] and true or false,
      text = entry.chain.n, done = entry.done, total = #entry.shown, partial = entry.partial or nil,
      xpLeft = entry.xpLeft, xpTotal = entry.xpTotal > 0 and entry.xpTotal or nil }
    for _, item in ipairs(entry.shown) do
      if collapsed[key] then ids[#ids + 1] = item.id else questRow(item, true, entry.index) end
    end
  end
  if #singles > 0 then
    local key = "singles"
    local done = 0
    for _, entry in ipairs(singles) do if entry.done == 1 then done = done + 1 end end
    rows[#rows + 1] = { kind = "header", key = key, collapsed = collapsed[key] and true or false,
      text = "Single quests", done = done, total = #singles }
    for _, entry in ipairs(singles) do
      if collapsed[key] then ids[#ids + 1] = entry.shown[1].id else questRow(entry.shown[1], false, entry.index) end
    end
  end
  if #ids == 0 and hidden == 0 then
    if query ~= "" and #query < 2 and not goal and not options.chains then
      rows[#rows + 1] = { kind = "note", text = "Type one more letter to search." }
    else
      rows[#rows + 1] = { kind = "note", text = query ~= "" and ("Nothing matches \"" .. query .. "\".") or "No quests here for your character." }
    end
  end
  if hidden > 0 then
    rows[#rows + 1] = { kind = "note", text = U.Plural(hidden, "finished or grey quest") .. " hidden (Hide done / Hide grey at the top)." }
  end
  return rows, ids
end

--------------------------------------------------------------------------------
-- What to do next
--------------------------------------------------------------------------------

--- Quests to pick up now, near the player first. Grouped by where they are
--- picked up: { { source, spot, distance, zone, quests = {ids} }, ... }.
--- options: limit (groups, default 12), hideGrey (default true), zone.
--- Red quests (Q.TooHigh) are never offered.
function Q.Recommend(options)
  options = options or {}
  local limit = options.limit or 12
  local hideGrey = options.hideGrey ~= false
  local here = options.here or Q.PlayerSpot()
  local zone = options.zone or (here and here.zone)
  local level = State.Level()
  local groups, byKey = {}, {}
  for id in pairs(data.quests) do
    if Q.IsVisible(id) and Q.Status(id) == "available" and not data.quests[id].rep and not data.quests[id].ev then
      local difficulty = Q.Difficulty(data.quests[id].l, level)
      if difficulty ~= "impossible" and not (hideGrey and difficulty == "trivial") then -- see Q.TooHigh
        local source, spot = Q.Place(id, "available", zone)
        if source and spot then
          local key = source.t .. source.id .. ":" .. spot.zone
          local group = byKey[key]
          if not group then
            local nearest, distance = Q.Nearest(source.spawns, here)
            if nearest and nearest.zone == spot.zone then spot = nearest end
            group = { source = source, spot = spot, distance = distance, zone = spot.zone, quests = {}, xp = 0 }
            byKey[key] = group
            groups[#groups + 1] = group
          end
          group.quests[#group.quests + 1] = id
          group.xp = group.xp + (Q.XP(id, "available") or 0)
        end
      end
    end
  end
  local function score(group)
    if group.distance then return group.distance end
    if zone and group.zone == zone then return 50000 end
    return 1000000 - group.xp
  end
  table.sort(groups, function(a, b)
    local sa, sb = score(a), score(b)
    if sa ~= sb then return sa < sb end
    return #a.quests > #b.quests
  end)
  for _, group in ipairs(groups) do
    table.sort(group.quests, function(a, b)
      local la, lb = data.quests[a].l or 0, data.quests[b].l or 0
      if la ~= lb then return la < lb end
      return a < b
    end)
  end
  local out = {}
  for index = 1, math.min(limit, #groups) do out[index] = groups[index] end
  return out, #groups
end

--- Quests in the log: { { id, status, ready, objectives zone, distance to
--- the turn-in for ready ones } }, ready ones first, then nearest.
function Q.LogEntries()
  local here = Q.PlayerSpot()
  local out = {}
  for order, id in ipairs(State.LogIds()) do
    if data.quests[id] then
      local status = Q.Status(id)
      local entry = { id = id, status = status, order = order }
      if status == "ready" then
        local ender = Q.Ender(id)
        if ender then
          entry.spot, entry.distance = Q.Nearest(ender.spawns, here)
          entry.spot = entry.spot or spotOf(ender.spawns)
          entry.source = ender
        end
      else
        local zones = Q.ObjectiveZones(id)
        entry.zone = zones[1]
      end
      out[#out + 1] = entry
    end
  end
  table.sort(out, function(a, b)
    if (a.status == "ready") ~= (b.status == "ready") then return a.status == "ready" end
    if a.distance and b.distance then return a.distance < b.distance end
    if (a.distance ~= nil) ~= (b.distance ~= nil) then return a.distance ~= nil end
    return a.order < b.order
  end)
  return out
end

--- Chains the character has started and can carry on now: { { chain index,
--- next quest id, done, total } }, most done first.
function Q.ChainsInProgress(limit)
  local out = {}
  for chainIndex, chain in ipairs(data.chains) do
    if #chain.q > 1 then
      local steps = Q.ChainSteps(chainIndex).list
      local done, nextId, active = 0, nil, false
      for _, id in ipairs(steps) do
        local status = Q.Status(id)
        if status == "done" then done = done + 1
        elseif Q.InLog(status) then active = true
        elseif status == "available" and not nextId then nextId = id end
      end
      if done > 0 and done < #steps and (nextId or active) then
        out[#out + 1] = { chain = chainIndex, next = nextId, done = done, total = #steps, active = active }
      end
    end
  end
  table.sort(out, function(a, b)
    if (a.next ~= nil) ~= (b.next ~= nil) then return a.next ~= nil end
    local fa, fb = a.done / a.total, b.done / b.total
    if fa ~= fb then return fa > fb end
    return a.chain < b.chain
  end)
  if limit then
    for index = #out, limit + 1, -1 do out[index] = nil end
  end
  return out
end

local function busiestZone(counts)
  local bestZone, bestCount = nil, 0
  for zone, count in pairs(counts) do
    if count > bestCount or (count == bestCount and tostring(zone) < tostring(bestZone)) then
      bestZone, bestCount = zone, count
    end
  end
  return bestZone, bestCount
end

--- One line saying where to go next for a set of quests, and the quest to
--- go to first (for a waypoint).
function Q.NextStep(ids, zone)
  local turnIns, pickups, firstIn, active, done = {}, {}, {}, 0, 0
  for _, id in ipairs(ids) do
    local status = Q.Status(id)
    if status == "done" then
      done = done + 1
    elseif status == "active" then
      active = active + 1
    elseif status == "ready" or (status == "available" and not Q.TooHigh(id)) then
      local _, spot = Q.Place(id, status, zone)
      local where = spot and Q.ZoneName(spot.zone) or "unknown place"
      local bucket = status == "ready" and turnIns or pickups
      bucket[where] = (bucket[where] or 0) + 1
      firstIn[bucket] = firstIn[bucket] or {}
      firstIn[bucket][where] = firstIn[bucket][where] or id
    end
  end
  if #ids == 0 then return "" end
  if done == #ids then return "All done." end
  local parts, target = {}, nil
  local busiest, count = busiestZone(turnIns)
  if busiest then
    parts[#parts + 1] = "turn in " .. count .. " in " .. busiest
    target = firstIn[turnIns][busiest]
  end
  busiest, count = busiestZone(pickups)
  if busiest then
    parts[#parts + 1] = U.Plural(count, "pickup") .. " in " .. busiest
    target = target or firstIn[pickups][busiest]
  end
  if #parts == 0 then
    if active > 0 then return "Next: finish objectives for " .. U.Plural(active, "quest") .. " in your log." end
    return "Nothing available yet: needs a higher level or earlier quests."
  end
  return "Next: " .. table.concat(parts, ", then ") .. ".", target
end

--------------------------------------------------------------------------------
-- Reverse index, for tooltips: what an NPC or item means for quests
--------------------------------------------------------------------------------

local function addTo(index, key, field, id)
  local entry = index[key]
  if not entry then
    entry = {}
    index[key] = entry
  end
  entry[field] = entry[field] or {}
  table.insert(entry[field], id)
end

local function buildIndex()
  npcIndex, itemIndex = {}, {}
  for id, quest in pairs(data.quests) do
    for _, n in ipairs(quest.sn or EMPTY) do addTo(npcIndex, n, "starts", id) end
    for _, n in ipairs(quest.en or EMPTY) do addTo(npcIndex, n, "ends", id) end
    for _, i in ipairs(quest.si or EMPTY) do addTo(itemIndex, i, "starts", id) end
    for _, i in ipairs(quest.rw or EMPTY) do addTo(itemIndex, i, "reward", id) end
    for _, objective in ipairs(quest.ob or EMPTY) do
      local kind, target = objective[1], objective[2]
      if kind == 1 then addTo(npcIndex, target, "target", id)
      elseif kind == 3 then
        addTo(itemIndex, target, "needed", id)
        local item = data.items[target]
        for _, dropper in ipairs(item and item.d or EMPTY) do addTo(npcIndex, dropper, "drops", id) end
      elseif kind == 5 then
        for _, n in ipairs(target) do addTo(npcIndex, n, "target", id) end
      end
    end
  end
end

--- What an NPC means for quests: { starts, ends, target, drops } lists of
--- quest ids (any may be nil), or nil.
function Q.ForNPC(npcId)
  forViewer()
  if not npcIndex then buildIndex() end
  return npcIndex[npcId]
end

--- What an item means for quests: { starts, needed, reward }, or nil.
function Q.ForItem(itemId)
  forViewer()
  if not itemIndex then buildIndex() end
  return itemIndex[itemId]
end

--------------------------------------------------------------------------------
-- Tree layout of one chain (see the UI for drawing)
--------------------------------------------------------------------------------

--- { nodes, edges, cols, rows, ids, name }.
---   nodes[i] = { id, col, row, status, ext (prerequisites in other
---   chains), out (quests in other chains it unlocks) }
---   edges[i] = { from, to, kind = all | any | parent | next, path = slots }
--- The shape is cached per chain and viewer; statuses are fresh each call.
local buildLayout
function Q.Layout(chainIndex)
  local layouts = forViewer().layouts
  local layout = layouts[chainIndex]
  if not layout then
    layout = buildLayout(chainIndex)
    layouts[chainIndex] = layout
  end
  for _, node in ipairs(layout.nodes) do node.status = Q.Status(node.id) end
  return layout
end

-- Copies of one step: same name and level, and the same quests before and
-- after them (any one of them counts). The data often has one copy per class
-- or race group. Copies are drawn side by side as a group, joined to the
-- next step by one shared bar instead of a line from every copy to every
-- copy. Returns the groups in chain order, { members = { node index, ... } },
-- and sets node.group.
local function variantGroups(nodes, edges)
  local function signature(index, groupOf)
    local before, after = {}, {}
    for _, edge in ipairs(edges) do
      if edge.to == index then before[#before + 1] = edge.kind .. groupOf[edge.from] end
      if edge.from == index then after[#after + 1] = edge.kind .. groupOf[edge.to] end
    end
    table.sort(before)
    table.sort(after)
    local quest = data.quests[nodes[index].id]
    return (quest.n or "") .. "|" .. (quest.l or 0) .. "|" .. table.concat(before, ",") .. "|" .. table.concat(after, ",")
  end
  -- Copies of copies line up only once their neighbours are grouped: repeat
  -- until nothing changes. A group is named by its first member.
  local groupOf = {}
  for index in ipairs(nodes) do groupOf[index] = index end
  for _ = 1, 4 do
    local first, changed = {}, false
    for index in ipairs(nodes) do
      local key = signature(index, groupOf)
      local leader = first[key]
      if not leader then
        first[key] = index
      elseif groupOf[index] ~= groupOf[leader] then
        local from, to = groupOf[index], groupOf[leader]
        for other in ipairs(nodes) do
          if groupOf[other] == from then groupOf[other] = to end
        end
        changed = true
      end
    end
    if not changed then break end
  end
  local groups, numberOf = {}, {}
  for index, node in ipairs(nodes) do
    local leader = groupOf[index]
    if not numberOf[leader] then
      groups[#groups + 1] = { members = {} }
      numberOf[leader] = #groups
    end
    node.group = numberOf[leader]
    table.insert(groups[node.group].members, index)
  end
  return groups
end

buildLayout = function(chainIndex)
  local chain = data.chains[chainIndex]
  local nodes, edges, indexOf = {}, {}, {}
  local ids = Q.ChainSteps(chainIndex).list
  for index, id in ipairs(ids) do
    nodes[index] = { id = id, col = 1, ext = {}, out = 0 }
    indexOf[id] = index
  end

  local linked = {}
  local function link(fromId, toIndex, kind)
    local fromIndex = indexOf[fromId]
    if not fromIndex then
      if kind ~= "next" and Q.IsVisible(fromId) then table.insert(nodes[toIndex].ext, fromId) end
      return
    end
    local key = fromIndex .. ">" .. toIndex
    if fromIndex == toIndex or linked[key] then return end
    linked[key] = true
    edges[#edges + 1] = { from = fromIndex, to = toIndex, kind = kind }
  end
  for index, node in ipairs(nodes) do
    local quest = data.quests[node.id]
    for _, pre in ipairs(quest.all or EMPTY) do link(pre, index, "all") end
    for _, pre in ipairs(quest.any or EMPTY) do link(pre, index, #quest.any > 1 and "any" or "all") end
    if quest.par then link(quest.par, index, "parent") end
  end
  for _, node in ipairs(nodes) do
    local follow = data.quests[node.id].nx
    if follow and indexOf[follow] then link(node.id, indexOf[follow], "next") end
    local _, elsewhere = Q.Unlocks(node.id)
    node.out = #elsewhere
  end

  -- Everything below lays out groups (most of them one quest); edges run
  -- between groups.
  local groups = variantGroups(nodes, edges)
  local groupEdges, seen = {}, {}
  for _, edge in ipairs(edges) do
    local from, to = nodes[edge.from].group, nodes[edge.to].group
    local key = from .. ">" .. to
    if from ~= to and not seen[key] then
      seen[key] = true
      groupEdges[#groupEdges + 1] = { from = from, to = to, kind = edge.kind, path = {} }
    end
  end
  edges = groupEdges
  for _, group in ipairs(groups) do group.col, group.span = 1, #group.members end

  -- Columns: one right of the latest prerequisite. The chain lists
  -- prerequisites first, so one sweep is enough; backward edges are ignored.
  local incoming = {}
  for _, edge in ipairs(edges) do
    if edge.from < edge.to then
      incoming[edge.to] = incoming[edge.to] or {}
      table.insert(incoming[edge.to], edge.from)
    end
  end
  local cols = 0
  for index, group in ipairs(groups) do
    for _, from in ipairs(incoming[index] or EMPTY) do
      if groups[from].col + 1 > group.col then group.col = groups[from].col + 1 end
    end
    if group.col > cols then cols = group.col end
  end

  -- Pass-through slots for every column a line skips, so lines never run
  -- under a box.
  local items, columns = {}, {}
  local function addItem(item)
    item.left, item.right, item.span = {}, {}, item.span or 1
    items[#items + 1] = item
    columns[item.col] = columns[item.col] or {}
    table.insert(columns[item.col], item)
    return item
  end
  for _, group in ipairs(groups) do addItem(group) end
  for _, edge in ipairs(edges) do
    local from, to = groups[edge.from], groups[edge.to]
    if from.col < to.col then
      local previous = from
      for col = from.col + 1, to.col - 1 do
        local slot = addItem({ col = col, slot = true })
        edge.path[#edge.path + 1] = slot
        table.insert(previous.right, slot)
        table.insert(slot.left, previous)
        previous = slot
      end
      table.insert(previous.right, to)
      table.insert(to.left, previous)
    end
  end

  -- Order inside columns: barycentre sweeps both ways, so few lines cross.
  for col = 1, cols do
    for order, item in ipairs(columns[col] or EMPTY) do item.pos, item.mid = order, order end
  end
  local function average(list, field)
    if #list == 0 then return nil end
    local sum = 0
    for _, other in ipairs(list) do sum = sum + other[field] end
    return sum / #list
  end
  local function reorder(col, side)
    local column = columns[col]
    if not column then return end
    for order, item in ipairs(column) do
      item.want = average(item[side], "pos") or item.pos
      item.order = order
    end
    table.sort(column, function(a, b)
      if a.want ~= b.want then return a.want < b.want end
      return a.order < b.order
    end)
    for order, item in ipairs(column) do item.pos = order end
  end
  for _ = 1, 3 do
    for col = 2, cols do reorder(col, "left") end
    for col = cols - 1, 1, -1 do reorder(col, "right") end
  end

  -- Rows: each item centred on what leads into it, then moved towards what
  -- it leads to where there is room. A group takes one row per member; mid
  -- is the middle of an item's rows.
  local function place(item, row)
    item.row = row
    item.mid = row + (item.span - 1) / 2
  end
  for col = 1, cols do
    local last = 0
    for _, item in ipairs(columns[col] or EMPTY) do
      local want = (average(item.left, "mid") or item.pos) - (item.span - 1) / 2
      place(item, math.max(last + 1, math.floor(want + 0.5)))
      last = item.row + item.span - 1
    end
  end
  for col = cols - 1, 1, -1 do
    local column = columns[col] or EMPTY
    local limit = math.huge
    for order = #column, 1, -1 do
      local item = column[order]
      local want = average(item.right, "mid")
      if want then
        want = math.floor(want - (item.span - 1) / 2 + 0.5)
        place(item, math.max(item.row, math.min(want, limit - item.span)))
      end
      limit = item.row
    end
  end
  local top, rows = math.huge, 0
  for _, item in ipairs(items) do
    if item.row < top then top = item.row end
  end
  for _, item in ipairs(items) do
    item.row = item.row - top + 1
    local bottom = item.row + item.span - 1
    if bottom > rows then rows = bottom end
    item.left, item.right, item.pos, item.want, item.order, item.mid = nil, nil, nil, nil, nil, nil
  end

  -- Each quest of a group in its own row, side by side.
  for _, group in ipairs(groups) do
    for offset, member in ipairs(group.members) do
      nodes[member].col, nodes[member].row = group.col, group.row + offset - 1
    end
  end
  return { nodes = nodes, groups = groups, edges = edges, cols = cols, rows = rows, ids = ids, name = chain.n }
end
