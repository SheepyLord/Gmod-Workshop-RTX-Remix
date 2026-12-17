-- LuaJIT's trace limits raised in the server realm of a local game (ADR 0404): the same two limits as the client
-- realm's lua/autorun/client/nativeloader_luajit.lua (maxtrace=8000, maxmcode=16384 KiB), for the add-ons' server Lua
-- of a game the player runs. nativeloader_luajit_limits_server 0 puts LuaJIT's limits back and flushes.
-- ADR 0206: nothing in a start where this machine's loader did not activate RTX (NativeLoaderRTXStart, set by
-- !!!!nativeloader_engine_guard.lua, which runs first).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
if not (jit and jit.opt and jit.opt.start) then return end

local enabled = CreateConVar("nativeloader_luajit_limits_server", "1", FCVAR_ARCHIVE,
    "Raise LuaJIT's trace limits in the server realm (maxtrace 8000, maxmcode 16384 KiB)")

local function apply(on)
    if on then
        jit.opt.start("maxtrace=8000", "maxmcode=16384")
    else
        jit.opt.start("maxtrace=1000", "maxmcode=512")
        jit.flush()
    end
end

apply(enabled:GetBool())
cvars.AddChangeCallback("nativeloader_luajit_limits_server", function(_, _, value)
    apply(tonumber(value) ~= 0)
end, "nativeloader_luajit")
