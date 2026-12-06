-- An exact reviewed packed-Lua transport captures this function before stock startup.
-- Its later unpacked chunks enter the server view; pinned stock bytes keep GMod's real realm.
local compile = CompileString
local stock = assert(__NATIVELOADER_PACKED_STOCK)
local view = assert(__NATIVELOADER_PACKED_VIEW)
local fail = assert(__NATIVELOADER_PACKED_FAIL)

return function(source, identifier, ...)
    if type(source) ~= "string" or type(identifier) ~= "string" then
        fail("invalid packed Lua source")
        return function() end
    end
    if stock(identifier, source) then return compile(source, identifier, ...) end
    local environment = view()
    if type(environment) ~= "table" then
        fail("packed Lua ran before the server view was ready")
        return function() end
    end
    local chunk = compile(source, identifier, ...)
    if type(chunk) == "function" then setfenv(chunk, environment) end
    return chunk
end
