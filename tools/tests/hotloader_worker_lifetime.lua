-- Exercise a real server Lua state in a child process so Windows can unload the DLL.
local ffi = require('ffi')
ffi.cdef[[
 void *LoadLibraryA(const char *path);
 void *GetModuleHandleA(const char *name);
 void *GetProcAddress(void *module, const char *name);
 int FreeLibrary(void *module);
 void *luaL_newstate(void);
 void luaL_openlibs(void *state);
 int luaL_loadstring(void *state, const char *source);
 int lua_pcall(void *state, int args, int results, int errfunc);
 const char *lua_tolstring(void *state, int index, size_t *length);
 void lua_close(void *state);
]]
local kernel = ffi.load('kernel32')
local lua = ffi.load('.\\lua_shared.dll')
local name = 'gmsv_nldelirium_win64.dll'
local handle = kernel.LoadLibraryA('.\\' .. name)
assert(handle ~= nil)
local function entry(symbol)
 local address = kernel.GetProcAddress(handle, symbol)
 assert(address ~= nil, symbol)
 return ffi.cast('int (*)(void *)', address)
end

local state = lua.luaL_newstate()
assert(state ~= nil)
lua.luaL_openlibs(state)
entry('gmod13_open')(state)
local active = arg[1] == 'activate'
local script = 'assert(type(nldelirium) == "table")'
if active then
 script = script .. [[
  assert(nldelirium.Open())
  local open, actors, _, _, threads = nldelirium.Info()
  assert(open and actors == 0 and threads == 0)
  assert(nldelirium.Close())
 ]]
end
assert(lua.luaL_loadstring(state, script) == 0)
if lua.lua_pcall(state, 0, 0, 0) ~= 0 then error(ffi.string(lua.lua_tolstring(state, -1, nil))) end
entry('gmod13_close')(state)
lua.lua_close(state)
assert(kernel.FreeLibrary(handle) ~= 0)
local mapped = kernel.GetModuleHandleA(name)
if active then assert(mapped == handle, 'solver code was unloaded')
else assert(mapped == nil, 'an unused module was retained') end
