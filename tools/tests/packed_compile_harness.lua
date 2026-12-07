-- LuaJIT harness for loader/client/packed_compile.lua (ADR 0358, ADR 0363): the compiler bridge a reviewed packed
-- Lua transport captures. Usage: luajit packed_compile_harness.lua <packed_compile.lua> <scenario>
local path, scenario = arg[1], arg[2]
local function check(condition, message)
    if not condition then
        io.stderr:write('FAIL ' .. tostring(scenario) .. ': ' .. message .. '\n')
        os.exit(1)
    end
end

-- GMod's CompileString: a function, or with handleError false the error text; otherwise it raises.
local compiled = 0
function CompileString(source, identifier, handleError)
    compiled = compiled + 1
    if type(source) ~= 'string' then error("bad argument #1 to 'CompileString' (string expected)", 2) end
    local chunk, err = loadstring(source, identifier)
    if chunk then return chunk end
    if handleError == false then return err end
    error(err, 2)
end

local failures = {}
local viewEnv = setmetatable({}, {__index = _G})
local viewReady = scenario ~= 'no_view'
__NATIVELOADER_PACKED_STOCK = function(name, source) return name == 'lua/includes/modules/stock.lua' end
__NATIVELOADER_PACKED_VIEW = function() if viewReady then return viewEnv end end
__NATIVELOADER_PACKED_FAIL = function(reason) failures[#failures + 1] = reason end
local bridge = assert(loadfile(path))()
check(type(bridge) == 'function', 'the file returns the bridge')

if scenario == 'stock' then
    local chunk = bridge('STOCK_RAN = true', 'lua/includes/modules/stock.lua')
    check(type(chunk) == 'function', 'a stock chunk compiles')
    check(getfenv(chunk) == _G, 'a stock chunk keeps the real realm')
    chunk()
    check(STOCK_RAN == true, 'the stock chunk ran in the real realm')
    check(#failures == 0, 'no failure for stock bytes')
elseif scenario == 'view' then
    local chunk = bridge('SERVER_RAN = true', 'addons/x/lua/autorun/client/x.lua')
    check(type(chunk) == 'function', 'a server chunk compiles')
    check(getfenv(chunk) == viewEnv, 'a server chunk enters the view')
    chunk()
    check(rawget(viewEnv, 'SERVER_RAN') == true and rawget(_G, 'SERVER_RAN') == nil, 'it wrote into the view')
    check(#failures == 0, 'no failure with a view')
elseif scenario == 'no_view' then
    -- ADR 0363: before the view exists the chunk is not dropped: it compiles as it would without the view and
    -- the module is told once per chunk so it can stand aside for this server.
    local chunk = bridge('EARLY_RAN = true', 'addons/y/lua/autorun/client/y.lua')
    check(type(chunk) == 'function', 'the chunk still compiles (it was a no-op before ADR 0363)')
    check(getfenv(chunk) == _G, 'it runs as it would without the view')
    chunk()
    check(EARLY_RAN == true, 'the server code ran')
    check(#failures == 1 and failures[1]:find('before the server view', 1, true), 'the module was told why')
elseif scenario == 'syntax_error' then
    local result = bridge('this is not lua', 'addons/z/lua/autorun/client/z.lua', false)
    check(type(result) == 'string', 'a syntax error comes back as text with handleError false')
elseif scenario == 'odd_arguments' then
    -- Not the transport's call shape: GMod's own CompileString answers it, error and all.
    local ok, err = pcall(bridge, nil, 'id')
    check(not ok and tostring(err):find('string expected', 1, true), "CompileString's own error")
    local chunk = bridge('ODD_RAN = true', nil)
    check(type(chunk) == 'function' and getfenv(chunk) == _G, 'a call without an identifier compiles as stock')
    check(#failures == 0, 'no failure for a call the bridge does not judge')
else
    check(false, 'unknown scenario')
end
print('PASS ' .. scenario)
