# Review of pull request 64 and its corrections

28 December 2026 (29 December UTC) · Claude · branch `claude/pr64-fixes`, from the pull request's head `17f07b29e`,
which stands on `main` `9735c8ef3` (the published package).
[PR #64](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/pull/64) is a live switch between path tracing (RTX) and
the game's own renderer (Source, shader model 3). Its author's reports: [Source shaders](source-sm3-report.md),
[the 4K field switch](sm3-field-28-report.md) and [profiles and effects](sm3-review-64.md).

The owner asked for a review by many agents that makes sure everything works, then for a faster and smoother result with
less RAM and video memory. They allowed changes to the pull request and no merge to `main`.

**Decisions** [0633](../decisions/0633-lua-material-values-survive-a-switch.md) to
[0651](../decisions/0651-the-skys-settings-are-read-where-they-lie.md) ·
[facts](../RESEARCH.md#the-review-of-pull-request-64-28-december-2026) ·
[game tests](../TESTING.md#game-tests-of-the-pull-request-64-review-28-december-2026)

## What was reviewed

43 agents. Sixteen read one area each: presentation, screen effects, the record of a frame and the camera in the
runtime; the glass; RTX Water; the switch's Lua; the RTX fixes' Lua; the Model Hotloader; the engine guard; servers and
trust; the default RTX session; performance; compatibility of a release; tests and tools; documents and translations. A
second agent checked each report against the code, the game's libraries or a run of its own outside the game. A critic
then named five questions that nobody had answered. Five agents answered them, and five more checked the answers.

101 findings came back, several of them for one fault: 55 important, 42 small, 4 older than the pull request. The checks
confirmed 96, called 4 plausible, refuted 1 and added 27. Ten groups of agents then corrected them, each with a reviewer
and most with a second pass.

## What was found

| For whom | Fault at `17f07b29e` | Corrected by |
|---|---|---|
| RTX, never switched | Any refusal of the engine guard left the game untraced or black: a future update of Garry's Mod, starts without the menu, render patches switched off | engine guard, runtime |
| RTX, never switched | DirectX level 95 changed the picture: glowing eyes gone, mouths stiff, colour correction over the traced picture, fog gone, surfaces of DX8 and DX9 shaders missing, Lua told that there are shaders | engine guard |
| RTX, never switched | With anti-aliasing on: three errors a second, a dead switch, no DLSS Frame Generation | switch, runtime |
| RTX, never switched | The map drawn a second time for the depth buffer, up to eight shadow passes a frame, more lights and grass | fixes, engine guard |
| RTX guests of an RTX host | The map's mirrors came back and took walls out of the picture; two controllers ran | fixes, switch |
| Everybody who switches | The game could end during the freeze: the reload ran beside the RTX fixes' worker. This, not the order of the controller, ended the runs `fx02` and `fx03`, and both had left a dump | fixes' native module, engine guard |
| Everybody who switches | Each switch kept one more full set of textures, lost every value that Lua had written on a material and blackened what Lua had painted | fixes' native module, engine guard, switch |
| Everybody who switches | Remasters came back without textures or settings, and never on a map started in Source | switch |
| Source | Colour correction, screen effects and outlines threw the result of DLSS and FSR away, and the picture shook. FSR 3 frame generation showed each real frame twice there | runtime |
| Source | Large models torn apart, a second iris in the eyes, linked portals invisible, lamps and the MMD light dark | fixes' native module, features, fixes |
| Source | Two splashes for each hit, the lake's mirror taken for the player's eye, the lake gone for a moment | RTX Water |
| Source | Loose glass cost milliseconds in every frame at rest beside furniture, was missing after it, and glowed in the dark | glass |
| Back in RTX | V-Sync off for good, up to 785 MiB of upscalers left, old splashes on the water | runtime |
| Two copies of the game at once | As with the published package, a copy that started froze the other one, blackened what Lua had painted, or ended it while it loaded a map. A switch could wait for it for over a minute | engine guard |

## What each group changed

- **Engine guard.** Two stages: RTX's materials and the old device's answers first, the switch second. A note gives the
  next start a device without shaders when even the first is refused. Textures stay on the card through a reload, shadow
  depth passes are left out in RTX, the fixes' worker rests ([README](../../engine_guard/README.md)).
- **Switch** (companion). What Lua wrote on materials is written again in the picture in which the engine made them
  anew. One order of events, every remaster by its hook's name, 20 seconds between two switches on another player's
  server, MSAA and lights from the menu, one controller for a guest, nothing from frame to frame in RTX, new texts in
  seven languages.
- **RTX fixes, Lua.** The session's settings of before, mirrors for the host alone, lamps and lights in Source, painted
  skies and chrome in both renderers, weapon patches and custom renderers that stand back, less work after a return.
- **RTX fixes, native.** The patch
  [`renderer-change`](../../packages/fixes/licenses/oversized-skinning/renderer-change/README.md): the hold, textures
  let go, Source's own vertex layouts, eyes and mesh files. An eye's states are on the device for its own draw alone, so
  copies of a prop with a clamped texture look alike in RTX again.
- **RTX Water.** One splash for each hit, work for the eye once a frame, the lake until the first traced frame, light on
  the spray, the coarsest meshes in Source.
- **Poolrooms remaster.** It steps aside in Source and comes back in the event. Its haze leaves Remix's near fog alone.
- **Model Hotloader.** Props keep their pictures and get tangents for Source, characters stream again in the first frame
  back, draw ranges are known by a number and not by an address.
- **Features.** Linked Seamless Portals, the MMD flashlight and solid hair follow the renderer. Blood colours needed no
  change.
- **Glass.** Source is told of loose glass mesh by mesh, and all glass is lit by its place. Flying dice no longer go on
  and off, and lying ones no longer vanish for a moment.
- **Runtime,** patches 0220 to 0232 and 0244: whoever uses a copy of the screen gets the finished picture, the frame
  generator too, 3D over it meets its depth, only images that are read, RTX's settings left alone, the shader constants
  before the first frame, the note's reader.
- **The lead,** patches 0233 to 0243 and 0245 to 0250, and parts of the guard, the switch and the fixes: less system and
  video memory, faster clouds, steadier frame times, textures kept through a switch
  ([0634](../decisions/0634-textures-stay-through-a-switch.md) to
  [0639](../decisions/0639-two-frames-may-wait-while-reflex-is-on.md),
  [0651](../decisions/0651-the-skys-settings-are-read-where-they-lie.md)), glows that count their own pixels, and copies
  of the game that leave each other alone ([0647](../decisions/0647-copies-of-the-game-leave-each-other-alone.md)).

## Evidence

All of this table without the game. "Breakages" are single wrong lines put into the finished code to see a test fail.

| Group | Tests | Breakages, all noticed unless said |
|---|---|---|
| Engine guard | 137 + 1 + 3 + 4 + 23 native cases, the last group twice; recognition on the real libraries of the public, dev and x86-64 builds | 109 |
| Switch | The 77 suites that read its files, but three that wait for the import; 96 random runs of clicks and freezes; 25 remasters with their own Lua: 100 of 100 runs end like an RTX start | each new behaviour once |
| RTX fixes, Lua | 31 test files | 76 |
| RTX fixes, native | 10 new cases, 288 runs of the worker and the reload, the tracker before and after over 48 histories, the built modules beside the game's own code for binding textures | 44 |
| RTX Water | 127 tests; RTX makes the same calls as before in 3,686 frames of each of six configurations | 94 |
| Poolrooms | 14 tests in 16 scenes | 28 |
| Model Hotloader | 484 tests; the compiled client module in 40 random sessions with 5,626 switches | 25 |
| Features | 26 test files | 19 |
| Glass | 104 native cases, 7 Python files, 280 random runs; RTX's lists bit for bit those of before | 64 in Lua, 29 native, one of them not noticed |
| Runtime | 159 of 159 unit tests of the final build, without the one that fills the video memory; 29 pairs of still pictures in each of four profiles and written-out generated frames from a small Direct3D 9 program with the pull request's DLL, the first version and the last | 29 |

## Frames and memory

gm_csgoagency at 4K on an RTX 5090 with DLSS Performance, the published package, the pull request and this branch:

- **Frames a second** 56, 59 and 64, and with 3x frame generation 143, 145 and 154. 99 % of the frames come within 22.7,
  22.4 and 19.9 ms.
- **RAM** 4.1, 4.3 and 2.8 GiB. **Video memory** 4.3, 4.3 and 4.0 GiB, in Source 5.3 GiB before and 3.4 now.

[All values](../decisions/0635-what-a-path-traced-session-does-not-hold.md#consequences), also for 1080p, with the
conditions.

## In the game

Besides the measurements these had one run each, on 29 December, while others used the computer:

- **Glass in Source** (gm_construct, public build): a tempered and an annealed pane break, fall and stay. At rest no
  mesh is made again. A small mesh costs 0.06 to 0.10 ms, and 477 to 627 draws of settled glass 0.25 to 0.5 ms of Lua a
  frame. Five panes and a rocket: the worst frame took 26 ms at a mean of 5.3. After RTX and back the same pieces lie
  there.
- **A guest** on a server without the package, both on one computer: Source after 2.0 seconds. The second choice waited
  for the 20 seconds and then came.
- **The development and the x86-64 branch** (gm_construct, two round trips each): levels 80 and 95 as intended, the
  values that Lua had written back each time, no Lua error. The first switch took 2.4 to 2.5 seconds, later ones 0.4 to
  0.8.
- **A second copy of the game** started three times beside a running one, once while that one loaded a map: nothing
  happened to it.
- **Host and guest, both with the package** (the packed `.gma`; the host on the public build, the guest on the dev
  branch, one computer): the guest joins, each side switches to Source and back several times, also both at the same
  moment, and both quit normally. With the guard as it was before 0647 the guest hung for 72 seconds and crashed.
- **VR, simulated** ([`vr_session.py --simulate`](../../tools/vr_session.py.md), gm_construct, the packed `.gma`): 1,120
  stereo frames, every pose matched, no Lua error, a normal quit, and both eyes and the mirror show the traced scene.

### What only the game showed

After the groups had finished, five testers played the lists of game tests on copies of the public build. They and the
lead found these, all fixed since and shown fixed in the game unless said:

| Fault | Where | Fix |
|---|---|---|
| Every window of the spawn menu was black in each RTX start until the first switch | this branch | The shader API hears of the device's programs again ([0640](../decisions/0640-rtx-does-not-depend-on-the-switch.md), point 2) |
| From the third map on everything in Source was the pattern of a missing texture, when two maps had been left in Source | this branch | Each change to Source counts a reference to the game's screen effects ([0640](../decisions/0640-rtx-does-not-depend-on-the-switch.md), point 6) |
| A game that another copy had told to release its resources, and not to take them back, ended on its way into the map | this branch | [0647](../decisions/0647-copies-of-the-game-leave-each-other-alone.md), point 2 |
| The map's graffiti and posters, and marks made in RTX, were nearly black in Source | the pull request too | [0649](../decisions/0649-a-switch-shows-no-half-made-picture.md) |
| Lights that Lua makes, the MMD flashlight among them, were dark in Source until their next update | the pull request too | [0649](../decisions/0649-a-switch-shows-no-half-made-picture.md) |
| The world was nearly black for a moment at each change, through the freeze, and for seconds when a map started in Source | the pull request too | [0649](../decisions/0649-a-switch-shows-no-half-made-picture.md) |
| At each return over a lake a white sheet stood for a tenth of a second | this branch; the pull request was not tried | [0649](../decisions/0649-a-switch-shows-no-half-made-picture.md) |
| Meshes that Lua had made for a material in one renderer were gone in the other: imported props, and those of other add-ons | the pull request too | [0650](../decisions/0650-a-mesh-that-lua-made-is-drawn-by-both-renderers.md) |
| A map that started in Source did not put its remaster to rest: gm_construct's skyline was black | the pull request too | The controller knows the remaster behind the load accelerator's measuring function |
| The one start in which the guard takes back its note was not traced on gm_construct and gm_flatgrass | this branch | The painted sky's script asks the guard, not for the note |
| A second sun stood in the RTX sky where the map has its own, or blinked there, and glows that ask how much of them is in view were lit through walls, also while a scope or the tool gun's camera drew | the pull request too | [0640](../decisions/0640-rtx-does-not-depend-on-the-switch.md), point 3 |
| In Source the glow of the sun, of lamps and of Lua's sprites blinked or was missing: the game got the pixel counts of other draws | the pull request too; an old fault of the renderer that only Source shows | Runtime patch 0248 ([why](../RESEARCH.md#the-renderer)) |
| For a minute after most returns a warm light flickered on the ground beside a character | the pull request too | [0637](../decisions/0637-source-gives-back-the-path-tracers-memory.md): the radiance cache stays during a visit. On a map that shows its own 3D sky each return also began with a picture from the sky's camera (runtime patch 0250) |
| An imported prop made see-through with the colour tool was not drawn in Source | the pull request too; in RTX the published package does the same | Its entity draws it in the pass that the game leaves it, also under a light with shadows and with a halo |
| One crash after 105 quick switches | plain game | [0648](../decisions/0648-a-model-file-may-end-with-its-header.md). Not repeated in some 400 more switches |

A watcher read the game's own lists of free memory from outside, 8,106 times in 96 test games: no damage. One game
had such damage before, once, as it loaded its server browser because another copy had just ended. The watcher paused the
game for each look, and one game hung at a map change because of that
([why](../RESEARCH.md#the-crash-of-fx02-and-fx03)).

A last reviewer read that night's changes to the guard and the switch, and ran them with the game's own functions in a
program of its own: 42,035 decals with 91 clean-ups between them, the window's messages, the look into a model file,
and the search for each function in all three builds of the game. One change was wrong: with the shader API's new
answers RTX had lost the fog that a map or a game mode asks for, which shows with Remix's volumetrics off. It is back
([0640](../decisions/0640-rtx-does-not-depend-on-the-switch.md), point 2), seen in the game with a red fog set from Lua.

Two more read the changes of the next morning and found three faults in them, each then shown in the game and corrected.
A see-through prop was gone again under a light with shadows. While a scope or the tool gun's camera drew, the glows of the
main view were still counted in RTX. And where RTX shows the map's own 3D sky, a return began with a picture from the
sky's camera and a new radiance cache.

### What the testers saw right

On copies of the public build at 720p, compared with the published package for RTX and with the game without the loader
for Source.

- **The switch.** Twice the twenty round trips that crashed the old build, and 116 quick ones in one game: no crash,
  private memory 5.54 GiB at the start and 5.56 at the end. Ten reversals to each side, a second click in the freeze,
  New Game without cheats, MSAA by hand, quitting in Source. Settings, painted targets, scopes, text screens, tints,
  edited walls, blue blood, holes and hidden parts all came back. With 835 add-ons the first switch took 4.1 seconds on
  gm_construct and later ones 0.7 to 0.9.
- **RTX without a switch** looks as in the published package: glowing eyes and lamps, mouths, eyes, special surfaces,
  fog, the colours of gm_poolrooms and gm_concretecity, the coast's water from below, props with scrolling textures.
  A blurred menu is blurred, which it is not in the published package.
- **Source:** ARC9 scopes, holosights, stickers and camos, MW Base optics, linked portals, lamps and lights, the MMD
  light, painted skies, chrome, the physics gun's halo, Edit Bones, the toolgun's screen, custom renderers.
- **Remasters** at rest in Source and complete after it, also on a map that started there: gm_construct, gm_flatgrass,
  gm_poolrooms, gm_vacationpool, gm_brmovie_complete, gm_frutiger_aero and OMV Dijiang. Source looked like the game
  without the loader in every view compared.
- **The renderer,** each picture copied as it was shown, generated ones too: DLSS frame generation at 3x and FSR 3 go on
  through four round trips each, and through 20 cases of a window resized, minimised or given another mode at a switch.
  Still pictures with ARC9 sights, scopes, colour correction, bloom or sharpening move by at most 0.016 pixels, but for
  one cheap scope at DLSS Performance (0.15). At 4K RTX holds 3.8 GB of video memory before a visit to Source and 4.1
  after each of five, and Source 3.1 with DLSS. The final build keeps the radiance cache in
  Source, about 0.2 GB at this resolution.
- **Imported characters and props:** eleven characters through quick switches and a change of the map, bullet holes on
  bodies and players, expressions, a running dance, eye whites, solid hair from the first pictures on, fresh PBR maps made
  during a visit, previews that stay open. One iris in each eye of the game's own people, as without the loader. Props keep
  their pictures, relief and colours. Meshes of 42,810 triangles are whole. Twelve round trips with four characters and
  four props end with the memory of the second. A crowd of 40 costs the processor a third less in Source than before.
- **Crash tests:** 30 round trips with quick reversals, 20 presses in the first minute of gm_csgoagency, breaking glass and
  walking there, a map change and a disconnect in Source: no crash, no error.
- **RTX Water:** one splash for each hit, near and far, no foam or rings left from Source, wet crates and footprints
  across a visit, the lake there from the first frame, caustics on the Poolrooms.
- **Special starts:** without the browser, with the render patches off, with a guard file altered on purpose (one
  restart brings RTX back), and the start after a note.

## What nobody has tested

- **VR in a headset.** Only the simulated session above has run on the new device.
- **Radeon and Intel cards and Proton.** On the dev and x86-64 branches nothing but the round trips and the fog.
- **A second computer:** a guest of an RTX host over a network, other players' lamps and shots.
- **The translations.** The switch's texts in six languages were written by agents, and no person has read them.

## Known limits

- In Source a skirt whose cloth and lining lie in the same place shows changing grey patches. The shadow of a standing
  imported character keeps its direction until the character moves, which matters only on maps whose sun wanders. From one
  exact view the flashlight lights small squares of hair twice. The pull request has the first and the last too.
- After the first visit to Source about 0.6 GB of the game's private memory and 0.2 GB of video memory stay in use.
- Bullet marks and blood on props, NPCs and ragdolls go at each switch.
- Site 19 RTX has no hook by which the switch knows a remaster. It keeps its visibility settings in Source.
- In RTX loose glass on a lift that has stopped hangs up to 2 units above its floor, as in the published package. The
  cause is known, and one more physics step would cure it. RTX was to stay as it is, so that is left to the owner.
- For 0.2 seconds before path tracing resumes the picture stands still
  ([0649](../decisions/0649-a-switch-shows-no-half-made-picture.md)).
- After a map was loaded with RTX, detail sprites and some static props have LDR light in Source.
- With the Standard sky or a map's own, each return sends the whole sky to Remix again, over a remaster's haze (the
  Poolrooms' is thinner then, which can hardly be seen) and light settings that the player chose later. The published package does the same. A tested change to `nativeloader_sky.lua`
  exists and is not in this branch.
- With Half-Life 2 RTX mounted, Source keeps its combined first-person models. A change for it exists too, without a
  test.
- In Source an ARC9 gun is not anti-aliased while its customise menu is open, beside a cheap scope's lens while aiming,
  and with the game's motion blur ([0642](../decisions/0642-sources-finished-picture-and-its-memory.md)).
- Below full resolution Source's picture lies a quarter of a pixel (Quality) to a whole one (Ultra Performance) further
  right and down than without an upscaler. It is constant, so nothing shakes. The glow of a prop held with the physics
  gun shows through its ribs in single pixels when an upscaler is on. The pull request had both, the second far worse.
- A map whose packed files are compressed, gm_frutiger_aero for one, stands still for 11 to 16 seconds at each switch: the
  game reads its 750 models and 6,391 files of light again and unpacks them each time. The other maps tried need one to
  three.
- The renderer takes the game's V-Sync "off" for on, unless Remix's own V-Sync option is set. The published package does
  the same. It was read in the code while the V-Sync fault was looked at, and it is not changed.
- In Source the render guard still refuses shaders that other add-ons bring, although the device could run them.
- The RT light tools give no light in Source, and no text in the game says so yet.
- Three pictures of the guide show the panel without the switch.
- A server can still ask for the first switch of a map. A file that its script puts into `garrysmod/data/native-loader`
  can take the switch from one start.
- `tools/poc_session.py` does not collect the game's own dumps (`crashes\*.mdmp`), and exit code 1 can be a crash.

Seen by the testers in the published package as well, and not touched here:

- `r_shadows 1` typed in RTX ends or hangs the game at one of the next NPCs. The package keeps it at 0 there. In Source, where it
  is 1, 48 rounds of spawning went well ([cause](../RESEARCH.md#the-games-shadows-and-rtxs-drawing-of-the-whole-map)).
- An ARC9 gun is drawn four times too large while the player also carries a gun of MW Base (`rtx_camera.cpp`), and the
  glass of one MW Base holosight is opaque.
- In RTX an imported prop made see-through with the colour tool is not drawn. Path tracing loses the opacity of such
  meshes, so drawn it would be solid. In Source it is right.
- gm_gmall_2 as a second map with the add-on wOS DynaBase can end in vphysics.dll.
- In RTX the light that bounces into the shade gets weaker once the view has been round the map. A shaded wall and face
  on gm_construct were lit warmly at the start (a doorway 45, 45, 44 of 255) and by the sky alone after a tour of seven
  views (18, 26, 35), to the same decimal with both packages. The neural radiance cache keeps its contents when the view
  jumps, and since 0249 over a visit to Source as well, so it is the place to look. (Found on 30 December: see-through
  texels of the characters upset the cache, [0730](../decisions/0730-the-radiance-cache-learns-the-light-itself.md).)

## Next steps

1. The owner looks at the switch and decides about the merge. **A merge publishes at once:** the Workshop item follows
   `main` again, and no hold is set, whatever older entries say. Set one first (`publish_workshop.py --hold`) to look at
   `main` before players get it. The renderer, the guard, the modules of the fixes, the glass module and the Hotloader's
   natives ship **together**.
2. After a merge to `main` the package is built once more. Start it on the dev branch's copy and have Windows Defender
   check it, as before every upload.
3. The runtime's 31 commits, patches 0220 to 0250, are not on the fork yet.
4. A faster switch on maps with compressed files, such as gm_frutiger_aero.
