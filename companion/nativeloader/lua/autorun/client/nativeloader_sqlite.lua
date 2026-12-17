-- GMod's client database in WAL mode (ADR 0405; gmod-turbo's SQLite WAL, with synchronous=NORMAL).
--
-- GMod opens cl.db with journal_mode=delete and synchronous=OFF: every sql.Query write outside a transaction creates and
-- deletes cl.db-journal, 0.31-0.38 ms a write, so an add-on writing 100 rows one by one stalled a frame by 31-38 ms. In
-- WAL a write costs 0.009 ms. WAL is kept in the database file, with cl.db-wal and cl.db-shm beside it; with
-- synchronous=NORMAL a crash of the game loses nothing committed (GMod's own OFF already risks the last commits on a
-- power cut, as NORMAL does in WAL). nativeloader_sqlite_wal 0 puts the journal back (now and at each start). The
-- server realm's twin (sv.db) is lua/autorun/server/nativeloader_sqlite.lua.
-- ADR 0206: nothing in a start where this machine's loader did not activate RTX (NativeLoaderRTXStart, set by
-- !!!!nativeloader_engine_guard.lua, which runs first).
if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
if not (sql and sql.Query and sql.QueryValue) then return end

local enabled = CreateClientConVar("nativeloader_sqlite_wal", "1", true, false,
    "Keep GMod's client database (cl.db) in SQLite's WAL mode: faster writes for add-ons")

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
cvars.AddChangeCallback("nativeloader_sqlite_wal", function(_, _, value)
    apply(tonumber(value) ~= 0)
end, "nativeloader_sqlite")
