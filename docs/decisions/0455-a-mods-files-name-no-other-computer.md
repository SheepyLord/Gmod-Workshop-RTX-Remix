# 0455. A Remix mod's files name no other computer

- **Status** Accepted 2026-12-21, in the round the user asked for that day ("Review and merge all items, and also review
  the repo's current state"). A finding of that review, checked before the fix.
- **Scope** Runtime patch 0150 and one new file of the runtime part
  (`usd/plugins/RemixModResolver/resources/plugInfo.json`). Package only, no loader change.

## Context

- The loader deploys the Remix mods of any subscribed Workshop item as content ([ADR 0027](0027-content-packages-from-any-subscription.md)).
  Content may not run code, so what a mod's files can make the runtime do matters.
- USD looks for whatever path a file names. On Windows, looking for a path on a share opens a network session, found or not.
  Patch 0101 (the review of 2026-11-16) refused such paths in a mod's graph only. Sublayers, references, payloads and
  textures went through USD's own resolver.
- A text option is saved as one line of `user.conf`. Scripts may set two of them, and nothing refused a line break in a
  value. Four counts that scripts may set had no upper bound.

## Decision

1. The runtime gives USD a resolver of its own: USD's default one, asked only for paths a mod may name. Refused are the
   shares of other computers and devices, in every spelling Windows accepts, device names such as `COM3.dds` in any
   folder, and control characters. Behind the prefix `\\?\` only a drive path without `.` and `..` is taken: there `..`
   climbs past the drive, and `//?/C:/../UNC/host/share` is that share. A game that itself runs from a share still reads
   it, also when it was started from a mapped drive letter: the runtime follows the letter to its share, so the rule asks
   with the runtime's own folders as well. One line in the log names the first eight refused paths.
2. The runtime's lookups beside USD ask the same rule: an unresolved texture path, and the folders and packages of a mod's
   sublayers.
3. If USD does not take the resolver, the log says so and mods still load. Refusing them all would break every map for a
   player whose files are mixed for one start.
4. A control character in a text option is refused, in the runtime and in the RTX fixes' own check. The runtime's writer
   of settings files leaves out any value with a line break as well, whoever set it.
5. `motionBlurSampleCount`, `precipitation.maxParticles`, `cloudViewSamples` and `cloudViewSamplesMax` get bounds well above
   any use.

**Rejected:** reading a mod's files before USD does, to look for such paths. Binary layers, archives and every new kind of
asset attribute would each need their own reader. The resolver is the one place all of them pass.

## Consequences

- USD makes a resolver only of a type that a plugin file names, so the package carries that file, and the gate checks that
  it matches the patch.
- A mod may still name any file of the player's own computer, as before: nothing it can read there leaves the computer.
- A mod that named files on a mapped drive letter still works. One that named them by share does not, unless the game runs
  from the same share.
- **Checked by an attack.** A reviewer who had not written the rule tried 120 spellings through 13 kinds of USD content and
  the runtime's own lookups, with a hook on Windows' file calls, and 4 million random ones against Windows' own
  conversion of paths. The first version let the `..` behind `\\?\` through and refused every mod of a game on a mapped
  drive. Both are in the unit tests now. A mapped drive was simulated, not tried on a real one.
