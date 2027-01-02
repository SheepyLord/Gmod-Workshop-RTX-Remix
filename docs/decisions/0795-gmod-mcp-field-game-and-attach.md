# 0795. GMod MCP support for the user's field game and attaching to a running game

- **Status** Proposed 2027-01-01 (requested by the user in conversation: both launching the field game through MCP
  and attaching to an already-running Steam-launched field game).
- **Scope** Developer tool only: [`tools/gmod_mcp`](../../tools/gmod_mcp/README.md). No change to the RTX package,
  the loader, the runtime, Steam depot files or `user.conf`; nothing in `packages/`, so merging publishes nothing to
  the Workshop.
- **Extends** [ADR 0402](0402-a-gmod-mcp-server-for-agents.md) (milestone 1: test copies only, which left "the field
  game on request" open for a later decision).

## Context

[ADR 0402](0402-a-gmod-mcp-server-for-agents.md) limited the GMod MCP server to test copies (`poc` and the copies in
`out/gmod_mcp/copies.json`) and to games launched by the server itself. On 2027-01-01 the user asked to drive their
own Steam-managed install (`<field install>`) with the MCP server in both ways:

1. **Attaching** to a field game already launched from Steam (without restarting it), and disconnecting without
   closing it.
2. **Launching** the field game directly through `gmod_start` (with a visible window and Workshop add-ons), while
   protecting the user's settings and Steam depot files.

## Decision

1. **Explicit two-key opt-in for the field install.** `mcp_copies.known_copies()` lists `field` alongside `poc` and
   configured test copies, and `mcp_copies.describe()` marks it with `"field": true` and lists `main_pids` (game
   processes that own a `Valve001` window, excluding Chromium helpers). `mcp_copies.refusal()` still refuses any
   Steam-managed install (`appmanifest_4000.acf`) or `FIELD_ROOT` by default. Only passing `allow_field=true` on
   `gmod_start` or `gmod_attach` permits driving the field install, and tool descriptions restrict it to requests made
   by the user in the current conversation (AGENTS.md rule 1).
2. **Attach and detach (`gmod_attach`, `gmod_detach`).**
   - `gmod_attach` locates the running `Valve001` process (`mcp_copies.find_main_pid`), takes the shared PoC GPU lock
     (`out/r10/poc.lock`), backs up `garrysmod/cfg/config.cfg` into the session's evidence folder (`config-before.cfg`),
     anchors console reads at the file's current byte offset (`log_origin`, never reading older logs and never moving
     `console.log`), writes the bridge files into `garrysmod/data/gmod_mcp/` (tracked by the ledger) and runs
     `mcp_host.py` on the user's visible desktop in attach mode (`attach_pid`, no crash-prompt watchdog, no
     hang-kill health monitor, no idle timeout, `detach_on_eof=true`).
   - `probe_mode()` identifies `singleplayer`, `listen_host`, `client` or `menu` through the server bridge's `Hello`
     (which also returns the active map and bridge boot timestamp). Games started from Steam without `-condebug` still
     support screenshots (`jpeg` / `PrintWindow`), Lua, world/player/NPC/entity/camera controls, RTXDebug, `gmod_probe`
     and bridge-backed map-change waits; `gmod_console_read` reports `condebug: false` and suggests adding `-condebug`
     in Steam launch options when console output is needed.
   - `gmod_attach` never creates `garrysmod/addons/gmod_mcp_live` in an already-running game; `gmod_addon` refuses with
     a clear explanation unless that folder was already mounted at launch.
   - `gmod_detach` (and `gmod_quit` on an attached session) calls `GMODMCP.Unload()` in both the client and server
     bridges (v2) to remove all hooks, timers, held camera and HUD overrides, restores convars changed by the session,
     leaves the game process running, removes non-locked ledger files (`data/gmod_mcp`, screenshots, `rtx_debug`,
     `rtx_agent`) while keeping any loaded `lua/bin` DLLs listed in the ledger for later cleanup, and releases the PoC
     lock when idle.
3. **Field-safe `gmod_start` (`copy="field"`, `allow_field=true`).**
   - Defaults for the field install are tailored to live play: `visible=true`, `workshop=true`, `map=null` (main menu
     unless a map is requested), `idle_minutes=0` (no idle auto-quit), `insecure=false` (VAC-compatible multiplayer
     unless `insecure=true` is requested for RTXDebug's developer gate), `cheats` unset unless requested, and
     `keep_display=true` when `width`/`height` are omitted so the user's saved display mode and resolution stay intact.
   - The host sets `SteamAppId=4000` and `SteamGameId=4000` in the child environment instead of writing
     `steam_appid.txt` into the Steam-managed folder (AGENTS.md rule 2), backs up `config.cfg` into the evidence
     folder, disables `settings_back` (so the user's own in-game setting changes are never overwritten at quit), leaves
     any existing `console.log` in place (reading only from `log_origin`), disables the hang-kill watchdog on visible
     field runs, and detaches instead of killing the game if the MCP server closes stdin.
4. **Gates and privacy unchanged.** All Lua routes, RTXDebug developer-gate rules (ADR 0237), server invisibility
   (ADRs 0343, 0349) and multiplayer console privacy filtering (`STRICT_SHAPES`) remain identical to ADR 0402.

## Consequences

- Agents have 25 GMod MCP tools (`gmod_attach` and `gmod_detach` added alongside field-capable `gmod_start`).
- Ordinary test-copy workflows (`poc`, branch copies) behave identically to milestone 1: hidden desktop, `-insecure`,
  `sv_cheats 1`, `settings_back`, 30-minute idle quit and full cleanup at exit.
- The field install is protected against accidental access by default (`allow_field=true` required), never gets
  `steam_appid.txt` or `settings_back` writes, keeps `user.conf` untouched, and detaches cleanly without killing the
  user's session.
