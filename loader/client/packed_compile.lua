-- An exact reviewed packed-Lua transport captures this function before stock startup.
-- Its later unpacked chunks enter the server view; pinned stock bytes keep GMod's real realm.
-- ADR 0363: a chunk the view cannot take (no view yet, or one that stood aside) compiles as it would without the
-- view, and the view stands aside for this server: the player stays instead of being disconnected.
local compile = CompileString
local stock = assert(__NATIVELOADER_PACKED_STOCK)
local view = assert(__NATIVELOADER_PACKED_VIEW)
local fail = assert(__NATIVELOADER_PACKED_FAIL)

return function(source, identifier, ...)
    if type(source) ~= "string" or type(identifier) ~= "string" then
        -- Not the transport's own call shape: GMod's CompileString answers it as always.
        return compile(source, identifier, ...)
    end
    if stock(identifier, source) then return compile(source, identifier, ...) end
    local environment = view()
    if type(environment) ~= "table" then
        fail("packed Lua ran before the server view was ready")
        return compile(source, identifier, ...)
    end
    local chunk = compile(source, identifier, ...)
    if type(chunk) == "function" then setfenv(chunk, environment) end
    return chunk
end
