# Questwright

A World of Warcraft: Forever addon that shows every quest and questline your character can do: what to do next, where to go, why a quest is locked, and what it gives.

See [Questwright/README.txt](Questwright/README.txt) for the full player guide, and [Changelog.md](Changelog.md) for what changed in each version.

## Install

Download the latest release zip from [CurseForge](https://www.curseforge.com/wow/addons/questwright) or [GitHub Releases](https://github.com/Misfit-XD/Questwright/releases) and extract it into

```
World of Warcraft\_forever_\Interface\AddOns\
```

so that the folder `Interface\AddOns\Questwright` holds `Questwright.toc`. Type `/qwr` in game.

## Repository layout

- `Questwright/` - the addon as it ships. `Data.lua` is generated; do not edit it by hand.
- `Changelog.md` - what changed in each version.
- `tools/build_questwright.py` - builds `Questwright/Data.lua` from QuestieDB and Questie.
- `tools/check_lua51.py` - checks the addon against Lua 5.1 limits (upvalues and locals) that the tests cannot catch.
- `tools/run_lua.js` - runs a Lua file with fengari (Lua in JavaScript), used by the tests.
- `tests/questwright.lua` - tests run outside the game against a fake WoW API.

## Building the quest data

The data comes from [QuestieDB](https://github.com/Questie/QuestieDB) and [Questie](https://github.com/Questie/Questie). Clone both, then:

```
python tools/build_questwright.py <QuestieDB checkout> Questwright/Data.lua --questie <Questie checkout>
```

The script reads their Lua files as text; it does not run them.

## Running the tests

```
npm install fengari@0.1.4 --prefix <folder>
FENGARI_DIR=<folder> node tools/run_lua.js tests/questwright.lua
python tools/check_lua51.py Questwright
```

## License

Questwright is GPLv3, see [LICENSE.md](LICENSE.md).

The quest data is derived from [QuestieDB](https://github.com/Questie/QuestieDB) and [Questie](https://github.com/Questie/Questie). Neither project has a single clean license: the Questie team allows forking and copying under the GPLv3 terms, but notes it cannot speak for every historic contributor. See [QuestieDB's LICENSE.md](https://github.com/Questie/QuestieDB/blob/master/LICENSE.md) and [Questie's LICENSE.md](https://github.com/Questie/Questie/blob/master/LICENSE.md). Questwright is not made by or affiliated with the Questie team, and does not use the Questie name or logo as its own.
