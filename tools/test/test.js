// Esegue un comando del plugin con una API PrusaSlicer simulata (Fengari = Lua in JS).
// Usage: node test.js <cubo|cilindro|cuore> ["param=valore;param=valore"]
// Prima volta: npm install (in questa cartella)
const path = require('path');
const {lua, lauxlib, lualib, to_luastring} = require('fengari');
const [cmd, ov] = process.argv.slice(2);
const tools = __dirname.split(path.sep).join('/');
const plugin = path.resolve(__dirname, '../../com.collecticraft.sliceseal').split(path.sep).join('/');
const L = lauxlib.luaL_newstate(); lualib.luaL_openlibs(L);
if (lauxlib.luaL_loadfile(L, to_luastring(tools + '/run.lua')) !== 0) { console.log(lua.lua_tojsstring(L, -1)); process.exit(1); }
for (const a of [tools, plugin, cmd || 'cubo', ov || '']) lua.lua_pushstring(L, to_luastring(a));
if (lua.lua_pcall(L, 4, 0, 0) !== 0) { console.log('LUA ERR', lua.lua_tojsstring(L, -1)); process.exit(1); }
