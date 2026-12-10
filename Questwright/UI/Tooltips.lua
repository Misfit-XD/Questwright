-- Questwright lines in the game's own tooltips:
--   quests (quest log entries and quest links): questline position and XP,
--   NPCs: quests they give, take, or that need them killed,
--   items: quests they start or are needed for.
-- Alt-click a quest in the quest log to open it in Questwright. Every hook is
-- optional; a client without the frame or function gets no extra lines.
local _, ns = ...
local U, Q, W, State, Window, data = ns.U, ns.Q, ns.W, ns.State, ns.Window, ns.data

local Tooltips = {}
ns.Tooltips = Tooltips

-- The block title, in the current theme's accent color.
local function header()
  W.EnsureStyle()
  return U.Color(W.T.accent, "Questwright")
end
local MAX_LINES = 4

local function questLine(id, prefix)
  local quest = data.quests[id]
  local status = Q.Status(id)
  return (prefix or "") .. W.LevelText(quest.l) .. " " .. W.QuestName(quest.n, status)
    .. " " .. U.Color(W.STATUS[status].color, "(" .. Q.STATUS_TEXT[status]:lower() .. ")")
end

--- Lines for a quest tooltip (questline position, unlocks, experience).
function Tooltips.QuestLines(id, fromLog)
  local lines = {}
  local chainIndex, step, total, nextIds = Q.Position(id)
  if chainIndex then
    lines[#lines + 1] = step and ("  %s: step %d of %d"):format(data.chains[chainIndex].n, step, total)
      or ("  Part of %s"):format(data.chains[chainIndex].n)
    if nextIds and #nextIds > 0 then
      local names = {}
      for index, other in ipairs(nextIds) do
        if index > 3 then names[#names + 1] = "..." break end
        names[#names + 1] = data.quests[other].n
      end
      lines[#lines + 1] = "  Leads to: " .. table.concat(names, ", ")
    end
  end
  local _, elsewhere = Q.Unlocks(id)
  if #elsewhere > 0 then lines[#lines + 1] = "  Also unlocks " .. U.Plural(#elsewhere, "quest") .. " in other questlines" end
  if not State.InLog(id) then
    local xp = Q.ExpectedXP(id)
    if xp then lines[#lines + 1] = "  " .. U.Color(W.T.xp, Q.XPText(xp)) end
  end
  if fromLog then lines[#lines + 1] = U.Color(W.T.accent, "  Alt-click: open in Questwright") end
  return lines
end

local function addQuestLines(tooltip, id, fromLog)
  if not (W.Setting("tooltips") and tooltip and id and data.quests[id]) then return end
  local lines = Tooltips.QuestLines(id, fromLog)
  if #lines == 0 then return end
  tooltip:AddLine(" ")
  tooltip:AddLine(header())
  for _, line in ipairs(lines) do tooltip:AddLine(line, 0.85, 0.85, 0.85) end
  tooltip:Show()
end

local function visibleOpen(ids, keep)
  local out = {}
  for _, id in ipairs(ids or U.EMPTY) do
    if Q.IsVisible(id) and keep(Q.Status(id)) then out[#out + 1] = id end
  end
  table.sort(out, function(a, b) return (data.quests[a].l or 0) < (data.quests[b].l or 0) end)
  return out
end

local function canTake(status) return status == "available" or status == "level" end
local function inLog(status) return status == "active" or status == "ready" end
local function working(status) return status == "active" end

--- Lines for an NPC tooltip, or an empty list.
function Tooltips.NPCLines(npcId)
  local info = Q.ForNPC(npcId)
  local lines = {}
  if not info then return lines end
  local function add(ids, label)
    for index, id in ipairs(ids) do
      if index > MAX_LINES then
        lines[#lines + 1] = U.Color(W.T.faint, "  +" .. (#ids - MAX_LINES) .. " more")
        break
      end
      lines[#lines + 1] = questLine(id, "  " .. label)
    end
  end
  add(visibleOpen(info.ends, inLog), U.Color(W.T.good, "Turn in: "))
  add(visibleOpen(info.starts, canTake), U.Color(W.T.gold, "Starts: "))
  -- Only quests that still need this NPC: finished objectives drop out.
  local needed, seen = {}, {}
  for _, list in ipairs({ visibleOpen(info.target, working), visibleOpen(info.drops, working) }) do
    for _, id in ipairs(list) do
      if not seen[id] and Q.NeedsNPC(id, npcId) then
        seen[id] = true
        needed[#needed + 1] = id
      end
    end
  end
  add(needed, U.Color(W.T.warn, "For: "))
  return lines
end

--- Lines for an item tooltip, or an empty list.
function Tooltips.ItemLines(itemId)
  local info = Q.ForItem(itemId)
  local lines = {}
  if not info then return lines end
  for _, id in ipairs(visibleOpen(info.starts, function(status) return status ~= "done" and status ~= "blocked" end)) do
    lines[#lines + 1] = questLine(id, "  " .. U.Color(W.T.gold, "Starts: "))
  end
  for _, id in ipairs(visibleOpen(info.needed, working)) do
    lines[#lines + 1] = questLine(id, "  " .. U.Color(W.T.warn, "Needed for: "))
  end
  return lines
end

local function addBlock(tooltip, lines)
  if #lines == 0 then return end
  tooltip:AddLine(header())
  for _, line in ipairs(lines) do tooltip:AddLine(line, 0.85, 0.85, 0.85) end
  tooltip:Show() -- resize to fit the new lines
end

--- NPC id from a creature GUID, or nil.
function Tooltips.NPCFromGUID(guid)
  if type(guid) ~= "string" or U.IsSecret(guid) then return nil end
  local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
  if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
  return nil
end

--------------------------------------------------------------------------------
-- Hooks
--------------------------------------------------------------------------------

local logHooked = false
if EventRegistry and EventRegistry.RegisterCallback then
  local ok = pcall(EventRegistry.RegisterCallback, EventRegistry, "QuestMapLogTitleButton.OnEnter",
    function(_, button, questID)
      if GameTooltip:IsShown() then addQuestLines(GameTooltip, questID or (button and button.questID), true) end
    end, ns)
  logHooked = ok
end
if not logHooked and hooksecurefunc and type(QuestMapLogTitleButton_OnEnter) == "function" then
  hooksecurefunc("QuestMapLogTitleButton_OnEnter", function(button)
    if button and GameTooltip:IsShown() then addQuestLines(GameTooltip, button.questID, true) end
  end)
end

if hooksecurefunc and type(QuestMapLogTitleButton_OnClick) == "function" then
  hooksecurefunc("QuestMapLogTitleButton_OnClick", function(button)
    if button and button.questID and IsAltKeyDown and IsAltKeyDown() then Window.ShowQuest(button.questID) end
  end)
end

local processor = TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
local types = Enum and Enum.TooltipDataType
if processor and types then
  if types.Quest then
    processor(types.Quest, function(tooltip, info)
      if info and type(info.id) == "number" and not U.IsSecret(info.id) then addQuestLines(tooltip, info.id, false) end
    end)
  end
  if types.Unit then
    processor(types.Unit, function(tooltip, info)
      if not W.Setting("unitTooltips") or tooltip ~= GameTooltip then return end
      local guid = info and info.guid
      if not guid and tooltip.GetUnit then
        local _, unit = tooltip:GetUnit()
        guid = unit and UnitGUID and UnitGUID(unit)
      end
      local npcId = Tooltips.NPCFromGUID(guid)
      if npcId then addBlock(tooltip, Tooltips.NPCLines(npcId)) end
    end)
  end
  if types.Item then
    processor(types.Item, function(tooltip, info)
      -- Not the comparison tooltips next to an item.
      if not W.Setting("unitTooltips") or (tooltip ~= GameTooltip and tooltip ~= U.Global("ItemRefTooltip")) then return end
      if info and type(info.id) == "number" and not U.IsSecret(info.id) then addBlock(tooltip, Tooltips.ItemLines(info.id)) end
    end)
  end
elseif GameTooltip and GameTooltip.HookScript then
  pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", function(tooltip)
    if not W.Setting("unitTooltips") then return end
    local _, unit = tooltip:GetUnit()
    local npcId = Tooltips.NPCFromGUID(unit and UnitGUID and UnitGUID(unit))
    if npcId then addBlock(tooltip, Tooltips.NPCLines(npcId)) end
  end)
end
