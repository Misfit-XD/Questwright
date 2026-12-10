-- What the game knows about this character: completed quests, the quest log,
-- level, class, race, faction, professions and reputations.
--
-- Everything is read in bulk and kept until an event says it changed, so
-- working out the status of thousands of quests costs no client calls.
-- State.version goes up on every change; caches elsewhere compare against it.
local _, ns = ...
local U = ns.U
local legacy = U.Global

local State = { version = 0 }
ns.State = State

-- Race id (third value of UnitRace) to its bit in quest race masks.
-- Forever's Skyborne races (ids 95 and 96) use bits 32 and 33.
State.RACE_BITS = {
  [1] = 1, [2] = 2, [3] = 4, [4] = 8, [5] = 16, [6] = 32, [7] = 64, [8] = 128,
  [9] = 256, [10] = 512, [11] = 1024, [22] = 2097152,
  [95] = 4294967296, [96] = 8589934592,
}

-- Reward items of one kind (fixed or choice) for a quest in the log.
local function collectLogItems(id, countFn, infoFn, into)
  local count = U.SafeCall(countFn, id)
  for index = 1, type(count) == "number" and count or 0 do
    local name, icon, number, quality, _, itemId = U.SafeCall(infoFn, index, id)
    if name or icon then
      into[#into + 1] = { name = name, icon = icon, count = number, quality = quality,
        id = type(itemId) == "number" and itemId or nil }
    end
  end
end

--------------------------------------------------------------------------------
-- Client calls. Tests replace State.api with fakes.
--------------------------------------------------------------------------------

State.api = {
  --- Every completed quest id as a list, or nil when the client cannot list them.
  completedList = function()
    if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
      local list = U.SafeCall(C_QuestLog.GetAllCompletedQuestIDs)
      if type(list) == "table" then return list end
    end
    local getCompleted = legacy("GetQuestsCompleted")
    if getCompleted then
      local set = U.SafeCall(getCompleted)
      if type(set) == "table" then
        local list = {}
        for id in pairs(set) do list[#list + 1] = id end
        return list
      end
    end
    return nil
  end,
  --- One quest's completed flag (used when completedList is not available).
  isCompleted = function(id)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
      return C_QuestLog.IsQuestFlaggedCompleted(id) and true or false
    end
    local isFlagged = legacy("IsQuestFlaggedCompleted")
    return isFlagged and isFlagged(id) and true or false
  end,
  --- The quest log as { [questId] = { ready = bool, index = log index } }.
  questLog = function()
    local log = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
      local count = U.SafeCall(C_QuestLog.GetNumQuestLogEntries) or 0
      for index = 1, count do
        local info = U.SafeCall(C_QuestLog.GetInfo, index)
        if info and not info.isHeader and not info.isHidden and info.questID and info.questID > 0 then
          local ready = C_QuestLog.IsComplete and U.SafeCall(C_QuestLog.IsComplete, info.questID)
          -- A quest with nothing to do (deliver a letter, speak to someone)
          -- can be turned in at once, though the game does not call it complete.
          local failed = C_QuestLog.IsFailed and U.SafeCall(C_QuestLog.IsFailed, info.questID)
          if not ready and not failed and C_QuestLog.GetQuestObjectives then
            local objectives = U.SafeCall(C_QuestLog.GetQuestObjectives, info.questID)
            ready = type(objectives) == "table" and #objectives == 0
          end
          log[info.questID] = { ready = ready and true or false, index = index }
        end
      end
      return log
    end
    local getTitle = legacy("GetQuestLogTitle")
    local count = U.SafeCall(legacy("GetNumQuestLogEntries")) or 0
    for index = 1, count do
      local _, _, _, isHeader, _, isComplete, _, questId = U.SafeCall(getTitle, index)
      if not isHeader and questId then
        local ready = isComplete == 1
        local boards = legacy("GetNumQuestLeaderBoards")
        if not ready and isComplete ~= -1 and boards then ready = U.SafeCall(boards, index) == 0 end
        log[questId] = { ready = ready, index = index }
      end
    end
    return log
  end,
  level = function()
    return UnitLevel and UnitLevel("player") or 1
  end,
  --- Class as its bit in quest class masks (Mage = 128), or nil.
  classBit = function()
    if not UnitClass then return nil end
    local _, _, classId = UnitClass("player")
    return classId and 2 ^ (classId - 1) or nil
  end,
  classFile = function()
    if not UnitClass then return nil end
    local _, file = UnitClass("player")
    return file
  end,
  raceBit = function()
    if not UnitRace then return nil end
    local _, _, raceId = UnitRace("player")
    return raceId and State.RACE_BITS[raceId] or nil
  end,
  --- "A", "H" or nil.
  faction = function()
    local group = UnitFactionGroup and UnitFactionGroup("player")
    if group == "Alliance" then return "A" end
    if group == "Horde" then return "H" end
    return nil
  end,
  --- Profession skill ranks as { [skillLineId] = rank }, or nil when unknown.
  skills = function()
    if not (GetProfessions and GetProfessionInfo) then return nil end
    local out = {}
    -- GetProfessions returns up to six indexes, any of which may be nil.
    local indexes = { U.SafeCall(GetProfessions) }
    for slot = 1, 6 do
      local index = indexes[slot]
      if index then
        local _, _, rank, _, _, _, skillLine = U.SafeCall(GetProfessionInfo, index)
        if skillLine and rank then out[skillLine] = rank end
      end
    end
    return out
  end,
  --- Skill lines that skills() can report at all. Others (First Aid,
  --- Riding) are unknown, never 0.
  reportedSkills = {
    [164] = true, [165] = true, [171] = true, [197] = true, [202] = true, [333] = true, [755] = true,
    [773] = true, [182] = true, [186] = true, [393] = true, [185] = true, [356] = true, [794] = true,
  },
  --- Standing with a faction as its reputation value (0 = start of
  --- Neutral, 3000 = Friendly), or nil when unknown.
  --- True or false when the client can tell whether the character knows a
  --- spell, else nil.
  knowsSpell = function(spellId)
    local isKnown = (C_SpellBook and C_SpellBook.IsSpellKnown) or legacy("IsPlayerSpell") or legacy("IsSpellKnown")
    if not isKnown then return nil end
    local known = U.SafeCall(isKnown, spellId)
    if known == nil then return nil end
    return known and true or false
  end,
  reputation = function(factionId)
    if C_Reputation and C_Reputation.GetFactionDataByID then
      local info = U.SafeCall(C_Reputation.GetFactionDataByID, factionId)
      if info and type(info.currentStanding) == "number" then return info.currentStanding end
    end
    local info = legacy("GetFactionInfoByID")
    if info then
      local _, _, _, _, _, value = U.SafeCall(info, factionId)
      if type(value) == "number" then return value end
    end
    return nil
  end,
  factionName = function(factionId)
    if C_Reputation and C_Reputation.GetFactionDataByID then
      local info = U.SafeCall(C_Reputation.GetFactionDataByID, factionId)
      if info and info.name then return info.name end
    end
    local info = legacy("GetFactionInfoByID")
    return info and (U.SafeCall(info, factionId)) or nil
  end,
  --- Objectives of a quest in the log: { {text, finished, have, need}, ... }.
  objectives = function(id)
    if not (C_QuestLog and C_QuestLog.GetQuestObjectives) then return nil end
    local list = U.SafeCall(C_QuestLog.GetQuestObjectives, id)
    if type(list) ~= "table" then return nil end
    local out = {}
    for _, objective in ipairs(list) do
      if type(objective) == "table" and objective.text and objective.text ~= "" then
        out[#out + 1] = { text = objective.text, finished = objective.finished and true or false,
          have = objective.numFulfilled, need = objective.numRequired, type = objective.type }
      end
    end
    return out
  end,
  --- Rewards the game reports for a quest in the log.
  logRewards = function(id)
    local rewards = { items = {}, choices = {} }
    rewards.xp = U.SafeCall(GetQuestLogRewardXP, id)
    rewards.money = U.SafeCall(GetQuestLogRewardMoney, id)
    collectLogItems(id, GetNumQuestLogRewards, GetQuestLogRewardInfo, rewards.items)
    collectLogItems(id, GetNumQuestLogChoices, GetQuestLogChoiceInfo, rewards.choices)
    return rewards
  end,
  --- icon, name, quality, link of an item (name and link nil until cached).
  itemInfo = function(itemId)
    local getIcon = (C_Item and C_Item.GetItemIconByID) or legacy("GetItemIcon")
    local icon = getIcon and U.SafeCall(getIcon, itemId) or nil
    local getInfo = (C_Item and C_Item.GetItemInfo) or legacy("GetItemInfo")
    local name, link, quality
    if getInfo then name, link, quality = U.SafeCall(getInfo, itemId) end
    return icon, name, quality, link
  end,
  --- The map the player is on and the position there (0..1), or nil.
  playerPosition = function()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local map = C_Map.GetBestMapForUnit("player")
    if not map then return nil end
    local position = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if not position then return map end
    local x, y = position:GetXY()
    return map, x, y
  end,
  --- World coordinates (yards) of a point on a map, or nil.
  worldPosition = function(map, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local _, world = U.SafeCall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    if not world then return nil end
    return world:GetXY()
  end,
  --- Width and height of a map in yards, or nil. The fallback measures the
  --- map edges with world positions, which works whatever way the world
  --- axes point.
  mapSize = function(map)
    if C_Map and C_Map.GetMapWorldSize then
      local width, height = U.SafeCall(C_Map.GetMapWorldSize, map)
      if type(width) == "number" and width > 0 and type(height) == "number" and height > 0 then return width, height end
    end
    local worldPosition = State.api.worldPosition
    local ax, ay = worldPosition(map, 0, 0)
    local bx, by = worldPosition(map, 1, 0)
    local cx, cy = worldPosition(map, 0, 1)
    if not (ax and bx and cx) then return nil end
    local width = math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2)
    local height = math.sqrt((cx - ax) ^ 2 + (cy - ay) ^ 2)
    if width <= 0 or height <= 0 then return nil end
    return width, height
  end,
}

--------------------------------------------------------------------------------
-- Cached state
--------------------------------------------------------------------------------

local completed = {}      -- quest id -> true
local completedAll = false -- false: ask the client per quest, caching answers
local log = {}            -- quest id -> { ready, index }
local player = {}         -- level, class, classFile, race, faction
local skills, reps = nil, {}

local subscribers = {}

--- Calls fn(kind) after every change: kind "state" when statuses may have
--- changed (State.version went up), "progress" when only objective counts
--- in the log moved. Listeners should batch their work.
function State.Subscribe(fn)
  subscribers[#subscribers + 1] = fn
end

-- Goes up on every change, objective progress included (State.version
-- does not move for progress alone).
State.progress = 0

local function notify(kind)
  State.progress = State.progress + 1
  for _, fn in ipairs(subscribers) do
    -- One failing listener must not stop the others.
    local ok, err = pcall(fn, kind)
    if not ok and geterrorhandler then geterrorhandler()(err) end
  end
end

local mapSizes = {}
--- Width and height of a map in yards (cached), or nil.
function State.MapSize(map)
  local size = mapSizes[map]
  if size == nil then
    local width, height = State.api.mapSize(map)
    -- Failures are not kept: the client may not know the map yet while
    -- loading.
    if not width then return nil end
    size = { width, height }
    mapSizes[map] = size
  end
  return size[1], size[2]
end

local function changed()
  State.version = State.version + 1
  notify("state")
end

-- True when two quest logs hold the same quests with the same ready flags.
local function sameLog(a, b)
  for id, entry in pairs(a) do
    local other = b[id]
    if not other or other.ready ~= entry.ready then return false end
  end
  for id in pairs(b) do
    if not a[id] then return false end
  end
  return true
end

local function sameSkills(a, b)
  if not (a and b) then return a == b end
  for line, rank in pairs(a) do if b[line] ~= rank then return false end end
  for line in pairs(b) do if a[line] == nil then return false end end
  return true
end

local function readPlayer()
  local api = State.api
  player = { level = api.level(), class = api.classBit(), classFile = api.classFile(),
    race = api.raceBit(), faction = api.faction() }
  player.key = tostring(player.class) .. "/" .. tostring(player.faction) .. "/" .. tostring(player.race)
end

-- Quests turned in this session. The completed list can lag behind a
-- turn-in, and never lists repeatable quests, so these stay marked done.
local turnedIn = {}
local rereadCompleted = false

local function readCompleted()
  completed = {}
  local list = State.api.completedList()
  completedAll = list ~= nil
  for _, id in ipairs(list or U.EMPTY) do completed[id] = true end
  for id in pairs(turnedIn) do completed[id] = true end
end

-- Objective counts of every quest in the log, as one string, so that a log
-- read with no real progress can be told apart and ignored.
local progressSnapshot = ""
local function snapshot(questLog)
  local parts = {}
  for id in pairs(questLog) do
    local line = { id }
    for _, objective in ipairs(State.api.objectives(id) or U.EMPTY) do
      line[#line + 1] = (objective.have or 0) .. (objective.finished and "+" or "-")
    end
    parts[#parts + 1] = table.concat(line, ",")
  end
  table.sort(parts)
  return table.concat(parts, ";")
end

--- Reads everything again.
function State.Refresh()
  readPlayer()
  -- A full read (login, loading screen) starts from the game's own list.
  turnedIn, rereadCompleted = {}, false
  readCompleted()
  log = State.api.questLog()
  progressSnapshot = snapshot(log)
  skills = nil
  reps = {}
  changed()
end

--- Reads the quest log again (after accepting, abandoning or progress).
--- Statuses only change when quests come or go or become ready; objective
--- progress alone is reported as "progress".
function State.RefreshLog()
  local fresh = State.api.questLog()
  local same = sameLog(log, fresh)
  log = fresh
  local progress = snapshot(fresh)
  local moved = progress ~= progressSnapshot
  progressSnapshot = progress
  -- A turn-in already took its quest out of the log, so the log can look
  -- unchanged after one; the completed list is read again all the same.
  local turnIn = rereadCompleted
  rereadCompleted = false
  if not same or turnIn then
    -- Turning in or taking a quest can flag others done without an event
    -- of their own (breadcrumbs, hidden flag quests): read the list again.
    if completedAll then readCompleted() end
    changed()
  elseif moved then
    notify("progress")
  end
end

function State.IsCompleted(id)
  local done = completed[id]
  if done == nil and not completedAll then
    done = State.api.isCompleted(id)
    completed[id] = done
  end
  return done and true or false
end

function State.InLog(id) return log[id] ~= nil end
function State.IsReady(id) return log[id] ~= nil and log[id].ready end

--- Quest ids in the log, in log order.
function State.LogIds()
  local list = {}
  for id in pairs(log) do list[#list + 1] = id end
  table.sort(list, function(a, b) return log[a].index < log[b].index end)
  return list
end

function State.Level() return player.level or 1 end
function State.Player() return player end

--- Rank in a profession, or nil when the client cannot tell.
function State.Skill(skillLine)
  if skills == nil then skills = State.api.skills() or false end
  if not skills then return nil end
  if skills[skillLine] then return skills[skillLine] end
  local reported = State.api.reportedSkills
  if reported and not reported[skillLine] then return nil end
  return 0
end

--- Reputation value with a faction, or nil when unknown.
function State.Reputation(factionId)
  local value = reps[factionId]
  if value == nil then
    value = State.api.reputation(factionId) or false
    reps[factionId] = value
  end
  return value or nil
end

--- Marks a quest as turned in (the event arrives before the log updates).
function State.TurnedIn(id)
  completed[id] = true
  turnedIn[id] = true
  rereadCompleted = true
  log[id] = nil
  changed()
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local refreshLog = U.Debounce(0.25, State.RefreshLog)

-- PLAYER_ENTERING_WORLD follows login and every loading screen.
U.On("PLAYER_ENTERING_WORLD", function()
  mapSizes = {}
  State.Refresh()
end)
U.On("QUEST_TURNED_IN", function(_, id) if id then State.TurnedIn(id) end refreshLog() end)
U.On("QUEST_ACCEPTED", function() refreshLog() end)
U.On("QUEST_REMOVED", function() refreshLog() end)
U.On("QUEST_LOG_UPDATE", function() refreshLog() end)
U.On("PLAYER_LEVEL_UP", function(_, level)
  player.level = tonumber(level) or State.api.level()
  changed()
end)
-- Both fire often (weapon skill-ups, every reputation gain). Only a value
-- that was asked for and really changed counts as a change.
-- Some quests are only for characters who have not learned a spell yet.
U.On("LEARNED_SPELL_IN_TAB", function() changed() end)
U.On("SKILL_LINES_CHANGED", function()
  if skills == nil then return end
  local fresh = State.api.skills() or false
  if sameSkills(skills or nil, fresh or nil) then return end
  skills = fresh
  changed()
end)
U.On("UPDATE_FACTION", function()
  local moved = false
  for factionId, value in pairs(reps) do
    if (State.api.reputation(factionId) or false) ~= value then moved = true break end
  end
  reps = {}
  if moved then changed() end
end)
