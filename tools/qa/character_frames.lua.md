# character_frames.lua

This client probe measures the clock between rendered frames in a disposable single-player
test copy. Use the same library, camera position, resolution, presets and clock for both
packages. The two characters come through the library's normal spawn request.

## Run

Hold the main checkout's `out/r10/poc.lock` during each session. Start with a prepared test
copy that already has the RTX package and two imported characters. Let any content installs
finish. Put a small configuration file in `out` with the IDs or unique prefixes of two local
characters. At least eight hexadecimal digits are required. For a second copy of the first
model, omit `second`. The optional `yaw` defaults to 0.

```lua
NL_CHARACTER_FRAMES = {first = "01234567", second = "89abcdef", seconds = 26, photos = true}
```

The example below uses the courtyard in gm_construct. For the Poolrooms use the same
starting map, add `--mount-workshop 2849511871 --change-map gm_poolrooms` on an account
subscribed to the map, and substitute `Vector(-1824,-385,-84)`. For every comparison
confirm the log reports the intended map, position and camera.

```powershell
python tools/lib/hidden_desktop.py -- python tools/poc_session.py --root <copy> --evidence out/frames run `
  --name first --addons --map gm_construct --extra=-insecure --extra=-tickrate --extra=120 `
  --width 3840 --height 2160 --settle 0 --screenshots 0 --timeout 420 --lua-shots 650 `
  --console "sv_cheats 1" --console "ai_disabled 1" --console "fps_max 0" --console "hideconsole" `
  --console "cl_drawhud 0" --console "r_drawviewmodel 0" `
  --console "lua_run local p=player.GetAll()[1] p:SetPos(Vector(823,-657,-143)) p:SetMoveType(MOVETYPE_NOCLIP) p:GodEnable()" `
  --lua out/frame_settings.lua --lua tools/qa/character_frames.lua
```

## Evidence

- `NL_CHAR_READY` reports the time from placement to the first client presentation.
  The first and second spawn windows include the three seconds after presentation.
- `NL_CHAR_WINDOW` prints timing, memory and focus counters. FPS is the number of intervals
  divided by their elapsed time. It excludes generated frames. `draw` in the raw samples
  is the interval from PreRender to PostRender. It excludes presentation and much of the
  simulation. Take GPU timings in a separate run.
- `empty`, `one`, `repeat`, `turn` and `two` are the steady windows. The turn sweeps
  90 degrees each way. Discard a comparison if focus changes, content installation overlaps
  a window, the two views disagree, the rendering settings differ or the game reports an error.
- Copy `garrysmod/data/nl_character_frames/*.json` into the session's evidence folder before
  the next run. `photos` asks the session tool for captures outside the timed windows.
  A second picture of one character gives a reference for ordinary animation and lighting noise.

## Side effects and result

The probe hides initial dialogs, controls the camera and uses partly cloudy weather at 14.5 hours.
It removes its hooks and restores the sky controls and panels at the end. The session spawns
citizens, writes placement settings in that copy and replaces the seven timing files. Use only
on a test copy. The session tool quits the game and reports whether it restored player settings.
`NL_CHAR_DONE` means success. A failure prints `NL_CHAR_ERROR`. Both paths issue `NL_SHOT_DONE`.
The Lua file has no separate process exit code.
