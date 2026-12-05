-- ADR 0338: no model reload from Lua while this game's own map objects exist. r_flushlod reloads every studio model,
-- and a reload frees the collision data of models whose physics objects live on (the map's ragdolls, anything
-- spawned): the next physics step that reads one ends the game. A server that shares its process with a player
-- (single player, a listen server) runs such add-on code at its start, before the map's objects exist (wOS
-- DynaBase's flush after mounting its animations): that stays. Once the map runs, a flush asked for by Lua is
-- left out, and the console names the add-on once. The client's flush is refused by the render guard.
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
if not SERVER or game.IsDedicated() then return end

local mapRunning = false
hook.Add("InitPostEntity", "NativeLoaderModelReload", function() mapRunning = true end)

local told = {}
local function caller()
    for level = 3, 12 do
        local info = debug.getinfo(level, "Sl")
        if not info then break end
        if info.what ~= "C" and not (info.short_src or ""):find("nativeloader_model_reload", 1, true) then
            return (info.short_src or "?") .. ":" .. tostring(info.currentline or 0)
        end
    end
    return "<unknown>"
end
local function refused(text)
    if not mapRunning or type(text) ~= "string" then return false end
    for command in text:gmatch("[^;\r\n]+") do
        if command:match("^%s*\"?[rR]_[fF][lL][uU][sS][hH][lL][oO][dD]%f[%A]") then
            local source = caller()
            if not told[source] then
                told[source] = true
                MsgN("[nativeloader] r_flushlod left out while the map runs: a model reload would free collision data "
                    .. "this game's physics still uses (" .. source .. ")")
            end
            return true
        end
    end
    return false
end

if isfunction(RunConsoleCommand) then
    local original = RunConsoleCommand
    RunConsoleCommand = function(name, ...)
        if refused(name) then return end
        return original(name, ...)
    end
end
if game and isfunction(game.ConsoleCommand) then
    local original = game.ConsoleCommand
    game.ConsoleCommand = function(text, ...)
        if refused(text) then return end
        return original(text, ...)
    end
end
