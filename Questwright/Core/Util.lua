-- Small helpers shared by every file. No frames are created here.
local addonName, ns = ...

local U = {}
ns.U = U
ns.name = addonName or "Questwright"

U.EMPTY = setmetatable({}, { __newindex = function() error("U.EMPTY is read-only", 2) end })

--- A global that may or may not exist: an older client function kept as a
--- fallback, or another addon's API. Looked up by name so editors with the
--- current API definitions do not flag it.
function U.Global(name)
  return _G[name]
end

--- True for a value the client hides from addons (a "secret" value, such as
--- a unit's GUID in an instance or in combat). Such a value still reports
--- type "string" or "number", but indexing, comparing or matching it raises
--- an error, so it must be checked before any use.
function U.IsSecret(value)
  local check = _G.issecretvalue
  return check ~= nil and check(value) and true or false
end

--- Calls a client function that may be missing or may error; nil if either.
function U.SafeCall(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g end
  return nil
end

--- True when bit (a power of two) is set in mask. Masks go past 32 bits, so
--- this uses arithmetic, not the bit library.
function U.HasBit(mask, bit)
  return math.floor(mask / bit) % 2 == 1
end

--- "1 quest", "2 quests".
function U.Plural(count, word, plural)
  if count == 1 then return "1 " .. word end
  return count .. " " .. (plural or (word .. "s"))
end

--- 12345 as "12,345".
function U.FormatNumber(number)
  local text = tostring(math.floor(number + 0.5))
  local before
  repeat
    before = text
    text = text:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
  until text == before
  return text
end

--- A packed map point (see the generator) as x, y in percent.
function U.Point(packed)
  return math.floor(packed / 10000) / 10, (packed % 10000) / 10
end

--- "48.9, 41.6".
function U.Coords(x, y)
  return ("%.1f, %.1f"):format(x, y)
end

--- Copper as "1g 20s 5c" (plain text, for tests and old clients).
function U.MoneyText(copper)
  local gold = math.floor(copper / 10000)
  local silver = math.floor(copper / 100) % 100
  local rest = copper % 100
  local parts = {}
  if gold > 0 then parts[#parts + 1] = gold .. "g" end
  if silver > 0 then parts[#parts + 1] = silver .. "s" end
  if rest > 0 or #parts == 0 then parts[#parts + 1] = rest .. "c" end
  return table.concat(parts, " ")
end

--- Text wrapped in a color code ("ffrrggbb").
function U.Color(hex, text)
  if not hex then return text end
  return "|c" .. hex .. text .. "|r"
end

--- Lowercase text with surrounding space removed.
function U.Normalize(text)
  return ((text or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""))
end

--- Items of list for which keep(item) is true, as a new list.
function U.Filter(list, keep)
  local out = {}
  for _, item in ipairs(list) do
    if keep(item) then out[#out + 1] = item end
  end
  return out
end

--------------------------------------------------------------------------------
-- Events: one frame, many listeners. Outside the game (tests) this is a stub
-- that U.Fire can drive.
--------------------------------------------------------------------------------

local listeners = {}
local eventFrame = CreateFrame and CreateFrame("Frame") or nil

--- Calls fn(event, ...) whenever the game fires event.
function U.On(event, fn)
  if not listeners[event] then
    listeners[event] = {}
    if eventFrame then pcall(eventFrame.RegisterEvent, eventFrame, event) end
  end
  table.insert(listeners[event], fn)
end

--- Runs every listener of an event (used by the event frame and tests).
function U.Fire(event, ...)
  for _, fn in ipairs(listeners[event] or U.EMPTY) do
    local ok, err = pcall(fn, event, ...)
    if not ok and geterrorhandler then geterrorhandler()(err) end
  end
end

if eventFrame then
  eventFrame:SetScript("OnEvent", function(_, event, ...) U.Fire(event, ...) end)
end

--- Runs fn after delay seconds, once, however often it is asked for in
--- between. Returns the function that asks for it.
function U.Debounce(delay, fn)
  local pending = false
  return function()
    if pending then return end
    pending = true
    local function run()
      pending = false
      fn()
    end
    if C_Timer and C_Timer.After then C_Timer.After(delay, run) else run() end
  end
end

--- Prints a line in the chat frame with the addon prefix.
function U.Print(text)
  local line = "|cff4fc3f7Questwright:|r " .. text
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(line) else print(line) end
end
