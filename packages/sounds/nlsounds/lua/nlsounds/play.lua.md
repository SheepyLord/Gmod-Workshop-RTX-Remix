# play.lua

The client part of [NLSounds](../../../README.md), included by its autorun
after `pick.lua`. It opens the package archives, prepares likely first takes,
sends positional effects to the Source mixer and owns loop handles. It does
not write files or send network messages.

- `Open(archive)`, `Has(group)` and `Present(path)` check the mount, group
  and selected file. A failed file check can succeed after a remount.
- `Play(group, at, strength[, pitch, gain, dice])` returns seconds on admission.
  `Emit(path, at, level, gain, pitch[, channel, dsp])` returns true once
  submitted. A rejected call returns nil and a short reason. Source controls
  final audibility. Existing per-frame, rate and family limits still apply.
  The pitch variation uses the sound bank's private stream.
- `Ready(groupOrList)` queues prewarming. `Known(path)` reports what was prepared.
- `Loop(group, entity[, dice, replace, choose])` returns a live patch wrapper
  or nil and a reason. The optional selection number rotates the take. A new
  patch must start successfully before the previous patch fades. At capacity
  the optional callback receives the current loops without the replaced one and
  the incoming entity and may identify a lower-priority victim. After the limit
  was lowered it is asked until the loops keep to it.
- `GameLoop(path, entity, level)` restores a displaced game scrape. Up to
  eight original loops have a separate allowance from the eight custom ones.
  Both use the same half-second timeout.
- `loop:Playing()` checks the patch. `loop:Set(strength[, pitch, fade, gain])`
  applies optional listener gain after the strength curve. `loop:Stop([fade])`
  releases the slot and optionally fades. The single `NLSounds.Loops` timer
  retires interrupted, removed, faded and forgotten handles.

No standalone exit code. The [bank harness](../../../../../tools/tests/sounds_harness.lua.md)
exercises the engine boundary under LuaJIT.
