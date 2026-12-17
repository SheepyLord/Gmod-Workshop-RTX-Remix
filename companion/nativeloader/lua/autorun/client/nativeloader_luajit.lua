-- LuaJIT's trace limits raised in the client realm (ADR 0404; gmod-turbo's LuaJIT tuning, only its two limits).
--
-- GMod runs LuaJIT 2.1.0-beta3 with LuaJIT's own limits: 1,000 traces and 512 KiB of machine code. A game whose hot Lua
-- needs more makes LuaJIT flush every trace and compile it again, over and over: with 1,500 distinct hot functions
-- called each frame the frame took 17 ms (p99 28 ms) against 5 ms (p99 8.5 ms) with the limits raised. Only the two
-- limits change (maxtrace=8000, maxmcode=16384 KiB): what LuaJIT compiles and how is as before. The server realm's
-- twin is lua/autorun/server/nativeloader_luajit.lua. nativeloader_luajit_limits 0 puts LuaJIT's limits back and flushes
-- (for a comparison).
-- ADR 0206: nothing in a start where this machine's loader did not activate RTX (NativeLoaderRTXStart, set by
-- !!!!nativeloader_engine_guard.lua, which runs first).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
if not (jit and jit.opt and jit.opt.start) then return end

local enabled = CreateClientConVar("nativeloader_luajit_limits", "1", true, false,
    "Raise LuaJIT's trace limits (maxtrace 8000, maxmcode 16384 KiB)")

local function apply(on)
    if on then
        jit.opt.start("maxtrace=8000", "maxmcode=16384")
    else
        jit.opt.start("maxtrace=1000", "maxmcode=512")
        jit.flush()
    end
end

apply(enabled:GetBool())
cvars.AddChangeCallback("nativeloader_luajit_limits", function(_, _, value)
    apply(tonumber(value) ~= 0)
end, "nativeloader_luajit")
