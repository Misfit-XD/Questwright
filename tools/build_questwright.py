"""Generate Questwright/Data.lua from a QuestieDB checkout.

Usage:
    python tools/build_questwright.py <path-to-QuestieDB-checkout> [output Data.lua]
        [--questie <path-to-Questie-checkout>]

With --questie, quests Questie hides on a Classic (Forever) client are left
out and world-event quests are tagged with their event (field ev).

Reads the Forever quest, NPC, object and item tables, folds in QuestieDB's
static corrections (which carry Forever-only quests and fixes), groups every quest into
chains by its prerequisite and follow-up links, builds one goal per zone,
dungeon and quest category, and writes one Lua data file for the addon.

Nothing from the checkout is executed. Data and correction files are read as
text and parsed as Lua table literals. Values this parser cannot evaluate
(function calls, file-local helper tables) are skipped and counted.

Source data is QuestieDB, with corrections from Questie. Neither has a single
clean license: the Questie team allows forking and copying under the GPLv3
terms (see their LICENSE.md files). The generated file is a derived work and
is distributed under GPLv3 on those terms.
"""

import functools
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

# One goal is built per zone, dungeon and quest category. A quest belongs to a
# goal when it is sorted under that area, or is started or ended by something
# standing in it, or starts from an item dropped there.

# Chain splitting. A chain that shows more than SPLIT_MIN quests to one
# character is cut at a hub: a quest (or its per-race variants) that unlocks
# at least SPLIT_BRANCHES otherwise unrelated groups of quests. The hub keeps
# its own story; every group it unlocks becomes a chain of its own.
SPLIT_MIN = 25
SPLIT_BRANCHES = 5

# Area ids that are quest categories, not places.
EXTRA_CATEGORIES = {16941: "Crafting"}

# Instance kinds. Every other dungeon entry is a five-player dungeon.
RAIDS = {1977, 2159, 2677, 2717, 3428, 3429, 3456}
BATTLEGROUNDS = {2597, 3277, 3358}

# Level ranges of the Forever instances, as the game recommends them. Quest
# levels inside an instance say little about the instance itself, so these
# are listed by hand. A dungeon with wings spans the range of all its wings.
INSTANCE_LEVELS = {
    2437: (13, 18),   # Ragefire Chasm
    16919: (13, 20),  # The Hall of Thanes
    16611: (15, 22),  # Ruins of Lordaeron
    718: (15, 24),    # Wailing Caverns
    1581: (17, 26),   # The Deadmines
    209: (20, 30),    # Shadowfang Keep
    719: (24, 32),    # Blackfathom Deeps
    717: (24, 32),    # The Stockade
    16732: (26, 33),  # Excavation Site: Wetlands
    16544: (28, 35),  # City of Dalaran
    721: (29, 38),    # Gnomeregan
    491: (29, 38),    # Razorfen Kraul
    796: (30, 46),    # Scarlet Monastery (Graveyard 30-38 to Cathedral 38-46)
    722: (37, 46),    # Razorfen Downs
    1337: (41, 51),   # Uldaman
    1176: (44, 54),   # Zul'Farrak
    2100: (46, 55),   # Maraudon
    1477: (50, 60),   # The Temple of Atal'Hakkar
    1584: (52, 60),   # Blackrock Depths
    2557: (54, 60),   # Dire Maul (East 54-60, West and North 56-60)
    1583: (55, 60),   # Blackrock Spire (Lower 55-60, Upper 59-60)
    2057: (58, 60),   # Scholomance
    2017: (58, 60),   # Stratholme
    1977: (60, 60), 2159: (60, 60), 2677: (60, 60), 2717: (60, 60),  # raids
    3428: (60, 60), 3429: (60, 60), 3456: (60, 60),
    3277: (10, 60),   # Warsong Gulch
    3358: (20, 60),   # Arathi Basin
    2597: (51, 60),   # Alterac Valley
}

# Level ranges of the zones. Quest levels make a poor guide here too (riding,
# donation and attunement quests sit at 40 and 60 in low zones), so the
# original zones use their known ranges and the Forever zones the ranges
# Blizzard announced. Capital cities get no range. Zones not listed fall
# back to the levels of their quests.
ZONE_LEVELS = {
    12: (1, 10), 1: (1, 10), 14: (1, 10), 215: (1, 10), 141: (1, 10), 85: (1, 10),
    16593: (1, 12),                        # Zephras Isle
    40: (10, 20), 38: (10, 20), 148: (10, 20), 130: (10, 20), 17: (10, 25),
    44: (15, 25), 406: (15, 27), 331: (18, 30), 10: (18, 30), 11: (20, 30), 267: (20, 30),
    400: (25, 35), 36: (30, 40), 45: (30, 40), 405: (30, 40), 33: (30, 45),
    15: (35, 45), 3: (35, 45), 8: (35, 45),
    16591: (35, 45),                       # Riverglades
    357: (40, 50), 47: (40, 50), 440: (40, 50), 51: (43, 50),
    16: (45, 55), 4: (45, 55), 490: (48, 55), 361: (48, 55),
    46: (50, 58), 28: (51, 58), 139: (53, 60), 618: (53, 60),
    493: (55, 60), 1377: (55, 60),
    616: (55, 60),                         # Mount Hyjal
    1519: None, 1537: None, 1657: None, 1637: None, 1638: None, 1497: None,  # capitals
}
# Dungeon entries that are not Forever instances: Deeprun Tram, and Season of
# Discovery areas whose stray spawn data would otherwise pull in quests.
NOT_INSTANCES = {2257, 15475, 15531, 15828, 16074, 16236}
# Areas with no zone entry that belong to a dungeon. 25 is Blackrock Mountain,
# the hall between Blackrock Depths and Blackrock Spire. 16560 is a second
# City of Dalaran area with the same map as 16544.
AREA_ALIASES = {25: 1584, 2257: 1519, 16560: 16544}
# NPCs whose only spawn is on a continent map (no zone to show): the area
# they actually stand in. Bodley stands in Blackrock Mountain.
NPC_AREAS = {16033: 25}

# Race bits within one faction. A mask that covers all of a faction's classic
# races is "everyone of that faction"; Classic rows lack the newer race bits.
CLASSIC_ALLIANCE = 1 | 4 | 8 | 64
CLASSIC_HORDE = 2 | 16 | 32 | 128

# Names that mark unused or internal quests in the source data. Case
# sensitive and anchored: "Test of Faith" and "Reduce, Reuse, Reconcile" are
# real quests.
JUNK_NAME = re.compile(r"<|DEPRECATED|\[Deprecated\]|^Deprecated\b|\bUNUSED\b|\bNYI\b|^TEST\b|^zz|^\[PH\]|^REUSE\b")

SPECIAL_REPEATABLE = 1

# Quest flags kept in the output: sharable, raid, daily, weekly.
KEPT_FLAGS = 8 | 64 | 4096 | 32768

# Entity output. Each NPC or object lists at most MAX_ZONES zones; per zone,
# quest givers keep POINTS_GIVER spawn points and objective targets keep
# POINTS_TARGET (for map pins). An item lists at most MAX_DROPPERS sources.
MAX_ZONES = 5
POINTS_GIVER = 3
POINTS_TARGET = 16
MAX_DROPPERS = 8

RACES = {
    "NONE": 0, "HUMAN": 1, "ORC": 2, "DWARF": 4, "NIGHT_ELF": 8, "UNDEAD": 16, "TAUREN": 32,
    "GNOME": 64, "TROLL": 128, "SKYBORNE_ALLIANCE": 2 ** 32, "SKYBORNE_HORDE": 2 ** 33,
}
RACES["ALL_ALLIANCE"] = RACES["HUMAN"] | RACES["DWARF"] | RACES["NIGHT_ELF"] | RACES["GNOME"] | RACES["SKYBORNE_ALLIANCE"]
RACES["ALL_HORDE"] = RACES["ORC"] | RACES["UNDEAD"] | RACES["TAUREN"] | RACES["TROLL"] | RACES["SKYBORNE_HORDE"]
ALLIANCE_RACES = RACES["ALL_ALLIANCE"]
HORDE_RACES = RACES["ALL_HORDE"]

CLASSES = {
    "NONE": 0, "WARRIOR": 1, "PALADIN": 2, "HUNTER": 4, "ROGUE": 8, "PRIEST": 16,
    "SHAMAN": 64, "MAGE": 128, "WARLOCK": 256, "DRUID": 1024,
}

# Correction files per entity type, in the order QuestieDB applies them for
# Forever (src/config.lua ownedCorrections): inherited Classic baseline,
# generated Forever delta, trace-derived data, trace-derived quest relations,
# authored Forever fixes. Faction tables (LoadFactionFixes / LoadDynamic)
# apply after all of these, as QuestieDB's Dynamic Corrections do.
CORRECTIONS = {
    "quest": ["legacy/classicQuestFixes.lua", "legacy/classicQuestReputationFixes.lua",
              "generated/foreverBaseQuest.lua", "traces/foreverQuestTraces.lua",
              "traces/foreverQuestRelationTraces.lua", "foreverQuestFixes.lua"],
    "npc": ["legacy/classicNPCFixes.lua", "generated/foreverBaseNpc.lua", "traces/foreverNpcTraces.lua",
            "foreverNPCFixes.lua"],
    "object": ["legacy/classicObjectFixes.lua", "generated/foreverBaseObject.lua", "traces/foreverObjectTraces.lua",
               "foreverObjectFixes.lua"],
    "item": ["legacy/classicItemFixes.lua", "legacy/itemStartFixes.lua", "generated/foreverBaseItem.lua",
             "traces/foreverItemTraces.lua", "foreverItemFixes.lua"],
}
KEY_NAMESPACES = {"questKeys": "quest", "npcKeys": "npc", "objectKeys": "object", "itemKeys": "item"}


# --------------------------------------------------------------------------
# Lua table literal parser
# --------------------------------------------------------------------------

class Unsupported(Exception):
    pass


class Symbol:
    """A name the parser could not turn into a value."""

    def __init__(self, name):
        self.name = name

    def __repr__(self):
        return f"<{self.name}>"


def strip_comments(text):
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c in "'\"":
            j = i + 1
            while text[j] != c:
                j += 2 if text[j] == "\\" else 1
            out.append(text[i:j + 1])
            i = j + 1
        elif text.startswith("[[", i):
            j = text.index("]]", i) + 2
            out.append(text[i:j])
            i = j
        elif text.startswith("--[[", i):
            i = text.index("]]", i) + 2
        elif text.startswith("--", i):
            j = text.find("\n", i)
            i = n if j < 0 else j
        else:
            out.append(c)
            i += 1
    return "".join(out)


NUMBER = re.compile(r"-?(?:0x[0-9a-fA-F]+|\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+)")
NAME = re.compile(r"[A-Za-z_][A-Za-z_0-9]*(?:\.[A-Za-z_][A-Za-z_0-9]*)*")
NAME_KEY = re.compile(r"([A-Za-z_][A-Za-z_0-9]*)\s*=(?!=)")


class LuaParser:
    """Parses Lua table literals. Tables come back as dicts keyed like Lua."""

    def __init__(self, text, resolve=None):
        self.s = text
        self.i = 0
        self.resolve = resolve or Symbol
        self.skipped = 0

    def ws(self):
        s, n = self.s, len(self.s)
        while self.i < n and s[self.i] in " \t\r\n":
            self.i += 1

    def peek(self):
        self.ws()
        return self.s[self.i:self.i + 1]

    def value(self):
        left = self.primary()
        while True:
            c = self.peek()
            if self.s.startswith("..", self.i):
                raise Unsupported("concatenation")
            if c in ("+", "-", "*") and c:
                self.i += 1
                right = self.primary()
                if isinstance(left, (int, float)) and isinstance(right, (int, float)):
                    left = left + right if c == "+" else left - right if c == "-" else left * right
                else:
                    left = Symbol("expr")
            else:
                return left

    def primary(self):
        c = self.peek()
        if c == "{":
            return self.table()
        if c in ("'", '"'):
            return self.string()
        if c == "(":
            self.i += 1
            inner = self.value()
            if self.peek() != ")":
                raise Unsupported("parenthesis")
            self.i += 1
            return inner
        m = NUMBER.match(self.s, self.i)
        if m:
            self.i = m.end()
            tok = m.group(0)
            if "x" in tok.lower():
                return int(tok, 16)
            return float(tok) if any(ch in tok for ch in ".eE") else int(tok)
        m = NAME.match(self.s, self.i)
        if not m:
            raise Unsupported(f"unexpected {self.s[self.i:self.i + 30]!r}")
        self.i = m.end()
        name = m.group(0)
        if self.peek() in ("(", ":", "[", "{", "'", '"') and self.peek():
            raise Unsupported("call or index")
        if name == "nil":
            return None
        if name in ("true", "false"):
            return name == "true"
        return self.resolve(name)

    def string(self):
        quote = self.s[self.i]
        self.i += 1
        out = []
        while True:
            c = self.s[self.i]
            if c == "\\":
                nxt = self.s[self.i + 1]
                out.append({"n": "\n", "t": "\t", "r": "\r"}.get(nxt, nxt))
                self.i += 2
            elif c == quote:
                self.i += 1
                return "".join(out)
            else:
                out.append(c)
                self.i += 1

    def skip_value(self):
        """Move past one value without evaluating it."""
        depth = 0
        while True:
            c = self.s[self.i]
            if c in "'\"":
                self.string()
                continue
            if self.s.startswith("[[", self.i):
                self.i = self.s.index("]]", self.i) + 2
                continue
            if c in "{([":
                depth += 1
            elif c in "})]":
                if depth == 0:
                    return
                depth -= 1
            elif c in ",;" and depth == 0:
                return
            self.i += 1

    def table(self):
        self.i += 1
        out = {}
        pos = 1
        while True:
            c = self.peek()
            if c == "}":
                self.i += 1
                return out
            key = None
            keyed = False
            start = self.i
            try:
                named = NAME_KEY.match(self.s, self.i)
                if c == "[" and not self.s.startswith("[[", self.i):
                    self.i += 1
                    key = self.value()
                    if self.peek() != "]":
                        raise Unsupported("key")
                    self.i += 1
                    if self.peek() != "=":
                        raise Unsupported("key")
                    self.i += 1
                    keyed = True
                elif named:
                    key = named.group(1)
                    self.i = named.end()
                    keyed = True
                val = self.value()
                if self.peek() not in (",", ";", "}"):
                    raise Unsupported("trailing expression")
            except Unsupported:
                self.skipped += 1
                self.i = start
                self.skip_value()
            else:
                if keyed:
                    out[key] = val
                else:
                    if val is not None:
                        out[pos] = val
                    pos += 1
            if self.peek() in (",", ";"):
                self.i += 1


ROW = re.compile(r"^\[(\d+)\] = (\{.*\}),?\s*$")
KEY_DECL = re.compile(r"^\s*\['(\w+)'\]\s*=\s*(\d+),", re.M)


def load_entities(path):
    """Parse a raw data file: returns (field name -> index, id -> row)."""
    keys, rows = {}, {}
    header = []
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            m = ROW.match(line)
            if m:
                rows[int(m.group(1))] = LuaParser(m.group(2)).value()
            elif not rows:
                header.append(line)
    for m in KEY_DECL.finditer("".join(header)):
        keys[m.group(1)] = int(m.group(2))
    return keys, rows


def ids(value):
    """A Lua list of ints (or nil) as a Python list."""
    if isinstance(value, dict):
        return [v for k, v in sorted((k, v) for k, v in value.items() if isinstance(k, int)) if isinstance(v, int)]
    if isinstance(value, int) and not isinstance(value, bool) and value:
        return [value]
    return []


def as_list(values):
    return {i + 1: v for i, v in enumerate(values)}


# --------------------------------------------------------------------------
# Corrections
# --------------------------------------------------------------------------

@functools.lru_cache(maxsize=None)
def load_constants(corrections_root):
    zones = {}
    text = strip_comments((corrections_root / "enum" / "zones.lua").read_text(encoding="utf-8"))
    for m in re.finditer(r"\b([A-Z][A-Z0-9_]*)\s*=\s*(-?\d+)", text):
        zones[m.group(1)] = int(m.group(2))
    def enum_block(filename, table):
        """NAME = number pairs of constants.<table> in enum/<filename>."""
        found = {}
        text = strip_comments((corrections_root / "enum" / filename).read_text(encoding="utf-8"))
        block = re.search(r"constants\." + table + r"\s*=\s*\{(.*?)\n\}", text, re.S)
        if block:
            for m in re.finditer(r"\b([A-Z][A-Z0-9_]*)\s*=\s*(-?\d+)", block.group(1)):
                found[m.group(1)] = int(m.group(2))
        return found

    # Correction files name these tables by their local aliases
    # (profKeys = QuestieProfessions.professionKeys, and so on).
    return {"zoneIDs": zones, "sortKeys": enum_block("quests.lua", "sortKeys"), "raceIDs": RACES,
            "classIDs": CLASSES, "specialFlags": {"NONE": 0, "REPEATABLE": SPECIAL_REPEATABLE},
            "profKeys": enum_block("professions.lua", "professionKeys"),
            "specKeys": enum_block("professions.lua", "specializationKeys"),
            "rankKeys": enum_block("professions.lua", "rankNames"),
            "factionIDs": enum_block("factions.lua", "factionIDs")}


def make_resolver(constants, unresolved):
    def resolve(name):
        space, _, member = name.partition(".")
        if space in KEY_NAMESPACES and member:
            field, _, op = member.partition("_")
            if op not in ("add", "remove"):
                field, op = member, None
            return ("field", KEY_NAMESPACES[space], field, op)
        table = constants.get(space)
        if table is not None and member in table:
            return table[member]
        unresolved[name if table is not None else space] += 1
        return Symbol(name)
    return resolve


STATIC_TABLE = re.compile(r"function\s+\w+:(?:Load|LoadAutomaticQuestStarts)\(\)")
# Faction tables inside LoadFactionFixes / LoadDynamic: one is returned
# depending on UnitFactionGroup("player").
FACTION_TABLE = re.compile(r"local\s+\w*(Alliance|Horde)\s*=\s*\{")


def correction_tables(path, resolve):
    """Yield (label, table, skipped count) for the tables in a file. label is
    "static", or "A" / "H" for the faction tables."""
    text = strip_comments(path.read_text(encoding="utf-8"))
    found = []
    m = STATIC_TABLE.search(text)
    if m:
        start = text.find("return {", m.end())
        if start >= 0:
            found.append(("static", start + len("return ")))
    for m in FACTION_TABLE.finditer(text):
        found.append(("A" if m.group(1) == "Alliance" else "H", m.end() - 1))
    for label, start in found:
        parser = LuaParser(text, resolve)
        parser.i = start
        yield label, parser.table(), parser.skipped


def merge_add(field, old, new):
    if not isinstance(new, dict):
        return old
    old = dict(old) if isinstance(old, dict) else {}
    if field == "spawns":
        for zone, points in new.items():
            current = list((old.get(zone) or {}).values()) if isinstance(old.get(zone), dict) else []
            old[zone] = as_list(current + list(points.values())) if isinstance(points, dict) else old.get(zone)
        return old
    if any(isinstance(v, dict) for v in new.values()):  # grouped lists, e.g. startedBy {npcs, objects, items}
        for group, values in new.items():
            if isinstance(values, dict):
                old[group] = as_list(list(dict.fromkeys(ids(old.get(group)) + ids(values))))
        return old
    return as_list(list(dict.fromkeys(ids(old) + ids(new))))


def merge_remove(field, old, new):
    if not isinstance(new, dict) or not isinstance(old, dict):
        return old
    old = dict(old)
    if field == "spawns":
        for zone in new:
            old.pop(zone, None)
        return old
    if any(isinstance(v, dict) for v in new.values()):
        for group, values in new.items():
            if isinstance(values, dict) and isinstance(old.get(group), dict):
                drop = set(ids(values))
                old[group] = as_list([v for v in ids(old[group]) if v not in drop])
        return old
    drop = set(ids(new))
    return as_list([v for v in ids(old) if v not in drop])


def apply_corrections(kind, keys, rows, table):
    touched = 0
    for entity_id, fields in table.items():
        if not isinstance(entity_id, int) or not isinstance(fields, dict):
            continue
        row = rows.setdefault(entity_id, {})
        for key, value in fields.items():
            if not (isinstance(key, tuple) and key[0] == "field" and key[1] == kind):
                continue
            _, _, field, op = key
            index = keys.get(field)
            if index is None:
                continue
            if op == "add":
                row[index] = merge_add(field, row.get(index), value)
            elif op == "remove":
                row[index] = merge_remove(field, row.get(index), value)
            elif value is None or value == {}:
                row.pop(index, None)
            else:
                row[index] = value
            touched += 1
    return touched


def load_corrected(root, report):
    data = root / "data" / "Forever"
    corrections_root = root / "src" / "corrections"
    unresolved = Counter()
    resolve = make_resolver(load_constants(corrections_root), unresolved)
    files = {"quest": "foreverQuestDB.lua", "npc": "foreverNpcDB.lua",
             "object": "foreverObjectDB.lua", "item": "foreverItemDB.lua"}
    result = {}
    for kind, filename in files.items():
        keys, rows = load_entities(data / filename)
        base = len(rows)
        deferred = {"A": [], "H": []}
        touched = skipped = 0
        for rel in CORRECTIONS[kind]:
            path = corrections_root / "Forever" / rel
            for label, table, skips in correction_tables(path, resolve):
                skipped += skips
                if label in deferred:
                    deferred[label].append(table)
                else:
                    touched += apply_corrections(kind, keys, rows, table)
        # Faction rows: copies of the rows a faction table touches, with that
        # faction's tables applied. Rows only a faction table creates join
        # the shared rows too (Alliance version first), so they exist at all.
        sides = {}
        for side, tables in deferred.items():
            own = {}
            for table in tables:
                for entity_id in table:
                    if isinstance(entity_id, int) and entity_id not in own:
                        own[entity_id] = dict(rows.get(entity_id, {}))
            for table in tables:
                touched += apply_corrections(kind, keys, own, table)
            sides[side] = own
        for side in ("A", "H"):
            for entity_id, row in sides[side].items():
                rows.setdefault(entity_id, dict(row))
        report.append(f"{kind}: {base} base rows, {len(rows) - base} added by corrections, "
                      f"{touched} fields corrected, {skipped} values skipped, "
                      f"faction rows A {len(sides['A'])} H {len(sides['H'])}")
        result[kind] = (keys, rows, sides)
    top = ", ".join(f"{name} x{count}" for name, count in unresolved.most_common(8))
    report.append(f"unresolved names: {top or 'none'}")
    return result


# --------------------------------------------------------------------------
# Hidden and world-event quests (from a Questie checkout, read as text)
# --------------------------------------------------------------------------

# Questie's view of a Forever client: Classic rules, not Season of Discovery.
QUESTIE_EXPANSIONS = {"Era": 1, "Tbc": 2, "Wotlk": 3, "Cata": 4, "MoP": 5}


def questie_condition(expr):
    """True, False or None (cannot tell) for a Questie blacklist value or
    event hide flag, as it evaluates on a Forever (Classic Era rules) client."""
    expr = expr.strip()
    if expr in ("true", "not Questie.IsSoD"):
        return True
    if expr in ("false", "nil", "HIDE_ON_MAP", "Questie.IsSoD"):
        return False
    text = expr.replace(" or HIDE_ON_MAP", "").replace("Questie.IsSoD", "false")
    text = text.replace("Expansions.Current", "1")
    for name, value in QUESTIE_EXPANSIONS.items():
        text = text.replace("Expansions." + name, str(value))
    text = text.replace("~=", "!=").replace("false", "0").replace("true", "1")
    # Only numbers, comparisons and and/or/not are left to evaluate.
    if not re.fullmatch(r"(?:[\d\s<>=!()]|\bor\b|\band\b|\bnot\b)+", text):
        return None
    try:
        return bool(eval(text, {"__builtins__": {}}))  # noqa: S307 - checked to be plain arithmetic
    except SyntaxError:
        return None


def load_questie_lists(questie_root, report):
    """(hidden quest ids, {quest id: event name}) from Questie's blacklist and
    holiday files. Event quests are shown only during their event, so they
    are tagged rather than hidden."""
    if questie_root is None:
        report.append("questie: no checkout given, no hidden list or event tags")
        return set(), {}
    corrections = questie_root / "Database" / "Corrections"
    events, hidden_events = {}, set()
    for path in sorted((corrections / "Holidays" / "quests").glob("*.lua")):
        for line in path.read_text(encoding="utf-8").splitlines():
            m = re.match(r"\s*tinsert\(eventQuests,\s*\{\"([^\"]+)\",\s*(\d+)(.*)\}\)", line)
            if not m:
                continue
            fields = [f.strip() for f in m.group(3).split(",", 5)]
            hide = fields[5] if len(fields) > 5 else "nil"
            if questie_condition(hide) is True:
                hidden_events.add(int(m.group(2)))
            else:
                events.setdefault(int(m.group(2)), m.group(1))
    text = (corrections / "QuestieQuestBlacklist.lua").read_text(encoding="utf-8")
    start = text.index("local questsToBlacklist = {")
    end = text.index("if Questie.IsSoD then", start)
    hidden, unknown = set(), 0
    for line in text[start:end].splitlines():
        m = re.match(r"\s*\[(\d+)\]\s*=\s*(.+?),\s*(--.*)?$", line)
        if not m:
            continue
        verdict = questie_condition(m.group(2))
        if verdict is None:
            unknown += 1
        elif verdict and int(m.group(1)) not in events:
            hidden.add(int(m.group(1)))
    hidden |= hidden_events
    report.append(f"questie: {len(hidden)} hidden quests, {len(events)} event quests, {unknown} conditions skipped")
    return hidden, events


# --------------------------------------------------------------------------
# Rewards
# --------------------------------------------------------------------------

def load_quest_xp(support):
    """quest id -> (experience level, base experience). Forever traces override
    the Classic table. The experience level is the level the game scales the
    reward by; it can differ from the quest level shown in the log."""
    xp = {}
    folder = support / "QuestXP"
    text = (folder / "xpDB-classic.lua").read_text(encoding="utf-8")
    for m in re.finditer(r"^\s*\[(\d+)\]\s*=\s*\{\s*(-?\d+)\s*,\s*(\d+)\s*\}", text, re.M):
        xp[int(m.group(1))] = (int(m.group(2)), int(m.group(3)))
    text = (folder / "xpDB-traces.lua").read_text(encoding="utf-8")
    for m in re.finditer(r"QuestXP\.db\[(\d+)\]\s*=\s*\{\s*(-?\d+)\s*,\s*(\d+)\s*\}", text):
        xp[int(m.group(1))] = (int(m.group(2)), int(m.group(3)))
    return xp


def load_faction_names(corrections_root):
    """faction id -> readable name, from the correction constants."""
    names = {}
    text = strip_comments((corrections_root / "enum" / "factions.lua").read_text(encoding="utf-8"))
    block = re.search(r"constants\.factionIDs\s*=\s*\{(.*?)\n\}", text, re.S)
    for m in re.finditer(r"\b([A-Z][A-Z0-9_]*)\s*=\s*(\d+)", block.group(1) if block else ""):
        names.setdefault(int(m.group(2)), m.group(1).replace("_", " ").title().replace("'S", "'s"))
    return names


# --------------------------------------------------------------------------
# Zones
# --------------------------------------------------------------------------

def load_zones(support):
    """Returns zones, dungeons, alias.

    zones: areaID -> {name, map}. dungeons: areaID -> {name, zone, x, y}.
    alias: alternative dungeon area or subzone -> the area it belongs to.
    """
    zones = {}
    alias = {}
    text = (support / "Zones" / "subZoneToParentZone.lua").read_text(encoding="utf-8")
    for m in re.finditer(r"\[(\d+)\]\s*=\s*(\d+),", text):
        if m.group(1) != m.group(2):
            alias[int(m.group(1))] = int(m.group(2))
    text = (support / "Zones" / "areaIdToUiMapId.lua").read_text(encoding="utf-8")
    for m in re.finditer(r"\[(\d+)\]\s*=\s*(\d+),\s*--\s*(.+)", text):
        name = m.group(3).split("->")[0].strip()
        if not name.startswith("Synthetic"):
            zones[int(m.group(1))] = {"name": name, "map": int(m.group(2))}
    dungeons = {}
    text = (support / "Zones" / "dungeons.lua").read_text(encoding="utf-8")
    # The base table holds Forever's entrances. Everything after it sits in
    # "if Expansions.Current >= Wotlk/Cata" blocks that never apply to
    # Forever, so it is cut off.
    cut = re.search(r"^if\s+Expansions\.", text, re.M)
    if cut:
        text = text[:cut.start()]
    for m in re.finditer(r"^\s*\[(\d+)\]\s*=\s*(\{.*\}),", text, re.M):
        try:
            row = LuaParser(strip_comments(m.group(2))).value()
        except (Unsupported, IndexError, ValueError):
            continue
        entry = {"name": row.get(1), "parent": row.get(3)}
        first = (row.get(4) or {}).get(1)
        if isinstance(first, dict):
            entry.update(zone=first.get(1), x=first.get(2), y=first.get(3))
        dungeons[int(m.group(1))] = entry
        for other in ids(row.get(2)):
            alias[other] = int(m.group(1))
    # Battleground entrances differ per faction: (isHorde and {z, x, y}) or {z, x, y}.
    point = r"\{\s*(\d+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*\}"
    pattern = re.compile(r"^\s*(?:\[(\d+)\]\s*=\s*\{.*?|dungeons\[(\d+)\]\[4\]\s*=\s*\{)\(isHorde and "
                         + point + r"\)\s*or\s*" + point, re.M)
    for m in pattern.finditer(text):
        area = int(m.group(1) or m.group(2))
        if area in dungeons:
            dungeons[area].update(hzone=int(m.group(3)), hx=float(m.group(4)), hy=float(m.group(5)),
                                  zone=int(m.group(6)), x=float(m.group(7)), y=float(m.group(8)))
    # The source gives Alterac Valley's entrances the wrong way round: the
    # Horde battlemasters stand at 62-65, 55-59 in Alterac Mountains and the
    # Alliance ones near 37, 77.
    if 2597 in dungeons:
        dungeons[2597].update(zone=36, x=39.5, y=80.2, hzone=36, hx=63.6, hy=58.8)
    for area in NOT_INSTANCES:
        dungeons.pop(area, None)
    alias.update(AREA_ALIASES)
    # Wings listed as separate dungeons with one name become one dungeon.
    first = {}
    for area in sorted(dungeons):
        name = dungeons[area]["name"]
        if name in first:
            alias[area] = first[name]
            del dungeons[area]
        else:
            first[name] = area
    return zones, dungeons, alias


# --------------------------------------------------------------------------
# Selection and output
# --------------------------------------------------------------------------

class LuaRaw(str):
    """Lua source written out as is."""


def lua(value):
    if isinstance(value, LuaRaw):
        return str(value)
    if value is None:
        return "nil"
    if value is True or value is False:
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return repr(value)
    if isinstance(value, str):
        return '"' + value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'
    if isinstance(value, (list, tuple)):
        return "{" + ",".join(lua(v) for v in value) + "}"
    parts = []
    for k, v in value.items():
        if v is None or v == [] or v is False:
            continue
        parts.append(f"{k if isinstance(k, str) else f'[{k}]'}={lua(v)}")
    return "{" + ",".join(parts) + "}"


def lua_override(value):
    """A faction override table: like lua(), but an emptied field is written
    as false so the runtime knows to clear it."""
    parts = []
    for k, v in value.items():
        parts.append(f"{k}=" + ("false" if v is None or v == [] or v is False else lua(v)))
    return "{" + ",".join(parts) + "}"


def main():
    args = list(sys.argv[1:])
    questie_root = None
    if "--questie" in args:
        at = args.index("--questie")
        questie_root = Path(args[at + 1])
        del args[at:at + 2]
    if not args:
        sys.exit(__doc__)
    root = Path(args[0])
    out_path = Path(args[1]) if len(args) > 1 else Path("Questwright/Data.lua")

    report = []
    db = load_corrected(root, report)
    qk, all_quests, quest_sides = db["quest"]
    nk, npcs, npc_sides = db["npc"]
    ok, objects, object_sides = db["object"]
    ik, items, _ = db["item"]
    zones, dungeons, alias = load_zones(root / "support" / "Forever")
    hidden, events = load_questie_lists(questie_root, report)
    for n, area in NPC_AREAS.items():
        if n in npcs:
            npcs[n][nk["spawns"]] = {area: {}}
            npcs[n][nk["zoneID"]] = area

    def number(row, index):
        value = row.get(index)
        return value if isinstance(value, (int, float)) and not isinstance(value, bool) else None

    def faction(row):
        """"A" or "H" for a one-faction quest, None when both can do it."""
        mask = row.get(qk["requiredRaces"])
        if not isinstance(mask, int) or mask == 0:
            return None
        alliance, horde = bool(mask & ALLIANCE_RACES), bool(mask & HORDE_RACES)
        return None if alliance == horde else ("A" if alliance else "H")

    def race_mask(row):
        """The race mask when only some races of a faction can take the quest."""
        mask = row.get(qk["requiredRaces"])
        if not isinstance(mask, int) or mask == 0:
            return None
        for classic, every in ((CLASSIC_ALLIANCE, ALLIANCE_RACES), (CLASSIC_HORDE, HORDE_RACES)):
            part = mask & every
            if part and (mask & classic) != classic:
                return mask
        return None

    def variants(q, table=None):
        """The shared row of a quest plus its Alliance and Horde rows, if any."""
        table = all_quests if table is None else table
        return [table[q]] + [quest_sides[side][q] for side in ("A", "H") if q in quest_sides[side]]

    def group_of(row, field, index):
        value = row.get(qk[field])
        return ids(value.get(index)) if isinstance(value, dict) else []

    def union(lists):
        return list(dict.fromkeys(x for part in lists for x in part))

    def named(table, keys, entity_id):
        return entity_id in table and isinstance(table[entity_id].get(keys["name"]), str)

    def has_place(row):
        """Something to take the quest from or hand it in to."""
        found = [n for n in group_of(row, "startedBy", 1) + group_of(row, "finishedBy", 1) if named(npcs, nk, n)]
        found += [o for o in group_of(row, "startedBy", 2) + group_of(row, "finishedBy", 2) if named(objects, ok, o)]
        found += [i for i in group_of(row, "startedBy", 3) if named(items, ik, i)]
        return bool(found)

    junk, unplaced = 0, 0
    quests = {}
    for q, row in all_quests.items():
        name = row.get(qk["name"])
        if not (isinstance(name, str) and name.strip()) or JUNK_NAME.search(name) or q in hidden:
            junk += 1
        elif not any(has_place(r) for r in variants(q)):
            unplaced += 1  # no giver and no turn-in anywhere: not a quest players can see
        else:
            quests[q] = row
    report.append(f"quests: {junk} junk or hidden, {unplaced} with neither giver nor turn-in left out")

    def canonical(area):
        """The zone or dungeon an area id belongs to."""
        seen = set()
        while area in alias and area not in dungeons and area not in seen:
            seen.add(area)
            area = alias[area]
        return area

    def group(q, field, index, row=None):
        """Ids in one group of startedBy / finishedBy; without a row, every
        faction's version together."""
        if row is not None:
            return group_of(row, field, index)
        return union(group_of(r, field, index) for r in variants(q, quests))

    def starters(q, row=None):
        return group(q, "startedBy", 1, row), group(q, "startedBy", 2, row), group(q, "startedBy", 3, row)

    def finishers(q, row=None):
        return group(q, "finishedBy", 1, row), group(q, "finishedBy", 2, row)

    def entity_zones(row, spawn_index, zone_index):
        found = set()
        spawns = row.get(spawn_index)
        if isinstance(spawns, dict):
            found |= {z for z in spawns if isinstance(z, int)}
        if isinstance(row.get(zone_index), int):
            found.add(row[zone_index])
        return found

    def npc_zones(n):
        if n not in npcs:
            return set()
        rows = [npcs[n]] + [npc_sides[side][n] for side in ("A", "H") if n in npc_sides[side]]
        return set().union(*(entity_zones(r, nk["spawns"], nk["zoneID"]) for r in rows))

    def object_zones(o):
        if o not in objects:
            return set()
        rows = [objects[o]] + [object_sides[side][o] for side in ("A", "H") if o in object_sides[side]]
        return set().union(*(entity_zones(r, ok["spawns"], ok["zoneID"]) for r in rows))

    def item_sources(i):
        """("npc" | "object", id) for every mob and container an item drops from."""
        if i not in items:
            return []
        return ([("npc", n) for n in ids(items[i].get(ik["npcDrops"])) if n in npcs]
                + [("object", o) for o in ids(items[i].get(ik["objectDrops"])) if o in objects])

    def source_zones(kind, entity_id):
        return npc_zones(entity_id) if kind == "npc" else object_zones(entity_id)

    def quest_areas(q):
        """Every zone, dungeon or category this quest belongs to."""
        sn, so, si = starters(q)
        en, eo = finishers(q)
        found = set()
        for n in sn + en:
            found |= npc_zones(n)
        for o in so + eo:
            found |= object_zones(o)
        for i in si:
            for kind, entity_id in item_sources(i):
                found |= source_zones(kind, entity_id)
        for row in variants(q, quests):
            sort = row.get(qk["zoneOrSort"])
            if isinstance(sort, int) and sort:
                found.add(sort)
        return {canonical(a) for a in found if a} | objective_dungeons(q)

    def instances_of(found):
        return {canonical(a) for a in found if a} & set(dungeons)

    def objective_dungeons(q):
        """Dungeons a quest sends you into: a creature or object to deal with
        spawns there, or most of the creatures dropping an item it needs."""
        value = quests[q].get(qk["objectives"])
        value = value if isinstance(value, dict) else {}

        def entries(index):
            """First fields of one objective list (creatures, objects, ...)."""
            group_ = value.get(index)
            for entry in group_.values() if isinstance(group_, dict) else []:
                if isinstance(entry, dict):
                    yield entry.get(1)

        found = set()
        for n in entries(1):
            if isinstance(n, int):
                found |= instances_of(npc_zones(n))
        for o in entries(2):
            if isinstance(o, int):
                found |= instances_of(object_zones(o))
        for i in entries(3):
            if isinstance(i, int):
                # Only droppers found nowhere but in the instance count, and
                # they must be most of them: a herb that also grows in one
                # dungeon does not make a quest a dungeon quest.
                droppers = item_sources(i)
                inside = Counter()
                for kind, entity_id in droppers:
                    places = {canonical(a) for a in source_zones(kind, entity_id) if a}
                    if len(places) == 1 and places <= set(dungeons):
                        inside[places.pop()] += 1
                found |= {d for d, count in inside.items() if count * 2 > len(droppers)}
        for credit in entries(5):
            if isinstance(credit, dict):
                for n in ids(credit):
                    found |= instances_of(npc_zones(n))
        return found

    # Prerequisite graph. pre[q] = quests that come before q.
    # A negative preQuestGroup id -X means X itself must be done; any other
    # entry also counts as met when one of its exclusiveTo quests is done.
    # The output keeps the ids positive in "all" and lists the strict ones in
    # "sx".
    def strict_pre(row):
        return [-p for p in ids(row.get(qk["preQuestGroup"])) if p < 0]

    def next_quest(q, row):
        """The quest's nextQuestInChain, or None when it cannot be right: the
        other faction's quest, or one whose own prerequisites leave q out."""
        nxt = row.get(qk["nextQuestInChain"])
        if nxt not in quests or nxt == q:
            return None
        target = quests[nxt]
        # A breadcrumb leads to its target, which never lists it in return.
        if row.get(qk["breadcrumbForQuestId"]) == nxt:
            return nxt
        mine, theirs = faction(row), faction(target)
        if mine and theirs and mine != theirs:
            return None
        listed = [abs(p) for p in ids(target.get(qk["preQuestGroup"]))] + ids(target.get(qk["preQuestSingle"]))
        if listed and q not in listed:
            return None
        return nxt

    def group_pre(row):
        return list(dict.fromkeys(abs(p) for p in ids(row.get(qk["preQuestGroup"]))))

    pre = defaultdict(set)
    for q in quests:
        for row in variants(q, quests):  # every faction's links, so chains hold both
            for p in group_pre(row) + ids(row.get(qk["preQuestSingle"])):
                if p in quests:
                    pre[q].add(p)
            parent = row.get(qk["parentQuest"])
            if parent in quests:
                pre[q].add(parent)
            nxt = next_quest(q, row)
            if nxt:
                pre[nxt].add(q)
    post = defaultdict(set)
    for q, before in pre.items():
        for p in before:
            post[p].add(q)

    sort_names = {value: name for name, value in load_constants(root / "src" / "corrections")["sortKeys"].items()}
    members = defaultdict(set)  # area -> quests that belong to it
    for q in quests:
        for area in quest_areas(q):
            members[area].add(q)

    def level_range(area):
        """Typical quest levels of an area, ignoring the outliers at both ends."""
        levels = sorted(l for l in (number(quests[q], qk["questLevel"]) for q in members[area]
                                    if canonical(quests[q].get(qk["zoneOrSort"])) == area) if l and l > 0)
        if not levels:
            return None, None
        return levels[len(levels) // 10], levels[min(len(levels) - 1, (len(levels) * 9) // 10)]

    GOALS = []
    for area in members:
        if area in dungeons:
            kind = "raid" if area in RAIDS else "battleground" if area in BATTLEGROUNDS else "dungeon"
            name = dungeons[area]["name"]
        elif area in zones and zones[area]["map"]:
            kind, name = "zone", zones[area]["name"]
        elif area < 0 and area in sort_names:
            kind, name = "category", sort_names[area].replace("_", " ").title()
        elif area in EXTRA_CATEGORIES:
            kind, name = "category", EXTRA_CATEGORIES[area]
        else:
            continue
        if area in dungeons:
            if area not in INSTANCE_LEVELS:
                raise SystemExit(f"instance {area} ({name}) has no entry in INSTANCE_LEVELS")
            lo, hi = INSTANCE_LEVELS[area]
        elif area in ZONE_LEVELS:
            lo, hi = ZONE_LEVELS[area] or (None, None)
        else:
            lo, hi = level_range(area)
        GOALS.append({"name": name, "kind": kind, "zone": area, "lo": lo, "hi": hi})
    kind_order = {"dungeon": 0, "raid": 1, "battleground": 2, "zone": 3, "category": 4}
    GOALS.sort(key=lambda g: (kind_order[g["kind"]], g["lo"] if g["kind"] != "category" and g["lo"] else 999, g["name"]))
    seeds = {g["zone"]: members[g["zone"]] for g in GOALS}

    # Chains = connected components of the prerequisite graph, minus the
    # links cut at hubs.
    cut = set()  # (earlier quest, later quest)

    def neighbours(q, inside):
        for other in pre[q]:
            if other in inside and (other, q) not in cut:
                yield other
        for other in post[q]:
            if other in inside and (q, other) not in cut:
                yield other

    def split(nodes):
        """Connected components of a set of quests."""
        nodes = set(nodes)
        seen, found = set(), []
        for q in sorted(nodes):
            if q in seen:
                continue
            comp, stack = [], [q]
            seen.add(q)
            while stack:
                cur = stack.pop()
                comp.append(cur)
                for other in neighbours(cur, nodes):
                    if other not in seen:
                        seen.add(other)
                        stack.append(other)
            found.append(comp)
        return found

    views = [(side, bit) for side in ("A", "H") for bit in CLASSES.values() if bit]

    def shown_size(comp):
        """The most quests of this chain that any one character sees."""
        best = 0
        for side, bit in views:
            count = 0
            for q in comp:
                row = quests[q]
                mask = number(row, qk["requiredClasses"])
                if (not mask or mask & bit) and faction(row) in (None, side):
                    count += 1
            best = max(best, count)
        return best

    def name_of(q):
        return quests[q][qk["name"]]

    def best_hub(comp):
        """The hub whose removal frees the most separate groups, or None."""
        members = set(comp)
        groups = defaultdict(set)  # per-race variants of one quest act as one hub
        for q in comp:
            later = frozenset(c for c in post[q] if c in members and (q, c) not in cut)
            if later:
                groups[(name_of(q), later)].add(q)
        best = None
        for (_, later), hub in groups.items():
            if len({name_of(c) for c in later}) < SPLIT_BRANCHES:
                continue
            earlier = {a for q in hub for a in pre[q] if a in members and (a, q) not in cut}
            pieces = split(members - hub)
            freed = [set(piece) for piece in pieces
                     if not earlier & set(piece) and later & set(piece)]
            if len(freed) >= SPLIT_BRANCHES and (best is None or len(freed) > best[0]):
                best = (len(freed), hub, set().union(*freed))
        return best

    components, queue, hubs_cut = [], split(quests), 0
    while queue:
        comp = queue.pop()
        hub = best_hub(comp) if shown_size(comp) > SPLIT_MIN else None
        if not hub:
            components.append(comp)
            continue
        _, hub_quests, freed = hub
        for q in hub_quests:
            for later in post[q]:
                if later in freed:
                    cut.add((q, later))
        hubs_cut += 1
        queue.extend(split(comp))
    components.sort(key=min)
    report.append(f"chains: {hubs_cut} hubs cut, {len(cut)} links cut")

    def level(q):
        return number(quests[q], qk["questLevel"]) or 0

    def ordered(comp):
        """Prerequisites first; ties by level then id."""
        members, done, out = set(comp), set(), []
        while len(out) < len(comp):
            ready = sorted((q for q in members - done if not (pre[q] & members) - done),
                           key=lambda q: (level(q), q))
            if not ready:  # cycle in source data: emit the rest by level
                ready = sorted(members - done, key=lambda q: (level(q), q))
            done.add(ready[0])
            out.append(ready[0])
        return out

    def chain_name(order):
        """The name most steps share; on a tie the first (root) quest's, so a
        chain is not named after a side quest that happens to sort last."""
        counts = Counter(name_of(q) for q in order)
        best = max(counts.values())
        for q in order:
            if counts[name_of(q)] == best:
                return name_of(q)

    chains = []
    for comp in components:
        order = ordered(comp)
        chains.append({"name": chain_name(order), "quests": order})
    chains.sort(key=lambda c: (len(c["quests"]) == 1, min(level(q) for q in c["quests"]), c["name"]))

    # ----------------------------------------------------------------------
    # Entities: NPCs, objects and items, stored once and referenced by id.
    # ----------------------------------------------------------------------
    used_zones = set()
    npc_out, object_out, item_out, faction_out = {}, {}, {}, {}

    def pack(x, y):
        """A map point as one integer: x and y in tenths of a percent."""
        return int(round(x * 10)) * 10000 + int(round(y * 10))

    def spread(points, limit):
        """Up to limit points taken evenly through the list."""
        if len(points) <= limit:
            return points
        step = len(points) / limit
        return [points[int(i * step)] for i in range(limit)]

    def place_zone(zone):
        """The zone or dungeon an area is shown under, or None when unnamed."""
        if not (zone in zones and zones[zone]["map"]) or zone in alias:
            zone = canonical(zone)
        # Area 0 is QuestieDB's "Existing fail-safe": a placeholder, not a place.
        if not zone or (zone in zones and not zones[zone]["map"] and zone not in dungeons):
            return None
        return zone if zone in dungeons or zone in zones else None

    def spawn_list(row, spawn_index, zone_index, limit):
        """[[zone, spawn count, packed point, ...], ...], most spawns first.
        Points are kept only when they belong to the zone's own map."""
        spawns = row.get(spawn_index)
        spawns = spawns if isinstance(spawns, dict) else {}
        merged = {}
        for zone, points in spawns.items():
            if not isinstance(zone, int):
                continue
            shown = place_zone(zone)
            if shown is None:
                continue
            coords = []
            for point in (points.values() if isinstance(points, dict) else []):
                if isinstance(point, dict):
                    x, y = point.get(1), point.get(2)
                    if isinstance(x, (int, float)) and isinstance(y, (int, float)) and 0 <= x <= 100 and 0 <= y <= 100:
                        coords.append(pack(x, y))
            entry = merged.setdefault(shown, [0, []])
            entry[0] += len(coords)
            if shown == zone and shown not in dungeons:
                entry[1].extend(coords)
        if not merged and isinstance(row.get(zone_index), int):
            shown = place_zone(row[zone_index])
            if shown is not None:
                merged[shown] = [0, []]
        ordered = sorted(merged.items(), key=lambda kv: (-kv[1][0], kv[0]))[:MAX_ZONES]
        used_zones.update(z for z, _ in ordered)
        return [[z, count] + spread(sorted(set(points), key=points.index), limit) for z, (count, points) in ordered]

    def spawn_total(kind, entity_id):
        table, keys = (npcs, nk) if kind == "npc" else (objects, ok)
        spawns = table[entity_id].get(keys["spawns"]) if entity_id in table else None
        if not isinstance(spawns, dict):
            return 0
        return sum(len(p) for p in spawns.values() if isinstance(p, dict))

    def use_npc(n, points=POINTS_GIVER, detail=False):
        """Adds an NPC to the output and returns its id, or None."""
        if n not in npcs or not isinstance(npcs[n].get(nk["name"]), str):
            return None
        row = npcs[n]
        entry = npc_out.get(n)
        if entry is None or points > entry["_points"]:
            sub = entry.get("sub") if entry else None
            lo, hi = number(row, nk["minLevel"]), number(row, nk["maxLevel"])
            rank = number(row, nk["rank"])
            entry = {"n": row[nk["name"]], "l": lo or None, "h": hi if hi and hi != lo else None,
                     "e": rank or None, "fr": row.get(nk["friendlyToFaction"]) if isinstance(row.get(nk["friendlyToFaction"]), str) else None,
                     "sp": spawn_list(row, nk["spawns"], nk["zoneID"], points), "_points": points, "sub": sub}
            npc_out[n] = entry
        if detail and isinstance(row.get(nk["subName"]), str):
            entry["sub"] = row[nk["subName"]]
        return n

    def use_object(o, points=POINTS_GIVER):
        if o not in objects or not isinstance(objects[o].get(ok["name"]), str):
            return None
        entry = object_out.get(o)
        if entry is None or points > entry["_points"]:
            object_out[o] = {"n": objects[o][ok["name"]],
                             "sp": spawn_list(objects[o], ok["spawns"], ok["zoneID"], points), "_points": points}
        return o

    def use_item(i, sources=False):
        """Adds an item; with sources, also the mobs and containers it drops
        from (most spawns first) and the vendors selling it."""
        if i not in items or not isinstance(items[i].get(ik["name"]), str):
            return None
        entry = item_out.setdefault(i, {"n": items[i][ik["name"]]})
        if sources and "_src" not in entry:
            entry["_src"] = True
            droppers = [(kind, e) for kind, e in item_sources(i)]
            droppers.sort(key=lambda d: (-spawn_total(*d), d[1]))
            kept = droppers[:MAX_DROPPERS]
            entry["d"] = [use_npc(e, POINTS_TARGET) for kind, e in kept if kind == "npc"]
            entry["od"] = [use_object(e, POINTS_TARGET) for kind, e in kept if kind == "object"]
            entry["d"] = [e for e in entry["d"] if e] or None
            entry["od"] = [e for e in entry["od"] if e] or None
            if len(droppers) > MAX_DROPPERS:
                entry["dk"] = len(droppers)
            vendors = [use_npc(v, POINTS_GIVER) for v in ids(items[i].get(ik["vendors"]))[:3]]
            entry["v"] = [v for v in vendors if v] or None
        return i

    # ----------------------------------------------------------------------
    # Quests
    # ----------------------------------------------------------------------
    quest_xp = load_quest_xp(root / "support" / "Forever")
    faction_names = load_faction_names(root / "src" / "corrections")
    reward_items = defaultdict(list)  # quest -> item ids it can reward
    for item_id, item in items.items():
        if isinstance(item.get(ik["name"]), str):
            for q in ids(item.get(ik["questRewards"])):
                reward_items[q].append(item_id)

    def use_faction(f):
        faction_out.setdefault(f, faction_names.get(f, "Faction " + str(f)))
        return f

    def objective_text(row):
        texts = row.get(qk["objectivesText"])
        parts = [t for t in (texts.values() if isinstance(texts, dict) else []) if isinstance(t, str)]
        text = " ".join(" ".join(parts).split())
        return text[:397] + "..." if len(text) > 400 else (text or None)

    def reputation(row):
        out = []
        value = row.get(qk["reputationReward"])
        for entry in (value.values() if isinstance(value, dict) else []):
            if isinstance(entry, dict) and isinstance(entry.get(1), int) and isinstance(entry.get(2), (int, float)):
                out.append([use_faction(entry[1]), int(entry[2])])
        return out

    def pair(row, field):
        value = row.get(qk[field])
        if isinstance(value, dict) and isinstance(value.get(1), int) and isinstance(value.get(2), (int, float)):
            return [value[1], int(value[2])]
        return None

    def text_or_none(value):
        return value.strip() if isinstance(value, str) and value.strip() else None

    def objectives(row):
        """What the quest asks for, in QuestieDB's own groups:
        {1, npc, text} kill or talk to, {2, object, text} use,
        {3, item, text} collect, {4, faction, value} reach reputation,
        {5, {npc, ...}, text} kill credit for any of these."""
        value = row.get(qk["objectives"])
        value = value if isinstance(value, dict) else {}
        out = []
        for index, kind in ((1, "npc"), (2, "object"), (3, "item")):
            group_ = value.get(index)
            for entry in (group_.values() if isinstance(group_, dict) else []):
                if not isinstance(entry, dict) or not isinstance(entry.get(1), int):
                    continue
                entity = (use_npc(entry[1], POINTS_TARGET) if kind == "npc"
                          else use_object(entry[1], POINTS_TARGET) if kind == "object"
                          else use_item(entry[1], True))
                if entity:
                    out.append([index, entity, text_or_none(entry.get(2))])
        rep = value.get(4)
        if isinstance(rep, dict) and isinstance(rep.get(1), int) and isinstance(rep.get(2), (int, float)):
            out.append([4, use_faction(rep[1]), int(rep[2])])
        credit = value.get(5)
        for entry in (credit.values() if isinstance(credit, dict) else []):
            if isinstance(entry, dict):
                targets = [use_npc(n, POINTS_TARGET) for n in ids(entry.get(1))]
                targets = [t for t in targets if t]
                if targets:
                    out.append([5, targets, text_or_none(entry.get(3))])
        return out

    def trigger(row):
        """An exploration objective: {text, zone, packed point}."""
        value = row.get(qk["triggerEnd"])
        if not isinstance(value, dict):
            return None
        text = text_or_none(value.get(1))
        where = value.get(2)
        for zone, points in (where.items() if isinstance(where, dict) else []):
            shown = place_zone(zone) if isinstance(zone, int) else None
            first = points.get(1) if isinstance(points, dict) else None
            if shown and isinstance(first, dict) and isinstance(first.get(1), (int, float)):
                used_zones.add(shown)
                point = pack(first[1], first[2]) if shown == zone else None
                return [text or "Explore", shown, point]
        return [text, None, None] if text else None

    def giver_faction(npc_ids, object_ids, item_ids):
        """"A" or "H" when every quest giver is friendly to one faction only.
        Some source rows lack a race mask, so this keeps Horde quests out of
        Alliance lists (and the other way round)."""
        if object_ids or item_ids or not npc_ids:
            return None
        sides = set()
        for n in npc_ids:
            side = npcs.get(n, {}).get(nk["friendlyToFaction"])
            sides.add(side if side in ("A", "H") else None)
        return sides.pop() if len(sides) == 1 and None not in sides else None

    def quest_entry(q, row):
        """The output table for one version (shared, Alliance or Horde) of a quest."""
        zone = number(row, qk["zoneOrSort"])
        zone = canonical(zone) if zone and zone > 0 and zone not in EXTRA_CATEGORIES else None
        follow = next_quest(q, row)
        # A next quest that already lists this one as a prerequisite needs no
        # link of its own.
        if follow and (q in [abs(p) for p in ids(quests[follow].get(qk["preQuestGroup"]))]
                       or q in ids(quests[follow].get(qk["preQuestSingle"]))):
            follow = None
        if zone:
            used_zones.add(zone)
        parent = row.get(qk["parentQuest"])
        sn, so, si = starters(q, row)
        en, eo = finishers(q, row)
        flags = (number(row, qk["questFlags"]) or 0) & KEPT_FLAGS
        crumb = row.get(qk["breadcrumbForQuestId"])
        given = row.get(qk["sourceItemId"])
        entry = {
            "n": row[qk["name"]],
            "l": number(row, qk["questLevel"]),
            "r": number(row, qk["requiredLevel"]),
            "z": zone,
            "c": number(row, qk["requiredClasses"]) or None,
            "f": faction(row) or giver_faction(sn, so, si),
            "ra": race_mask(row),
            "nx": follow,
            "all": [p for p in group_pre(row) if p in quests],
            "sx": [p for p in strict_pre(row) if p in quests],
            "any": [p for p in ids(row.get(qk["preQuestSingle"])) if p in quests],
            "par": parent if parent in quests else None,
            "ex": [x for x in ids(row.get(qk["exclusiveTo"])) if x in quests],
            "rep": bool((number(row, qk["specialFlags"]) or 0) & SPECIAL_REPEATABLE),
            "sn": [n for n in (use_npc(n, POINTS_GIVER, True) for n in sn) if n],
            "so": [o for o in (use_object(o, POINTS_GIVER) for o in so) if o],
            "si": [i for i in (use_item(i, True) for i in si) if i],
            "en": [n for n in (use_npc(n, POINTS_GIVER, True) for n in en) if n],
            "eo": [o for o in (use_object(o, POINTS_GIVER) for o in eo) if o],
            "ob": objectives(row),
            "tr": trigger(row),
            "o": objective_text(row),
            "xp": quest_xp[q][1] if quest_xp.get(q, (0, 0))[0] > 0 and quest_xp[q][1] > 0 else None,
            "xl": quest_xp[q][0] if q in quest_xp and quest_xp[q][0] > 0
                  and quest_xp[q][0] != number(row, qk["questLevel"]) else None,
            "rw": [use_item(i) for i in sorted(set(reward_items.get(q, [])))],
            "rp": reputation(row),
            "gi": use_item(given) if isinstance(given, int) and given else None,
            "sk": pair(row, "requiredSkill"),
            "mr": pair(row, "requiredMinRep"),
            "xr": pair(row, "requiredMaxRep"),
            "ml": number(row, qk["requiredMaxLevel"]) or None,
            # requiredSpell: the character must know it, or must not when negative.
            "rs": number(row, qk["requiredSpell"]) or None,
            # Closed for good once this quest is done.
            "uc": number(row, qk["availableUntilCompleted"]) or None,
            # Offered only once this quest is taken or done.
            "sw": number(row, qk["availableStartingWith"]) or None,
            # Not offered while this quest is in the log.
            "dq": number(row, qk["disabledByQuest"]) or None,
            "bc": crumb if crumb in quests else None,
            "qf": flags or None,
            "ev": events.get(q),
        }
        for key in ("mr", "xr"):
            if entry[key]:
                use_faction(entry[key][0])
        return entry

    # Faction versions. QuestieDB returns a different correction table to
    # Alliance and Horde characters (LoadFactionFixes / LoadDynamic). A quest
    # with such a version keeps the shared fields and adds fa (Alliance) and
    # fh (Horde): only the fields that differ for that faction, false for a
    # field that faction does not have. The runtime copies the viewer's
    # table over the quest (Core/Quests.lua ApplyFaction). When both
    # factions agree, their version simply becomes the shared one.
    def empty(value):
        return value is None or value == [] or value is False

    def override(base, side):
        return {k: side.get(k) for k in side if side.get(k) != base.get(k) and not (empty(side.get(k)) and empty(base.get(k)))}

    quest_out, overridden = {}, 0
    for q in sorted(quests):
        entry = quest_entry(q, quests[q])
        side_entries = {s: quest_entry(q, quest_sides[s][q]) for s in ("A", "H") if q in quest_sides[s]}
        if len(side_entries) == 2 and side_entries["A"] == side_entries["H"]:
            entry, side_entries = side_entries["A"], {}
        for s, side_entry in side_entries.items():
            diff = override(entry, side_entry)
            if diff:
                entry["f" + s.lower()] = LuaRaw(lua_override(diff))
                overridden += 1
        quest_out[q] = entry

    # NPCs and objects with faction versions (spawn places), same shape.
    entity_overrides = 0
    for out, sides, table, keys in ((npc_out, npc_sides, npcs, nk), (object_out, object_sides, objects, ok)):
        for entity_id, entry in out.items():
            for s in ("A", "H"):
                row = sides[s].get(entity_id)
                if row is None:
                    continue
                side_sp = spawn_list(row, keys["spawns"], keys["zoneID"], entry["_points"])
                if side_sp != entry["sp"]:
                    entry["f" + s.lower()] = LuaRaw(lua_override({"sp": side_sp}))
                    entity_overrides += 1
    report.append(f"faction versions: {overridden} quest overrides, {entity_overrides} npc/object overrides")

    zone_out = {}
    for z in sorted(used_zones | {g["zone"] for g in GOALS if g["kind"] != "category"}):
        if z in dungeons:
            d = dungeons[z]
            maps = sorted({zones[a]["map"] for a in [z] + [a for a, to in alias.items() if to == z]
                           if a in zones and zones[a]["map"]})
            zone_out[z] = {"n": d["name"], "dungeon": True, "pz": d.get("zone"), "x": d.get("x"), "y": d.get("y"),
                           "hpz": d.get("hzone"), "hx": d.get("hx"), "hy": d.get("hy"), "maps": maps}
            for parent in (d.get("zone"), d.get("hzone")):
                if parent in zones and parent not in zone_out:
                    zone_out[parent] = {"n": zones[parent]["name"], "map": zones[parent]["map"]}
        elif z in zones:
            zone_out[z] = {"n": zones[z]["name"], "map": zones[z]["map"]}

    chain_of = {q: i + 1 for i, c in enumerate(chains) for q in c["quests"]}

    def closure(start, links, inside):
        """start plus every quest reachable through links, staying inside."""
        found, stack = set(start), list(start)
        while stack:
            for other in links[stack.pop()]:
                if other in inside and other not in found:
                    found.add(other)
                    stack.append(other)
        return found

    # A goal lists the quests that belong to its place, plus every quest that
    # leads up to them (how you get there). Follow-ups that happen somewhere
    # else belong to that place's goal instead: "The Unsent Letter" drops in
    # The Deadmines, but the Stormwind questline after it is listed under
    # Stormwind, not under The Deadmines. "sub" lists the part per chain when
    # it is not the whole chain.
    seed_quests = set().union(*seeds.values())
    parts = []      # per goal: chain index -> quests of that chain listed there
    goals_of = defaultdict(set)  # quest -> indexes of goals listing it
    home_of = defaultdict(set)   # quest -> goals it belongs to itself (not as a lead-up)
    for goal_index, goal in enumerate(GOALS):
        by_chain = defaultdict(set)
        for q in seeds[goal["zone"]]:
            by_chain[chain_of[q]].add(q)
            home_of[q].add(goal_index)
        part = {}
        for index, here in by_chain.items():
            part[index] = closure(here, pre, set(chains[index - 1]["quests"]))
            for q in part[index]:
                goals_of[q].add(goal_index)
        parts.append(part)
    # A quest with no known place of its own (no spawn data) belongs where
    # the quest just before it in its chain belongs (its home, not places it
    # only leads up to), in chain order so that several such steps in a row
    # follow along.
    for chain in chains:
        for q in chain["quests"]:
            if home_of[q] or q in seed_quests:
                continue
            for p in pre[q]:
                if chain_of.get(p) != chain_of[q]:
                    continue
                for goal_index in home_of[p]:
                    parts[goal_index].setdefault(chain_of[q], set()).add(q)
                    goals_of[q].add(goal_index)
                    home_of[q].add(goal_index)
    listed = {q for q in goals_of if goals_of[q]}

    goal_out, partial_count, trimmed = [], 0, 0
    for goal_index, goal in enumerate(GOALS):
        sub = {}
        for index, relevant in sorted(parts[goal_index].items()):
            order = chains[index - 1]["quests"]
            if len(relevant) != len(order):
                sub[index] = [q for q in order if q in relevant]
                partial_count += 1
                trimmed += len(order) - len(relevant)
        goal_out.append({"n": goal["name"], "kind": goal["kind"], "z": goal["zone"], "lo": goal["lo"],
                         "hi": goal["hi"], "chains": sorted(parts[goal_index]), "sub": sub or None})
    report.append(f"goals: {partial_count} chains shown in part, {trimmed} quests left to other goals, "
                  f"{len(quest_out) - len(listed)} quests in no goal")

    def clean(entry):
        return {k: v for k, v in entry.items() if not k.startswith("_")}

    lines = [
        "-- Generated by tools/build_questwright.py. Do not edit by hand.",
        "-- Quest data derived from QuestieDB (https://github.com/Questie/QuestieDB) and Questie",
        "-- (https://github.com/Questie/Questie). The Questie team allows copying under the",
        "-- GPLv3 terms; see their LICENSE.md files.",
        "local _, ns = ...",
        "ns.data = {",
        "quests = {",
    ]
    lines += [f"[{q}]={lua(v)}," for q, v in quest_out.items()]
    lines += ["},", "npcs = {"]
    lines += [f"[{n}]={lua(clean(v))}," for n, v in sorted(npc_out.items())]
    lines += ["},", "objects = {"]
    lines += [f"[{o}]={lua(clean(v))}," for o, v in sorted(object_out.items())]
    lines += ["},", "items = {"]
    lines += [f"[{i}]={lua(clean(v))}," for i, v in sorted(item_out.items())]
    lines += ["},", "chains = {"]
    lines += [lua({"n": c["name"], "q": c["quests"]}) + "," for c in chains]
    lines += ["},", "goals = {"]
    lines += [lua(g) + "," for g in goal_out]
    lines += ["},", "factions = {"]
    lines += [f"[{f}]={lua(n)}," for f, n in sorted(faction_out.items())]
    lines += ["},", "zones = {"]
    lines += [f"[{z}]={lua(v)}," for z, v in sorted(zone_out.items())]
    lines += ["},", "}", ""]
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text("\n".join(lines), encoding="utf-8")

    for line in report:
        print(line)
    print(f"entities: {len(npc_out)} npcs, {len(object_out)} objects, {len(item_out)} items")
    print(f"quests: {len(quest_out)}, with objectives {sum(1 for v in quest_out.values() if v['ob'])}, "
          f"exploration {sum(1 for v in quest_out.values() if v['tr'])}, "
          f"skill {sum(1 for v in quest_out.values() if v['sk'])}, "
          f"min rep {sum(1 for v in quest_out.values() if v['mr'])}, "
          f"breadcrumbs {sum(1 for v in quest_out.values() if v['bc'])}")
    multi = sum(1 for c in chains if len(c["quests"]) > 1)
    print(f"output: {multi} chains, {len(chains) - multi} single quests, {len(zone_out)} zones")
    kinds = Counter(g["kind"] for g in goal_out)
    print("  goals:", ", ".join(f"{count} {kind}" for kind, count in kinds.items()))
    missing = sorted(z for z in used_zones if z not in zone_out)
    if missing:
        print("  zones without a name:", missing)


if __name__ == "__main__":
    main()
