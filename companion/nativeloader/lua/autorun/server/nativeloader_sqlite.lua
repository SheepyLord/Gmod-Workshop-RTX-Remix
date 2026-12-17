-- GMod's server database in WAL mode in a game the player runs (ADR 0405): sv.db as the client realm's
-- lua/autorun/client/nativeloader_sqlite.lua keeps cl.db (journal_mode=WAL, synchronous=NORMAL); an unbatched write
-- 0.31-0.38 ms before, 0.009 ms in WAL. nativeloader_sqlite_wal_server 0 puts the journal back (now and at each start).
-- ADR 0206: nothing in a start where this machine's loader did not activate RTX (NativeLoaderRTXStart, set by
-- !!!!nativeloader_engine_guard.lua, which runs first).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
if not (sql and sql.Query and sql.QueryValue) then return end

local enabled = CreateConVar("nativeloader_sqlite_wal_server", "1", FCVAR_ARCHIVE,
    "Keep GMod's server database (sv.db) in SQLite's WAL mode: faster writes for add-ons")

local function apply(on)
    local mode = tostring(sql.QueryValue("PRAGMA journal_mode") or ""):lower()
    if on then
        if mode ~= "wal" then sql.QueryValue("PRAGMA journal_mode=WAL") end
        sql.Query("PRAGMA synchronous=NORMAL")
    elseif mode == "wal" then
        sql.QueryValue("PRAGMA journal_mode=DELETE")
    end
end

apply(enabled:GetBool())
cvars.AddChangeCallback("nativeloader_sqlite_wal_server", function(_, _, value)
    apply(tonumber(value) ~= 0)
end, "nativeloader_sqlite")
