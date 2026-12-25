# Alive 6 field report

25 December 2026 · Codex · `codex/alive6` from `cf61475e3`

The player asked for expressions that a spectator can read well after an impact, a character on
the ground who shows pain and fatigue, and a gradual change from conscious movement to quieter
involuntary motion. They asked to try the package in their game before distribution. After the
field trial they approved the [Workshop update](#publication-status) from
[Alive 5](alive5-field-report.md#publication-status) to Alive 6.

## What changes for the player

- Through the fall the [controller](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_model.lua.md)
  remembers the impact, the effort of moving and the direction of attention. A character can look
  toward the wound, turn onto one cheek or soften the expression toward a visitor. Use can help
  a temporary faint. A fatal injury keeps the existing deadlines.
- The [native layer](../../packages/model-hotloader/source/LIFE.md) works from measured travel on
  each face. It uses the model's two pain shapes only if they stay on the lips. Brows, gaze, eyelid
  tension and the mouth follow the same stroke. The ordinary breath and upper-arm limits are
  unchanged. [ADR 0590](../decisions/0590-expression-through-a-fall.md) covers the handoff.
- [The release and pulses](../decisions/0591-impact-and-rest.md) reuse the current joint targets.
  The last catch and each weaker group can involve a different joint. The physics gun suppresses
  pending movements without storing them for later. Actual impacts still work. The player can
  change the stage durations, twitch strength and passive reaction settings independently.
- A guest can capture the visible pose with Face Poser. A late batch of old slider values could
  overwrite the captured mouth when the stock tool started reading the controls again.
  [The selection code](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/faceposer.lua.md)
  checks a return to the stored value for a quarter second. It leaves deliberate edits alone.

## Candidate

The version built from `f8b78f502` is `0.0.0-dev.20261225134137+037b3a90`. The archive contains 2,696 manifest files
and occupies 3,779,576,607 bytes. Its SHA-256 is
`436416856835456abeb13c4c773091346d8c0783a2c2392c59385a7ddc1866e6`. The loader verified the archive and the package report checked every entry.
All 14 changes from Alive 5 belong to the Model Hotloader. The other package contents, including
the guide picture, menu script and sound archives, are unchanged. Only the Face Poser script changed
between the first visual candidate and this build. The native patch follows the previous two
[Alive patches](../../packages/model-hotloader/source/Source.md).

## Evidence

Paths below are relative to `out/alive6` in the integration worktree. The game sessions in
`out/worktrees/alive/out/lab/runs/codex6` and the field captures under `out/alive/field/evidence`
are in the main checkout. Player files, character assets and raw recordings stay out of Git.

- `tools/inputs.py verify` checked all 18 parts. The Hotloader passed 16 native checks including
  fixture faces, repeated hits, revival, pressure against the floor, the breath slider and the
  mouth limit at low pixel density. The [measurements](../RESEARCH.md#character-reactions-on-the-ground-2026-12-25)
  include the 535-model survey and 600 seeded movement timelines.
- In the four portrait trials, two variants of one face, another rig with the two custom keys
  and a rig using the fallback produced 8,371 samples and 111 screenshots. They used real NPC
  damage and a later hit. The last sample over one quarter of the peak change in any mouth
  control came 3.82 to 5.22 seconds after the later impact. The three matching earlier trials
  gave 0.29 to 0.49 seconds. The visible result depends on the pose.
  The portrait camera followed the head. Three trials turned an unpinned body once for visibility.
  Two used shorter stage durations. Separate tests left the falls untouched.
- The living and passive clocks passed 2,500 randomized timelines with 6,390 interruptions.
  Another 1,500 trials covered early endings, held bodies, disabled twitches and variable frame
  intervals. See `mood/stress1.log` and `cadence/stable1.log`. Temporary loss of consciousness and
  the Use interaction also ran in a test game. Help during a faint worked and a passive body
  stayed passive.
- The game sessions were muted. A separate offline check replayed observed breath timings
  through all 40 voices. It decoded 102 distinct recordings for 4,296 cues and measured a
  decrease of about 9 dB from the first breaths to the quiet phase before spatial attenuation.
  See `audio-signal.log`. These tests cover timing and signal levels. The in-game mix still needs a listener's judgment.
- Two local players used a loopback-only game with `sv_allowcslua 0`. On the final archive
  the guest made three real NPC selections and nine ragdoll selections. All 22 channels matched
  the clipboard and the stock controls, including after the tool's next read. The game replayed
  18 clicks. The test checked both new mouth controls. All seven checked Lua files matched the
  source. Both processes closed normally and restored their settings. See `pose6RC3-checks.json`.
  In five more selections, the test deliberately replayed the original lip values after the fresh ones,
  with delays up to seven frames. All five matched after the stock tool updated. One earlier run of
  this extra test ended during host startup, before the guest joined. Its machine-load record was
  inconclusive. The retry completed, and both game copies restored their settings.
- The exact archive was installed, launched and removed on dev build 27327625, x86-64 build
  27102206 and public build 27128702. Each run reached `gm_construct`, applied all seven engine
  patches, reported zero Lua errors, returned a positive duration for both breath strokes and left
  fresh library ragdolls lifeless. The Start here order, Quick Filter and the original welcome
  picture passed too. All three copies passed depot verification after the test. See
  `release/20261225-134333Z-436416856835/results.json`.
- `tools/test.ps1 -Config Release` ended with `All checks passed.` The 64 native checks passed and
  the four Python groups discovered 29, 105, 40 and 3,711 tests. Nineteen were skipped. That makes
  3,930 passes across the release command. The first run had missed the new native patch in the test
  that reconstructs the older sources. The corrected list applies the entire chain in reverse. The final
  log is `gate-rc3.log`. Windows Defender cleared the GMA and 2,698 unpacked files (`rc3-av.json`).

## Field game

The field game started on `gm_construct` at 3840 × 2160 and 120 ticks per second, with its own
add-ons and Workshop content. One shot hit a live Combine NPC. The visible ragdoll remained
conscious for 36.37 seconds and unconscious for 23.50 seconds. The early rate reached 39.4 breaths
per minute. Finger motion, a changing facial expression and the late release all registered.
The physics gun picked up the body with zero impact events. A later shot produced one new reaction
that remained active after one second and returned to rest. All 19 observations passed. The game
reported zero Lua errors and quit normally. The session is `alive-6`, with six screenshots and
the summary in `alive-6-checks.txt`.

The switch changed one local package path. All 14 replacements matched the archive and the loader
journal, 44,091 other file hashes matched and the other 49 packages kept their versions and sources.
The previous selection and the files being replaced were backed up before the switch. Four data files
written by the test session were restored from verified copies, including the recent character list
and map-specific water cache. A comparison of the saved state found only the intended changes to
the loader's configuration and journal. The original loader binaries and `user.conf` stayed intact.

The local selection takes precedence over the Workshop. With the game closed, `Go back.cmd` in
`out/alive/Alive-6` restores the previous selection and `Workshop only.cmd` returns control to
subscriptions.

## Publication status

The player released the hold on 25 December 2026. Steam accepted the tested archive for
[Workshop item 3829070317](https://steamcommunity.com/sharedfiles/filedetails/?id=3829070317)
at 20:21:43 UTC. The public manifest is 8818786275431657233. The [change note](https://steamcommunity.com/sharedfiles/filedetails/changelog/3829070317)
contains all three entries in order. The title, description, preview and visibility stayed the same.

The existing subscription downloaded the 3,779,576,607-byte archive. Its SHA-256 matched the
[field build](#candidate). The archive, change note and Steam receipt are in
`out/workshop/ready/Alive-6` in the main checkout. The local selection is unchanged. The separate
EEER item and the loader are unchanged too.

## Next step

The player can compare the two builds in `out/alive/Alive-6/Character study.html`. It uses in-game
screenshots and matched offline frames. A fall can put the face under hair or a hand. The player can
also hold a limb still or freeze a pose. Leave the local package in place until the player chooses to
switch builds.
