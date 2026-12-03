// Run a Lua file with the fengari VM (pure JavaScript Lua 5.3).
//
//   FENGARI_DIR=<folder containing node_modules/fengari> node tools/run_lua.js script.lua [args...]
//
// Used for two jobs: running QuestieDB's offline generator code to export
// corrected data, and running the addon's tests outside the game.
const path = require("path");

const base = process.env.FENGARI_DIR || process.cwd();
const fengari = require(require.resolve("fengari", { paths: [base, path.join(base, "node_modules")] }));
const { lua, lauxlib, lualib, to_luastring } = fengari;

const [script, ...args] = process.argv.slice(2);
if (!script) {
  console.error("usage: node run_lua.js script.lua [args...]");
  process.exit(2);
}

const L = lauxlib.luaL_newstate();
lualib.luaL_openlibs(L);

lua.lua_createtable(L, args.length, 0);
args.forEach((value, index) => {
  lua.lua_pushstring(L, to_luastring(value));
  lua.lua_rawseti(L, -2, index + 1);
});
lua.lua_setglobal(L, to_luastring("arg"));

if (lauxlib.luaL_dofile(L, to_luastring(script)) !== lua.LUA_OK) {
  console.error(lua.lua_tojsstring(L, -1));
  process.exit(1);
}
