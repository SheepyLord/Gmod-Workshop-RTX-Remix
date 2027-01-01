# remix_settings_harness.lua

The bounce_defaults case covers the new default twelve, upper bound fifteen and saved-override
precedence, alongside the existing no-write-on-open and restart behavior.

Runs the Common Remix settings panel with mocked GMod ConVars, widgets, queued console commands,
hooks and the write-only Remix API. Arguments: menu Lua path, scenario (`fresh`, `legacy`, `replay`,
`edit`, `restart`, `invalid`, `reset`, `bounce_defaults`, `player_shadow`, `rendering_pages`, `renderer`), and the RTX fixes' own
default for `rtx_pseudoplayer`. Before the menu loads, the harness creates `rtx_pseudoplayer` with
that default, as `cl_rtx_misc.lua` does in the game (the fixes' autorun runs before the companion's
`autorun/client`), so every scenario runs with the body proxy on.

Asserts that construction never writes, stale values do not override native saves, explicit zero
persists, invalid settings are rejected, and reset is safe. `player_shadow` starts from a player
shadow saved off in Alt+X: map start and a new session leave it off, turning the body off writes
nothing, and only turning it on requests `rtx.playerModel.enablePrimaryShadows = True`; `replay`
(startup replay on) requests it at map start. `rendering_pages` (the user's request of 2026-12-14) builds
Rendering > Model outlines and Rendering > Eye whites: the eye-white switch, the brightness slider (0-200, its
setting `nativeloader_eye_white_brightness`) and the chooser's button (`nativeloader_eye_white_materials`) are on
Eye whites, registered right after Model outlines, which keeps only its four other settings; opening either page
writes nothing to Remix and changes no setting. No disk or game changes. Prints PASS and exits 0, or
LuaJIT exits nonzero on an assertion.

The `renderer` case builds Start here and Common Remix settings beside a renderer controller whose answers it sets. It checks
the switch's help, every form of the status line (tracing, the drawn size, shader family, upscaler and generator in Source,
on its way, the wait on another player's server, a poster, MSAA in the way, VR), that the line is read four times a second
and written only when it changes, a host's older controller without the newer answers, and that only Common Remix settings
has the choices for Source, and only with a module that takes them.

The start_order case checks the rendered Start here and New effects buttons after a menu rebuild,
including reversed and translated labels. A missing panel or an unrelated category stays untouched.

The post scenario verifies all post-processing switches and slider limits, no writes
on open, reuse of the master controls and reset without clearing unrelated preferences.

The invalid-choice case writes all five legitimate FSR levels and rejects an out-of-range or custom tier.

The `matching guest` and `verified only` cases run the guest menu under a
separate hook namespace. They require one Start here entry at initialization
and after a menu rebuild and one replay of each checked preference.
`older host` is the same with a host's menu that does not say it is ready.
In `viewed host` that menu has globals of its own, as in the server view, and
the guest's menu starts.
