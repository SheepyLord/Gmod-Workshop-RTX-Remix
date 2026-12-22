# Testing in game: compare, AABB, and the rig

The user wants measured verification and decides any change to a standard. Three levels:

| Situation | Tool | Evidence |
| --- | --- | --- |
| A new character was published: show the effect | `rpai compare "<pmx>"` | before and after from the user's camera, with the floor's noise |
| Tuning one model's preset (a pin, a region, a class value) | `scripts/abtest.py` with 2-3 variant layers | AABB sheets and metrics |
| Changing a default or a standard (`classify.py`, skin, face) | a full-body AABB with `scripts/abtest.py` | sheets and a metrics table for the user's decision |

Numbers are mean differences on the 0-255 scale.

## Getting the game ready

- The character is spawned and has loaded: a first spawn takes seconds, and its maps load in the first frame that draws it.
  `abtest.py bones --asset <id8>` shows that it is there and lists the bones for framing.
- Everything goes through the console bridge, so no display is needed. Do not restart the user's game. When it stops
  answering, wait once (about 90 s), then go on with what you have and tell the user.
- The user may change the scene while you work (hide parts, set morphs, respawn, add or remove copies, quit). Read the bones
  again before every capture; never assume an entity index.
- **The player must stand near the target.** Far away the ragdoll is not drawn, its client bones go stale and the camera
  films bare floor. With the user's consent (single player): save the player's position and angles, `lua_run
  Entity(1):SetPos(...)`, `Entity(1):Freeze(true)`, check with `abtest.py bones` that the bones are where you expect,
  capture, then put everything back.
- **Several games may run.** The bridge takes the first window it finds: pass the game's folder (`rpai ... --game-root
  <game>`, `abtest.py --game-root <game> capture ...`).
- **Other sessions** capture in the same game under the same camera hook name: look for running `abtest.py` processes and
  never overlap captures.
- **Hold the RTX package's settings still** through a whole A/B and record them: painted shadows
  (`nativeloader_hide_painted_shadows`), solid hair (`nativeloader_solid_hair`), eye whites (`nativeloader_eye_whites`) and
  their brightness (`nativeloader_eye_white_brightness`, which scales rpai's eye emission too), the sky's time and weather.
- **Few reloads:** one per variant, not one per view. Each stages what is drawn again. When the console stops answering,
  `abtest.py` stops, keeps the partial shots and puts the live layer back: report that rather than retry.

## Camera

`abtest.py` installs a client `CalcView` hook (`rpai_abtest_cam`) per view and removes it at the end. Frame from bones: the
target is a bone plus an offset, the camera the target plus an offset. For a shot straight down, a horizontal component of
0.01 picks which way is up. After a camera cut the denoiser needs about 4 s; repeats of one view about 1.5 s between shots.

**Several copies** of a model share every Remix material, so one capture covers a face-up and a face-down one: give each view
an `"ent"` (order by entity index, 0 first). `--hide` hides the listed parts on every copy and restores exactly what was
visible on each.

## Hiding parts (to see skin or an inner layer)

Only through Model Hotloader's own API, `mmdhl.SetMaterialVisible(ent, materialIndex, bool)`, with the 0-based PMX index
(`classes.json`'s keys); `SetSubMaterial` does nothing here. `abtest.py --hide` records the visibility and restores only what
it changed.

A part that stays invisible while every flag says visible is hidden by a material morph (such as a `[Fullbody]` morph):
`mmdhl.Decode(mmdhl.native.GetState(mmdhl.GetInstance(ent))).morphs` holds the weights, `mmdhl.GetRig(ent).morphs` the
names. It is the user's setting: leave it, and do not loop on it.

## Framing adult models

Many models keep a base body under their clothes, and the user may unclothe them or set morphs for a test. Aim each view at
the surface under test: the neck and collarbones (about 1 unit toward the head from the clavicles, field of view 32), the
abdomen and waist, the arms from above and from the side, the knees and shins, for stockings the inner and outer side of
each leg, where the UV halves meet.

**Keep every frame whole** (the user, 2026-10-25). In these local sessions do not crop screenshots, do not drop or reframe a
shot because the base body is in it, and do not change morphs or parts to hide it: uncropped frames and an untouched scene
make the shots comparable. Leave `crop` out of `views.json`; an enlarged inset may stand beside the full frame. Images sent
to the user stay free of adult content.

## AABB capture

1. **One complete model layer per variant.** For a class or preset change: `rpai generate --settings variant.json --only
   <textures>`, `rpai publish --settings variant.json --no-prune`, then copy `mods/ai_pbr/models/<key>.usda` to
   `variant_X.usda`. `--no-prune` keeps every variant's DDS. For "original Remix", delete that texture's `over "mat_<HASH>"`
   block from a copy. The per-model preset merges after `--settings` and wins: put variant values where it sets nothing.
2. **Capture:** `abtest.py capture --asset <id8> --model-key <key> --variant A=... --variant B=... --views views.json
   --repeats 2 --out <dir>`. It swaps each layer in, settles, shoots every view twice back to back, and puts the original
   layer back.
3. **Measure:** `abtest.py metrics <dir> --baseline A --mask skin` (or `all`) writes `metrics.md`, `metrics.json` and a sheet
   per view:
   - **noise:** the mean |shot 1 - shot 2| on the mask, the floor every effect is compared with;
   - **change:** the mean |variant - baseline| on the mask;
   - **detail kept:** the spread of the band-passed redness and luminance, relative to the baseline. This is what showed
     de-lighting fade painted detail.
4. **Publish the chosen state** normally, without `--no-prune`: that removes the variants' DDS.

**Bracket the baseline** when an effect is small or a surface must not change: `--variant A=... --variant B=... --variant
A2=<copy of A>`. Compare B with the mean of A and A2 and quote |A2 - A| as the drift. The light drifts over minutes: patches
with a repeat noise of 0.05-0.3 moved by up to 5 in 4 minutes, and an unbracketed run put 2.4-6.1 of "change" on the
untouched floor. Compare only shots of one run, and measure patches rather than whole frames when something in the scene may
have moved.

**A layer switched off and on:** two traps made a working layer measure as no change.

- *Streaming.* After a publish, or after a layer comes back into `mod.usda`, the albedo shows within seconds, the roughness
  and metallic maps after tens of seconds. Wait at least 30 s before an "on" shot.
- *Reloads queue.* A switch written while Remix still loads the last publish is applied late. Take an "on" shot before you
  switch off, wait 20 s for "off", and accept the run only when `|off - before|` clearly exceeds the noise and
  `|on - before|` comes back near it.

Without a layer the runtime still draws the character with materials of its own, converted from the model's Source materials.
Compare with the "off" state of the same run, not a remembered one.

**Thin lines (seams, creases).** Means over a frame hide a line of 3-6 px. Build a line mask from two variants that differ
only by the fix, then measure each variant's band-passed luminance (1-6 px) on the mask minus a ring 4-12 px round it, inside
its own frame, so that the exposure cancels.

**A quick sweep** (emission, roughness) changes only the layer: `rpai publish --emissive-intensity X`, or a layer whose
texture input is replaced by a constant. Fixed screen patches with hair and floor as references work well for faces and eyes.

## A character that a pack already covers

- **A variant in `ai_pbr` may not take over** a hash that another mod supplies in a running game, although `ai_pbr` comes
  first in path order: the runtime keeps a hash with the mod that had it. Swap the variants into the owning mod's own layer
  (`abtest.py capture --mod <that mod>`), with texture paths that reach the variants' DDS. Back up its `mod.usda` and layer
  first and put both back byte for byte: the loader checks the package's files by hash.
- **A plain red albedo** on the sheet is a quick proof that a swap applies. Give each swap 20 s before the first shot.
- **Remix's debug views** need the debug module's developer gate (ADR 0237): a local single-player game started with
  `-insecure`, with `sv_cheats 1` (the New Game screen sets it to 0). Then `RTXDebug.Remix.SetDebugView(23, 0)` shows the
  albedo (89 roughness, 32 raw albedo), and `RTXDebug.Remix.RestoreConfig("rtx.debugView.debugViewIdx")` puts it back.
  `-insecure` in the user's launch options is their call.

## Presenting a decision

Send the sheets, then ask, each option with its measured trade-off ("B keeps 95-101 % of the detail and cannot be told from
A"). Recommend the conservative one when nothing beats the original by more than the noise. **If no variant is accepted, the
original RTX Remix look comes back.** Record the decision and its evidence in [standards.md](standards.md) and in
`classify.py`'s comments.
