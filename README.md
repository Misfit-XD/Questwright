# QuestWise

A World of Warcraft: Forever addon that shows every quest and questline your character can do: what to do next, where to go, why a quest is locked, and what it gives.

See [Questwise/README.txt](Questwise/README.txt) for the full player guide.

## Install

Download the latest release zip and extract it into

```
World of Warcraft\_forever_\Interface\AddOns\
```

so that the folder `Interface\AddOns\Questwise` holds `Questwise.toc`. Type `/qw` in game.

## Repository layout

- `Questwise/` - the addon as it ships. `Data.lua` is generated; do not edit it by hand.
- `tools/build_questwise.py` - builds `Questwise/Data.lua` from QuestieDB and Questie.
- `tools/check_lua51.py` - checks the addon against Lua 5.1 limits (upvalues and locals) that the tests cannot catch.
- `tools/run_lua.js` - runs a Lua file with fengari (Lua in JavaScript), used by the tests.
- `tests/questwise.lua` - tests run outside the game against a fake WoW API.

## Building the quest data

The data comes from [QuestieDB](https://github.com/Questie/QuestieDB) and [Questie](https://github.com/Questie/Questie). Clone both, then:

```
python tools/build_questwise.py <QuestieDB checkout> Questwise/Data.lua --questie <Questie checkout>
```

The script reads their Lua files as text; it does not run them.

## Running the tests

```
npm install fengari@0.1.4 --prefix <folder>
FENGARI_DIR=<folder> node tools/run_lua.js tests/questwise.lua
python tools/check_lua51.py Questwise
```

## License

GPLv3, see [LICENSE.md](LICENSE.md). The quest data is derived from QuestieDB, which is also GPLv3.
