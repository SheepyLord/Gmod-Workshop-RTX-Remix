# Handovers

## Claude and Codex handoffs

Read the newest entry for your task first. When handing work over, add an entry at the top with the date, author,
task and branch or commit. Say what changed and where, which checks ran and what they showed, and what the next
agent can pick up. Link to the task report or decision record for details. See the [rules for reports](#rules-for-reports).
For work on another local branch, `git show <branch>:docs/handover/README.md` reads that branch's index from any worktree.

- **2027-01-02 UTC · Antigravity (Gemini) · Surface Material (PBR) v2 + DirectML DINOv2**
  ([ADR 0796](../decisions/0796-surface-pbr-v2-source-fidelity-and-full-channels.md),
  [ADR 0797](../decisions/0797-uv-island-segmentation-and-sub-region-rules.md),
  [ADR 0798](../decisions/0798-cross-gpu-directml-dinov2-surface-pbr-engine.md))
  on `feat/surface-pbr-v2`, after `c44caedb8`. Rebuilds automatic Surface PBR end-to-end: fixes false BFT/MWB detection
  on Silver Palace characters and ARC9/CS:GO weapons, extracts full Source Phong/parallax/selfillum parameters, enables
  per-texel multi-material PBR with skin/hair/stocking protection, adds calibrated POM `displace_in` (tiling world
  masonry/floors only), emissive, anisotropy, thin-film, `Style` (`rtx_pbr_style`), `Height / POM` (`rtx_pbr_height`),
  and a 4096 MiB / Auto BC4+BC5 disk cache (`packages/fixes/licenses/oversized-skinning/surface-pbr-v2/`). Adds native
  `.mdl/.vvd/.vtx` UV-island segmentation, automatic 5-stage model-aware UV & bone-weight refinement (`RefineMapsWithUV`:
  bone priors, small-island metal coherence, large-cloth despeckling, same-island RGB-guided edge snapping, polished-metal
  grain suppression, 6-pass output PBR gutter dilation, and UV-seam-safe normal gradients), declarative
  `surface_regions.json` rules, and the in-game Sub-Region PBR Editor (`rtx_pbr_regions`, `rtx_pbr_uv`, all 6 addon i18n
  catalogs updated). Adds the MIT cross-GPU ONNX Runtime + DirectML bridge (`gpu_pbr/rtx_surface_gpu.dll`, native
  `448x448` PBR head with transparent `224->448` fallback, vendored MIT headers in `third_party/onnxruntime/`) and
  2x H100 DDP DINOv2-ViT-B/L training + distillation pipeline (`tools/surface_net_v2/`). Verified live before/after and
  locked clear-sky Model A vs Model B on `<PoC install>` with DirectML active
  ([numbers](../RESEARCH.md#surface-material-pbr-v2-and-directml-dinov2-2-january-2027)): disk footprint dropped 3.5x–3.8x
  (355.13 -> 93–102 MiB), vivid-normal Model A (`178.56 MiB` FP16, `val_acc 82.97%`, `n_rms_ratio 0.771`, `chars 1.072`)
  runs at **10.26 ms/texture** warm DirectML median (`4.50 s` map convert, `0 MiB` idle VRAM), and full Release CTest
  (70/70) + `test_surface_pbr_v2.py` + packaging/repo checks pass. Bundled the DirectML runtime (`rtx_surface_gpu.dll`,
  `onnxruntime.dll`, `DirectML.dll`) and vivid-normal native 448x448 FP16 `rtx_surface_gpu.onnx` as the `gpu-pbr` part
  (`packages/gpu-pbr/`, `tools/workshop.json`, `tools/ci/pins.json`). Ready for owner review and PR #109 merge.

- **2027-01-01 UTC · Antigravity (Gemini) · [GMod MCP field game and attach support](../decisions/0795-gmod-mcp-field-game-and-attach.md)**
  on `feat/gmod-mcp-field`, after `fc20c1e97`. Implements both field-game paths requested by the user:
  `gmod_attach` / `gmod_detach` for already-running games (including Steam-launched field games with or without
  `-condebug`) and `gmod_start(copy="field", allow_field=True)` for launching the field game visibly while preserving
  display settings, `config.cfg`, `console.log` and Steam depot immutability (`SteamAppId=4000` in env). Bridges bumped
  to v2 with `M.Unload()` to remove hooks/timers/HUD overrides on detach. Unit tests and repo checks pass; leave merge
  to the owner.

- **2027-01-01 UTC · Claude · The weight of a load counts once** on `claude/load-mass-once`, after `bcaf34d27`. The
  load sampler added a prop's own mass once per contact point, the first of the three points that the entry below left
  open. It now compares the touching bodies and adds each of them once. The fixture had hidden this, because it gave
  every contact the same table. Its contacts now name a body by a handle of their own, as in the game, and the cases
  for the weight fail on the code before. Checked in the game, before and after in one session: a plate that lies loose, is
  welded, is frozen, and has a player step on it and off again
  ([numbers](../RESEARCH.md#a-loads-own-weight-1-january-2027)). Next: `active_drive.lua:1410` makes the same mistake
  for leg contacts under `mmdhl_active_ragdoll_leg_self_collision 1`, which is not the default. It is left as it is.

- **2027-01-01 UTC · Claude · Repairs after the review of pull requests 96 to 103** on
  `claude/character-review-fixes`. All 45 findings are repaired, each with a test that fails on the code before. The
  pull request lists them with their lines. `main` had received only pull request 96, because the others were merged
  into each other's branches. The branch therefore begins with the seven commits of 97 to 103, unchanged. Rebuilt and
  stored: the Hotloader natives, the Delirium module, the RTX client module and the renderer's `d3d9.dll` (runtime patch
  0270). Checked in the game on gm_construct, before and after: a fatal injury under Passive and Wake, a pair of which
  one half is removed during a takeover, moving decks with a forced dropout, a load asleep at the first look, and
  reused entity slots on a listen server ([numbers](../RESEARCH.md#bodies-floors-and-slots-that-go-1-january-2027)).
  Next: two real clients for the reused slots and an older host. Three neighbouring points are left as they are: a prop
  counts its weight once per contact point (`life_burden.lua`, `s.bodies` uses handles as keys), the outermost four
  units of a shore off the grid can stay sharp (`waterEvalBank`), and the brow eases by frame. A second, independent
  reading of the repairs found four gaps and a side effect, all closed here.

- **2027-01-01 UTC · Codex · Multiplayer identity** on
  `codex/character-identity-on-reuse`, after `fd42e39c7`. The listen host
  missed a repeated citizen and the guest kept a prior NPC role on a new
  ragdoll. The [identity change](../decisions/0794-send-the-current-character-on-slot-reuse.md)
  covers omitted identity fields and neutral control values. Check both
  actors before a renderer refresh can conceal the problem.

- **2027-01-01 UTC · Codex · Overlapping contacts** on
  `codex/character-contact-series`, after `d16c024f7`. Two-contact
  tests passed, but the game exposed a [third report](../decisions/0792-keep-one-response-per-landing.md)
  that changed the amount twice. A [nested Wake](../decisions/0793-keep-an-accepted-injury-through-a-pain-listener.md)
  could also clear a fatal injury. The character suites cover response
  counts, timing, authority and removal. Repeat the contact orderings
  on a test copy before trying the full motion and renderer sequence.

- **2027-01-01 UTC · Codex · Quiet breathing** on
  `codex/character-refresh-continuity`. A close listener missed every
  sleeping stroke during compression. A [pressure fade for sleep](../decisions/0788-keep-quiet-breaths-under-a-partial-load.md)
  kept both original endpoints. The new airway check failed before the
  change and passed after it. Verify actual mixer admission and relief
  on the combined build.

- **2027-01-01 UTC · Codex · Renderer and character lifetime** on
  `codex/character-refresh-continuity`, based on `codex/character-listen-audio`.
  A two-client run exposed an [instance replacement](../decisions/0787-keep-a-character-through-a-client-refresh.md)
  after a shader switch. The controller now checks the previous owner
  before release. The first replay failed three of four cases and the
  expanded replay passed all twelve, including a temporarily invalid
  actor returning with old Lua fields. Recheck both renderers, the visual proxy,
  sounds and cleanup on the next assembled build.

- **2027-01-01 UTC · Codex · Guest character materials** on
  `codex/character-listen-audio`. Verified startup now keeps completed
  [material controllers](../decisions/0786-keep-the-guests-material-registries.md).
  Early and late eye starts, both outline revisit rates and guest hair
  budgets passed. Check the rendered faces and renderer round trip with
  two clients.

- **2027-01-01 UTC · Codex · Guest rain** on `codex/character-listen-audio`.
  The [normal clock](../decisions/0785-share-the-guests-weather-clock.md)
  keeps the visible sky and character wetness together. The Standard and
  Enhanced fixtures now agree, with one refresh when a guest-only map
  add-on reapplies its settings. Recheck the two-client transition on
  the assembled package.

- **2027-01-01 UTC · Codex · Listen-server sound** on
  `codex/character-listen-audio`, based on `codex/character-contact-refinement`.
  A real two-player join exposed a missing [audio controller](../decisions/0784-one-audio-controller-per-listener.md)
  even though voices and lips worked. Four startup cases failed before the
  change. All ten sound harness scenarios now pass. One main menu per
  guest also avoids a second preset replay. Recheck both clients' audio
  state, map processing and menus on the assembled package.


- **2027-01-01 UTC · Codex · Feet and diagnostic labels** on
  `codex/character-contact-refinement`, based on
  `codex/character-support-timing`. The [contact check](../decisions/0783-require-sole-contact-before-adding-height.md)
  uses the existing two foot samples. The hosted regression verifies that
  a rising foot keeps its impulse when the estimate stays unchanged.
  A lift test moved the floor without reporting any velocity. The
  calibration now ends on that move and on a stock Physics Gun pickup.
  On a stationary prop, a final contact can move with the foot.
  The [follow-up measurements](../RESEARCH.md#a-rising-foot-and-the-height-of-the-floor-1-january-2027)
  separate this movement from a change of floor height.
  The joint harness also reproduced a mild elbow angle labelled as
  overstrain after release. Check both using the combined package.

- **2027-01-01 UTC · Codex · Actions during contact callbacks** on
  `codex/character-support-timing`, after `e9284ea26`. A pending NPC
  [removal](../decisions/0790-stop-a-takeover-on-pending-removal.md)
  could outlive its permission check. A nested copy or grip could consume
  a [landing](../decisions/0789-settle-each-approved-landing-once.md).
  A [rotating limb](../decisions/0791-include-rotation-in-quiet-contact-checks.md)
  could skip contact measurement. The focused character tests cover the
  callback order, delayed removal, response and ownership. Repeat the
  public-game pickup, setup and handback cases on the combined build.

- **2027-01-01 UTC · Codex · Late contact in a landing** on
  `codex/character-support-timing`. The [original deadline](../decisions/0779-keep-the-landing-window-open.md)
  now survives an early copy. The fixtures include a stronger new part,
  another contact at the same foot and a second flight at 100 Hz. The
  NPC checks also cover removal during the permission callback. Compare
  the real landing groups on both sides of a change to Active control.

- **2027-01-01 UTC · Codex · Full load cache and interrupted takeover**
  on `codex/character-support-timing`. New loads displaced old contact
  data on the first scan in all four [replacement cases](../decisions/0782-current-contacts-at-the-load-limit.md).
  The controller fixture stopped a handoff if the NPC acquired a parent,
  started dancing, died or lost control eligibility during a callback.
  Recheck physical contacts, load release and character actions in game.

- **2027-01-01 UTC · Codex · Character permissions** on
  `codex/character-support-timing`. [Recheck after damage](../decisions/0781-recheck-permissions-after-damage.md)
  covers a change of owner during a request. The server fixtures refused
  both Sleep and Fully kill after access changed. They also refused Stand
  after a change of actor, generation, selection or controller status.
  Verify the same ownership rules through both ends of a listen session.

- **2026-12-31 UTC · Codex · Prop protection during takeover** on
  `codex/character-support-timing`. A regression test reset the engine owner
  and another mirrored a different player into it. Both now preserve
  [the NPC link](../decisions/0780-keep-the-npc-link-through-spawn-hooks.md).
  Verify a real guest's state actions against the separate creator record.

- **2026-12-31 UTC · Codex · Landing during a control change** on
  `codex/character-support-timing`. A physical drop and its replay
  exposed [a second charge](../decisions/0778-only-a-new-approach-can-cause-a-second-landing.md).
  The impact harness covers the measured reversal and a later approach.
  Recheck the physical drops alongside the combined NPC and tool scenes.

- **2026-12-31 UTC · Codex · NPC transfer** on `codex/character-support-timing`.
  [One earlier owner assignment](../decisions/0777-set-the-npc-owner-before-spawning-its-body.md)
  keeps an NPC and its own new ragdoll out of Source's separation solver.
  The game comparison includes a placement with the same initial pose
  and an independent animated NPC. Recheck the creator, physics tool
  and state controls on a listen host and a guest.

- **2026-12-31 UTC · Codex · Contacts across control changes** on
  `codex/character-support-timing`. The public copy passed the travelling
  support comparison at [both tick rates](../RESEARCH.md#physical-contacts-and-controller-transfers-31-december-2026).
  Check [landing ownership](../decisions/0774-preserve-accepted-landing-injuries.md),
  [sleeping joints](../decisions/0775-validate-sleeping-joint-inputs.md) and
  [contact reports](../decisions/0776-contact-samples-survive-a-part-change.md)
  together when changing a character's state. Recheck a stationary NPC
  separately from the generated stand.

- **2026-12-31 UTC · Codex · Timing on moving supports** on
  `codex/character-support-timing` above `codex/character-visuals`.
  The [three-tick comparison](../decisions/0772-translation-over-game-ticks.md)
  fixed the lead on the public build's 50 Hz test course. The motion harness
  includes a retired physics object that rejects comparison. Recheck the
  same tracks at the standard tick rate as well as at 50 Hz.
  The generated stand also needs [forearm clearance](../decisions/0773-leave-room-for-the-forearms-in-the-generated-standing-pose.md).
  The physical probe compares a narrow placement with an untouched rig and
  normal controller startup. Check both collision pairs and the shoulder limits.

- **2026-12-31 UTC · Codex · Character visuals for review** on
  `codex/character-visuals`, based on `codex/character-sandbox`.
  The [measured changes](../RESEARCH.md#character-effects-and-water-31-december-2026)
  include the stock world decal and the renderer round trip. The runtime
  build checked 747 shader declarations. All 92 changed shaders passed
  Vulkan validation. Review the combined package with a second client.

- **2026-12-31 UTC · Codex · Water, blood and renderer integration** on
  `codex/character-rendering` above `codex/character-sandbox`. The public copy
  confirmed the [shared renderer choice](../decisions/0762-one-renderer-choice.md)
  and [the map's separate blood marks](../decisions/0769-match-the-world-blood-decal.md).
  [Pool floors](../decisions/0768-pool-floor-caustics-follow-the-water-above.md)
  and [the coast](../decisions/0770-close-views-of-broad-water-faces.md)
  exposed two other effects in close views. Verify those same views on the
  indexed runtime. Keep all captures and test archives local.

- **2026-12-31 UTC · Codex · Active gesture and posture** on `codex/character-sandbox`.
  [0771](../decisions/0771-brief-active-joint-motion.md) covers a wrist excursion
  found on the standing controller. The angle and passive moment remain visible.
  The gesture, grip, anatomy and Life checks passed. Recheck the same brow
  movement and the independent pinned-arm control in the integrated game.

- **2026-12-31 UTC · Codex · Controller lifetime** on `codex/character-sandbox`.
  [Late actions](../decisions/0766-retire-unsent-actions-on-rebinding.md) and
  [controller health](../decisions/0767-controller-health-between-activations.md)
  follow the character across a change of control. Tests cover switches inside
  a damage callback window and a fresh controller after release. The public copy
  confirmed six grips, three get-ups and a complete default-length sequence.
  Recheck repeated NPC menu handoffs, pair contact and swimming in the combined build.

- **2026-12-31 UTC · Codex · Character sandbox review** on `codex/character-sandbox` from
  `fa171adea`. The [integration changes](character-physics.md) retain the map reader
  update. The public copy ran the [contact and state cases](../RESEARCH.md#character-motion-contact-and-sound-31-december-2026)
  at 50 Hz as well. Check the accepted head hit across the NPC handoff and the
  combined renderer on the same build.

- **2026-12-31 UTC · Codex · Character integration** on `codex/character-physics`.
  [Measurements](../RESEARCH.md#character-motion-contact-and-sound-31-december-2026) cover
  three rigs, two swimming controllers and six listening conditions on the public build.
  Focused checks passed for 430 cases, including delayed commands, state restoration,
  frozen limbs, pressure and release. The next check is the combined visual and renderer package.

- **2026-12-31 UTC · Codex · [Character physics and rendering](character-physics.md)** on `codex/character-physics` from
  `70e879450`. The public game reproduced [a free ragdoll sinking](../RESEARCH.md#how-far-a-free-body-sinks-31-december-2026).
  Check handoffs, support and water first. Then compare the same scene after a renderer switch.

- **2026-12-31 UTC · Claude · Maps whose compiler left edges unused are read** ([0512](../decisions/0512-an-edge-no-face-uses-does-not-cost-the-map.md)),
  on `claude/friendly-bun-f2ac0c`. Where NikNaks is not loaded, the RTX fixes' map reader refused a whole map for one edge that names no vertex; VBSP++
  leaves such edges, and no face uses them. The fix was finished on 23 December and never pushed. It is now the thirty-fourth native patch,
  [`leftover-edges`](../../packages/fixes/licenses/oversized-skinning/leftover-edges/README.md), line for line the same change, and both modules are built from it.
  No Lua, loader or renderer change.
  **Evidence:** 597 map files read with `main`'s reader and this one: the same 518 answer the same, seven more are read
  ([RESEARCH](../RESEARCH.md#what-the-rtx-fixes-map-reader-refuses-and-which-real-maps-that-hits)). Two hidden starts of the public build without NikNaks, the
  two modules laid over the published package (`overlay.py`): gm_brmovie_complete makes 3,308 lights of its lamps (0 before), with 38,285 faces, 185,471
  corners, 239 displacements and 2,645 props as offline, and 60 of 60 rays from the player's eye meet the world where the engine's trace does; gm_construct
  as before (137 lights, 9,460 faces, 110 displacements, 182 props, 52 of 52 rays). No Lua error. The readers inside both built modules, the x86-64
  one too, called by a small program, read gm_brmovie_complete, gm_gmall_2 and gm_construct with the offline numbers. In December 346,400 maps damaged
  at random were read with an address sanitizer without a read out of bounds.
  **Not run:** the complete `tools\test.ps1`, a package build, a server, the x86-64 and dev branches of the game, the other maps of the list in a game.
  **Next:** the owner's merge. Left 4 Dead 2's light records are a change of their own: 59 of its 62 maps are still refused.

- **2026-12-31 UTC · Claude · The round of 30 December on the Workshop**: item 3829070317 holds `main` at `1805292bb`, pull requests 75, 76, 78 to 84, 86 to 88,
  91 and 92 (version `0.0.0-dev.20261231043649+ef8d7281`, 2.32 GB instead of 3.84). **Checked with exactly this file:** the complete suite in Release (4,198 Python
  tests; all native tests, two of them after a second look, below); an update over the last package in the public build's copy with gm_construct, a change to
  gm_mall and a server with Nova Defender; the same server and gm_construct on the dev branch (build 27327625 of 30 December) and on x86-64: no script
  error, nothing found by the anti-cheat but its own control command; Windows Defender on the package and its 2,313 unpacked files. **Not run:** a second
  player with this package, an 8 GB card, AMD, Proton.
  **The second look:** two tests of the engine guard's renderer switch crashed in the first run and in 7 of about 1,600 runs after it. The crash was the test
  program's own ([RESEARCH](../RESEARCH.md#a-library-that-is-loaded-again-can-lie-elsewhere-31-december-2026)); `claude/material-tests-new-engine` repairs it, and the
  module that ships is unchanged. **Next:** what players report about the new parts.

- **2026-12-31 UTC · Claude · [A second surface network](../decisions/0674-a-second-network-that-knows-weapons-and-props.md)** on
  `claude/surface-network-2` (pull request 83). `rtx_surface_net.dat` brings the network and its own twenty-one numbers. It was trained three times: with
  three filters nobody had asked for, without them, and once more for metal, after the statistics that ship turned out not to be those that
  metal had been learned with. Two rules of the converter change for weapons and gear: gold and brass count as metal where the network says so, and a
  weapon's folder leaves no doubt; both fixes modules are built again. `tools/surface_net/` has every step from the scans to the finished file.
  **Evidence:** 1,121 materials the network never saw and four starts on the public build with `main` as of pull request 92 laid over the last package;
  numbers in the record and in [RESEARCH](../RESEARCH.md#the-second-network-adr-0674-2026-12-31). **Not run:** the complete `tools\test.ps1`, a package build,
  the x86-64 and dev branches, a server, an 8 GB card. **Next:** the owner's merge ("Squash and merge": older commits hold a 1 MB list that is gone
  again); then what players say about metal on their weapon packs (`metalFrom` and `metalBright` can be changed with `weighing.py` alone).

- **2026-12-30 UTC · Claude · A package 40 % smaller with everything in it** ([0750](../decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)), on
  `claude/heuristic-feistel-209af1`. 3,865 to 2,317 MB: the shaders in `d3d9.dll`, the textures of the Remix mods and the night sky are packed with
  Zstandard, and the renderer unpacks them (runtime patches 0264 and 0265). `tools/texpack` and `tools/pack_textures.py` do it when the package is built;
  the inputs in Git LFS are as they were. The engine guard and the material editor's bridge read packed textures through the renderer. No loader change.
  **Evidence:** all 761 compiled shaders equal those of `main`'s renderer; all 532 in the imported DLL and all 577 packed textures come back byte for
  byte. Hidden starts on the public build at 4K against `main`'s renderer: the same picture within the noise; start, loading and memory no worse; a
  loose texture wins, also one that is put there or removed while the game runs with live reload; the material editor reads and copies packed ones,
  on loader 1.1.0 as well. A review by Codex had found the gaps in these last two. An update over today's package leaves no old texture behind. Windows Defender
  finds nothing in the DLL. Numbers: [RESEARCH](../RESEARCH.md#the-package-with-its-shaders-and-textures-packed-30-december-2026).
  **Not run:** the complete `tools\test.ps1`, the x86-64 and dev branches, a server, AMD, an 8 GB card, Proton, GitHub's package workflow, a start from a
  cold disk. **Next:** the owner's merge; then the owner's word on a loader that unpacks the remaining files (about 650 MB) and on optional content in
  Workshop items of its own. A next step in the renderer: shader variants against each other, up to 80 MB more. `dist/README-native-loader.txt`
  still says that the first start unpacks 3.5 GB; that changes with the next loader release.

- **2026-12-30 UTC · Claude · A dance camera that fits the dancer, glass that falls through grass** (issues 89 and 90;
  [0742](../decisions/0742-an-imported-camera-is-taken-as-large-as-the-dancer.md), [0743](../decisions/0743-what-the-game-lets-through-holds-no-broken-glass.md)),
  on `claude/camera-height-glass-rest`. "Auto camera height" takes the imported camera path as large as the dancer, round where the dancer is
  (`Ground.CameraFit` in the Animation Player's `sh_ground.lua`), whose way the server sends. Things without a shape are no longer told to the glass's physics
  (`debris_scene.lua`), and its module leaves out terrain patches that nothing collides with (`bsp.cpp`).
  **Evidence:** one hidden start on `modern_house` at 1080p with the old and the new behaviour side by side
  ([camera](../RESEARCH.md#the-size-of-mmds-camera-paths-30-december-2026), [grass](../RESEARCH.md#map-grass-that-only-looks-solid-30-december-2026));
  the new module in a second start on gm_construct (pieces on the floor and on a crate) and its reader on five maps; `check.py`.
  **Not run:** the complete `tools\test.ps1`, a package build, a server with other players, the x86-64 and dev branches.
  **Seen on the way, unchanged:** the player's own computer poses a dance only in the session that built it, and never an imported character at another
  "Model size"; otherwise it shows the server's pose.

- **2026-12-30 UTC · Claude · A shorter switch on maps with packed files**, on `claude/frosty-dubinsky-6633fc`, on top of `claude/fluid-effects`
  ([0740](../decisions/0740-a-packed-maps-files-are-unpacked-ahead-of-a-switch.md), [0741](../decisions/0741-a-switch-computes-no-light-of-props-in-advance.md)).
  In the engine guard: `read_ahead.*` unpacks a map's files ahead of the engine while a switch's reload runs, `prop_light.*` has the light of
  static props computed once instead of four times. gm_frutiger_aero went from 14 seconds to 3 (to Source) and from 9 to 2 (to RTX).
  Seen in hidden starts at 1080p: twenty round trips on that map, three on gm_construct and gm_csgoagency with the packaged modules and with the
  new ones, two on the dev and on the x86-64 build. A second reader found one fault, in the menu's script, and it is repaired. Facts:
  [RESEARCH](../RESEARCH.md#what-a-switch-reads-from-a-packed-map-30-december-2026). `check.py` passes: 76 Python test files, 69 native tests, five of
  them only in a checkout with a short path. **Not run:** the complete `tools\test.ps1`, a server, more than one map with packed files.
  **Next:** the same threads for the first load of such a map; the fixes' worker, which reads some 250 textures of a packed map again after each
  return to RTX.

- **2026-12-30 UTC · Claude · Another graphics preset while you play** ([0731](../decisions/0731-the-radiance-caches-buffers-live-as-long-as-the-frames-that-use-them.md)), on
  `claude/preset-crash`. "Graphics preset" on the RTX tab, changed in a running game, lost the graphics device. Runtime patch 0263 keeps the radiance
  cache's buffers until the frames that use them are done; the renderer is built from patches 0001 to 0263.
  **Evidence:** 95 live changes in one start without a loss, 24 of them through the tab; the renderer before lost the device at the first
  ([RESEARCH](../RESEARCH.md#a-live-change-of-the-caches-quality-preset-lost-the-graphics-device-repaired-by-runtime-patch-0263)).
  **Not run:** the complete `tools\test.ps1`, a package build, the x86-64 and dev branches. **Next:** the owner's merge. NVIDIA's own source has the
  same gap; telling them is the owner's decision.

- **2026-12-30 UTC · Claude · Warm light in the shade** ([0730](../decisions/0730-the-radiance-cache-learns-the-light-itself.md)), on
  `claude/stoic-murdock-50f8c9`. The fading light in the shade from the [review of pull request 64](pr64-review-report.md#known-limits): NVIDIA's radiance cache
  learnt light divided by a surface's colour times its opacity, and see-through hair upset it. One line in the generated renderer layer switches the
  division off; no new `d3d9.dll`. **Evidence:** pictures against the same view without a cache, two maps, tours, night, rooms, the smaller tiers and
  frame times, in the decision and in [RESEARCH](../RESEARCH.md#the-radiance-cache-and-the-light-that-bounces-into-the-shade-30-december-2026).
  **Not run:** the complete `tools\test.ps1`, a package build, AMD or Intel (they do not use this cache). **Next:** the owner's merge. For a later renderer
  round: the cache could divide by reflectance plus transparency instead. Beside it: `tools\steam\overlay.py --branch` does not find
  `config/dxvk/01_classic_remix_defaults.conf` for a changed `layers/classic_remix_defaults.conf`, because the package gives layers a number; name the
  place by hand until that is repaired.
  **Found there:** another graphics preset in a running game lost the graphics device; repaired since, see the entry above.

- **2026-12-30 UTC · Claude · [Surface materials](../decisions/0672-surface-pbr-from-names-and-pictures.md)** on
  `claude/topbr-materials` after `d792dad13`. The fixes module converts every opaque texture of maps, props, weapons, hands, characters
  and vehicles from its names and, by a small network ([0673](../decisions/0673-a-small-network-judges-pictures.md)), its picture;
  page **Surface materials (PBR)**, on by default, in place of "Map and prop PBR". Five starts on the public build, numbers in the record.
  Runtime patch 0255 comes with the water foam's renderer. Next: a second network that knows weapons and props (trained on
  atlases of 3D models); an 8 GB card; the translations need a reader.

- **2026-12-30 UTC · Claude · [Foam on the water](../decisions/0710-foam-covers-a-share-of-the-water-and-opens-by-holes.md)**
  ([0711](../decisions/0711-the-renderer-makes-foam-where-water-breaks.md), [0712](../decisions/0712-foam-is-set-by-one-choice-or-in-detail.md)) on
  `claude/water-foam`, runtime patches 0256 and 0257. A bench without the game and one hidden start on gm_construct at 4K showed calm water, a car's splash, a swimmer, an airboat, a shore with waves, the storm, both ways of the renderer switch, a map change and the page; 0.33 ms for surf.
  Pools lie still beside a lake ([0713](../decisions/0713-each-water-of-a-map-by-itself.md)): judged offline on 65 maps, and seen in a second start on a map with
  two pools and on gm_construct. The renderer with 0255 to 0257 is imported. Next: somebody looks at a sea map.

- **2026-12-30 UTC · Claude · [Light through glass, lenses and mirrors](../decisions/0680-light-through-glass-is-followed-from-the-lamps.md)
  and the tool [Glass & Optics](../decisions/0681-optical-things-are-made-with-one-tool.md)** on `claude/optics-caustics`, runtime patches 0258 and 0259. A test
  program of the renderer alone against a brute-force tracer, and two hidden starts on gm_construct at 4K: a rainbow on the hangar's brick, the table of
  lenses, the mirror's patch, props of glass, ice and gold, the flashlight at night, both ways of the renderer switch. A review of the renderer's code
  found nine faults, all repaired. A third start with the imported renderer: ragdolls, five bottles turning in low sun without a hitch, a saved game and a
  duplicate, Source and back (video memory 3,692 MB, 2,746, 3,575), a map change; and a server with a second player. One body costs 0.2 to 0.4 ms.
  Next: a person plays with the tool, and looks at the spot of a ball from close by, where the cells still show faintly.

- **2026-12-30 UTC · Claude · [Fire, smoke](../decisions/0700-fire-and-smoke-are-simulated-in-the-renderer.md) and
  [blood](../decisions/0703-blood-is-a-liquid-beside-the-games-thread.md) under RTX** on `claude/fluid-effects`, on top of `claude/optics-caustics`; runtime
  patches 0261 (the rays that ask for light, shared) and 0262 (the simulation). `fluid/` is the game's side: add-on, module, page in seven languages.
  Three hidden starts on gm_construct showed fires, burning things and people, smoke, steam and explosions by day and night, blood on a wall, the switch off and on and
  Vanilla (Source); [numbers](../decisions/0700-fire-and-smoke-are-simulated-in-the-renderer.md#measured) at 4K, with the shaders of each state ready. `rtx_fluid_check` passes on the public build. Found there and
  repaired: three hashes of the game's pictures, flames lower than the map asks for, a light that reached into a wall, images kept after switching off, and no return after
  Vanilla (Source). A review of the pull request found four more, all repaired: motion vectors with the wrong sign, sparks that lost most of their light, numbers of a closed
  box taken for those of the next, and a count of drops read while another thread wrote it. **Next:** the slowest pictures with many fires; a grain in thin flames when the
  eye is close; an 8 GB card; the translations need a reader. Still the game's own: plasma, floating dust, hot air, and particle systems that Lua starts by itself.

- **2026-12-30 UTC · Claude · Checks and packages that repeat no work**, on `claude/faster-checks` from `d35c76c45`
  ([0720](../decisions/0720-one-command-runs-what-a-branch-can-break.md) to [0723](../decisions/0723-a-packages-bytes-are-worked-on-once.md)).
  `tools\check.ps1` runs what a branch can break and remembers each pass by content for all worktrees, `tools\steam\overlay.py` tries
  changed files in a test copy without a package, imports compress on several processors, a package of the same inputs is built once,
  a new renderer tree takes over shaders, and `tools\test.ps1` runs side by side. Times and where they went:
  [RESEARCH](../RESEARCH.md#where-the-time-of-checks-and-package-builds-went-30-december-2026).
  **Checks:** `check.ps1` on this branch: 82 Python test files, 24 native tests and the conventions pass; what 82 recorded files name was
  compared with what the trace saw them read, and two gaps closed (files copied by Windows itself, the script LuaJIT is started with).
  One package was built and not uploaded. **Not run:** the complete `tools\test.ps1` (its script was tested in a repository of three test
  files), a game with the overlay, GitHub's workflows, a whole renderer build with `-ShadersFrom`. **Next:** the first upload's
  `tools\test.ps1 -Config Release` teaches `check.ps1` the 230 files it has not seen; look at its time and its list of skipped tests.
- **2026-12-30 UTC · Claude · [3D audio](../decisions/0690-3d-audio-beside-the-games-mixer.md)** on `claude/ray-traced-audio`
  after `d35c76c45`. A client module (`audio/native`) takes the sounds with a place out of the game's mixer and renders them
  with rays against the map, measured heads or loudspeakers; page **RTX Remix > Sound > 3D audio**, on by default. A crash review found
  13 weak places, among them an entity without a position that would have silenced every 3D sound until the next map, and a
  freeze at map starts with an unknown engine; all are repaired, and so are the review's four on the pull request. The 26 module cases and the Lua test pass; three game runs
  without RTX and one with the package measured it (numbers in the record). Later runs with the package on
  x86-64, on the dev branch and on a server with two players were good. Next: a person listens in the game; the translations need a reader.

- **2026-12-30 UTC · Codex · [MMD flashlight default](../decisions/0671-mmd-flashlight-soft-by-default.md)**
  on `codex/mmd-flashlight-default-off`. The Lua harness caught the old default and now checks
  the soft beam before enabling **Cast RTX shadows**. The importer index verifies. No game test
  was requested. PR ready for the owner's review after the repo checks.

- **2026-12-30 UTC · Codex · [PR #74 review](../decisions/0670-rtx-flashlight-shadows.md)** on
  `codex/flashlight-shadows` after `f85123f92`. Kept the documentation from both merged PRs
  and moved the proposed flashlight decision to 0670. The close prop, debug beam and missing
  trace tests failed before the fixes and now pass. A live close-up at `a1f95b232` showed a
  dark circle on a crate with the MMD light. Both lights now allow for the focused radius.
  Evidence is under `out/review74`.
  Leave the merge to the owner.

- **2026-12-30 UTC · OpenAI Codex · [RTX flashlight shadows](../decisions/0670-rtx-flashlight-shadows.md)**
  on `codex/flashlight-shadows`. Both lights tested on the hidden RTX copy with a spawned citizen and drum.
  [Measurements](../RESEARCH.md#rtx-flashlight-shadows) and captures in the main checkout's
  `out/flashlight-shadows`. PR #74 adds per-light toggles and camera-relative angles. Review the translated labels before landing. No upload.

- **2026-12-30 UTC · Codex · [PR #73 review](../decisions/0664-one-map-reload-per-click.md)** on
  `claude/map-pack-reload-commands` after `7eed16097`. Reproduced the early Source switch before
  `3f52a846e`. The guest now keeps its callback and cooldown across a menu rebuild. Reloads wait
  for the current view and leave other add-ons' commands alone. With Flatgrass on both clients the
  [guest's private hook](../decisions/0666-pause-the-guests-map-pack.md) also needs to pause the map.
  The private host and subscribed guest passed on `4afe44c8c` with the renderer fixes in
  `5b1741637`. The follow-up handles repeated registrations, pack errors, nested scripts and
  the supplied menu bar. All 21 focused tests pass. Evidence is under `out/review7273`.
  Keep the pull request open for the owner's merge.

- **2026-12-29 UTC · Claude · [Map packs on servers with Nova Defender](../decisions/0660-a-map-packs-reload-command-stays-off-servers.md)**
  on `claude/map-pack-reload-commands`, updated to `main` `c72c692e1`. 26 map packs on the Workshop register
  `<prefix>rtx_reload`, which Nova Defender reports as a cheat's command. The RTX package now keeps it off servers and has
  the action in the spawn menu's bar, so no pack needs an upload. One Lua file of the companion, no binary. Played with
  gm_flatgrass RTX: on a dedicated server with Nova Defender 1.12.0 from the x86-64 branch and from the public build, each
  with the published package and with this one, in single-player on the dev branch, and as the host of a game for four
  ([how](../TESTING.md#a-map-pack-on-a-server-with-nova-defender-29-december-2026),
  [facts](../RESEARCH.md#what-nova-defender-finds-of-the-map-packs-29-december-2026)). The same pull request holds the
  user's new rule that [only a person merges to `main`](../decisions/0661-only-a-person-merges-to-main.md). Next: the
  user's merge, which releases the package.

- **2026-12-30 UTC · Codex · [PR #72 review](../decisions/0663-check-the-current-draw.md)** on
  `codex/compat-65-71` after `65ac49c7e`. Reproduced and fixed triangle overflow on many-sided
  faces, stale variable addresses and both Sobel transitions. The focused cases pass and the
  public, dev and x86-64 engine checks match. Both engine guard modules were rebuilt.
  The public client drew the missing room on Vague and kept the map in 786 frames with
  both camera add-ons. The plate comparison exposed a [client-only override](../decisions/0665-local-model-materials-in-rtx.md)
  that the traced draw dropped. The repeat matched Source on all eight tint choices.
  [0668](../decisions/0668-validate-live-material-values-and-map-splits.md) covers undefined
  values and unreadable lists. [0669](../decisions/0669-share-the-sky-camera-classification.md)
  covers the post-clear camera in patch 0254. The dedicated sky test passed 2,502 checks.
  Evidence is under `out/review7273`. Check the final package alongside PR #73 and leave merging to the owner.

- **2026-12-29 UTC · Claude · GitHub issues [65](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/65),
  [67](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/67),
  [68](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/68) and
  [71](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/71)** on `codex/compat-65-71`, from `03bf7d260`. Codex
  began the round and wrote the rule for the Sobel shader; Claude took it over. A map's surfaces are drawn in as many parts
  as the engine needs ([0662](../decisions/0662-every-surface-of-a-map-is-drawn.md)), tints and eyes follow the game's
  materials ([0658](../decisions/0658-the-material-says-what-a-tint-is-for.md)), and an add-on's own camera no longer makes the
  map pass for the sky ([0659](../decisions/0659-a-second-camera-is-no-sign-of-a-3d-sky.md)): two new parts of the engine guard
  and runtime patches 0252 and 0253, built from `codex/rt-65-71` of the fork's clone. Everything is imported. In the PoC the
  map of 67 is complete, the model of 68 is tinted as in Source with irises of 91 pixels against 92, no frame of 789 was lost
  with the add-ons of 65 (63 of 452 with the rule off), and a HUD's Sobel is left out. The facts are in the last three sections
  of [RESEARCH.md](../RESEARCH.md), the evidence in `out/issues-65-71` (`trial.py`, a file for each case, `tests/`). Not checked in
  the game: the x86-64 branch, whose code patterns were compared with its DLLs, and AMD cards. Next: the owner's review. A
  merge to `main` publishes at once, because no hold is set. Open: the engine's limit of 128 kinds of decals in one pass,
  which floods the console on the map of 67.

- **2026-12-29 UTC · OpenAI Codex · [PR #64 follow-up](pr64-final.md)** on `codex/sm3-field-28`
  after Claude Code's review at `49bfff4fd`. Build `c7fd268e` keeps model decals, restores
  material edits independently, resets MSAA on request, preserves manual MSAA water waves
  and filters mirrors per player. See [0652](../decisions/0652-replay-material-edits-independently.md)
  through [0656](../decisions/0656-restore-the-private-listen-test-setting.md). The public
  and development clients tested together. Agency and Construct passed on the field client
  at 4K. Evidence and the active field archive are in `out/sm3/pr64-final`. Keep the archive,
  leave the PR open and wait for the owner before merging or publishing.

- **2026-12-29 UTC · Claude · [The review of pull request 64 and its corrections](pr64-review-report.md)** on
  `claude/pr64-fixes`, from the pull request's head `17f07b29e`. 43 agents reviewed the live renderer switch, and 96 of
  101 findings were confirmed. Ten groups corrected them, and the lead made RTX need less memory and run more evenly:
  decisions [0633](../decisions/0633-lua-material-values-survive-a-switch.md) to
  [0651](../decisions/0651-the-skys-settings-are-read-where-they-lie.md), runtime patches 0220 to 0250. Five testers then
  played [the game tests](pr64-review-report.md#in-the-game), and what they found is corrected too. Everything is
  imported, and the pull request's branch has it. Next: the owner's look and decision. Not merged and not published. A
  merge to `main` publishes at once, because no hold is set.

- **2026-12-29 UTC · Codex · [PR #64 visible effects](sm3-review-64.md#effects-follow-up-29-december-2026-utc)**
  on `codex/sm3-field-28` after `73ea49459`. Build `3547730b` fixes the
  uncut fabric behind holes, draws native glass fragments in Source and
  uses simulated water heights for reflections and refraction. Four 4K
  round trips passed on Construct and Agency. Evidence and the current
  package are under `out/sm3/review-64/revision`, with captures in sibling
  `runs` and `lab` directories. Keep generation 246 installed for review.
  Leave the PR open and the Workshop unchanged.

- **2026-12-28 UTC · Codex · [PR #64 review](sm3-review-64.md)** on
  `codex/sm3-field-28` after `09e3bff0c`. The menu, Source profile,
  single-sample controls and shared effects are in local build `11ad278e`.
  The [field report](sm3-review-64.md) covers the 4K checks. Evidence and
  installation backups are under `out/sm3/review-64`. Keep the local
  package available for the owner. Await review before merging or publishing.

- **2026-12-28 UTC · Codex · Animation Player labels** on `codex/dec28-gameplay`
  after `12bb15fca`. The [in-game check](../RESEARCH.md#recovery-dance-playback-and-focus-28-december-2026)
  caught two clipped units in the Motion tab. Shortened the labels across the
  nine catalogs. Compare the next menu capture with `out/qa63/games/photo2`
  and verify that the new package differs only in those catalogs.

- **2026-12-28 UTC · Codex · [Recovery on a ledge](../decisions/0627-recover-a-lagging-limb.md)**
  on `codex/dec28-gameplay` after `4b33d37c9`. A second 960-case sweep measured
  the head and hips when animation takes over and each limb during the three
  staged returns. See `out/qa63/smoothreport.log` and the
  [in-game results](../RESEARCH.md#recovery-dance-playback-and-focus-28-december-2026).
  The music helper stays outside material exemptions. Ground lock applies fully
  at the first measured frame. Verify the final package digest before distribution.

- **2026-12-28 UTC · Codex · [Gameplay and camera controls](../RESEARCH.md#recovery-dance-playback-and-focus-28-december-2026)**
  on `codex/dec28-gameplay`. Issues 59, 60, 62 and 63 cover depth of field and other
  post effects, first-person visibility, dance and local music settings, and the
  NPC recovery and death paths. The 960-case stage and initial public PoC runs
  are under `out/qa63`. Recheck the final face calculation in the packaged game
  and verify the public and dev receipts and Release gate.

- **2026-12-28 UTC · Codex · [XuanFang follow-up](sm3-field-28-report.md#xuanfang-follow-up)**.
  On `codex/sm3-field-28`, the two compared packages have identical model reload
  code. The map team reports a separate single-player workaround in its private
  copy. Keep that work with the map. Field generation 244 is unchanged.

- **2026-12-28 UTC · Codex · [4K field switch](sm3-field-28-report.md)**.
  Keep SM3 on `codex/sm3-field-28` in `out/worktrees/rt28`, off main and the Workshop.
  The branch includes the current Life release. Runtime `eedc37893` in `out/r53`,
  local build `67fdb797`, generation 244. Four complete round trips on the final
  build across three maps. A quiet first-frame device loss on the earlier build
  did not recur in eight later starts. The underlying driver cause is unconfirmed.
  See `out/sm3/field-28` in the main checkout. Keep the candidate and the rollback
  folder. The next check is normal play and any new startup failure report.

- **2026-12-27 UTC · Codex · [Main menu and SM3 hold](main-menu-sm3-report.md)**.
  The owner requested that SM3 stay local. GitHub `main` at revert `9a81092ee`
  has the exact tree of `cd86009b8`. Continue in `out/worktrees/rt28` on
  `codex/agency-sm3`. The startup fix is `7da42e8c1`, local build `d99c0767`.
  The menu drew in `out/sm3/main-menu/runs/menu05` on the private game.
  The next check is the owner's 4K startup and return to the menu. Keep the
  local override and Workshop hold. No more game launches in this round.

- **2026-12-27 UTC · Codex · [Agency in the field game](agency-sm3-report.md)**.
  Local `codex/agency-sm3` in `out/worktrees/rt28`, runtime fork `28fd064b2` in
  `out/r53` (patch 0214, today 0215). Field generation 237 selects `f3abc78e`. Two 4K
  round trips, 16 captures, six readable menus, both SM3 pairs and all 4,282
  deployed files verified. See `out/sm3/agency` and `out/sm3/agency-release` in the
  primary checkout. The next step is the owner's play test. Keep the archive
  in place and keep the Workshop hold.

- **2026-12-27 UTC · Codex · [Source SM3 field test](source-sm3-report.md#field-test)**.
  The owner requested the merge to `main` from `codex/source-sm3` and local installation of
  `eeaf2406`, with Workshop publication held. Generation 232 selects that exact local package
  with loader 1.1.1. All 4,282 tracked files verified. Generation 231 remains the Workshop
  rollback. Backups and receipts are in `out/sm3/field` in the primary checkout. Keep the GMA
  at its recorded location and the hold in place until the owner requests publication.

- **2026-12-27 UTC · Codex · [Source SM3 continuation](source-sm3-report.md)**.
  Local `codex/source-sm3` in `out/worktrees/rt28`, package inputs `0d35b17a6`, guard
  `0977175e0`, runtime fork `d4761993e` in `out/r53` (patches 0210–0213, today 0211–0214). The corrected
  archive is `eeaf2406` in the primary checkout's `out/sm3/verified/package`. Earlier
  candidates are superseded. See the [decision](../decisions/0599-source-materials-on-the-live-device.md),
  [panel check](../../tools/qa/renderer_switch_probe.lua.md) and
  [reversal check](../../tools/qa/renderer_reversal_probe.lua.md). Keep the Workshop
  subscription and field installation unchanged pending owner evaluation.
  All 14 packaged sessions exited normally. Release checks and both archive scans passed.

- **2026-12-27 UTC · Codex · [Source SM3 handover](source-sm3-report.md#handover-at-2026-12-27-0833-utc)**.
  The local candidate is on `codex/source-sm3` in `out/worktrees/rt28`. The runtime fork is
  `codex/source-sm3` in `out/r53`. Shader Model 3, native water, mirrors, models and the
  reconstruction path have been exercised in isolated games. The latest material-sort-list
  correction is uncommitted. The existing `.gma` was built before it and must be rebuilt.
  The earlier dev run was inconclusive on a busy machine. An x86-64 menu test crashed on exit
  and needs an exact rerun. See the report for commits, receipts, test results and next steps.
  GitHub, Workshop and the field game still carry the previous published switch.

- **2026-12-27 UTC · Codex · [Source SM3 candidate](source-sm3-report.md)**.
  Local `codex/source-sm3` in `out/worktrees/rt28`, guard source `db620465d` and runtime
  patches 0210 and 0211 (today 0211 and 0212). See [ADR 0599](../decisions/0599-source-materials-on-the-live-device.md)
  and `out/sm3` in the primary checkout for the evidence. The next step is owner evaluation.
  The existing Workshop subscription and field install remain unchanged.

- **2026-12-28 UTC · Codex · [Life settings and corrections](alive-reevaluation.md#corrected-decisions)** on
  `codex/alive-publication`. The owner requested direct corrections to the original records
  and enabled resting reflexes and stumbling alongside ordinary fall tension. The Release gate
  passed before the two final default changes. The [public and dev checks](../RESEARCH.md#life-and-eeer-distribution-checks-28-december-2026)
  record the shared video setting change separately. The [glass probe](../decisions/0621-release-check-for-native-glass.md)
  now checks native tempered sheets. Use the package receipts to identify the installed versions.

- **2026-12-28 UTC · Codex · [Life and Feelings distribution](alive-reevaluation.md#distribution)**
  on `codex/alive-publication`, following `codex/alive-recovery`. The owner approved the merge
  and publication of the nonverbal build and its separate EEER companion. The earlier trial
  records below describe the local evaluation. Check the two Workshop receipts independently.

- **2026-12-28 UTC · Codex · [Private evaluation results](alive-reevaluation.md#results-from-the-isolated-evaluation)**.
  Tested `033ca8f06` on `codex/alive-recovery` with standalone `8d0ffdb10`
  on `codex/eeer-recovery`. The Release suite, four-stage sequence, manual
  poses and isolated host and guest checks passed. The owner shortened
  the timing comparison and declined an extended stage run. Both
  supplemental audio trials retain their actual load verdicts. The owner
  decides on deployment separately. Keep this package out of publication.

- **2026-12-28 UTC · Codex · [Return glances](../decisions/0620-returned-gaze.md)**.
  On `codex/alive-recovery` a delayed hand gesture no longer cancels a
  nearby character's social response on the same turn. A 24-run fixture
  reproduced the failure and verifies the correction. Recheck the packed
  server, original timing bounds and a real pair in the private lab.

- **2026-12-28 UTC · Codex · [Changing movement limits](../decisions/0619-life-crowd-priority.md)**.
  The same direct-contact priority now applies to an active limit reduction
  on `codex/alive-recovery`. All 48 independent reductions kept the selected
  contact. Verify a live change on the private test copy.

- **2026-12-28 UTC · Codex · [Crowd responses](../decisions/0619-life-crowd-priority.md)**.
  The `codex/alive-recovery` branch corrects witness order and protects
  the listener's target at the voice and movement limits. Recheck the
  multiplayer delivery and matched game timings with tracing off.

- **2026-12-28 UTC · Codex · [Stage and editor compatibility](../decisions/0618-native-life-capabilities.md)**.
  On `codex/alive-recovery`, a separate bridge matrix reproduced a failed
  stage change and a missing editor action. Both are covered by regression
  tests. Verify the package again before a private gameplay evaluation.

- **2026-12-28 UTC · Codex · [Life and Feelings recovery](alive-reevaluation.md)**.
  The isolated `codex/alive-recovery` worktree follows `9a81092ee`. Standalone EEER
  has its own `codex/eeer-recovery` branch. See the report for the packet, pose,
  sound and controller regressions, archive inspections and local evaluation
  procedure. Private review recordings and gameplay evidence stay outside Git.
  The optional loader update is excluded from these evaluation packages. Do not
  promote these files to a release or change an installation from this handoff.

- **2026-12-27 UTC · Codex · [RTX switch shipped](renderer-switch-report.md#distribution)**.
  `ef7d6f351` is on GitHub `main`. Workshop item 3829070317 now carries
  `0.0.0-dev.20261227043948+9fb3e055`. The subscription's SHA-256 matched the tested archive.
  Field generation 231 uses the Workshop item with all 4,284 files verified. It supersedes
  the local field test below. No override is needed. `out/rt28/release` holds the receipts.
  For a later hotfix, keep the announcement's cookie key so returning players see it only once.

- **2026-12-27 UTC · Codex · RTX switch rollout** from `codex/issue28-switch`.
  The owner requested the GitHub merge, Workshop update and return to Workshop in the field game.
  [ADR 0598](../decisions/0598-renderer-update-notice.md) covers the one-time announcement.
  The release checks and receipt live in `out/rt28/release` in the primary checkout.
  [Implementation and verification](renderer-switch-report.md).

- **2026-12-27 UTC · Codex · Issue 28 field deployment** on local `codex/issue28-switch`.
  The owner requested a field test with no Workshop upload. Applied the [tested package](renderer-switch-report.md#verified-package)
  through loader 1.1.1 as a local override, generation 230. All 4,284 tracked files verified,
  34 candidate hashes matched and the next deployment is unchanged. Workshop generation 229
  remains available for rollback. Evidence and backups are in `out/rt28/field` in the primary checkout.
  Keep the archive in `out/rt28/package` while testing. To return to Workshop when requested, remove
  only this candidate from `allow.local` and verify the plan before applying it. Leave the other
  local package and subscriptions in place. Await the player's test.

- **2026-12-27 UTC · Codex · [Renderer switch for issue 28](renderer-switch-report.md)**.
  Local `codex/issue28-switch` in `out/worktrees/rt28`, runtime patch 0209. Reproduce the
  [panel check](../../tools/qa/renderer_switch_probe.lua.md) before distribution. Evidence under
  `out/rt28` in the primary checkout. No loader tag or Workshop upload.

- **2026-12-26 UTC · Codex · [Loader 1.1.1](loader-111-report.md#release-verification)**.
  The accepted [tag](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v1.1.1)
  is `7a8941c96`. The release worktree is `out/worktrees/issue53`, local
  `codex/local-release111`, with private verification records in `out/release111`.
  [Workshop delivery](loader-111-report.md#workshop-delivery) of `0.0.0-dev.20261226020741+71f9ee86` is complete.
  Six signed-loader launches, Defender and the subscription hash passed. The package carries
  the update notice in seven languages. Keep issue 57 open for the reporter.

- **2026-12-25 · Codex · Loader 1.1.1 and Workshop storage** on `codex/issue57-reshade`,
  integrated from the local `codex/issue53-enhancements` worktree based on `adcebb02c`.
  [ADR 0595](../decisions/0595-read-workshop-enhancements-in-place.md) covers direct reads and
  rollback. [ADR 0596](../decisions/0596-explain-unseen-vulkan-layers.md) covers the new evidence
  on issue 57. [The candidate checks](loader-111-report.md#combined-testing-25-december-2026)
  include the 48-pack measurement and a complete two-pack upgrade with rollback preserved.
  The release, signed offer and Workshop upload remain separate decisions.

- **2026-12-25 · Codex · Loader 1.1.1 candidate** on `codex/issue57-reshade`, from `e2dabe5b5`.
  The player approved the two ReShade fixes plus all five reviewed startup and update fixes,
  conditional on testing. The [release report](loader-111-report.md) records checks and remaining
  release steps. [The reply](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/57#issuecomment-8076433115)
  is on issue 57. Keep the issue open and leave the signed 1.1.0 offer in place pending a new release.

- **2026-12-25 · Codex · ReShade Home key, issue 57**, local `codex/issue57-reshade` from `e2dabe5b5`.
  The [investigation](issue57-reshade-report.md) reproduced the root-only first-start gap and a false
  active status with a Vulkan path override. The working Direct3D 9 install and both RTX packages
  opened the overlay on the default branch. There were 18 completed launches. Ask for the reporter’s
  second-launch diagnostics before attributing their failure. No product change or issue reply.

- **2026-12-25 · Codex · Alive 6 on the Workshop** from `f8b78f502` on `codex/alive6`, merged to `main`.
  The player approved the update and the hold is over. The [publication check](alive6-field-report.md#publication-status)
  matched the Steam subscription download to the archive that passed the field trial. All three changes
  appear in [one note](https://steamcommunity.com/sharedfiles/filedetails/changelog/3829070317).
  Keep the local copy available while the field game uses it. Use this build for future comparisons.

- **2026-12-25 · Codex · Alive 6 field trial** on `codex/alive6` from `cf61475e3`. The player requested
  longer passive reactions, expressions that follow the injury and breath, and a gradual, varied release.
  See [the expression](../decisions/0590-expression-through-a-fall.md), [the motion](../decisions/0591-impact-and-rest.md)
  and [measurements](../RESEARCH.md#character-reactions-on-the-ground-2026-12-25). The [field report](alive6-field-report.md)
  records the final package built from `f8b78f502`. All 19 field observations, 17 multiplayer captures,
  three game branches, the release command and both Defender scans passed. The local comparison sits
  alongside the active package. The player initially approved the field game and GitHub, then approved
  the [Workshop update](alive6-field-report.md#publication-status). Keep the private sound archives out of Git.

- **2026-12-25 · Codex · Alive 5 on the Workshop** from `f2911f65f` on `codex/alive5`, merged to `main`.
  The player approved publication. [Item 3829070317](https://steamcommunity.com/sharedfiles/filedetails/?id=3829070317)
  and the field game have the same archive. The original pool corridor is back in the README and guide.
  Start here precedes New effects on both public and dev. The [release checks](alive5-field-report.md#publication-status)
  passed. The previous hold is over. For the next long changelog, check that [each part appears](../RESEARCH.md#workshop-change-notes-2026-12-25).
  The separate EEER item is unchanged.

- **2026-12-25 · Codex · Start here first** on `codex/alive5`. Sandbox sorts translated labels as it
  creates the buttons. The [menu](../../companion/nativeloader/lua/autorun/client/nativeloader_menu.lua.md)
  now orders the rendered rows by ID. The player authorized publishing the finished RTX package including
  the restored welcome picture. This supersedes the previous hold request. The separate EEER item is unchanged.

- **2026-12-25 · Codex · README and Welcome image** on `codex/alive5`. The player asked for the original
  tiled pool corridor in both places. Restored the exact `rtx_on.jpg` from `fc5098309` and the original
  [README](../../README.md) image text. Its URL pins the old JPEG so browsers use a fresh cache key.
  This image-only update supersedes the previous [field build](alive5-field-report.md) for staging.
  The updated archive and hashes are in `out/workshop/ready/Alive-5` in the main checkout.
  The Workshop hold remains active.

- **2026-12-25 · Codex · Alive 5 field follow-up** on `codex/alive5-field`. The player tried Alive 4 and
  requested quieter breathing, visible Face Poser capture, lower arms, lifeless spawns and more natural reactions.
  The [field report](alive5-field-report.md) covers the changes, checks, package hash and outstanding review.
  The server controller split, renderer import, dev, public and x86-64 starts, two-player checks and Defender
  scans supersede the outstanding checks in the preceding handoff. The local field game passed 14 of 14 checks.
  The player then requested a GitHub main merge and a locally staged GMA. **No Workshop upload.** The shared
  publisher is on hold. Keep the sound archives outside Git. The next step is explicit authorization to publish.

- **2026-12-24 · Claude · The round "alive": water, glass and characters that feel what happens to them**, on
  `claude/alive-int` (renderer: the fork's `claude/alive-joint11-safe`, `34185b9df`, one commit a patch on
  `claude/alive-joint-linear`, from `6317746b2`): the user's request for better water and glass, characters that are
  alive with their add-on EEER built in, and bullet holes and ragdoll joints on by default, all of it fast; then two
  rounds from what they said after playing the first and the third build. **It is in the user's own game only**: they
  decided that nothing goes to the Workshop or to `origin` this round. For the landing three branches lie ready,
  unpushed, and merge without a conflict: `claude/alive-int` (the code), `claude/alive-land-rt` (runtime patches 0163
  to 0204 with their gate test) and `claude/alive-land-docs` (records, changelog, report). What a player gets, the
  numbers, what the reviews found and **what is not proven** are in the [report](alive-report.md); the decisions are
  ADRs 0529 to 0585 (0558 was reserved and not used). **In short:** `mmdhl.CharacterKind(ent)` and the hooks
  `MMDHLCharacterAppeared`, `Changed`, `Gone` say who is here, and joints, holes, sounds and the life layer run only
  then ([ADR 0529](../decisions/0529-who-is-here-and-nothing-runs-without-somebody.md)). One mind for each character
  on the server, `mmdhl.life` ([ADR 0531](../decisions/0531-life-and-feelings-of-imported-characters.md)), says what
  is true; the Model Hotloader's natives make faces, looks, breath and hands of it
  ([ADR 0537](../decisions/0537-the-life-of-a-character-is-made-in-the-natives.md)); a death goes through stages
  ([ADR 0564](../decisions/0564-the-last-moments-and-what-is-left-of-a-body.md),
  [ADR 0576](../decisions/0576-four-stages-from-life-to-death.md)), and ragdolls can drown
  ([ADR 0565](../decisions/0565-ragdolls-can-drown.md)). **The Dynamic Active Ragdoll is on by default and announced**
  ([ADR 0578](../decisions/0578-the-dynamic-active-ragdoll-is-on-by-default.md)), the physical fingers are not. Sounds
  are a part of their own, asked for by name
  ([ADR 0538](../decisions/0538-the-packages-sounds-are-a-part-of-their-own.md)). RTX Water finds what each limb does
  and its core throws the water ([ADR 0541](../decisions/0541-what-a-body-does-in-the-water-is-found-part-by-part.md),
  [ADR 0543](../decisions/0543-rtx-waters-core-the-same-waves-for-less.md)). Loose glass is grains in the glass module
  ([ADR 0568](../decisions/0568-loose-glass-gives-way.md)). The renderer lights particles, closed bodies of glass and
  wet things and lets the sun shine through the game's waves (ADRs 0544 to 0549, 0554 to 0559,
  [0570](../decisions/0570-white-water-is-a-film-and-a-cloud.md),
  [0573](../decisions/0573-wet-is-light-and-lies-where-the-water-was.md)). Every effect has a switch that a player
  finds ([ADR 0572](../decisions/0572-every-effect-has-a-switch-a-player-finds.md)). **Mind the size:** the package is
  3.8 GB, and the game refuses a `.gma` with more than 4 GiB (4.29 GB) of data; the renderer's file alone grew by
  171 MB. **Before you build the package:** the five archives of the part `sounds` are not in git; they have to lie
  under `out/inputs-alive/sounds` of the checkout or of the main checkout
  ([packages/sounds](../../packages/sounds/README.md)), and GitHub's package workflow cannot build the part until the
  user says whether they may be public. **Before it lands:** split the Model Hotloader's `active.lua`: packed it is
  62,195 bytes, over our own margin of 61,440 (the game sends 65,536 at most), and
  [`test_client_lua_size.py`](../../tools/tests/test_client_lua_size.py.md) is red until then. **Before it goes to the
  Workshop:** the user's word; a start on the dev and x86-64 branches, Defender's check, the whole gate; and their
  word on what guests of a server get and on EEER's own upload (its branch `alive/eeer` in the add-on's repository).
  **Written and not in it:** the cure for flat looks through distant waves (the fork's `claude/alive-water-flat`,
  `2d502b3a5`; tried on the bench only), the fade over the head's step at a take-over (`claude/alive-w-native-fade`;
  not as it is, it would twist somebody who runs), and sharing that reads a character's files beside the game's thread
  (lane twoplayers' report). **Evidence:** `out/alive` of the main checkout (state page, reports, reviews, pictures)
  and `out/lab` of the round's worktree `out/worktrees/alive` (sessions, films, probes). **Checks, package and the
  user's word:** the last package (0.0.0-dev.20261225080531, SHA-256 `d22b9b6acbdbb84f...`, renderer `bce3b2c59e36e35e...`)
  went into the user's game on 2026-12-25; one hidden start there at 3840x2160 with their settings and add-ons: no Lua
  error, a normal quit, frame rates as with the build before. The four stages were seen in the test copies only. The
  user's verdict was open at that handoff. Their subsequent comments and the verified field installation
  are recorded in the [Alive 5 follow-up](alive5-field-report.md).

- **2026-12-23 · Claude · The performance round "turbo"**, on `claude/turbo` (renderer: the fork's `claude/main-0162`,
  runtime patches 0154-0162): the user's request for more frames, no sudden stops and less memory with the same picture.
  Twelve parts, their numbers, what was dropped and what is not proven are in the [report](turbo-report.md); the
  decisions are ADRs 0513 to 0527 (0466 and 0467 for the local study it took over). **In short:** a character's vertices
  are made where they are drawn and travel beside the picture's work, a new character's textures are there before its
  first draw, the renderer's options are compiled into its shaders on NVIDIA cards, idle texture copies are packed, the
  night sky image is read before the evening needs it, and the package's Lua works when something changed. **Against the
  released package**, quiet: 12.6 -> 10.5 ms with the map alone at 3840x2160, 14.5 -> 11.3 with four characters, 10.9 ->
  6.9 on gm_csgoagency at 1920x1080; 2.4 GB less memory with four characters. **The user's word** on the picture: "same
  picture was not exact, small, very hard to notic difference is okay". **Checks:** old and new compared bit by bit
  wherever that was possible; reviews by agents that had not written the code (the package's commits up to `80182f969`,
  the renderer's lanes); the packaged `d3d9.dll` beside the released one in the review's averaged scene with ray
  reconstruction; 3,520 Python tests on the finished runtime and natives; sessions on two copies of the public build,
  one each on the dev branch and the x86-64 build, and beside the Lua of 137 of the user's add-ons, without an error of
  ours; Windows Defender on the package and its 2,536 unpacked files. **Not seen:** VR, AMD, Intel and 8 GB cards,
  mirrors and portals with the compiled options, a server with several players. **Evidence:** `out/lab` of the round's
  worktree. **The user's verdict** (2026-12-23): "Very good, I like it, you impressed me. Do what ever you need to do,
  Merge it to main and publish". So it landed on `main` as one commit, `30f0299ea`. Published as
  `0.0.0-dev.20261224061229+e2828c29`, content digest `2978a7e5`, the same as that of the package that was tested and
  measured; Steam's record: 3,463,453,887 bytes, updated 2026-12-24 06:13 UTC. Before the push, on that commit: 3,520
  Python tests, 64 CTests, a session on the dev branch (build 27327625) and Windows Defender on the archive and its
  2,536 unpacked files. **Next:** with the next runtime build the fork's `6317746b2` on `claude/main-0162-next` (a unit
  test's own fault). A character's pictures in strips are built and switched off (ADR 0517); corrected and compared with
  what the game loads they are on `claude/turbo-w-load-strips` and need a review and a session with real spawns. The
  light helpers of large maps that may rest are on `claude/turbo-lights` and the fork's `claude/turbo-lua-rt` (record
  0528).

- **2026-12-23 · Claude · The fifth upload since the review round**, one commit, `4d4b4bce3`: the user's four points in the entry
  below. Checks: 3,432 Python tests; the natives' `damage` test with 1,213 checks, each of its 55 rules broken once to see it
  fail; games on copies of the public build with the finished package (a dance with the feet setting and the height offset
  switched while it plays, holes and bursts on two characters and an NPC, the changed pages), one look each on the public and
  the dev build with no error in either console; Defender on the package and its 2,507 unpacked files. No loader source and no
  renderer changed. Published as `0.0.0-dev.20261223081657+8036c560`, content digest `a969af5d`; Steam's record: 3,462,095,311
  bytes, updated 2026-12-23 08:18 UTC.

- **2026-12-22 · Claude · The user's four points of the evening**, on `bullet-lining` and `feet-on-ground`, both in
  `int1222`:
  - The MMD player's dance light burned characters white who only stood in it
    ([ADR 0462](../decisions/0462-the-dance-light-minds-whoever-stands-in-it.md)).
  - Dances keep the feet on the ground, and **Height offset** works where the old pelvis slider did nothing
    ([ADR 0463](../decisions/0463-dances-keep-the-feet-on-the-ground.md), which holds its measurements and its game check).
  - Bullet holes, still off and unannounced: the character's own skin where a model has no body under its clothing, and a
    cut that goes as deep as the player sets and ends at the body
    ([ADR 0464](../decisions/0464-a-layer-beneath-holes-and-where-a-cut-ends.md), [report](issue41-beneath-report.md)).
  - **Recalculate normals for RTX** left the Model Hotloader's window for RTX Remix > Rendering > Model outlines, the place of
    the other settings of how imported models look under RTX.

  **Next:** the user's verdict on the holes. The player's standalone Workshop item has neither the light nor the feet. The
  Character Director is halted on the user's word of this day ("it is not ready to be delivered yet"): nothing of it is on
  `main`, and nothing is to be done on it until they say so. It was taken out of their game on 2026-12-23.

  **Inconclusive: the graphics card lost twice at a first start after the renderer had changed**, in the user's game on
  2026-12-22 08:50 and 2026-12-23 02:25 (`VK_ERROR_DEVICE_LOST`, the driver's `SKEDCHECK05_LOCAL_MEMORY_TOTAL_SIZE failed`).
  The machine was not quiet: another game had been open for hours at the second, test games of our own ran beside the first,
  and neither session had recorded it. So it says nothing about our renderer, and what an entry of 2026-12-23 here said of
  "the published one" is withdrawn. The user put the search on hold. Since then every session records whether the machine was
  quiet ([rule](../TESTING.md#a-crash-counts-only-on-a-quiet-machine)).

- **2026-12-22 · Claude · The fourth upload of the day**, one commit, `0793e706c`: the three entries below (video memory at
  camera cuts, a character's pictures before it, the render guard's look-up) and why evenings on gm_construct are clearer
  ([RESEARCH](../RESEARCH.md#the-whole-map-drawing-the-engines-areas-and-the-3d-skyboxs-room)). Checks: 3,404 Python tests, no
  loader source changed since the native tests of the second upload, one look each on copies of the public and the dev build
  with no error in either console, Defender on the package and its 2,506 unpacked files; the packaged renderer and the Model
  Hotloader's natives had their own test games before (the entries say which). Published as `0.0.0-dev.20261222145332+03156250`, content digest
  `f4ed204c`; Steam's record: 3,461,893,273 bytes, updated 2026-12-22 14:54 UTC.

- **2026-12-22 · Claude · Camera cuts no longer fill the video memory**, on `runtime-0153` from `int1222`
  ([ADR 0461](../decisions/0461-the-radiance-cache-stays-over-a-camera-cut.md)): runtime patch 0153 (`6665f3b57` on the
  fork's `claude/main-0153`), the packaged `d3d9.dll` built from it, its records, documents and gate test. What the
  entry below found: each cut gave NVIDIA's radiance cache a moved box, for which its library makes a new network and
  holds the old one. **Seen in a game**, on copies of the public build, the published renderer against this one: 60 cuts
  took 3,044 MB; with this one 77 cuts and a new map never held more than 101 MB, and gave it back. After a cut from far
  away into a dark room the first picture is dark where it glowed. The numbers are in the ADR. **Checks:** the packaged
  DLL is the one of the last two sessions. 147 gate tests of the runtime, `check_repo.py` and `inputs.py verify` pass.
  Of 94 tests that read documents and package inputs one fails in this worktree, `test_plain_and_xz_and_the_index`: it
  compares a path, and the worktree lies outside the main checkout. Of the fork's 121 unit tests 101 pass; the twenty
  others need the GPU and end with 0xC0000005 from the build folder, with the published renderer just the same. **Not
  seen:** VR's true stereo, where each eye has a cache of its own; a long session of a player; an 8 GB card. **Next:**
  the private branch's thirteen renderer patches move up by one number; tried, and only `docs/fork-touchpoints.md` needs
  both sides kept. A change of the resolution or of one of the cache's own options still holds the network before for as
  long as it had lived.

- **2026-12-22 · Claude · A character's textures loaded before it comes, and an instance that outlives a corner**, on
  `textures-for-main` from `int1222` ([ADR 0460](../decisions/0460-a-characters-pictures-come-before-it.md)): what ADR 0458
  left open, and two findings of a code review. `mmdhl/pictures.lua` is new; `server.lua`, `ui.lua` and `bodygroups.lua` ask
  it; `carrier.lua`, `instances.lua` and `native_render.lua` keep an instance out of sight; `source/loading-thread.patch`
  holds the natives' part, a race that 0458 had brought among it.
  **Seen in a game**, two starts on a copy of the public build. In the first, with the published natives, two characters came the old
  way and two the new way, one from the NPC tab, two in the library window, and two went round a corner 14 times: longest frame
  1,241 and 2,091 ms the old way, 329 and 323 the new way. In the second, with the natives of this branch, two characters loaded while the
  workers were replaced 948 times. No Lua error in either. The ADR has the numbers and what else ran on the computer.
  **Checks:** 47 of 47 native tests; the one for the race ends the program without the repair in 9 of 11 runs. Of 3,234 Python tests
  21 need a built `nlctl`, which this worktree does not have; the others pass or are skipped. `check_repo.py`, `inputs.py verify`.
  **Not seen:** a server with other players, a slow disk, an 8 GB computer, a package built and published from this commit.
  **Next:** characters of a save or a duplication and the player's own model, which still load everything in one call. Beside it, for
  the runtime: every camera cut costs 50.66 MB of video memory, because the radiance cache is configured anew
  ([RESEARCH](../RESEARCH.md#what-a-camera-cut-costs-in-video-memory-2026-12-22) names the place).

- **2026-12-22 · Claude · The render guard looks a drawing call's caller up once**, on `guard-for-main` from `int1222`
  ([ADR 0511](../decisions/0511-the-render-guard-looks-a-drawing-calls-caller-up-once.md)). Every textured rectangle and
  material binding of every menu and HUD named its caller's file and line to ask two things about the file; the answers are
  remembered now. What the guard refuses stays the same. **Measured offline** with the guard's benchmark, which has a new
  workload for it (`bench_render_guard.py --workload drawing`): the guard's own share of a frame with 1,000 such calls, 1.40
  to 0.33 ms for a menu and 1.91 to 0.45 ms for HUD icons, five runs a side and the same in the other order. No game was
  timed. **Checks:** `check_repo.py` and the 3,398 Python tests without a native build (44 skipped), the ones that need
  `nlctl` again with `int1222`'s; `hot_paths` fails with the guard as it was. One, `test_plain_and_xz_and_the_index`, fails
  in every worktree outside the main checkout's folder, as this branch's is, because it expects its scratch folder below
  the main checkout.
  The same look-up has run since the evening before in the game sessions of a local branch that is not merged, two of them
  beside 137 other Lua add-ons: no error of the guard, and its refusals still named file and line. This branch by itself has
  not been in a game. **Next:** goes out with `textures-for-main`.

- **2026-12-22 · Claude · Less work in the frame a character appears, and in every frame with one**, on `speed-for-main`
  from `int1222` ([ADR 0458](../decisions/0458-what-is-done-in-the-frame-a-character-appears.md)). One commit for each
  change, with its test: the check for textures of a single colour, the copies of face textures, the hotloader's entity
  adapters, its scene for hair and clothing, its physics level, a rig's and a description's text, the natives' part, and
  the names of eye whites. The four natives are built from these sources with `tools/ci/build_hotloader.ps1`.
  **Seen in a game**, one session with the published package and one with this branch's files in it, on a copy of the
  public build: an imported character for the first time, a second of the same model, a crate beside the hair hidden by
  `SetNoDraw` (noticed at the next tick) and one by a clear colour (after 7 ticks, at once before), the package's own
  dance on an NPC, no Lua error in either. **Timed** once each with two other games running: the two longest frames
  of a first appearance 1,566 and 1,215 ms before, 1,463 and 132 ms after. Nothing was timed on a quiet computer.
  **Checks:** 47 of 47 native tests, the Python modules that read the changed files, `check_repo.py`, `inputs.py verify`.
  The native test `secondary_async` has a limit in milliseconds and fails on a busy computer, 7 times of 9 without these
  changes and 6 of 9 with them. **Published** as the third upload of 2026-12-22, one commit, `9a38b534`: 3,387 Python
  tests, no loader or runtime source changed since the last round's native tests, one look each on copies of the public and
  the dev build (no error in either console), Defender on the package and its 2,505 unpacked files. Version
  `0.0.0-dev.20261222105709+0bd381d6`, content digest `3012bd24`; Steam's record: 3,461,860,070 bytes, updated 2026-12-22
  11:00 UTC. **Not seen:** a server with other players, a computer with 8 GB. **Next:** the stop that is left when a
  character first appears (the ADR says where to look), and a character who comes back round a corner, whose instance is
  destroyed as soon as she leaves the player's view and made again in one frame (32 to 40 ms): `textures-for-main`.

- **2026-12-22 · Claude · The second upload of the review round**, one commit, `1704dcf8`: the entries of issue 41 and of
  the midday sun below, the tests that hold on a busy computer (`flaky-tests`: limits that end a hang and judge nothing,
  [docs/TESTING.md](../TESTING.md#tests-on-a-busy-computer-and-in-a-checkout-with-a-long-path)), and the menu's texts: GMod's
  menu cannot read an empty file, and going back to Automatic had left one
  ([RESEARCH](../RESEARCH.md#gmods-main-menu-cannot-read-an-empty-file-2026-12-22-claude)). Checks: 64 of 64 CTests with every
  processor busy, 3,375 Python tests, a session with bullet holes on the finished package (22 of 22 holes back after off and
  on, nothing installed while off), one look each on copies of the public and the dev build with no menu error left (52
  before), Defender on the package and its unpacked files. Speed: the version before and this one at the same moment in two
  copies, twice, the copies exchanged, 150 s each with no other game: this one was the faster in both (0.78 and 0.91 of the
  other's median frame time), so nothing got slower; by how much it is faster so short a check cannot say. Published as
  `0.0.0-dev.20261222093114+86d4c0fb`, content digest `e10f13fc`; Steam's record: 3,461,842,545 bytes, updated 2026-12-22 09:34 UTC. Next, on the
  user's word: five loader fixes on `loader-steady-start`.

- **2026-12-22 · Claude · GitHub issue 41 merged: bullet holes in imported characters' clothing**, off and not announced
  until the user has tried them (`mmdhl_damage` 0): `issue41-plan` with `int1222` in it. The entries of 2026-12-21 and
  2026-12-20 on this issue below; its runtime patch is 0152 now, on 0151, with two findings of its reviewers in it. Both
  sides had changed the Model Hotloader's natives, so the four are built from the merged sources: 46 of 47 native tests
  (`character_import_worker` needs a script this copy does not hold), and the 114 Python modules that read what the merge
  changed (1,129 tests). The Lua and what it draws are as they were in the four launches of the review; the finished package
  had one launch of its own ([ADR 0453](../decisions/0453-bullet-holes-before-anyone-turns-them-on.md),
  [report](issue41-phase4-report.md#the-merge)). Next: the user's trial; then its defaults, a changelog line and the page.

- **2026-12-22 · Claude · gm_construct's midday sun**, on `noon-sun`: [noon-sun-report.md](noon-sun-report.md). With the
  Sun higher than 38 degrees no direct sunlight reached the ground, and a miniature city hung in the sky: the whole-map
  drawing took the sealed room of the map's 3D skybox with it. The RTX fixes' twenty-seventh native patch leaves that room
  out on every map that has one (`rtx_patch_hide_skybox_room`), in both builds of the module; run on the public build and
  the x86-64 copy, with five maps. It closes the open points of the reports on the map's own sky and on servers. Open: after
  a visit into the room Remix keeps its parts until the view passes over them, and the companion could use the runtime's own
  cover test for rain now ([ADR 0457](../decisions/0457-the-3d-skyboxs-room-stays-out-of-the-whole-map-drawing.md)).

- **2026-12-22 · Claude · The review round, merged and published** as one commit, `3586802d`, for the user's "Review and
  merge all items, and also review the repo's current state": the entries of 2026-12-21 below, the runtime at patch 0151
  ([ADR 0455](../decisions/0455-a-mods-files-name-no-other-computer.md), a rule that was attacked with 4 million spellings
  before it shipped; [ADR 0456](../decisions/0456-shaders-with-the-same-spir-v-stored-once.md), 101 MB less) and the agent
  skills. One commit, because its branches held renderer builds that were replaced before the end; the branch `int1222`
  keeps them. Checks: 64 of 64 CTests, 3,136 Python tests (the one that failed asked RTX Water's record for the fixes' own
  sources; corrected), nine of the fork's unit tests, one look each on copies of the public and the dev build at
  1920x1080, Defender on the package and its 2,492 unpacked files. Published as `0.0.0-dev.20261222074155+22d31617`, the
  checked package's content digest `b2d838aa`; Steam's record: 3,459,521,461 bytes, updated 2026-12-22 07:44 UTC. Its
  speed was not compared with the version before: other work kept the computer busy, and nothing new runs for every
  frame but the halos (0.04 ms at 3840x2160). Next: the noon sun on gm_construct (`noon-sun`), tests on a busy computer
  (`flaky-tests`), GitHub issue 41.

- **2026-12-21 · Claude · The security review's fixes**, on `security-fixes`:
  [security-fixes-report.md](security-fixes-report.md). Six findings of that day's review: what text a Remix option takes
  from Lua, native functions that held their module's state while Lua could run, choices about loader updates that cannot
  be read, Steam account ids in three documents, two smaller corrections. The same fault was looked for in every native of
  the package, found in the texture tracker, the debug module and the Model Hotloader, and fixed there. The fixes'
  twenty-sixth native patch, the debug module 0.2.3, the Hotloader's natives built from both changes of that day. The RTX
  client module was built again from the merged sources
  ([ADR 0454](../decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)).

- **2026-12-21 · Claude · Proton: the Model Hotloader's packed models (GitHub issues 33 and 48)**, on
  `proton-hotloader`: [proton-hotloader-report.md](proton-hotloader-report.md). Under Proton the game ended at the first
  map, because Wine has no Compression API. The Hotloader half of the branch `proton-compat` (ADR 0379), reviewed again:
  its decoder compared with Windows' own on 40 GiB of real files and under AddressSanitizer, two rules corrected, the
  four natives built from today's sources, a test that shows the runtime what Wine shows it. Windows unchanged. Not run
  under Proton that day, because the Linux machine was off: that is the open step. The players' documents say what
  Proton needs and lacks; a reply to issue 48 waits for the user to post it.

- **2026-12-21 · Claude · The documents against the code, and a short AGENTS.md**, on `review-docs`, for the user's
  "also review the repo's current state". A review found 29 statements that the code contradicted, in the README, the
  player README, the issue chooser and the documents beside this folder. All are corrected and were checked again while
  they were written; the one on Linux and Proton is the Proton task's.
  The README's list for a removal by hand has a test now
  ([test_readme_removal_list.py](../../tools/tests/test_readme_removal_list.py.md)). [AGENTS.md](../../AGENTS.md) holds
  the rules, a short status, the repo map, the commands and the glossary, 15 KB instead of 128 KB; what it said about
  past rounds is in [the roadmap](../ROADMAP.md) and in this file, and `tools/check_repo.py` refuses it past 15 KiB. The
  window for a game without its loader names both files and the missing one
  ([ADR 0459](../decisions/0459-the-leftovers-window-names-the-missing-loader-file.md)); it was not run in a game. Work
  that lay uncommitted in the main checkout since November landed too: the introduction above, the four Site 19 reports,
  [the facts on issue 28](../RESEARCH.md#stock-gmod-graphics-with-upscaling-and-frame-generation) and the entries of
  2026-12-10 and 2026-12-07 by Codex below.

- **2026-12-21 · Claude · FSR 3 frame generation, a lost GPU and a frozen game (GitHub issue 49)**:
  [issue49-fsr-frame-generation-report.md](issue49-fsr-frame-generation-report.md). An RTX 3060's crash, not reproduced
  on the RTX 5090 in 110 s at full load and 900 counted frames. On the way: a change of the resolution with the feature
  on hung or crashed the game every time, with the published runtime too. The runtime broke five rules of AMD's library
  and of Vulkan; patch 0149 keeps them. The hint that recommended the feature waits for a player's word
  ([ADR 0452](../decisions/0452-fsr-frame-generation-by-fidelityfxs-rules.md)).

- **2026-12-21 · Claude · Sun dogs and the other ice halos in the Enhanced sky**, on `ice-halos`, merged:
  [ice-halos-report.md](ice-halos-report.md) (the user's request of 2026-12-21: every ice halo of the
  Enhanced sky's cirrus from ray optics and ice's index, the light each path takes from a Monte Carlo tracer of
  hexagonal crystals with plates of several thicknesses, NUMOS's own ring off, the camera and mirrors and glass;
  runtime patch 0148 on 0147, the branch rebased onto `main` at `7682c1cd`; the shaders kept small after Slang's
  inlining had grown them by 23 MB; the editor's Halos and sun dogs row in six languages; PoC launches with the halos
  on and off at seven light heights, the Moon, Partly cloudy, a thick sheet and the lake, and a 4K cost run;
  [ADR 0446](../decisions/0446-ice-halos-in-the-enhanced-sky.md)).
- **2026-12-21 · Claude · R2, the classic install's last 15 options**, on `r2-parity`, merged:
  [r2-parity-report.md](r2-parity-report.md) (neither the runtime of 0001-0145 and 0147 nor the classic install's own
  `d3d9.dll` of October declares any of them: 14 from the RTX fixes' stock `dxvk.conf`, written for NVIDIA's older auto
  exposure, local tonemapper, ACES finish and bloom, one a nightly's sky-occluder category; none mapped or brought back,
  the layer leaves them out, and `build_runtime.ps1` checks every layer key against the runtime's declarations before
  compiling; three PoC launches, the published package, the same with the 15 keys at extreme values and the branch's,
  with the same 159 effective values; what bringing the old auto exposure, local tonemapper or occluder category back
  would cost, for the user to choose; R2 closed with its first measure, the pool rooms like the classic install, not
  reached and not measured again; the review's corrections;
  [ADR 0447](../decisions/0447-classic-options-no-runtime-reads.md)).
- **2026-12-21 · Claude · Old API clients' material extensions read at their own size**, on `old-client-materials`:
  [old-client-materials-report.md](old-client-materials-report.md). The upstream merge of 2026-12-17 read 32 bytes past
  the opaque and translucent material extensions of every API client of the package, all 0.1000.1. Runtime patch 0147
  reads them through copies of the client's own bytes. The report covers the fork's unit test with clients at an
  unreadable page, a gate test that fails when a later patch drops the copies, and game runs on runtimes 0145 and 0147
  in the copies of the public and dev builds. `av_check.py` now scans by full path
  ([ADR 0445](../decisions/0445-old-api-clients-material-extensions-read-at-their-own-size.md)). Pushed as `d95d4bf2`
  and published as `0.0.0-dev.20261221093513+887befa9`, the checked package's content digest; Steam's record:
  3,553,795,309 bytes, updated 2026-12-21 09:36 UTC.
- **2026-12-21 · Claude · The standalone Advanced MMD Animation Player: today's fixes and your own music from a
  folder**, on `mmd-music-folder` (the package, merged) and the standalone repository's branch
  `player-sync-music-import-1221`: [mmd-standalone-music-report.md](mmd-standalone-music-report.md) (the round of
  2026-12-20 brought to the standalone item; GMod's file functions measured; the music folder, copies and in-place
  files, a dance that switches at once, the copy a playing channel held; one `cl_music.lua` for both copies; seven PoC
  runs without RTX and one on the dev copy; then the review before the merge: file names on PCs without Windows' UTF-8
  option, what may be deleted, the window after a closed file dialog, a choice after the song has ended, each with a
  test that fails without its fix, none of it run in the game yet;
  [ADR 0449](../decisions/0449-a-players-music-from-the-music-folder.md)). The standalone item's upload, of the code
  before the review, is in the report.
- **2026-12-21 · Claude · GitHub issue 41, the review before the merge**, on `issue41-plan`:
  [issue41-phase4-report.md](issue41-phase4-report.md#the-review-before-the-merge) (five reviewers' findings on the
  feature's Lua and natives, each checked, those that hold fixed: no setting archived, nothing installed while off, older hits found by
  their word without a pose, logs sent as they are missing, queues with an end, a hole's cost bounded on parts that repeat
  their texture, the default rule read off a library of 757 characters; 114 Lua and 60 native mutations; four PoC runs;
  [ADR 0453](../decisions/0453-bullet-holes-before-anyone-turns-them-on.md), Accepted, with 0443, 0444, 0448, 0450 and
  0451). Off and not announced.
- **2026-12-21 · Claude · GitHub issue 41, phase 4: bullet holes for players who see a character later, corpses,
  duplicates and saves**, on `issue41-plan`: [issue41-phase4-report.md](issue41-phase4-report.md) (the
  server's hit log, the client's request on each new instance and its replay a few hits a frame, serials beside seeds,
  corpses and players' ragdolls, the entity modifier for copies and saves, Show holes off clearing; LuaJIT scenarios
  with five mutations; two PoC runs: a copy, a character out of sight and back, an NPC and its client-side and kept
  corpses, a `gmsave` round trip, holes off and on, frame time during a replay; phase 3's record renumbered 0448, as
  `main` has its own 0445; then the user's "Yes, build it": a hit painted later is traced in the pose it was made in, as
  a replay on a body that had moved missed cloth, 3 of 6 after a save of a corpse, and goes by the word of the game that
  painted it first; a crash after a clear and a shot fixed; an independent review's twelve findings fixed;
  [ADR 0450](../decisions/0450-bullet-holes-for-later-players-corpses-and-copies.md),
  [ADR 0451](../decisions/0451-a-hit-painted-later-is-traced-in-the-pose-it-was-made-in.md)). Off and not
  announced.
- **2026-12-21 · Claude · GitHub issue 41, phase 3: bullet holes from the game's hits**, on `issue41-plan`:
  [issue41-phase3-report.md](issue41-phase3-report.md) (the server's bullets, fallback and explosions on carriers sent as
  points on their bones, each client painting them on its own pose, the settings in a Bullet holes sub-tab and the seven
  catalogs, the right-click clear and a character's own parts, the hole limit's repaint, the standalone add-on leaving
  carriers alone; LuaJIT scenarios and 221 C++ checks; PoC launches with real bullets, a shotgun shell and an explosion,
  the switch off and on, the limit, the clear, the windows; [ADR 0448](../decisions/0448-bullet-holes-from-the-games-hits.md)).
  Off and not announced.
- **2026-12-21 · Claude · GitHub issue 41, phase 2: bullet holes painted by the Model Hotloader's natives**, on
  `issue41-plan`: [issue41-phase2-report.md](issue41-phase2-report.md) (the hit search on posed chunks, the
  per-texel brush with UV gutters filled, damaged triangles drawn in a second pass with the part's mask set on the
  render thread, test commands behind `mmdhl_damage_test`; 205 C++ checks; five PoC launches with the character the
  add-on comes with: holes with her PBR kept, every masked draw bound under queued rendering, a second copy untouched,
  holes that follow a fall and a clear that releases every slot, the cost per shot and per frame;
  [ADR 0444](../decisions/0444-bullet-holes-painted-by-the-hotloaders-natives.md)). Off and not announced.
- **2026-12-20 · Claude · GitHub issue 41, phase 1: a damage mask per draw in the runtime**, on
  `issue41-plan`: [issue41-phase1-report.md](issue41-phase1-report.md) (the risk checked first: a Model Hotloader part's D3D9
  draw happens inside `IMesh::Draw` on the thread that runs its job, so a mask set right before it reaches it; runtime
  patch 0152's (0146 then) `rtxmask_*` exports, draw state, surface data and shaders; four PoC launches with a test module: holes
  with smooth, alpha-tested edges and the PBR kept around them, an unmasked neighbour at the noise floor, queued
  rendering, a later rectangle, a cleared and a destroyed mask, light through the holes, an alpha-tested fence, the
  frame time; [ADR 0443](../decisions/0443-a-damage-mask-per-draw-in-the-runtime.md)), after the plan
  [issue41-hotloader-damage-plan.md](issue41-hotloader-damage-plan.md) (2026-12-20: why the bullet damage add-on fails on
  Hotloader characters, the user's decisions, the design and its four phases).
- **2026-12-20 · Claude · The Enhanced sky's zenith starburst in reflections, and a lens flare**, on
  `claude/vibrant-wing-ab3375`, merged as one commit on the user's "Approved, merge and publish":
  [zenith-starburst-report.md](zenith-starburst-report.md) (NUMOS's reflection cloud dome, whose texels beside the
  poles the B-spline reader drew as streaks toward the zenith; runtime patch 0144's copy of the dome with its polar rows
  blurred around their rings; three PoC launches with the filter switched inside each, the streaks 1-8 degrees from the
  zenith 2.6-10 times fewer; the PoC copy's saved Standard sky; [ADR 0441](../decisions/0441-no-starburst-at-the-zenith-in-reflections.md);
  and the user's lens flare: runtime patch 0145, one pass that reads how much of the sun shows from the image, the RTX
  Remix tab's Lens flare row, a PoC launch on and off; [ADR 0442](../decisions/0442-a-lens-flare-from-the-sun.md)).
  Before the push: the Release gate, the Python tests again on the squash, Defender on the package and its unpacked
  files, and the lens flare probe in the copies of the dev and x86-64 builds. Pushed as `82a2a54d` and published as
  `0.0.0-dev.20261221044831+b44e1046`, the checked package's content digest; Steam's record: 3,553,794,797 bytes,
  updated 2026-12-21 04:49 UTC.
- **2026-12-20 · Claude · GitHub issue 46's follow-up, the sky from under RTX Water**, on `water-underwater`:
  [issue46-underwater-report.md](issue46-underwater-report.md) (the runtime's camera starting in air and the surface
  that led into the water from below; RTX Water's native Version 5, held back by the R16 pin, carried onto the
  package's core as a fifth patch, both module builds; three launches in the copy of the public build with the
  setting on and off; the far view under water, the Enhanced sky's zenith starburst found on the way;
  [ADR 0440](../decisions/0440-rtx-waters-camera-starts-in-the-water-under-the-surface.md)). A draft reply to the
  reporter is in the report; it is posted only on the user's word. Before the push: the Release gate, Defender on the
  package and its unpacked files, and the probe in the copies of the dev and x86-64 builds. Pushed as `80efe084` and
  published as `0.0.0-dev.20261220220537+1c2f8766`, the checked package's content digest; Steam's record: 3,553,745,700
  bytes, updated 2026-12-20 22:06 UTC.
- **2026-12-20 · Claude · The round of the user's report of 2026-12-20, merged on `integrate-2026-12-20`**: the lead's
  render guard and three Opus workers' branches, each reviewed, merged with the shared docs kept whole, then the
  Release gate on the merge. [ui-guard-report.md](ui-guard-report.md) (the user's flat, white game: the Advanced MMD
  Animation Player's tag, `gui/corner8` on the runtime's UI list and the 3D skybox pass; runtime patch 0143, the
  skybox pass left without add-ons' 2D, the composite at `PreDrawHUD`; [ADR 0431](../decisions/0431-ui-drawn-in-the-3d-scene-keeps-path-tracing.md)),
  [hotloader-fingers-47-report.md](hotloader-fingers-47-report.md) (relaxed fingers wiped by a server's first bone
  change, the experimental fingers on a hidden tab, GitHub issue 47; ADRs 0436-0438),
  [mmd-player-sync-report.md](mmd-player-sync-report.md) (music back in step after a lag, a player's own music, Play
  From Frame, the tags on the screen; ADRs 0433-0435) and [issue43-mwbase-report.md](issue43-mwbase-report.md) (MW
  Base's stencil sights, a window through the lens; ADR 0439). Draft replies to the reporters of issues 43 and 47 are
  in their reports; they are posted only on the user's word. Before the push: the Release gate on the merge (64 CTest tests,
  3,036 Python tests), the package `0.0.0-dev.20261220154142+fee6ca27` and its 2,462 unpacked files clean in Windows
  Defender, and one RTX start of it on the dev build 27327625's copy with the guard's probe (gm_construct with its own
  3D skybox: the map loaded, a normal quit, no Lua error, the guard's nine steps as on the public build; the loader
  installed and uninstalled, 2,861 files verified against the copy's manifests). Pushed as `36b7a061` and published
  as `0.0.0-dev.20261220155841+49381c27`, the same content digest as the checked package; Steam's record: 3,553,733,669
  bytes, updated 2026-12-20 16:00 UTC.
- **2026-12-19 · Claude · RTX Water's grey noise over the water, a guard**, GitHub issue 46 (RTX 5070 Ti) and the user's question after its investigation: [issue46-water-guard-report.md](issue46-water-guard-report.md), [ADR 0429](../decisions/0429-rtx-water-keeps-the-maps-water-faces-undrawn.md). RTX Water hid the map's own water faces only by asking Remix to hide a tag's hash, which the runtime keeps in its user layer, could refuse unseen, or miss on a tag loaded from another copy; the faces now also get `MATERIAL_VAR_NO_DRAW` while RTX Water draws the water (PoC g1: the published RTX Water shows the issue's picture once the category is removed, this one stays clear), refused categories are tried again, and a self-check reads each tag file against its CRC-32 in `cl_data.lua` and names other copies (PoC g3: an old copy of the hide tag alone gives the issue's picture with the category intact). Also, at the user's request during the work, RTX Water is calm by default (ADR 0430). Package only.
- **2026-12-19 · Claude · A flat grey picture on AMD Radeon cards**, GitHub issue 45 (RX 7900 XT): [issue45-amd-grey-report.md](issue45-amd-grey-report.md), [ADR 0428](../decisions/0428-shader-bindings-match-their-layout-on-amd.md). Without DLSS the runtime runs TAA-U and the fork's RCAS sharpening pass, whose shader declared a combined `Sampler2D` where its layout has a `TEXTURE2D` and a `SAMPLER`: NVIDIA's driver built it, AMD's refused it, and the post effects after it read an image nothing had drawn. Reproduced on this machine's integrated Radeon (`VK_LOADER_DRIVERS_DISABLE=nv*`); runtime patch 0142 declares a texture and a sampler, `tools/runtime_shader_bindings.py` checks every managed shader against its layout in each runtime build (716 declarations, no other mismatch). The issue's only comment is a malware lure, reported to the user. A reply for the reporter is drafted; posting is the user's.
- **2026-12-18 · Claude · Texture detail merged: the raise and RTX Water's tags**, the user's "Merge and publish"
  in the gmod-turbo validation session, which had started both side sessions for a player's gm_poolrooms report:
  the Texture detail raise (ADR 0425, `claude/goofy-jang-634107`, merged) and RTX Water's tag textures (ADR 0426,
  0423 on `claude/practical-torvalds-c34449`, squashed), combined on `integrate-texture-detail` from `6d7609b8`.
  Before the push: the Release gate (64 CTest tests, 2,963 Python tests), the package
  `0.0.0-dev.20261218221128+7c8918e5` (2,459 files) and its 2,461 unpacked files clean in Windows Defender, and one
  RTX start each with `+mat_picmip 1` on the dev build 27327625's copy (the loader installed and uninstalled, 2,861
  files verified against its manifests) and the PoC (public build 27128702): the menu raised Texture detail from
  Medium, gm_construct's 204 base textures loaded whole, a normal quit, no Lua error, and the shared video settings
  key the same before and after.
- **2026-12-18 · Claude · RTX Water's grey, noisy water at a lower Texture Detail**, a player's report relayed by the
  user (gm_poolrooms): [poolrooms-water-report.md](poolrooms-water-report.md),
  [ADR 0426](../decisions/0426-tag-textures-keep-their-hash-at-every-texture-detail.md). Reproduced in the
  PoC at Texture Detail Medium: the game halves RTX Water's tag textures, Remix loses their hashes, and the map's own
  water faces draw as grey noise over the water; no package change caused it. The 30 tags of RTX Water and the
  Poolrooms remaster carry `TEXTUREFLAGS_NOLOD` (hashes unchanged, a new test); clear at Medium and Low after. Also
  found: runtime patch 0140 reads an old API client's material past its end (no visible effect found; a follow-up).
  A draft reply to the player is in the report. Merged and published 2026-12-18 (numbered 0423 on its branch).
- **2026-12-18 · Claude · Texture detail raised to High for an RTX session**, the coordinating session's brief after the
  gm_poolrooms water report and the user's answer "Only when below High":
  [texture-detail-warning-report.md](texture-detail-warning-report.md). GMod's own Problems window has no check for
  `mat_picmip`, and ADR 0335's eight left-out warnings hide nothing about it; the menu realm may set `mat_picmip` (its
  refused commands leave it out, client Lua's do not) and the game saves it only on `mat_savechanges`, so the
  companion's menu script raises it for the session and the RTX Remix tab says so; a failed raise or the player's own
  lower level is warned about there, counted on the warning sign with its own Dismiss. The map's textures measured whole
  after the raise and half without it; checked in the copies of the x86-64, public and dev builds; ADR 0425, merged and
  published 2026-12-18.
- **2026-12-18 · Claude · ReShade in RTX sessions on the main branch**, GitHub issue 42 and the user's "Package now,
  loader later": [issue42-reshade-report.md](issue42-reshade-report.md). Released loaders read the game's ReShade only
  in `bin\win64`; on the main branches ReShade's setup puts it beside `gmod_win64.exe`. The engine guard makes RTX
  sessions' settings from it with the loader's own code (`nl::reshade::prepare` with the game folder), and every
  released loader enables ReShade from the next start; the loader's own fix waits for the next loader release.
  ADR 0424, package only.
- **2026-12-18 · Claude · RTX on Windows 10 again**, players' reports after the uploads of 2026-12-17 and
  2026-12-18 relayed by the user: [rtxio-win10-report.md](rtxio-win10-report.md). The runtime merge's RTX IO
  0.6.39557084 `rtxio.dll` imports Windows 11's I/O ring functions and `d3d9.dll` links it, so Windows 10 refused
  the runtime (error 127) and the loader started without RTX. RTX IO 7's library beside the runtime,
  `tools/windows_imports.py` and the package build's refusal of native files with Windows 11-only imports,
  `package.yml` keeping the packaged `rtxio.dll`; ADR 0423.
- **2026-12-17 · Claude · Bookmarked: the Model Hotloader in starts without RTX**, the user's report of 2026-12-17
  relayed by the coordinating session, and their "Bookmark this for now, no build":
  [hotloader-without-rtx-report.md](hotloader-without-rtx-report.md). Five PoC starts: with RTX off the loader hides
  the Hotloader's folder (ADR 0013) and it is gone without a word; the user's stand-alone item runs there on the
  package's natives with a "needs attention" notice; without the loader it stands down (ADR 0395) and its deployed
  copy keeps the stand-alone from running. Options A (a loader change), B (package only, the modules find their runtime
  themselves, against ADR 0206's off switches) and C, with what a build of each needs; nothing built.
- **2026-12-17 · Claude · Four more branches merged**, the user's list after the second round of side sessions: the
  runtime merged with NVIDIA's dxvk-remix `main` of 2026-12-17 (ADR 0420,
  [upstream-1217-report.md](upstream-1217-report.md); NVIDIA's texture budget by GPU memory kept
  at its default, the user's choice after first asking to double it), the package indexes without local paths, the
  RTX joiners' client Lua size limit (ADR 0418) and physical fingers P1 (ADR 0419, first numbered 0418, shipped off),
  combined on `integrate-2026-12-17b` from `71835bf7`; the runtime part's 54 local paths written as placeholders with
  `inputs.py origins --fix`. Before the push: the Release gate (64 CTest tests, 2,946 Python tests), the package
  `0.0.0-dev.20261217235906+b6db1972` (2,459 files) and its unpacked files clean in Windows Defender, and one RTX start
  each with loader 1.1.0 on the copies of the public build, the dev build 27327625 and the PoC: the map loaded, a
  normal quit, no Lua error, the earlier speed-ups in place, the map lights' 137 lights on the dev copy and the PoC,
  and the new runtime's texture budget, 8.42 GB on the 32 GB card where the old runtime's was 15.74 GB.
- **2026-12-17 · Claude · Built P1: physical fingers for Model Hotloader ragdolls**, the user's "Start P1 here" on the
  plan below: [physical-fingers-report.md](physical-fingers-report.md), [ADR 0419](../decisions/0419-physical-fingers-for-hotloader-ragdolls.md).
  Off by default and not announced until the user's verdict: the fingers of the nearest ragdolls simulated on each
  client in the Hotloader's natives (XPBD chains, the measured passive moments, gravity at each joint), resting on the
  map, entities, other characters and the ragdoll's own body, pushing nothing; a palm-sized hand at spawn; posed hands
  held. Six PoC runs: the first found a 2.7 fps cost beside dense meshes, fingers that never rested under gravity and
  a test that moved nothing on the client; later ones a thumb the palm box shook and hands that never slept; each
  fixed and measured again (a pile of five ragdolls 44-62 fps with the fingers, 82-89 without, by how tangled it lies). Branch `claude/physical-fingers-plan-ae98ae`,
  merged into `main` on 2026-12-17 at the user's word (ADR 0419, first numbered 0418).
- **2026-12-17 · Claude · A player with RTX who joins a game hosted with RTX**, the coordinating session's brief after
  the join without RTX: [join-with-rtx-report.md](join-with-rtx-report.md). With the same package version the joiner
  runs its own copies and loses nothing; when the two versions differ and the host refuses client Lua (GMod's
  default), the server cannot send the package's four client files over 64 KB compressed and the joiner lost the
  ones that changed (the Advanced MMD Animation Player broke, the companion showed English). ADR 0418:
  every client Lua file under the limit, checked by a test; translations one language a file, the damage file cut in
  two, the companion's translations also in parts. Checked in two RTX games before and after; merged into `main` on 2026-12-17 at the user's word.
- **2026-12-17 · Claude · Four branches merged**, the user's "Validate and Merge the passed branches to main" and
  their list: gmod-turbo's speed-ups (ADRs 0403-0406; the disconnect decision renumbered from 0402, the engine guard's
  modules rebuilt for it), the stacked ragdolls (ADR 0416), the join notice and the physical fingers plan, combined on
  `integrate-2026-12-17` from `4f261975`. Before the push: the Release gate, Windows Defender on the package and its
  2,426 unpacked files, and an RTX start of the package with loader 1.1.0 on the copies of the public and dev builds and
  the PoC, each with the four changes in place. The dev copy (build of 2026-12-02) printed a Lua error from the RTX
  fixes' map lights, `util.TraceHull` returning nil at `cl_remix_api_map_lights.lua:846`; the published package prints
  it there too and the public copy does not ([the merge](gmod-turbo-validation-report.md#merged-2026-12-17)).
- **2026-12-17 · Claude · gmod-turbo's optimizations validated**, the user's request of 2026-12-17 to continue the
  bookmarked review, decide what is safe to take and measure it: [gmod-turbo-validation-report.md](gmod-turbo-validation-report.md).
  v6.2 and v6.3 read (the public build now supported, its own note that public `FindFile` is indexed); every candidate
  checked in the public, dev and x86-64 binaries and measured under RTX in the copies of the public and dev builds and
  the PoC. Leaving a game with a stalled `sound.PlayURL`: 25.6 s to 0.85 s with a prototype that hands the engine's
  `Cancel` to a thread of its own (safe only because the engine bumps the Lua state id before closing it, which
  gmod-turbo's comment gets wrong); spawn icons paced: worst frame 152-178 ms to 48-64 ms; LuaJIT's trace limits:
  p99 25-28 ms to 8.5 ms with 1,500 hot functions a frame (synthetic); WAL: a write 0.3 ms to 0.009 ms (the user
  decides). Not taken: `FindFile` (x86-64 only), cache writes (0.15 s), `CreateTransitionOps` (40-80 ms), LZMA level
  (nothing compressed), the GC drain (worse p99). The user chose all four: built on the branch as ADRs 0403-0406
  (the engine guard's threaded cancel, the companion's spawn icons, trace limits and WAL), merged into `main` on 2026-12-17 at the user's word.
- **2026-12-17 · Claude · Stacked ragdolls that kicked each other awake**, the user's report of 2026-12-17 (two
  stacked ragdolls with the Dynamic Ragdoll Collision Joint twitched every 1-3 s and never came to rest):
  [realistic-ragdoll-report.md](realistic-ragdoll-report.md#stacked-ragdolls-that-kicked-each-other-awake). The joint's
  freeze put one ragdoll to sleep while the other lay awake against it, and the engine undid that with a kick to both;
  ragdolls that touch are now put to sleep together (ADR 0416, package only). Merged into `main` on 2026-12-17 at the
  user's word.
- **2026-12-17 · Claude · A player without RTX who joins a game hosted with RTX**, the GMod MCP session's brief after
  its two-copy check showed the joining client the Model Hotloader's notice as a raw key:
  [join-without-rtx-report.md](join-without-rtx-report.md). Not with the current package: the whole package stands
  down on such a client since ADR 0395, checked with a second copy of the game joining the PoC. The same player still
  got Garry's Mod's "The addon "nativeloader" is creating errors": the companion's leftovers window included its 1.2 MB
  translations at load, which the host sends without their content; it reads them only for its window now. The four
  largest client Lua files never reach a joining player; whether that matters for players with RTX is left open. Merged into `main` on 2026-12-17 at the user's word.
- **2026-12-17 · Claude · Planned: physical fingers and toes for imported characters**, the user's request to plan an
  enhancement of the Dynamic Ragdoll Collision Joint by discussion: [physical-fingers-plan.md](physical-fingers-plan.md).
  Five rounds of questions: fingers that react to everything drawn (the map, props' meshes, other characters, the
  character's own body) but push nothing, simulated on each client by dynamic one-way chains in a new subsystem of the
  Hotloader's natives; a palm hull and a drawn hand lifted out of meshes; posed hands as held targets; toes Off, One or
  Five by hand per model and per character. An offline survey of the field library's rigs (fingers, toes, socks and
  shoes, the hand's paddle hull) and the literature behind the passive model. Nothing built. The plan merged into `main` on 2026-12-17 (docs only).
- **2026-12-16 · Claude · A GMod MCP server for agents, milestone 1**, the user's request of 2026-12-16 relayed by
  the coordinating session, and the user's answers to the design questions: [gmod-mcp-report.md](gmod-mcp-report.md).
  `tools/gmod_mcp` and `.mcp.json`: 23 tools over stdio (standard library), one host per game on a hidden desktop
  reusing `poc_session.py`, test copies only, every change through a route the player has with refusals reported,
  NPC reaction rules in the game, live Lua and binary add-ons; 102 unit tests; the scripted session in the PoC in
  single-player, as a listen-server host, without RTX and with a second copy joining (ADR 0402). Merged into `main`
  on 2026-12-17 at the user's word, with chat and client modules on another server no longer refused.
- **2026-12-16 · Claude · Props under RTX: where the CPU went**, the coordinating session's brief after the user's
  Frutiger Aero remaster: [props-cpu-report.md](props-cpu-report.md). gm_frutiger_aero's 3,738 static props held the
  frame at 5-6 fps with the GPU a quarter busy. Profiled by thread and function in the PoC: the runtime hashed every
  draw's unchanged geometry again each frame, and a console start skinned every prop on the CPU. Runtime patch 0139
  (geometry hashes kept for unchanged static draws) and the fixes' twenty-fifth native patch, `rigid-hardware`
  (one-bone models on the hardware path): 198 to 72 ms a frame in a console start, 109-117 to 36-42 ms in a menu
  start, the same hashes and pictures. ADR 0401; merged and published on 2026-12-16.
- **2026-12-16 · Claude · Bookmarked: gmod-turbo's engine fixes**, the user's request of 2026-12-14 to review
  Facepunch's garrysmod-requests issue 3482, and their "Bookmark this, we continue to check this in the future":
  [gmod-turbo-review.md](gmod-turbo-review.md). Five candidates with what to measure first and where each would
  go, what we already have, what would break path tracing; nothing built.
- **2026-12-16 · Claude · Meshes of 32,768 vertices or more under RTX**, the coordinating session's brief after the
  user's Frutiger Aero remaster: [big-meshes-report.md](big-meshes-report.md). Source's software draw refuses such a
  group, and ADR 0053's hardware draw refused every one-bone (`$staticprop`) group: gm_frutiger_aero's globe,
  escalators and sculpture's arms never reached Remix; its fish schools (several bones) were drawn. The fixes'
  twenty-fourth native patch, `rigid-groups`, draws a one-bone model's oversized group without a certificate
  (ADR 0400); before and after in the PoC, both engine lines in a game, a same-session switch in a diagnostic
  build, a QA tool for a model's big groups. Merged and published on 2026-12-16; the remaster's own copies of those
  meshes should go.
- **2026-12-14 · Claude · The eye-white settings on a page of their own**, the user's QoL comment relayed by the
  coordinating session: [eye-white-page-report.md](eye-white-page-report.md). RTX Remix > Rendering > Eye whites holds
  Steady eye whites for imported characters, Eye-white brightness and Choose eye-white materials, which were in Model
  outlines; Model outlines keeps its four other settings; settings, defaults and saved choices unchanged. The guide's
  texts and picture follow, translated into the six languages; a harness scenario checks both pages; checked in the
  PoC at 1920x1080, at 3840x2160 with GUI Scaler and in French and Japanese. Merged into `main` (`0d76e776`) and published on 2026-12-14.
- **2026-12-13 · Claude · A start without RTX, RTX Water on a map of sea, and water that looks like water**, the
  user's report of 2026-12-13 relayed by the coordinating session: [rtx-off-water-report.md](rtx-off-water-report.md).
  With an off switch every autorun of the package returns and its classes are not registered (ADR 0395; the map
  skill's add-ons get the gate, Thermae RTX's two lines are in the coordinating session's notes); RTX Water's native
  core takes gm_thermae's whole sea, fourth native patch, both engine lines (ADR 0396); the wave layers at water's
  speeds and Clear spring as clear as pure water (ADR 0397, the user's "Keep the look" after the before and
  after screenshots). Merged into `main` on 2026-12-13 by the coordinating session.
- **2026-12-13 · Claude · Loader 1.1.0 released and delivered**, the user's "Merge all commits and publish a
  workshop update and loader release": [loader-update-report.md](loader-update-report.md#the-release-2026-12-13). Both branches merged, the
  merged package checked in a game in both layouts, the first upload; the release's update record would have known
  no release (ADR 0398, fixed before the tag); v1.1.0 released, every file clean in Windows Defender, started from
  its own files on both branches, marked latest; the package delivers it, and the released 1.0.5 updated itself to
  1.1.0 in a game on both branches.
- **2026-12-12 · Claude · Loader updates install by default**, the user's request of 2026-12-12 and their choice
  "Automatic for everyone now": [auto-loader-update-report.md](auto-loader-update-report.md). The RTX client module
  records the consent the loader's own window records on Install, with the loader's own update code compiled in
  consent-only form for loaders 1.0.4, 1.0.5 and 1.1.0; the companion's notice says so with a few lines on what is new,
  Don't install and a choice of automatic installs (ADR 0394). Merged into `main` on 2026-12-13;
  package only; tested in the loader's update harness on both routes and, before the release, in a game.
- **2026-12-12 · Claude · The next loader update, prepared as loader 1.1.0**, the user's request of 2026-12-12:
  [loader-update-report.md](loader-update-report.md). The four bookmarked loader changes gathered (the diagnostics
  label, the bundle README's graphics cards, the 4 MiB manifest, Proton's loader side), packages in the vanilla layout
  read beside the old one with nothing unpacked at the switch (ADR 0391, built by an Opus subagent and reviewed), and an
  account switch that costs what changed (ADR 0392: with 4 GiB of packs per account, 51-56 s, 16 GB read and 4.1 GB
  written per switch down to 2.5 s, 4.5 MB and 7.5 MB); branch `loader-update` (`out/worktrees/lu`), with `main`
  merged in and pushed on 2026-12-12, GitHub's `build.yml` passing (run 49072915753 on `a4eed551`, after two of
  `main`'s tests were fixed for the runner); merged into `main` as `6db94f57` at the user's word and published as
  `0.0.0-dev.20261213062537+0e9f00e1`; no tag or release yet.
- **2026-12-12 · Claude · A guard against a second weapon floating in first person**, GitHub issues 39 and 40, the
  user's "Address issues #40 and #39 first" and, after the reports could not be reproduced, "No, ship the guard":
  [issue40-weapon-copy-report.md](issue40-weapon-copy-report.md). The floating model is where the RTX fixes' weapon copy
  is drawn; a copy of the public build with the published package showed nothing in nine runs (two maps, two player
  models, cheats off before the map as a menu start, Hardware Skinning, a listen server, shots right after a switch); the package's Remix layer now
  counts the player's copies as the player's at any distance (ADR 0393). Branch `issue40` (`out/worktrees/i40`), pushed
  as `5f01a0b0` after the Release gate; uploaded `0.0.0-dev.20261212235649+055c3e7f` (item 3829070317), the package the
  game run played (digest `45104cb7`). What to ask the reporters is in the report.
- **2026-12-11 · Claude · NikNaks out of the RTX package**, the user's request of 2026-12-11 relayed from a side chat
  and their amendment under NikNaks' licence: [niknaks-unbundle-report.md](niknaks-unbundle-report.md). Stage one
  (ADR 0389): the bundled NikNaks 0.73 removed and kept out of later packages, the fallback's table made safe for a
  NikNaks loaded after it; four starts in a copy of the public build (the loader removes the deployed copy, the fixes
  run on their reader, NikNaks 0.98 used when present, 0.98 takes over a forced reader), published. Stage two (ADR
  0390): the fixes' own map interface, `RTXMap`, from NikNaks' public methods or the fixes' reader, the thirteen files
  that read the map converted by three subagents and reviewed, both sources compared in game on four maps, the x86-64
  build and a listen server that blocks client Lua; branch `rtx-map-interface` (`out/worktrees/s2`). Pushed as
  `c015ae92` after the Release gate (its one failure, `nl_loader_update_bin`'s timing case `race`, passed three times
  alone); uploaded `0.0.0-dev.20261212015059+4ae98331` (item 3829070317), byte for byte the package the game sessions
  ran (digest `aa71cc0c`).
- **2026-12-11 · Claude · The branches of 2026-12-08 to 2026-12-11 merged**, the user's "There are a few branches we
  worked on, please merge everything that does not require a loader update, and bookmark everything else that
  does": the QoL round of 2026-12-10 (ADRs 0380-0385), ARC9 gun screens (ADR 0386), ARC9 camos (ADR 0387), the
  map read without NikNaks (ADR 0388) and the content-pack check's rule for Remix layers USD cannot read, each
  picked onto `origin/main` `c0ce28c0` on the branch `integrate-2026-12-11` (`out/worktrees/i11`): the shared docs
  kept from both sides, `packages/fixes/files.json` merged entry by entry, the Release gate run there before the
  push. Pushed as `be9b0c5e`; its own publish found Steam closed, and a retry once Steam ran again uploaded
  `0.0.0-dev.20261211212330+f9ceb15b` (item 3829070317; ADR 0058's publisher copy got past a stale Steam process
  id). The Proton branch (`proton-compat`, ADR 0379) needs a loader release: bookmarked in the roadmap's row "The next
  loader release: bookmarked changes" beside `loader-diagnostics-main` and `loader-manifest-4mib`.
- **2026-12-10 · Claude · The QoL round of 2026-12-10**, ten requests of the user given by the coordinating session:
  [qol-2026-12-10-report.md](qol-2026-12-10-report.md). The Model Hotloader's library (heights in metres, each tab's
  place, a Users folder; ADR 0380), the MMD flashlight in the RTX Remix tab (ADR 0381), a 24-hour day, the PBR note
  (ADR 0382), Edit Bones' reason (the engine's entity limit, ADR 0383), ARC9's icons (ADR 0384), path tracing through
  the view models (ADR 0385); the first-scope lag not explained. Tests in a copy of the public build; merged into
  `main` and published on 2026-12-11.
- **2026-12-10 · Claude · ARC9 gun screens while aiming**, a side task of the QoL round of 2026-12-10, which saw the Basic Clock charm twice while aiming the user's ARC9 MP5 under RTX: [arc9-gun-screen-camera-report.md](arc9-gun-screen-camera-report.md). The companion's 2D copy of ARC9's gun screens now projects with the camera ARC9 drew its gun with, named by the ARC9 patch's screen provider (ADR 0386); why the path-traced screen shows the time now and why the copy stays. Merged into `main` and published on 2026-12-11.
- **2026-12-10 · Claude · ARC9 camos and an aimed red dot under RTX**, a task of the coordinating session from the QoL
  round's ARC9 checks: [arc9-camos-report.md](arc9-camos-report.md). With an ARC9 camo, an aimed holosight's body
  drew flat black (Barska, EOTech) or white (Kobra): ARC9's camo proxies set `$detail` at every bind, and the
  fixed-function detail pass broke ARC9's zero-alpha holosight draw after the path-traced image. A second RTX fixes
  patch keeps that `$detail` off in RTX sessions (ADR 0387). Merged into `main` and published on 2026-12-11.
- **2026-12-11 · Claude · The map read without NikNaks, and a NikNaks note in the main menu**, the coordinating
  session's task from the user's request of 2026-12-10: [niknaks-fallback-report.md](niknaks-fallback-report.md). The
  fixes' twenty-third native patch gives the binary module a map reader; `remixlua/niknaks_fallback.lua` stands in for
  NikNaks where it does not load, answering as the packaged NikNaks 0.73 does (compared on gm_construct and
  gm_flatgrass); `cl_rtx.lua` no longer stops without NikNaks; a main-menu note asks for the subscription (ADR 0388).
  Merged into `main` and published on 2026-12-11.
- **2026-12-10 · Claude · Garry's Mod under Proton (GitHub issue 33)**, a task of the coordinating session: [proton-report.md](proton-report.md). Reproduced on a Linux machine (Wine 10, then Proton 11 through Steam, an RTX 4090 Laptop GPU): Wine loads its own `winmm.dll` and `wsock32.dll` unless the launch options override both; loader 1.0.5's deployment failed with the issue's error 32 (Wine's `FindFirstFileW` does not share deletion), then its activation (kernelbase's command line is plain pointers under Wine), then the Model Hotloader at every map's start (no Compression API in Wine). All three fixed under Wine only (ADR 0379), Windows unchanged; the draft reply to the issue is in the report. Performance measured after the user's question: playable, the GPU sets the pace (42 fps at the 3840x2400 GNOME gives the game at 133 % scaling, 82 at the panel's 2560x1600, about twice on screen with FSR 3 frame generation). Branch `proton-compat` (`out/worktrees/proton`); its two loader fixes released in loader 1.1.0 on 2026-12-13.
- **2026-12-10 · Codex · Concrete City RTX bunker-wall upscale trial** on local `main`.
  The installed `concretewall_bunker01c` albedo supplied the opaque 1024-square source. The hosted
  image model detailed 16 overlapping crops. Local compositing preserved the source colours.
  The comparison (`comparison.png`) and full-size PNGs are in
  `out/texture-upscale/bunker01c/`. The output decoded at 4096 square and averaged 1.63 levels
  of RGB difference per channel when reduced to 1024. A preliminary local GPU trial was excluded.
  The PNG is ready for visual review. In-game appearance has not been tested.
- **2026-12-08 · Claude · The duplicator with the Dynamic Active Ragdoll and the Workshop folder**, a task of the
  coordinating session for two bugs the user reported: [dupe-workshop-folder-report.md](dupe-workshop-folder-report.md).
  A copy of the body that stands in for a hit character is a copy of that character, its corpse is copied, a body the
  engine has is copied loose with its gravity and without the face module's writes (ADR 0378); the library lists the
  Workshop models as soon as the scan knows the packages (ADR 0377). Branch `hotloader-dupe-tab` (`out/worktrees/dupe`);
  at the user's "Merge and publish", merged into `main` as `af8a43d5` and published on 2026-12-08 as
  `0.0.0-dev.20261209041908+369e666c`.
- **2026-12-07 · Claude · GitHub issue 29's remainder**, a task of the coordinating session, the user's choice "Part
  1 and option A" of [issue29-bone-tools-design.md](issue29-bone-tools-design.md):
  [issue29-bone-tools-report.md](issue29-bone-tools-report.md). A carrier bone's scale reaches the imported
  character with every bone below it (the natives' palette), a scale of 0 no longer stops the frame's later
  characters; the Pose bones window and its API for the character's own PMX bones, a posed bone's children following
  it (ADR 0376). The user accepted it; merged into `main` as `3b405ac2` and published on 2026-12-07 as `0.0.0-dev.20261207203649+c4a2a46c`.
- **2026-12-07 · Claude · GitHub issues 26, 27, 29, 31 and 32**, given by the coordinating session as QoL fixes:
  [qol-issues-26-32-report.md](qol-issues-26-32-report.md). Branch `qol-issues-32-26` (`out/worktrees/qi`),
  merged into `main` as `3c34f806` and published on 2026-12-07 as `0.0.0-dev.20261207191157+ef4cb62f`. RTX Water High by default with a Simulation quality Ultra and its third native patch built into
  both modules (ADR 0374; Ultra as the default left to the user); GMod's widgets and Ragdoll Mover's discs drawn
  under RTX (ADR 0375); translated model names with their original (ADR 0373); the MMD player's hidden debug windows
  hide the actors' tags (ADR 0372). Issue 29's remainder (bone scale, a character's own bones) needs the Model
  Hotloader's natives. PoC runs 01-08 reproduced and checked each in the game.
- **2026-12-07 · Claude · the review before the upload**, the user's "Perform a round of code review for all
  changes, fix potential issue you found, then push to GitHub and Workshop":
  [review-2026-12-07-report.md](review-2026-12-07-report.md). Seven findings in the changes since `75752c1b`: the
  server view's files and `RunString` (ADR 0370), the Hotloader's choices on its own servers (ADR 0371); hook
  tables that take a server's edits were built and taken out again. The hip swing end (ADR 0369, built by its own session) merged with it. The Workshop hold released on
  the user's word; the item carries the server view from this upload on.
- **2026-12-07 · Codex · Issue 28 feasibility**. Reviewed public `main` at `23b8b4d8` and packaged runtime
  `e40f22e1b`. The shipped DLL passed its tracing-off raster pixel test. Both temporal upscalers and frame
  generators depend on the traced frame today. A proposed first prototype would select stock shaders at launch,
  compare `gm_construct` with vanilla, then capture raster depth, motion and scene colour before the HUD.
  [Source locations and test evidence](../RESEARCH.md#stock-gmod-graphics-with-upscaling-and-frame-generation)
- **2026-12-07 · Codex · The standalone Delirium playroom without a game** (nothing in the package). The separate clone
  `out/worktrees/delirium-no-game`, local branch `no-game`, holds three commits that are on no remote: `df90061` merges upstream
  0.9.3 (`23aea85`), `6724875` loads an optional `default-body.glb` beside the release executable, `3d851aa` fits external
  contacts to the rigged mesh's vertices (mean gap to the hit shapes 26.0 to 23.4 mm on 3,157 check vertices). An imported
  test character ("Character A") stands, walks in four directions and falls in it with a wider stance. Two focused tests
  passed and the stock 300-frame trace matched the build before byte for byte. The logs are in `out/delirium-sync`. The
  package keeps its own pin of the engine.
- **2026-12-06 · Claude · `codex/rtx-server-si` reviewed, fixed and merged**, the user's "Review, validate and commit /
  merge ... don't upload to workshop, deploy into my field game for me to test first" and their choice "Fix the view
  first": [server-view-merge-report.md](server-view-merge-report.md). The view no longer disconnects (a server
  script's error is printed, the view stands aside where it cannot follow; ADR 0363) and is a live window on the
  game instead of copies that broke ULX, DLib and DarkRP servers (ADR 0364); single-player no longer hashes every Lua
  file. A Workshop hold (ADR 0362) keeps item 3829070317 as it is until the user releases it. Live checks on Codex's
  Nova fixture with ULib, DLib and a custom hook core; the package deployed in the field game for the user's test.
  The user's test on their own server: a kick for too many Lua errors (the view's `debug.traceback()` answered nil;
  fixed), then their requests: server-script errors through GMod's own protected call (ADR 0366), no Model Hotloader
  on servers that block client Lua (ADR 0365); then white menus on their server, the view's DirectX 9 shader
  answers, real again (ADR 0367); a server's own keys before the player's binds (ADR 0368). Next: the user's field
  test, then `--unhold`.
- **2026-12-06 · Codex · Physgun console-spam fix deployed for field QA** on `codex/rtx-server-si`: the user's 244-line extract had 79 repeated early-hook timeouts and 161 repeated periodic-limit notices at 6/7 physgun materials. The fixes part now makes removed callbacks inert and keeps one bounded periodic timer chain. A copied field-build client on the supplied public backend stayed at 6/7, logged one periodic terminal notice and exited with zero Lua errors. The actual field client stayed at 6/7, logged zero timeout spam in its bounded run and exited with zero Lua errors. The exact `si6` GMA passed the Release gate (63/63 native, 2,700 Python with 15 skips) and all 17 parts. The user approved the loader's concurrent subscription reconciliation; the backed-up field apply activated generation **153**, **35** packages. Final status had **zero drift**, all **2,901** Steam depot files matched, and test-written `config.cfg` bytes were restored. [Report](server-invisible-report.md#physgun-colour-console-spam-follow-up-2026-12-06) and `out/server-invisible/physgun-spam/` hold the source, before/after logs, snapshot, package, gate and install evidence. Next: user field QA; if the console still flashes, capture the new isolated log and the map/time. The 300-frame Think limit was not reached in the bounded runs. No push, merge, `main` or Workshop update.
- **2026-12-06 · Codex · Public RXBreach follow-up deployed for field QA** on `codex/rtx-server-si`: the reviewed Srlion priority constants keep their table identities in the filtered server view, and the RTX fixes' model material reader skips incomplete entries. The prior public join's four LeyHitreg errors and package-source stacks became **zero** in the copied-client and actual field-client runs; the field run reached the Breach menu, started fixers on **3,456** materials, exited normally and reported **zero Lua errors**. Field single-player showed the RTX sky with zero Lua errors. The exact `si5` GMA passed the Release gate (**63/63** native, **2,700** Python with 15 skips), all **17** input parts, and a backed-up field apply as generation **152** with **36** packages and **zero drift**. All **2,901** Steam depot files matched. [ADR 0359](../decisions/0359-keep-reviewed-hook-priorities-and-bound-model-textures.md) · [report](server-invisible-report.md#public-server-priority-and-model-follow-up-2026-12-06); evidence, snapshots, public sessions and the pinned GMA are under this worktree's `out/server-invisible/scp-startup/`. Next: user field QA and a decision on publication. The public server's private anti-cheat log was unavailable, and the user's gamemode and visible-menu exceptions remain. No push, merge, `main` or Workshop update.
- **2026-12-06 · Codex · Reviewed packed-Lua startup deployed for field QA** on `codex/rtx-server-si`: the user's `scp_plus+` error was reproduced in a copied-field client. Its GluaPack core replacement arrived before `hook`, and `si2` produced 193 Lua errors; a matched Remix-off client joined with zero. The package now accepts only the exact reviewed early transport and Srlion hook bytes into real startup, compiles later packed server code in the filtered view, and uses default physgun colour when that gamemode lacks `cl_weaponcolor`. A live copied-client bridge joined with zero Lua errors. The first `si3` field replacement exposed the view's source through missing-file errors in the disposable server log; `si4` removed that trace through silent compile checks and a native include view. The final tracked-input GMA `0.0.0-dev.20261206+si4` is active in the backed-up field game as generation **151**, **36** packages, **zero drift**. The Release gate passed **63/63** native and **2,700** Python tests (15 skipped); field single-player and Nova dedicated QA had **zero Lua errors**, Nova verified, four pooled project channels stayed at zero, and the server's two missing-file probes logged **zero** package bootstrap paths. All **2,901** Steam depot files remained unchanged and the test-generated `client.vdf` bytes were restored. [ADR 0358](../decisions/0358-reviewed-packed-lua-startup.md) · [report](server-invisible-report.md#packed-lua-server-startup-follow-up-2026-12-06); snapshots, logs, origin traces and the GMA are under this worktree's `out/server-invisible/scp-startup/`. Next: user field QA on a supplied public backend when a non-reserved slot opens, then decide whether to publish. The final native include variant and bounded Srlion hook-table probe were not directly exercised there; the user's gamemode and menu visibility exceptions remain. No push, merge, `main` commit, Workshop update, loader bootstrap change or DeepSeek worktree edit.
- **2026-12-06 · Codex · Filtered server-view field candidate deployed** on `codex/rtx-server-si` at `ed0666d7` plus the first-map menu follow-up `4db6f2b5`. The pinned `0.0.0-dev.20261206+si2` local package is active in the backed-up field game as generation **147**, with **34** packages, **zero drift** and **2,901** unchanged Steam depot files. The full Release gate passed **63/63** native tests and **2,700** Python tests (15 skipped) after the hotfix. Field single-player rendered the RTX sky; a Nova/DLib/ULib dedicated join and map change had zero Lua errors and no selected command or net alerts. On the field game's first remote map, its late add-on reset still removed the RTX tab at 12 seconds; the bounded menu sync restored the tab and panel by the 25-second probe, and a trace-free screenshot shows them. The original field `client.vdf`, `config.cfg`, `user.conf`, `rtx.conf` and GMod registry bytes were restored after QA. [Report](server-invisible-report.md#field-hotfix-deployment-and-final-qa-2026-12-06) · [ADR 0356](../decisions/0356-filtered-server-lua-view-with-gamemode-exception.md) · [ADR 0357](../decisions/0357-remote-spawn-menu-survives-late-addon-resets.md); evidence and both field backups are under this worktree's `out/server-invisible/`. Next: the user can try the deployed local package on their own remote server and decide whether to publish; the three `gmod.GetGamemode()` guard sources and the synchronized menu are intentional server-Lua visibility exceptions. No push, merge, `main` commit, Workshop update, loader bootstrap change or DeepSeek worktree edit.
- **2026-12-06 · Codex · Copied field-build server-view gate remains open** on `codex/rtx-server-si`: the diagnostic package DLL now recognizes the field `lua_shared.dll` by exact hash and classified controlled server files and inbound `LuaCmd`; a delayed root include exposed a real-view bypass that was closed in the next PoC. Sandbox/DLib callback repairs took a copied-build run from 2 Lua errors, through a rejected 2,366-error attempt, to zero; the final named shader probes matched a loader-off control. Stock Nova authenticated. The current view is still behind test flags, emits a diagnostic origin marker, trusts local stock-file bytes without an authenticated manifest and lacks fail-closed disconnects. [ADR 0355](../decisions/0355-field-build-server-view-remains-diagnostic.md) and the [report](server-invisible-report.md#field-build-same-interface-filter-gate-2026-12-06) cite `out/server-invisible/provenance/field-copy-*/` and the source snapshot `out/server-invisible/provenance/bridge17-source/`. The focused native target passed; `check_repo.py` has five experimental-source/pin problems; the full Release gate has not run. Next: authenticate stock-file exceptions, remove diagnostic surfaces, implement and prove disconnects, broaden probes, pass Release and host gates before the user-authorized field deployment. No field install, loader bootstrap, DeepSeek worktree, `main` or Workshop change.
  The shared PoC was restored to the prior `nodebug` package and loaded `gm_construct` with normal exit and zero Lua errors.
  A later test-only forced failure requested a local disconnect before its server probe ran; the normal matched run had zero Lua errors. This does not close the unsupported-path gate. Evidence: `out/server-invisible/provenance/field-copy-{failclosed18,bridge18-normal}/`.
- **2026-12-05 · Codex · Same-state DLib/ULib compatibility gate failed** on
  `codex/rtx-server-si`: a PoC-only package DLL hid selected RTX names and kept verified
  private callbacks running through 100 engine carriers. It also preserved a server
  include's four return slots. In matched loader-off controls, DLib's public `Think`
  callback ran 3,728 times and ULib's 3,828; in filtered RTX sessions both ran **0**.
  Seven DLib and one ULib included-file errors were trapped even though the game logged
  zero Lua errors. [ADR 0354](../decisions/0354-same-state-view-breaks-server-hook-libraries.md)
  and the [report](server-invisible-report.md#same-state-dlib-and-ulib-compatibility-gate-2026-12-05)
  point to `out/server-invisible/provenance/{hook-libs-source,includes2-mp,dlib-loaderoff,ulib-mp,ulib-loaderoff}/`.
  The tracked experiment was restored; the earlier `nodebug` PoC package loaded
  `gm_construct` with zero Lua errors. Eight untracked experimental source files remain
  after automatic approval review blocked deletion; the restored CMake list excludes
  them. Next: design and prove a native bridge for server-owned hook dispatch and
  metatable extensions before trying another filter. The true no-loader PoC exited before
  a map; the user chose to keep field-game windows open and use a labeled loader-off
  control. No field install, DeepSeek worktree, `main` or Workshop change.
- **2026-12-05 · Codex · Filtered hook view still leaks the guard** on `codex/rtx-server-si`:
  a PoC-only same-state filter fixed the earlier live-table and loaded-module identity checks,
  but a bounded server Lua walk still found a render-guard callback through `hook.Call`, and
  `debug.getinfo(hook.Add)` named the guard. A private test hook returned `private-ok`
  in the late unfiltered view and **nil** in the filtered server view, as intended;
  engine dispatch in the filtered run was not directly measured. [ADR 0353](../decisions/0353-filtered-hook-view-leaks-guard-source.md)
  and the [report](server-invisible-report.md#filtered-hook-view-guard-source-gate-2026-12-05)
  cite `out/server-invisible/provenance/` logs, the diagnostic GMA and archived source.
  The tracked experiment was restored and the prior `nodebug` PoC package loaded
  `gm_construct` with zero Lua errors. Automatic approval review blocked removal of eight
  untracked experimental source files; the restored CMake list does not build them.
  Next: design a view that does not leak guard wrappers and directly prove private callback
  continuity, then repeat matched vanilla, DLib/ULib, host and full Release gates. No field
  install, `main`, Workshop or DeepSeek worktree change.
- **2026-12-05 · Codex · Same-state view stopped at live-hook gate** on `codex/rtx-server-si`:
  the user accepted filtering every inbound `LuaCmd`, resolving ADR 0351's authorship choice.
  A test-only package DLL classified controlled roots and carried a private environment through
  timer, net and compiled-code callbacks. The PoC view hid the selected RTX globals, hooks,
  files and renderer answers, and Nova authenticated with zero client Lua errors. Its cloned
  `hook.GetTable` kept stock source and bytecode but lost live-table semantics: a newly added
  server hook was visible without the filter and absent with it. [ADR 0352](../decisions/0352-same-state-filter-fails-live-hook-semantics.md)
  and the [report](server-invisible-report.md#same-state-filter-live-hook-gate-2026-12-05)
  link `out/server-invisible/provenance/` evidence. The experiment was removed; the previous
  `nodebug` PoC package loaded `gm_construct` with zero Lua errors. Next: review the failed
  mediation gate before designing private-hook dispatch or a genuinely live filtered table.
  The one-line PoC control add-on remains because automatic review blocked deletion (ADR 0351).
  No field install, `main`, Workshop or other worktree change.
- **2026-12-05 · Codex · Same-state Lua filter stopped at provenance gate** on `codex/rtx-server-si`:
  [ADR 0351](../decisions/0351-server-lua-result-filter-fails-origin-gate.md) and the
  [test report](server-invisible-report.md#same-state-result-filter-provenance-gate-2026-12-05)
  record the test-only package-DLL trace. Server-sent files carried a `!` datatable path in the
  controlled PoC, but `SendLua`, `BroadcastLua` and local `lua_run_cl` use one `LuaCmd` handler, and
  a net payload's `CompileString` bypassed `RunStringEx`. Authenticated origin and later callback
  lineage were not proved, so no result filter shipped. Source was restored and the prior `nodebug`
  candidate loaded `gm_construct` with zero Lua errors. Evidence: `out/server-invisible/provenance/`;
  next step is a new authenticated transport-to-callback design if the user wants to pursue this
  boundary. Automatic approval review blocked removing one inert test add-on from the PoC; its
  relative path is in ADR 0351. No field install, `main`, Workshop or other worktree change.
- **2026-12-05 · Codex · Second CLIENT isolation stopped at the PoC gate** on `codex/rtx-server-si`:
  [ADR 0350](../decisions/0350-second-client-interface-fails-the-poc-isolation-gate.md) and the
  [gate report](server-invisible-report.md#second-client-interface-feasibility-gate-2026-12-05) record
  an early retained state that ran separate Lua and closed safely, but had none of GMod's client
  libraries. A package-binary call to the game's library registrar left that state without those
  APIs and made the real PoC game report 68 Lua errors (matched prior run: zero). The earlier
  `nodebug` candidate was restored and quit with zero errors. Native test patch, logs and session
  records: `out/server-invisible/shadow-spike/`. Server-Lua provenance, the dedicated Nova comparison
  and full isolation remain unproved. Next: review the failed gate before proposing a new bridge
  architecture; do not deploy the probe. No field install, `main`, Workshop or other worktree change.
- **2026-12-05 · Codex · Full server-invisibility audit** on `codex/rtx-server-si`:
  the [current-candidate audit](server-invisible-report.md#full-goal-audit-after-the-optional-debug-candidate)
  compares the green Release gate and PoC/dedicated game results with the user's complete requirement.
  Public package commands and net receivers are zero in the tested remote client, four pooled project
  channels received 0/0 messages, and the tested local RTX features work. The exact server-sent
  probe still recovers 44 private RTX names, 174 private commands, 286 hook IDs, deployed files and
  the Lua DX prelude. The supported second CLIENT interface overwrites the engine's client-state
  pointer, so it cannot provide the requested independent vanilla view. Evidence and the candidate
  GMA are under this worktree's `out/server-invisible/`; the full gate log is
  `out/server-invisible/release-gate-nodebug.log`. Next: a bounded detector/acceptance scope or
  server cooperation is needed before “a normally functioning arbitrary probe finds nothing” can
  be specified and proved. No main commit, push, merge, Workshop publication, field install or
  DeepSeek worktree change.
- **2026-12-05 · Codex · Optional RTXDebug stays off remote verified clients** on
  `codex/rtx-server-si`: [ADR 0349](../decisions/0349-optional-rtx-debug-transport-stays-off-other-servers.md)
  removes the debug add-on's Lua from the forced remote catalog. The dedicated Nova probe found
  two RTX-related public globals rather than three, one fewer related hook per map, zero public
  package commands/receivers, zero pooled project sends, and the same 116/107 remaster lights.
  Single-player and listen-host probes still had `RTXDebug.Status()` and rendering configuration.
  The exact deliberate server-sent probe still recovered private RTX and command tables and found
  hooks, files and the DX prelude. Candidate GMA and evidence:
  `out/server-invisible/{releases,nodebug-after,nodebug-sp,nodebug-listen,injector-feasibility/deliberate-nodebug}`;
  [report](server-invisible-report.md#optional-rtx-debug-transport-candidate-2026-12-05).
  The exact-source Release gate passed 63/63 CTests and 2,700 Python tests with 15 skips
  (`out/server-invisible/release-gate-nodebug.log`). Next: investigate remaining native/prelude
  globals and deliberate-probe surfaces. No main commit, push, merge, Workshop publication,
  field install or DeepSeek worktree change.
- **2026-12-05 · Codex · Remote RTX net receivers removed from the public client table** on
  `codex/rtx-server-si`: [ADR 0348](../decisions/0348-verified-remote-lua-registers-no-client-net-receivers.md)
  keeps verified package `net.Receive` callbacks unregistered on another player's server. The
  dedicated PoC probe went from 60/60 package receiver names to 0/0 on Poolrooms/gm_construct;
  Nova verified without detections, four pooled project channels still received 0/0 messages,
  and the remasters created 116/107 lights. Single-player and listen-host checks retained their
  tested features. [Report](server-invisible-report.md#verified-remote-client-receivers-candidate-2026-12-05)
  and GMA/evidence under `out/server-invisible/{releases,netreceivers-after,netreceivers-sp,netreceivers-listen}`.
  The exact deliberate probe still found private RTX/command tables, 288 hook IDs, files and the
  DX prelude (`out/server-invisible/injector-feasibility/deliberate-noreceivers/`). The exact-source
  Release gate passed 63/63 CTests and 2,700 Python tests with 15 skips
  (`out/server-invisible/release-gate-noreceivers.log`). Next: address the remaining deliberate-probe
  surfaces and broaden remote feature/traffic checks. No main
  commit, push, merge, Workshop publication, field install or DeepSeek worktree change.
- **2026-12-05 · Codex · Short-worktree Release gate** on `codex/rtx-server-si`
  (`out/worktrees/si`, from `8ef31d36`): the same candidate passed `tools/test.ps1 -Config Release`
  with Python 3.12/Pillow: **63/63 CTests** and **2,700 Python tests with 15 skips**, `All checks
  passed.` Both loader-update junction tests also passed individually in this short checkout.
  The candidate GMA and selected game/server evidence were copied under this worktree's
  `out/server-invisible/`; its SHA-256 matched the prior report. [Gate and limits](server-invisible-report.md#short-worktree-release-gate-follow-up).
  An exact-candidate deliberate server-sent probe still found 44 private RTX names, 174 private
  commands, hooks, receivers, files and renderer differences; evidence is under
  `out/server-invisible/injector-feasibility/deliberate-silentsends/`. Next: continue the user's
  full invisibility audit. No main commit, push, merge
  or Workshop publication; the field install and DeepSeek's worktree remain untouched.
- **2026-12-05 · Codex · Verified remote net sends stay local** on `codex/rtx-server-trace`:
  [ADR 0347](../decisions/0347-verified-remote-lua-sends-no-project-net-messages.md) makes the
  packaged client bootstrap suppress owned sends even when another player's server pools a matching
  channel. A disposable Nova server with four project channels pooled received 9/10 project messages
  before and 0/0 after on Poolrooms/gm_construct, while the maps still created 116/107 lights and
  Nova verified with zero detections. Single-player and a two-slot listen host retained their tested
  features. Candidate GMA and raw evidence: `out/server-invisible/{releases,traffic-pooled-before,traffic-pooled-after,silentsends-sp,silentsends-listen}`;
  [report](server-invisible-report.md#verified-remote-net-silence-candidate-2026-12-05). A second
  `sv_allowcslua 1` session also received 0/0, but used the same verified bootstrap route. The
  package builder's transient Windows rename denial was fixed and tested. The exact-source Release
  gate had 61/63 CTests and 2,700 Python tests with only three missing-Pillow errors; the image
  cases passed with Python 3.12, but the full gate remains red. Next: audit ordinary remote loading
  and all remaining deliberate client-probe paths. The field install, DeepSeek's worktree, `main`, origin and Workshop
  were untouched; do not commit to main, push, merge or publish until the user says so.
- **2026-12-05 · Codex · Private remote Lua commands experiment** on `codex/rtx-server-trace`:
  verified scripts' Lua command callbacks now stay outside GMod's public client command table on a
  remote server. The same long dedicated probe saw 226/231 package-prefixed names become 0/0 on
  Poolrooms/gm_construct, with 116/107 lights and zero stock Nova detections. Single-player and a
  two-slot listen host kept their tested features. A deliberate server script still recovered 174
  private command names through a package callback and `debug.getupvalue`, along with the remaining
  hooks, receivers and files. [Report](server-invisible-report.md#experimental-private-commands-2026-12-05)
  and candidate GMA/evidence under `out/server-invisible/{releases,privatecommands,privatecommands-sp,privatecommands-listen}`;
  deliberate probe under `out/server-invisible/injector-feasibility/command-escape/`. The disposable
  client fixture was installed with this candidate for its tests; its later build is recorded above.
  The earlier bootstrap and edited material
  file remain preserved under `out/server-invisible/vanilla-baseline-backup/`. Next: validate all
  package command uses, then address the deliberate-probe escapes and direct server traffic. The
  exact-source Release gate returned 61/63 CTests and seven Python failures; the seven passed on
  isolated reruns or with Python 3.12/Pillow, while the full gate remains red. No main commit,
  push, merge or Workshop publication without the user's word.
- **2026-12-05 · Codex · Native Lua origin and private globals** on `codex/rtx-server-trace`:
  [ADR 0346](../decisions/0346-verified-client-lua-keeps-its-own-global-table.md) adds a checked
  `RunStringEx` origin hook to the package DLL and gives the verified package scripts a shared private
  global table in a remote client realm. A disposable dedicated server's own client probe saw 3
  RTX-related globals rather than 18; stock Nova completed with zero detections, and the client log
  reported 116/107 remaster lights. Single-player kept the sky, menu, reload action and 116 lights.
  The candidate GMA and logs are under `out/server-invisible/{releases,origin-private,origin-private-sp2}`;
  [the report](server-invisible-report.md#native-origin-and-private-globals-candidate-2026-12-05)
  names the remaining commands, hooks, receivers and files. A deliberate server script also found the
  private table through an RTX hook callback and read the package id from a local status file; evidence
  is under `out/server-invisible/injector-feasibility/deliberate/`. The identical probe on a vanilla
  PoC client returned zero RTX-matching names and no package files, with 14 result fields different
  (`out/server-invisible/injector-feasibility/vanilla-vs-rtx.json`). That disposable client copy was
  vanilla for the control run and has since been restaged; its earlier project bootstrap and edited
  material file remain preserved under
  `out/server-invisible/vanilla-baseline-backup/`. The full invisibility goal is open:
  propagate trustworthy origin through callbacks, address those surfaces and all outgoing traffic,
  then repeat the Release gate and run a listen-host regression. This candidate's gate had 61/63
  CTests and six Python failures that passed on isolated reruns or with Python 3.12/Pillow; the
  [report](server-invisible-report.md#native-origin-and-private-globals-candidate-2026-12-05) names each.
  The field install, DeepSeek's worktree,
  `main`, origin and Workshop were untouched. Wait for the user's word before main commit, push,
  merge or publication.
- **2026-12-05 · Codex · Native Lua injector feasibility** on `codex/rtx-server-trace`:
  [the assessment](server-invisible-injector-feasibility.md) checks an early Lua-interface hook,
  per-script API filtering, a private Lua state and outbound reply rewriting against the existing
  dedicated-server probe. The package module already runs a prelude before server Lua, but the same
  server-sent client probe still finds 18 RTX globals, 226 package-prefixed commands, 159 hook IDs,
  60 net receivers and deployed files. No DLL change can presently establish universal invisibility
  while RTX and the enhancements remain active. No tracked game code or field installation changed;
  a LuaJIT `setfenv` harness under `out/server-invisible/injector-feasibility/` hid direct reads from
  the server chunk but showed a local callback still returning the real RTX state.
  A server-sent PoC probe then hid direct RTX reads in its filtered environment but still found RTX
  through `debug.getregistry()._LOADED._G`; its local read remained intact. The LAN-bound dedicated
  server and hidden-desktop client logs are under `out/server-invisible/injector-feasibility/live/`.
  Static analysis of the PoC `lua_shared.dll` shows that creating a second `CLIENT` interface
  replaces the engine's recorded client pointer, so that API is not a safe shadow realm.
  Earlier evidence remains under `out/server-invisible/after/`. Next: use a specific field-server detection or
  a bounded acceptance criterion to guide further compatibility work. Do not commit to `main`, push,
  merge or publish until the user says so.
- **2026-12-05 · Codex · RTX settings no longer identify a player at join**, on `codex/rtx-server-trace`:
  [ADR 0345](../decisions/0345-enhancement-settings-travel-with-actions.md) makes seven Hotloader settings,
  the Advanced Material Editor backend and portal draw distance local until an action needs them. A new GMA
  validated by `nlctl` ran on the disposable dedicated server with `sv_allowcslua 0`: stock Nova completed
  verification with zero detections, server Lua saw **zero** package-specific userinfo keys rather than nine,
  63 verified scripts had no payload errors and Poolrooms/gm_construct kept 116/107 lights. Single-player and
  listen-host probes read the saved Hotloader choices and the editor's RTX HELLO without userinfo. Source imports,
  focused tests and the [measured report](server-invisible-report.md) are on the branch; raw evidence is under
  `out/server-invisible/`. The final Static Prop tool update kept listen-host choices, and the final Release
  gate passed conventions and 61/63 CTests; the two loader-update junction timeouts persisted, while three
  Python scratch-rename failures passed on isolated rerun. DeepSeek's `out/worktrees/nvi`, the field install,
  Nova and the remote server were not changed. Next: review older-server tool behavior and the remaining
  client-probe visibility. The [full-goal audit](server-invisible-report.md#full-goal-audit-after-the-final-candidate)
  confirms the direct join/Nova results but records that the same server-provided Lua can still identify active
  RTX through globals, commands, hooks and files. The field anti-cheat source/log was deferred by the user until
  tomorrow; it or a revised acceptance boundary is needed for the next meaningful compatibility step. Wait for
  the user's word before any main commit, push, merge or Workshop publication.
- **2026-12-05 · Codex · RTX server trace follow-up** on `codex/rtx-server-trace`, an independent worktree based on
  DeepSeek's `8baea316` without changing `out/worktrees/nvi`. [ADR 0344](../decisions/0344-debug-commands-follow-the-host-and-server-resets-stay-local.md)
  makes the host's debug commands appear after a late listen start and disappear on exit, with no debug lifecycle
  hooks on a remote client; resetting classic settings no longer calls a remote server command. Stock Nova on a
  disposable dedicated server with `sv_allowcslua 0` went from six detection lines to zero, 63 verified scripts
  and zero payload errors remained, and both remasters kept 116/107 lights. A named server Lua probe still found
  nine project-specific userinfo keys; arbitrary client Lua can still identify RTX. Single-player and listen-host
  checks passed. The Release gate passed conventions, 60/63 CTests and 2,675 Python cases (4 failed, 14 skipped);
  the three native and four Python failures and their isolated reruns are in the [report](server-invisible-report.md),
  with evidence under `out/server-invisible/`. The user's field log/gluapack check is deferred at their request.
  Next: review the residual visibility and the branch; no main commit, push, merge or Workshop publication.
- **2026-12-05 · DeepSeek · RTX servers cannot see the package's debug commands or its reload names**, on
  `codex/rtx-server-invisible` (worktree `out/worktrees/nvi`, from `main` at `295c5495`), carrying
  `codex/rtx-nova-compatibility`'s two commits (the menu reloads, ADR 0361, and the single-player probe gate,
  ADR 0360). The full audit is in the [plan](server-invisible-plan.md); [ADR 0343](../decisions/0343-the-rtx-package-is-server-invisible.md)
  makes both debug commands exist only in single-player and on a listen host (not registered at all on another
  player's server), keeps the verified catalog, the DX-level answer and the render guard with their reasons, and
  records the residual visibility it does not claim to hide. Stock Nova 1.12.0 on a separate dedicated server
  reported `poolrtx_reload` and `cfrtx_reload` before and **nothing** after; the client ran 63 scripts with 0
  errors and rebuilt 116/107 lights. Single-player kept the sky, the 116 lights, the RTX Remix menu and its reload
  action, and the debug commands. [Report](server-invisible-report.md); evidence `out/server-invisible/{before,after,sp2}`.
  The Release gate result is in the report. Next: the user's word, then merge (a commit on `main` publishes item
  3829070317) and update the gm_construct item from its patch.
- **2026-12-06 · Claude · Irises on the default branch**, GitHub issue 1 again:
  [issue1-main-eyes-report.md](issue1-main-eyes-report.md). The fixes' eye shaders find their helper by the x86-64
  module's name; the engine guard answers that lookup with the default branch's module (ADR 0341). Reproduced and
  fixed in a copy of the default branch's build; the x86-64 PoC unchanged.
- **2026-12-05 · Claude · Garry's Mall 2's frame rate**, the user's report that the map was too laggy to play:
  [gmall2-perf-report.md](gmall2-perf-report.md). The frame was the CPU's, every prop in the camera's PAS drawn every
  frame with gmRTX's frustum culling off; the map's add-on now culls props and entities to the view (Remix's
  anti-culling keeps what it has seen), 58-80 ms to 29-38 ms a frame in the user's game, the pictures unchanged; the
  map's item 3850281578 updated, nothing in this repository's package. After the user's "aggressive approach is okay",
  at their 4K the GPU limits (92-96 %): PVS and at most 3 path bounces by default, 3-5 ms more. Found on the way and
  not fixed: a crash at the map's start in `shaderapidx9.dll` (seven of seventeen field launches).
- **2026-12-05 · Codex · Accepted character behavior** on `codex/active-ragdoll-release`. Merged the approved build into main as `bf2be97dd7d9`. Steam confirmed `0.0.0-dev.20261205080948+4b1302bf` with one neutral change note. [Build and verification](active-ragdoll-accepted-report.md).
- **2026-12-05 · Codex · RTX reload actions work with stock Nova**, on `codex/rtx-nova-compatibility`.
  The main RTX package and separate gm_construct RTX item replace the two console commands with menu
  actions. Stock Nova verified both dedicated sessions without alerts and both actions rebuilt their map
  lights. The [report](rtx-map-reload-menu-report.md) identifies both candidate builds and the source patch
  for the separate item.
- **2026-12-05 · Codex · Nova Defender flags two RTX commands**, on `codex/rtx-nova-compatibility` from
  `8332eef8`. A dedicated server with stock Nova 1.12.0 reproduced both alerts. With the one-line server patch,
  the same client completed Nova verification with both RTX commands visible and all 63 scripts loaded.
  Unsigned debug probes are single-player only in the candidate. The
  [report](nova-defender-compatibility-report.md) links the patch and identifies the build and evidence.
- **2026-12-05 · Claude · Textures in .usdz archives**, the user's "One item, archives" for the Site 19 item:
  [usdz-textures-report.md](usdz-textures-report.md). Runtime patch 0138 reads a DDS from the `.usdz` archives in a
  mod's folder where it lies; the content-pack skill's `texture_archives.py` packs them and `check_pack.py` counts
  them. Site 19's 11,985 textures in five archives, a manifest of 3,276 bytes. In the PoC the archives draw exactly as
  the loose builds do (the earlier `.pkg` build was sharper on grazing floors: its containers uploaded every mip);
  streamed floors stay soft because sampler feedback picks the isotropic mip, a runtime follow-up.
- **2026-12-04 · Codex · GMall 2's load crash**, the user's field report: [gmall-pureclass-report.md](gmall-pureclass-report.md).
  On `codex/gmall-secondary-collision`, the field `PureClass` dump leads from the Model Hotloader's
  scene capture through VPhysics's collision query to a pure virtual method. The package candidate
  skips only that collision method, with a conservative fallback on unknown VPhysics code. In an
  isolated server the mall map keeps all 9,135 collision objects; the field-only shape is not in
  that fixture. The four natives and hash policy were rebuilt as package inputs, and the 3.52 GB
  local package passed `nlctl` validation. The full Release gate failed in unrelated loader-update
  junction tests and three Pillow-dependent Python tests; the signing case and image tests
  passed separately. No main push or Workshop update was made. The next agent can reproduce the
  loader gate failure from the logs, rerun the full gate with Python 3.12, then publish and check
  the field load of this map. The report has the evidence and exact limits.
  **Claude's review (same day)**, in the report's Review section: the check made strict (a guarded read, the table
  and slot 2 inside VPhysics's image), the skipped shapes' entities named on the console once a map (harness
  scenario `unreadable`), the natives rebuilt with `build_hotloader.ps1` (Codex's Ninja `/Z7` build was 40-60 %
  larger), the full Release gate passed, and a copy of the field's public build ran gm_gmall_2 with the map's own
  add-on and a character before and after: 9,285 objects, none skipped, no crash. One commit on `main`,
  `0aafaeac`, published as `0.0.0-dev.20261205013043+11ce5559`, the tested package's digest. The field load of
  gm_gmall_2 with the user's add-ons is the check left (the console names the shape's entity).
  **The user's field game still closed** (three access violations in VPhysics's own physics step). Field runs with
  probes found the cause: wOS DynaBase's client `r_flushlod` while the game loads, which in single player frees the
  collision data of the map's ragdolls (Lamarr's first). ADR 0338: the render guard refuses it in a hosted game, a
  server autorun after `InitPostEntity`; reproduced and fixed in a copy of the public build (the report's
  "The cause in the field game" section). Published as `0.0.0-dev.20261205034100+6de271ac` from `1d540c32`; the
  field game then loaded the mall three times without a crash, at 18 fps (54.5 ms a frame at 1920x1080): lights,
  physics, AI and GUI Scaler ruled out, the cause of the 15 ms server tick not found (the report's measurements).
- **2026-12-04 · Codex to Claude · Site 19 exterior noclip** (local package from `main` at `163891f0`).
  Normal culling and a 4,096-unit draw distance bring the near exterior camera from 413 ms to 5.3 ms median.
  The updated merged GMA uses the existing install path. See the [noclip report](site19-noclip-report.md).
- **2026-12-04 · Codex to Claude · Combined Site 19 Gamma Final package** (local package from `main` at `163891f0`).
  One GMA holds the map and RXSEND model PBR layers. Five Remix texture containers preserve every mip. The loader
  deploy and the PoC passed. See the [combined package report](site19-combined-report.md) and `out/site19-combined`.
- **2026-12-04 · Codex to Claude · Site 19 weapons and characters RTX** (local package from `main` at `163891f0`).
  Separate RXSEND PBR GMA for weapon viewmodels, world meshes, playable bodies, NPCs and equipment. The compact
  manifest fits all 8,039 DDS files. Loader deployment and PoC captures passed. See the
  [model package report](site19-models-report.md) and `out/site19-model-pbr`.
- **2026-12-04 · Codex to Claude · Site 19 Gamma Final RTX** (local package from `main` at `163891f0`).
  The content GMA layers compact PBR on textures from the map's two RXSEND prop packs and scopes PAS visibility
  and light batching to Gamma Final. The expanded pass follows compiled mesh and skin assignments across 1,272 texture sets.
  The archived materials, live hashes and PoC checks are in the
  [Site 19 report](site19-remix-report.md), with the build and evidence under `out/site19-rtx`.
- **2026-12-03 · Claude · RTX packages' Lua and debugging on servers**, the user's report of 2026-12-03 ("In a server in the active field game, the sunlight does not reach the ground") and their decision to widen ADR 0052, with their answers "Any subscribed item that is a rtx package" and "Reports + unsigned probes (when game running only), but not ones in addons/": [mp-lua-report.md](mp-lua-report.md). On a server that refuses client Lua the gm_construct remaster's Lua never ran, so its sky, sun, lights and visibility were missing; the RTX client module now runs the add-on Lua of every RTX package from a subscribed Workshop item, each file checked, never local or development packages, the menu realm still the RTX package's alone; the companion's `nativeloader_debug_report` and unsigned probes (`nativeloader_debug_run`, a file written while the game runs, from its own folder only) let any player's agent see a client on a server (ADR 0336, package only, branch `mp-lua`). Checked in a test copy on a local listen server before and after; the Enhanced sky's ground on gm_construct's 3D skybox room is left as a finding. The live drivers are scratch in the worktree's `out\tmp\mplive`, the evidence in `out\mplive`. Published as `0.0.0-dev.20261204023041+2c75aa6b` from `09acf8f6`.
- **2026-12-03 · Claude · The weather and the sun at night**, the user's report of 2026-12-03 (four QoL items) and GitHub issue 22: [sky-qol-report.md](sky-qol-report.md). The Weather setting did nothing after an edit in the Enhanced sky editor: Start from is now Preset weather, one choice with Weather (ADR 0333). The map's sun at night was the RTX fixes' map lights' `light_environment` light (no time of day) and, on gm_construct RTX, its haze sun that watched only the Standard sky's sun options: the RTX sky mutes the first and sends its sun on those options under Enhanced too (ADR 0334). Package only. The diagnostics' "unknown" branch is the loader's panel: fixed on the local branch `loader-diagnostics-main` and bookmarked for the next loader release (the user: "Bookmark it"). The Problems window's note: the uncommitted 2026-11-30 work brought onto main (see the report). Published with ADR 0335 as `0.0.0-dev.20261204005643+f5884e8c` from `94949052`.
- **2026-12-03 · Claude · GMod's warnings under RTX and the minimum specification**, the user's request of 2026-12-03 ("the problems menu does not have a description saying the 8 issues are not a problem (or hiding the 8 issues shown)"): the work of 2026-11-29 (the user's two requests and their "Tab only"), left uncommitted in `out\worktrees\spec`, brought onto the branch `problems-tab` (worktree `out\worktrees\probtab`, from `main` at `f785f205`), then merged into `main` as `94949052` and published as `0.0.0-dev.20261204005643+f5884e8c`. In RTX starts GMod's eight warnings RTX causes are left out of the Problems window and the warning sign's count, an RTX Remix tab says why and compares the computer with the minimum specification, and below it warns with Dismiss (ADR 0335, package only). The [report](requirements-report.md)'s last section has what changed in the port and what a copy of the public build 27124575 showed.
- **2026-12-03 · Claude · The RTX fixes on the public branch**, the user's report of 2026-12-03 ("The lights menu went missing in the RTX remix menu", and a Derma error): [branch-gates-report.md](branch-gates-report.md). The fixes' Lua tested `BRANCH` for the 64-bit game, "unknown" on the public branch; `jit.arch` now, the forced light updaters reset once (ADR 0329, package only). The Derma error is a race under queued rendering with the fixes' module, measured in a copy of the public build; at the user's word fixed in the fixes' twenty-second native patch, `render-thread-vars` (ADR 0331): off the main thread material variables come from the material's own parameters, both module builds rebuilt, 44 misses in 24,095 frames to 2 in 88,106, a small remainder whose source was not found; after the user's report that the spawn menu still raised it, `GetTexture` asks a nil again, at most twice (ADR 0332). Worktree `out/worktrees/stut`.
- **2026-12-03 · Claude · A smooth first minute on a map**, the user's report of 2026-12-03 ("the game has a lot of
  severe stuttering in the first minute and especially when walking around", on gm_csgoagency) and their choice "When
  first used": measured in their field game on a hidden desktop with a walking probe and a 10 ms thread sampler. The
  [report](first-minute-stutter-report.md): a freeze every 3 s through the first half-minute was the Model Hotloader
  making its ten kept characters ready while the map ran, none ahead in a game a player hosts now (ADR 0326); a quit
  from the main menu cost the next start its load accelerator, kept now when the loader saw a clean end (ADR 0327);
  the Hotloader's Workshop scan and the Character Motion Importer's index prune checked every file in one frame (up
  to 10.7 s): the scan takes a share of each frame now, and the prune, still seconds of slow frames when only paced,
  lists its folders once (ADR 0328); what the walk did not cover and the first seconds' open items.
- **2026-12-03 · Claude · The Dynamic Active Ragdoll's sixth round (experimental, off by default)**, the user's message of 2026-12-03 on the fifth ("Fix the straight elbows in reactions too"; "Adopt the rpe addon, make the facial reaction and eye tracking persistent on the character [...] an uncomfortable / painful face should be shown"; "the character always point their head down, this needs more variety"); still not on the Workshop page, in the changelog or the README; on `delirium-physics`, committed on `main` as `25250677` and published as `0.0.0-dev.20261203205037+612cf80c`. The [report](active-ragdoll-round6-report.md) and [ADR 0330](../decisions/0330-active-ragdolls-bent-elbows-a-level-head-a-look-and-a-face-of-its-own.md): the straight elbows were the engine's own aim for an arm it had nothing for, now held to a floor of 16 degrees in the engine, while in the body the game's physics moves the left elbow still reads nearly straight (open, with what was ruled out); the head down was a shot never told who fired and a neck the engine read as bent, now a neck recentred at the bind pose, a shot's reaction that knows the attacker and a look drawn at each hit (at the shooter, away, or the wound alone); both through a fourth change to the engine's source at build time; the body has a face of its own over its NPC's (pain, strain in the physics gun, fear when carried, effort, a dying face) and eyes on whoever hit or holds it or where EEER's eye tracking has its NPC look, EEER's code unchanged; two module tests that hung on one chaotic outcome asked differently; what the PoC runs with EEER showed, what was not tested.
- **2026-12-03 · Claude · The Dynamic Active Ragdoll's fifth round (experimental, off by default)**, the user's report of 2026-12-03 on the fix after round four ("We just need a few more fine tuning": arms "always trying to keep straight", "the palm is always open", "too weak and quite easy to lose balance", damage "too less", the ragdoll "can struggle to hard on the ground and keeps rolling") and their request that their add-on EEER (Workshop 3667904171) "should be applied to the character and character in Delirium driven state"; still not on the Workshop page, in the changelog or the README; on `delirium-physics`, committed on `main` as `5043e983` and published as `0.0.0-dev.20261203133535+7b9bbc63`. The [report](active-ragdoll-round5-report.md) and [ADR 0325](../decisions/0325-active-ragdolls-arms-at-rest-hands-that-close-hits-where-they-land-and-eeer.md): the engine's zero pose was the rig's A-pose (arms 41 degrees out, elbows straight), and every agent made upright now rests its arms by its sides, bent, through two functions the build puts into the engine's C interface; hands curl at rest and close when hit; a hit's limb and hit group come from the part its line meets and the model's hitboxes (a stand-in body's limb hits had done a quarter of the NPC's); falls, walls and props hurt more; the ground's rolling was the engine's injured-on-the-ground for the whole time there, now short stirs and stillness; EEER's faces reach the body that is seen and its corpse support waits for the engine, from our side, EEER's code unchanged; what the PoC runs showed, what was not tested.
- **2026-12-02 · Claude · The Dynamic Active Ragdoll after the user's report on round four (experimental, off by
  default)**, the user's report of 2026-12-02 on the fourth round ("The round's result needs adjustment, currently it
  is very buggy": a hit was "just a minor body lean and return within a second", and a character the physics gun
  took "can't stand and instantly dropped to the ground") and their word on the first answer to the second point
  ("the character should more closely be grabbed by physics gun [...] if the physics gun get moved too fast, the
  character can not keep up and could lost balance"); still not on the Workshop page, in the changelog or the
  README; on `delirium-physics`, committed on `main` as `61902d25` and published as `0.0.0-dev.20261203075716+a78d9bc9`. [The report's last section](active-ragdoll-round4-report.md#the-users-report-on-the-round-and-the-fix) and
  [ADR 0321](../decisions/0321-active-ragdolls-every-hit-the-engines-and-a-gun-that-holds-a-character-on-its-feet.md):
  the lean was the round's flinch at its default of 12 %, which is off by default now, and a game that kept 12 in
  `server.vdf` is moved to 0 once; the round's hold told every body the gun took to hang, and now the game's
  physics holds the point aimed at on the beam's end while a character on its feet keeps its balance, steps after
  the beam, loses its feet when the beam outruns it, is carried off its feet and stands again with a fresh agent
  when it is set down; four versions of that hold and what the PoC showed of each (a spring led at a walk, which
  the user's second word turned down; the game's hold, which hung a character over a dip of 5 units and turned one
  held by its hips upside down; the same at the height the standing pose gives, which held the packaged run's
  character 3 units off the ground; along the ground only, up and down the engine's, and not by the hips); the
  tie that lasted a tick; stray mouse clicks in two runs, and the probe that shuts them out.
- **2026-12-02 · Claude · The next loader's features (released as loader 1.0.4 on 2026-12-03)**, the user's approval of
  2026-12-02 of the five designs ("With Codex, please built all items recorded in the loader-next-designs.md"), with
  their request to port RTX Water's native core and the debug module ("Also delegate CodeX to port it"); seven Codex
  workers each in a worktree until the user's message of 20:28, then Opus subagents for the fix rounds, the
  independent reviews after 20:28 and the integration; merged to `main` and released as loader 1.0.4 by
  `build.yml` on the tag `v1.0.4`. The [report](loader-next-report.md): signed project
  files and render recipes from a signed file with engine conditions (ADR 0320, ADR 0311); faster unchanged starts and
  package updates with shared payload files and durability barriers (ADR 0312); Workshop packages that follow the
  signed-in Steam account, `workshop.account` "auto" by default (ADR 0313); six small fixes (ADR 0314); a known
  running game, an optional processor set and the load accelerator without RTX (ADR 0315, 0316, 0318); the loader
  updating itself (ADR 0317); RTX Water and the debug module on both engine lines (ADR 0319); the lead's departures
  from the designs; each piece's review and what was fixed; what the tests cover and the deployer's timings on a
  replica; what went wrong in the round, among it the crash-snapshot switch only a game session showed; the game
  sessions on the PoC, the x86-64, public and dev copies and with the released 0.16.0; what was not tested; what is
  left for the release; the release itself, with loader updates delivered by the RTX package (ADR 0323) and a notice
  for players on the x86-64 beta (ADR 0322), and the rehearsals' test failures. Open: the package's next step after
  the tag (the release's files and the record set to 1.0.4); `workshop.account` stays "auto" by default (the lead's
  choice, open to the user); a proposed rule for running tests, unanswered.
- **2026-12-02 · Claude · The Dynamic Active Ragdoll, round four (experimental, off by default)**, the user's message
  of 2026-12-02 on the third round ("Your proposals for a next round are accepted [...] A driven source ragdoll is
  preferred if we currently don't have it", with four points: clipping, the physics gun's drag, water, and states
  that last as in the engine's playroom); still not on the Workshop page, in the changelog or the README; on
  `delirium-physics`, committed on `main` as `1a446f85` and published as
  `0.0.0-dev.20261203020626+58b1146c`. The [report](active-ragdoll-round4-report.md): the stand-in ragdoll is simulated by the game
  and the engine runs in its FOLLOW mode; the first version of the loop between them exchanged every body's place
  and velocity, passed its trials against a game without joints and never let a fallen body rest in the game (16
  seconds at 300 to 560 inches a second); the engine joins its parts again from the hips each step, so the second
  version exchanges the hips' motion and each body's turn and spin, through the game's own joints, and passes the
  trials against a made-up game with joints, which are now the module's tests; the seat (the engine's copy a little
  lower where the game's floor holds the feet up); the physics gun's hold on the game's body; swimming; lingering,
  hurt limbs, wounded on the ground; a flinch on the character's own animation, shapes ahead of stale bones, stairs,
  a brace before a vehicle; the module 0.4.0 and the build's second change to the engine's source; what the game
  runs found; what was not tested, the limits, and the grab when falling left for a next round. ADR 0310.
- **2026-12-02 · Claude · The loader on Garry's Mod's main branches (released as loader 1.0.4 on 2026-12-03)**, the user's request of
  2026-12-02 for the next loader release ("make the loader adapt to the main branch 64 bit version [...] don't make the
  release yet", and "our loader should be update resistance"), a side session's work with Codex workers for research,
  tests, review and documentation; on `main` with a neutral commit subject, no changelog line, the loader's version and
  the release record unchanged. The [report](main-branch-report.md): the bootstrap as two files (`winmm.dll` by the
  executable's entry point, `wsock32.dll` by `launcher.dll`'s `LauncherMain`, whatever the executable is called), the
  game's root from the file's own place, one start per process, refusals that say why; the tests of both layouts, the
  smoke test and a first RTX session on a copy of the public build, three sessions on the x86-64 PoC (the new files,
  the released 0.16.0, a mix); an independent review's six findings in the fallback paths and their fixes; the
  package's native modules on those branches' other engine build (ADR 0309: the engine guard's four render recipes
  for it, the load accelerator, the RTX fixes' second build `gmcl_RTXFixesBinaryMain`, each asking which engine it is
  in), what the sessions on copies of the public and dev builds found that no offline check had, and the x86-64 PoC
  with the same package; what was not tested; what is left for the release. ADR 0308, ADR 0309. With it,
  [five designs for the next loader](loader-next-designs.md) (self-update, faster starts, subscriptions per Steam
  account, a bundle of small fixes, render recipes that survive a game update). Open: the user's decisions on the
  designs, and the release.
- **2026-12-02 · Claude · The Dynamic Active Ragdoll, round three (experimental, off by default)**, the user's
  report of 2026-12-02 on the second round ("Nice work, let's continue improving the experience, also propose your
  own improvements": the body too far back of the character and its accuracy, more varied reactions, transition
  times that follow the animation, a held weapon with finger motion, collision with glass); still not on the
  Workshop page, in the changelog or the README; on `delirium-physics`, committed on `main` as `dbb35494` and
  published as `0.0.0-dev.20261202213928+1fa591fa`. The
  [report](active-ragdoll-round3-report.md): "too backward" was four things (a carrier's animation stands 2.2 units
  over the ground, the engine stands with its hips 2.6 units less far ahead of its ankles, the NPC was put back by
  its hips, a standing body's feet crept) and each has its answer (the engine's ground raised, its lean, the NPC
  seated by its feet, planted feet); walls as the engine's boxes from 48 sweeps (the brush-only trace mask had never
  seen a frozen prop); glass broken by the body's weight; the engine's reactions by weapon, character and moment;
  times that follow the poses; the weapon on the body's hand, dropped by its size, fetched, pointed; fingers on
  living NPCs and bodies; what the PoC runs found (the first of the package as built: the server keeps an NPC's
  bones for a tenth of a second after it is moved, and the way back went to a pose 4 units off); the cost a tick;
  what was not tested, the limits and proposals for a next round. ADR 0307.
- **2026-12-02 · Claude · The ragdoll joints inside the physics step (the Dynamic Ragdoll Collision Joint)**, the
  user's "Yes, try it" to stopping a lying ragdoll's last creep with "Freeze ragdolls that have stopped" off, on
  `realistic-ragdoll`; committed on `main` as `683c5e9c` and published as `0.0.0-dev.20261202181504+9bd69394`. The
  [report](realistic-ragdoll-report.md#joints-inside-the-physics-step):
  no native module was needed, a hidden scripted entity's motion controller takes a ragdoll's 18 bodies and is called
  in each physics step (a controller on the ragdoll itself never is); a steady twist walked two crates 7-19 units in
  12 s as pushes before each tick and 0.01-0.03 inside the step; the server's joints now push inside the step through
  one such driver per ragdoll, and lying, dropped and stacked ragdolls stay put (0.00-0.04 units against 1.3-6.0),
  often asleep by themselves. Left: now and then a foot resting against the floor keeps fluttering without moving the
  body; clients' own corpses keep the pushes before each tick. ADR 0306. Open: the user's test.
- **2026-12-02 · Claude · The Dynamic Active Ragdoll, round two (experimental, off by default)**, the user's report
  of 2026-12-02 on the first round ("a very good proof of concept round [...] Please continue to improve it": a real
  layer between Source's physics and the engine, a downed character that is the game's ragdoll, no teleport back to
  the animation; "only newly spawned models") and their choices "Body shape, always" and "Running into it shoves it";
  still not on the Workshop page, in the changelog or the README; on `delirium-physics`, committed on `main` as
  `08b81f71` and published as `0.0.0-dev.20261202130458+44824d82`. The
  [report](active-ragdoll-round2-report.md): 18 colliders of the body's own hulls in the game's physics, sent after
  the engine's pose and read back as pushes; a living NPC's on its bones, with a prop's push, a hit or a run into
  it handing it to the engine; the physics gun's pull; down as the game's own ragdoll; the get-up by the engine's
  playroom's stand-in motion (its learned get-up stood up 0 of 48 bodies); the blend back to the animation; what
  the PoC runs found (a sleeping ragdoll's pose is not sent on, a crate counted twice, the first touch is a hand);
  the cost a tick; what was not tested and the limits. ADR 0305.
- **2026-12-02 · Claude · Passive ragdoll joints (the Dynamic Ragdoll Collision Joint)**, the user's report of
  2026-12-02 (ragdolls shifting by themselves with "Freeze ragdolls that have stopped" off and when two lie on each
  other; their hint: the axes or the joints' dependence; their principle: everything passive), on `realistic-ragdoll`;
  committed on `main` as `395f1ed8` and published as `0.0.0-dev.20261202123831+d8ed6345`. The [report](realistic-ragdoll-report.md#passive-joints): the axes checked right (angular
  velocities against each body's turn, 0.996); the dependence did work (Riener & Edrich's cross terms disagree: up to
  4.6 J round a loop), as did moments along fixed axes (up to 14 J), and the joints applied at once shook the pelvis
  three of them share. Now elastic elements on every joint they cross, each moment along its angle's gradient, the
  joints in turn, the spin cap over the whole tick; the harness's `passive` and `step_in_turn`. Left: a lying ragdoll
  pressed into the floor still creeps a little (the per-tick impulses against it); slack tissue and quiet ticks were
  tried and dropped. ADR 0304. Open: the user's test.
- **2026-12-02 · Claude · The Dynamic Active Ragdoll, a second ragdoll sub-menu (experimental, off by default)**, the
  user's request of 2026-12-01 for the method of Delirium Physics on living NPCs and ragdolls, with their four design
  choices and their instruction of 2026-12-02 (nothing on the Workshop page, in the changelog or the README until they
  decide; off by default; inert while off), on `delirium-physics`; committed on `main` as `012ea7c1` and published as
  `0.0.0-dev.20261202095721+d1244e63`. The [report](active-ragdoll-report.md): the engine
  as a GPL-3.0-only server module in a part of its own, built from a pinned commit; what a carrier needed (the hips
  seated from the hip joints, the soles from the foot hulls, the arms hanging as the neutral pose), why a shot at the
  takeover threw a character at up to 49 m/s and how a takeover is made clean, why a fallen body needs a fresh agent
  to stand again; six PoC runs; four bodies cost 1.1 ms a tick side by side; what was not tested and the choices for
  the next round. ADR 0303.
- **2026-12-01 · Claude · The Enhanced ground's colour, near the sky's, with a Ground colour setting**, the user's
  "Yes, fix it here" for the flat ground seen through windows, then "Natural ground colour", "Make a near-sky color
  for me, with a new setting to adjust" and "Merge and publish", on `sky-glass`; committed on `main` as `e1ba7737` and
  published as `0.0.0-dev.20261202060449+892f977a`. The [report](sky-glass-report.md#the-grounds-colour):
  the roof's ground level measured as no visible change; runtime patch 0136 (fork `1ccf67d50`) adds
  `rtx.atmosphere.numos.groundColor`, 0.16, 0.21, 0.28 by default, for the plain below the horizon; the companion's
  Enhanced sky editor gains **Ground colour** (six languages); candidates and the final check in the PoC. ADR 0302.
- **2026-12-01 · Claude · Ragdolls that moved by themselves with the Dynamic Ragdoll Collision Joint**, the user's report
  on the build of ADR 0299 (ragdolls moving their whole body and shifting on the ground by themselves, worst with body
  weights and the anatomical ranges; the joints felt pulled the wrong way and strained), relayed by the main session, on
  `realistic-ragdoll`; committed on `main` as `dd6110f6` and published as `0.0.0-dev.20261202054615+db4626d2`. The [report](realistic-ragdoll-report.md#ragdolls-that-move-by-themselves):
  PoC runs 24-29 with test switches found the joints' own moments driving the creep, and the whole torso taking the
  hips', the shoulders' and the neck's reactions since round one; each joint's moment now acts on its own two bodies, a
  clavicle's with the chest (alone it shook a weighed arm); rest within round two's limits again; with body weights the
  head, hands and feet keep the carrier's damping and inertia. A hook on the step (run 28) found the rest: the wrist's
  axial turn, which the anatomy does not have, pushed a hand the floor held past 10 degrees every tick (1,189 of a
  weighed drop's 1,345 large pushes); it is gone, and ADR 0299's ranges stop the wrist's deviation and the ankle's
  inversion and eversion at their soft ends. Run 29: every case at rest within 12 s, the weighed drops with the
  anatomical ranges too. The harness's `step_reactions` and `light_joints`. ADR 0301. Open: the user's test, the
  anatomical ranges' verdict (ADR 0299), a foot's inversion while it lands.
- **2026-12-01 · Claude · The Enhanced ground through window glass**, the user's report of 2026-12-01 on Atmospheric
  House RTX (Workshop 3849340171) relayed by the main session, on `sky-glass` (worktree `out/worktrees/skyglass`);
  committed on `main` as `31aa6277` at the user's "Merge and publish" and published as
  `0.0.0-dev.20261202031300+684a6c72`. The [report](sky-glass-report.md): reproduced in the PoC with the field's
  own package; the blotches below the horizon were the reflection cloud dome, which the glass and mirror path laid over
  the ground whole; on a house in a void the library's ground level is the roof, so the camera is under the cloud
  frame's planet and the dome's lower half holds the deck seen through the planet. Runtime patch 0135 (fork
  `51d278fbd` on `claude/sky-glass`) lays the dome over the ground only where a cloud layer lies between the ray's
  origin and the ground; `tools/tests/test_runtime_ground_clouds.py`. ADR 0300. Open: the ground level under a roof
  itself (the ground below the horizon at the eye in both views on such maps), a decision for the user.
- **2026-12-01 · Claude · Anatomical joint ranges for Model Hotloader ragdolls (off by default)**, the user's "Do this
  task here" for the follow-up of ADR 0298, on `realistic-ragdoll`; committed on `main` as `96d80be9` and published as
  `0.0.0-dev.20261202015459+5d5b27a2` (the [report](realistic-ragdoll-report.md#anatomical-joint-ranges)), off by default
  and out of `CHANGELOG.md` until the user's in-game verdict. A setting of the Dynamic Ragdoll Collision Joint builds ragdolls spawned while it and the
  joints are on with SCMI's hard ranges widened to a body's (ankle 55, knee 150, wrist, neck, hip, elbow, spine; never
  narrowed; the editor's own limits win and are never mixed with them). The constraint axes' motions were measured on
  750 rigs and in the game. ADR 0299. Open: the user's test; corpses of player models and NPCs; the shoulders.
- **2026-12-01 · Claude · The Dynamic Ragdoll Collision Joint (the realistic ragdoll joints, round three)**, the user's
  report of 2026-12-01 relayed by the main session, on `realistic-ragdoll`; committed on `main` as `59689d15` and
  published as `0.0.0-dev.20261202010452+95444ed5`. The [report](realistic-ragdoll-report.md#round-three). Out of experimental,
  still off by default, its changelog line in: a sub-tab of the library's Physics & Performance tab, coloured
  Character Models and Static Props tabs, rewritten texts; limpness 100 % with round two's stored 50 moved once; real
  body weights as an option, off by default (their first trunk lengths blew a ragdoll apart, fixed; with them a
  ragdoll's thighs drift apart over an edge); high heels read from the foot's own shape over the field's 742 rigs,
  the toe bone only a check; rest after four still windows, six while hanging; relaxed fingers no longer straightened
  by gravity counted twice; `mmdhl_realistic_ragdoll_report`. ADR 0298. Open: the build's hard limits (the ankle stops
  plantarflexion at 25 degrees) need an anatomical physics build; heels untested in a game (no heeled character in the
  PoC); the field.
- **2026-12-01 · Claude · The code validation of 2026-12-01, every finding fixed** on `validation-fixes`, the user's
  "All of them"; committed on `main` as `ad27c738` and published as `0.0.0-dev.20261201223146+cb08a649`. The
  [report](validation-fixes-report.md): the review (eight independent reviewers, each finding
  checked), the sixteen findings and their fixes with the tests that catch them, the builds (the fixes' twentieth
  native patch `bind-pins`, the Model Hotloader's natives, runtime patch 0134, the engine guard and load accelerator
  modules), the checks: the gate, and E1's case run in the PoC (a flush from a render hook: the check saw 3,063 calls,
  3,064 ran, the game went on). ADR 0297. Open: no field session; the other hangs need states a session does not
  reach on purpose.
- **2026-12-01 · Claude · Realistic ragdoll joints (experimental, off by default)**, the user's request of 2026-12-01,
  committed on `main` as `ea0d9559` and published as `0.0.0-dev.20261201174349+e2d82170`, switched off, as the user
  asked, for them to test (the upload's change note is its version line, which names the commit); its changelog line
  waits for their validation. The [report](realistic-ragdoll-report.md): the research (Riener & Edrich's coupled hip,
  knee and ankle, the hip's adduction, the elbow, wrist and fingers, with sources), Model Hotloader ragdolls' passive
  joint moments as internal impulses each tick, relaxed fingers on the client, the PoC runs with the switch off and
  on, and how to try it (`mmdhl_realistic_ragdoll 1`, or the ragdoll editor's Feel tab). ADR 0295. Round two, the
  user's feedback of the same day: a Realistic Ragdoll tab in the External Models library and on Utilities (limpness,
  stiffness, damping, two-joint muscles, rest, body parts, finger settings), a held ragdoll no longer put to sleep
  where it is let go, the calf over an edge measured as in the Thomas test (ADR 0296); `5d4102fd`, published as
  `0.0.0-dev.20261201203243+ed40cb2b`.
- **2026-12-01 · Claude · Performance round 3 and the player model selector's crash** on `perf-round-3`, merged to
  `main` as the user asked ("Update to workshop when you finish") as `7cf07034` and published as
  `0.0.0-dev.20261201165924+33e113f0`. The [report](perf-round-3-report.md): the field
  crash's dump read (the view matrix stack empty at `BeginQueue`), the engine guard's matrix stack guard with a test
  switch that reproduces the field's window when passive and holds when active (ADR 0292); runtime patch 0132, less
  work per draw (Codex task R5, finished by Claude; ADR 0293) and 0133, merged acceleration structures reused (Codex
  task R6, finished by Claude; ADR 0294), measured in two rounds; the trade-off options measured, not changed. Codex
  was stopped at the user's word (no Codex in any session); its packed work is in the main checkout's
  `out/perf1/codex`. Open: the selector crash's culprit (the guard's log in the field will name it), round 1's two
  unmeasured options. The trade-off options stay as they are (the user's decision, 2026-12-01).
- **2026-12-01 · Claude · The fixes' client module built with optimisation** on `perf-fixes-opt`, merged to `main` at
  the user's word ("Merge and publish"; their "Yes, build it" of 2026-11-30 was for building it) as `6776b6ef` and
  published as `0.0.0-dev.20261201060934+53e0a2ff`. The [report](perf-fixes-optimised-report.md):
  the first optimised build was slower, because the fixes' detour of `R_StudioSetupSkinAndLighting` sat five bytes
  inside the function and optimised code kept its `this` pointer in the register that goes wrong there; Codex's
  nineteenth native patch `hook-entry` (task F3) hooks the entry and checks every signature detour; then
  gm_csgoagency at the 8 GB settings 14.7 to 13.5 ms a frame. ADR 0291. Open: a 4K run, the
  `r_forcehwskin` path, the release build on GitHub (same code, another file). After a game update run
  [`tools/qa/hook_signature_audit.py`](../../tools/qa/hook_signature_audit.py.md).
- **2026-11-30 · Claude · Performance round 2** on `perf-round-2`, merged to `main` at the user's word ("After the 4K
  run") as `4d779386` and published as `0.0.0-dev.20261201035555+9dca0789`. Built by Codex (tasks H1, F2, R3, R3b, R4
  and the integrations RI2, RI3) and Claude (the outline revisits, the light helper's file-check fix), measured by
  Claude in rounds of at most 20 minutes of launches (the user's limit of 2026-11-30): the
  [report](perf-round-2-report.md). Runtime patches 0128-0131, ADRs 0286-0290. Open: the fixes' module
  built with optimisation (built since: the entry above), round
  1's candidates 3 and 4 and the options with a trade-off, a 4K run with the window in front. The release gate's
  parallel native run fails `nl_client_catalog_tests` at random (`test_leftovers.cpp:292` beside
  `nlctl_uninstall_loader`); it passes alone and serially. ADR number 0285 is left free for the uncommitted record on
  `menu-spec-notice`.
- **2026-11-30 · Performance round 2, H1** on `perf-r2-hotloader`. The [carrier bone capture report](perf-r2-hotloader-report.md) records the four-character fixture, offline results, native symbols and the checks for the game run.
- **2026-11-30 · Performance round 2, F2.** One-triangle light updater helpers on `perf-r2-lights`. The [handover](perf-r2-lights.md) has the engine and runtime trace, model hashes, offline measurements and in-game acceptance check.

- **2026-11-30 · Claude · Performance round 1** on `perf-round-1`, merged to `main` at the user's word ("When finished,
  please proceed to the publish step") after `tools\test.ps1 -Config Release` passed. The five changes the user picked
  from the [baseline](perf-round-1-baseline.md) (runtime patches 0125-0127 coded by Codex, the fixes' eighteenth native
  patch `bind-cache` coded by Codex, the glass draw loop by Claude; ADRs 0280-0284) and their measurement are in the
  [report](perf-round-1-report.md): six PoC launches as the user asked on 2026-11-30, the earlier code switched in and
  out inside each, one command (`out/perf1/bench_round1.py` in the main checkout). Open: candidates 3, 4, 6, 7, 8, B,
  D and the options with a trade-off ([ROADMAP](../ROADMAP.md#performance-round-1-2026-11-29)); the fixes' module
  built with optimisation, not measured. The uncommitted ADR 0280 on `menu-spec-notice` needs a new number.
- **2026-11-28 · I18, add-on rendering under RTX.** The [report](issue18-report.md) gives the round 4 QA archive, the callback and binding corrections, the r55 CPU snow exception and Claude's PoC checks (runs 14-20). [Original investigation](issue18-dynsnow-plan.md)
- **2026-11-28 · Codex · WU, Workshop character updates** on `workshop-updates`, merged to `main` after Claude's two-launch PoC check passed. The [WU report](workshop-updates-report.md) records the field evidence, the local fixtures and that check of the selected player, the Citizen's head and the v1 save.
- **2026-11-28 · Codex · GL, broken glass on large maps** on `glass-big-maps`, merged as `f19183d9` and published as `0.0.0-dev.20261128112110+264866ef` after Claude's PoC check on gm_csgoagency. [GL report](glass-big-maps-report.md).

- **2026-11-27 · Codex · Repeated props in Modern House** on `codex/sky-postfx-frame-time`. Runtime patches 0121–0124 were published to Workshop item 3829070317 as `0.0.0-dev.20261128044434+589c2535` from `d68b753e`. The [combined handoff](repeated-mesh-frame-report.md) records the source, checks and game evidence.

- **2026-11-27 · Codex · Lower clouds and post-processing** on `codex/sky-postfx-frame-time`. Runtime patches 0121–0123 established the comparison baseline for the combined update. The [report](renderer-frame-output-report.md) records the build, PoC checks and remaining verification limits.

- **2026-11-26 · Codex to Claude · Repository onboarding** (`codex/agent-handoffs`, from `main` at `163891f0`).
  Codex added the startup link in [AGENTS.md](../../AGENTS.md) and this section. [CLAUDE.md](../../CLAUDE.md)
  already imports those instructions. The walkthrough covered package discovery and trust, journaled deployment,
  the PoC test protocol and the Workshop publish hooks. In the main checkout, `tools\test.ps1 -Config Release`
  passed all 35 CTests. The Python suites reported 2,291 tests with four skips. The local log is
  `out/agent-handoffs/release.log`. At handoff, the local `origin/main` ref pointed to `197e74d5`, six commits
  ahead of the reviewed base. The next development task is for the user to assign.

## Plans and reports

The Model Hotloader's frames without a character (2026-11-27), Codex's finding relayed by the user (the pre-render
callback used 0.46 ms a frame with no imported character): [hotloader-idle-report.md](hotloader-idle-report.md) (the
client's entity list checks only what may have changed instead of every prop, ragdoll and NPC each frame; legacy
searches only while a legacy entity exists; the natives rest when nothing needs them; the server's tick no longer
searches for server-side worlds nothing makes; measured A B A B in the PoC; package only, ADR 0273; merged on the
user's "Merge and publish").

The Enhanced sky below the horizon (2026-11-27), the user's report "the horizon looks a bit off":
[sky-enhanced-horizon-report.md](sky-enhanced-horizon-report.md) (the library's lit ground under the haze instead of a
wall of fog past a map's edge; No horizon in Enhanced with the clouds of the opposite side; runtime patches 0118-0120),
plan and briefs [sky-enhanced-horizon-plan.md](sky-enhanced-horizon-plan.md), task report
[runtime and companion](sky-enhanced-HR-report.md) (with HR2).

Our night sky on the Enhanced sky (2026-11-27), as the user approved the design:
[sky-enhanced-night-report.md](sky-enhanced-night-report.md) (the night sky image and its editor in Enhanced, real
stars one choice away, shooting stars, the Moon's glow, a solar eclipse that darkens the sky; runtime patches 0116 and
0117), design and briefs [sky-enhanced-night-plan.md](sky-enhanced-night-plan.md), task reports
[runtime](sky-enhanced-NR-report.md) (with NR2) and [companion](sky-enhanced-NC-report.md).

The Enhanced sky's round 3, the user's report after the merge (2026-11-26):
[sky-enhanced-round3-report.md](sky-enhanced-round3-report.md) (no black circle round the Sun or the Moon with DLSS,
runtime patch 0115; less mist by default and a Mist setting with Off), plan
[sky-enhanced-round3-plan.md](sky-enhanced-round3-plan.md), task reports [runtime](sky-enhanced-S-report.md) and
[companion](sky-enhanced-H-report.md).

The Enhanced sky (the user's request of 2026-11-25), merged on 2026-11-26 after two rounds on the user's "Merge and
publish": [sky-enhanced-round2-report.md](sky-enhanced-round2-report.md) (round 2: sun rays, the editor, mist
choices, a rainbow, the weathers retuned; the user's decisions at the merge; what is still wrong), after
[sky-enhanced-report.md](sky-enhanced-report.md) (round 1: the NUMOS library as a second sky). Plans and briefs:
[round 1](sky-enhanced-plan.md), [round 2](sky-enhanced-round2-plan.md). Task reports: [runtime](sky-enhanced-R-report.md),
[companion](sky-enhanced-C-report.md) and [package](sky-enhanced-P-report.md) in round 1;
[runtime](sky-enhanced-R2-report.md) and [companion](sky-enhanced-E-report.md) in round 2; the library's Remix menu in
seven languages, runtime patch 0114, after the user's answers: [sky-enhanced-M-report.md](sky-enhanced-M-report.md).

[main-branch-plan.md](main-branch-plan.md) planned Garry's Mod's main and prerelease branches, where the 64-bit game is
`gmod_win64.exe` in the game folder. The user postponed it on 2026-11-25; it was built and released as loader 1.0.4 on
2026-12-03: [main-branch-report.md](main-branch-report.md).

VR V8 (the user's requests of 2026-11-13: the V4 neutral-yaw fixture, precise and two-handed grabbing, a freeze key,
frame generation in the headset, the desktop's resolution) was approved by the user on 2026-11-13 and merged to
`main`; Claude coded it on the branch `vr8` and ran it in the PoC and on the Index: [report](VR-V8-report.md).

VR V6 (performance) and V7 (true stereo) were approved by the user on 2026-11-13 and merged to `main`; Claude coded
both on the branch `vr6`, and V5 was skipped: [report](VR-V6-V7-report.md), [plan](VR-V6-V7-plan.md).
VR V2-V4 were approved by the user on 2026-11-12 as a deliverable at this stage and merged to `main`; Claude finished
V4 after Q's [hand-over](VR-V4-Q-resume.md). The [V4 report](VR-V4-report.md) starts with the final state, its test
results and what is still untested.

V2/V3 Q's implementation and evidence work is complete on v2q: [Q report](VR-V2V3-Q-report.md).
It records the 15-check scripted confirmations, both flat batches (including the first startup
failure), the passing full Release gate, preserved failures/recovery and the limits. Natural
controller alignment (C), the old absolute ghost guard and V4 package acceptance remain open;
the measured V2/V3 artifact predates the inbound W source.

VR V1, "RTX in the headset", was approved by the user and merged into `main` on 2026-11-10. **Start with
[VR-V1-report.md](VR-V1-report.md)**: what works and what does not, each spike's result, the measured costs, what in
the plan turned out wrong, how to look with the headset on, and the proposal for V2. The design,
made with the user on 2026-11-10, is [VR-plan.md](VR-plan.md). Its work plan with the
interfaces between the pieces is [VR-V1-plan.md](VR-V1-plan.md), and its tasks' briefs are
[VR-V1-A-sdk-and-probe.md](VR-V1-A-sdk-and-probe.md), [VR-V1-C-runtime.md](VR-V1-C-runtime.md),
[VR-V1-D-module.md](VR-V1-D-module.md), [VR-V1-E-addon-and-page.md](VR-V1-E-addon-and-page.md) and, for putting them
together, [VR-V1-Q-integration.md](VR-V1-Q-integration.md). The reports are
[A: SDK and probe](VR-V1-A-report.md), [C: runtime](VR-V1-C-report.md),
[D: module](VR-V1-D-report.md), [E: add-on and page](VR-V1-E-report.md),
[Q: integration and acceptance](VR-V1-Q-report.md) and
[Q: first review fixes and render-side pacing](VR-V1-Q-review-report.md). The last report supersedes the
serial pacing decision and measurements in the earlier reports. The module/add-on review follow-up is accepted;
the second independent runtime review is followed by
[Q: runtime review corrections and renewed acceptance](VR-V1-Q-runtime-review-report.md), accepted and merged into `vr`.
Claude directs and reviews, Codex writes the code
(the user's choice for the VR work). VR reaches `main` only when the user approves a milestone.

R28, the user's request of 2026-11-10 (GitHub issue 2 resolved in the package: no Windows Error
Reporting snapshot of a crashed game, no texture preload at the end of a load; add-ons like HyperReal FX kept from
lagging the game: periodic screen read-backs stopped, repeated font definitions made once, slow hooks named and
`nativeloader_lag_report`; the light updater's bounded draw list): [R28-report.md](R28-report.md), done by Claude with a
Claude subagent for the review (no Codex).

After it, the user's report of 2026-11-11 (unsubscribing did not uninstall RTX on a computer where other Steam
accounts subscribe; an uninstall that left an earlier RTX installation): [unsubscribe-report.md](unsubscribe-report.md),
by Claude, package only ([ADR 0188](../decisions/0188-unsubscribing-with-the-loader-already-installed.md)).

Then the user's request of 2026-11-13 (a player still had the RTX Remix menu and a broken sky after removing the add-on;
make sure no RTX and bundled add-on stay after an unsubscribe or in a start without RTX):
[uninstall-leftovers-report.md](uninstall-leftovers-report.md), by Claude, package only
([ADR 0206](../decisions/0206-rtx-a-removed-loader-left-removes-itself.md)).

Then the user's report of 2026-11-11 on material colours above 1 under RTX (`[507 | -1] npc_citizen`; the user's
rule: "in Remix, `$color` should be capped at 1 wherever it exists"): [colour-cap-report.md](colour-cap-report.md), by
Claude, package only ([ADR 0190](../decisions/0190-material-colours-above-1-capped-for-remix.md)).

Then the RTX fixes' crash on the queued render thread, which the VR work's crash triage traced to the fixes (a prop
lighting hook calling into an entity the main thread had already deleted): [queued-draws-report.md](queued-draws-report.md),
by Claude, package only, merged and published 2026-11-12
([ADR 0192](../decisions/0192-the-fixes-never-read-a-queued-draws-renderable.md)).

Then the user's report of 2026-11-12 ("The field game takes a long time to load enhancements each start"): the Remix
runtime reread every replacement texture of every mod at each start; runtime patch 0086 keeps those reads between
starts: [mod-load-cache-report.md](mod-load-cache-report.md), by Claude, package only, merged and published 2026-11-12
([ADR 0195](../decisions/0195-the-mod-loader-keeps-its-texture-reads-between-starts.md)).

Then GitHub issue 5 of 2026-11-13 ("Default texture pack is not ready: resource_sampling_unsupported" at the centre
of the screen on every map): MineMod's line, caused by the render guard keeping its shaders inert; the guard keeps it
off the screen: [issue5-report.md](issue5-report.md), by Claude, package only, merged on the user's approval without
an in-game check and published 2026-11-13
([ADR 0210](../decisions/0210-an-add-ons-notice-of-the-guards-refusal-stays-off-the-screen.md)).

Then the user's requests of 2026-11-14 on the lights (the RTX flashlight's automatic brightness, on by default; the
dance animation player's light with uniform lighting, aim, colour temperature, a rim light and presets):
[lights-report.md](lights-report.md), by Claude on the branch `qol-lights`, package only, merged into `main` with the round (`qol-1114`) without an in-game check, on the user's "Commit and push"
([ADR 0208](../decisions/0208-the-rtx-flashlights-automatic-brightness.md),
[ADR 0209](../decisions/0209-the-dance-lights-uniform-lighting-and-options.md)).
Then GitHub issue 6 of 2026-11-13 ("Gmod ToPBR stopped loading?": textures written, no material shown): ToPBR's scan
of the other mods published nothing when it could not read a file (a binary Remix Toolkit mesh was enough); ToPBR stays,
publishes past such mods and its page says what it does beside Imported game PBR; the automatic categorization is
bounded, obeys its switches and keeps the player's `rtx.conf` choices: [issue6-topbr-report.md](issue6-topbr-report.md),
by Claude, package only, on the branch `qol-topbr`, merged into `main` with the round (`qol-1114`) without an in-game check, on the user's "Commit and push"
([ADR 0212](../decisions/0212-topbr-kept-and-publishes-past-unreadable-mods.md),
[ADR 0213](../decisions/0213-automatic-categorization-hardened.md)).
Then the user's request of 2026-11-14 for a main-menu note on demo PBR resources (Workshop collection 3834474695)
and what a map without PBR looks like: by Claude on the branch `qol-menu`, merged into `main` with the round (`qol-1114`) without an in-game check, on the user's "Commit and push" ([ADR
0217](../decisions/0217-a-main-menu-note-on-pbr-for-maps.md); no report of its own: the decision record and
[pbr_note.lua.md](../../companion/nativeloader/lua/nativeloader/menu/pbr_note.lua.md) hold it).
Then the user's QoL request of 2026-11-14 (a long silent wait between "Ready to play!" and a playable map; an estimate
of a load's length learned from the loads before): [load-eta-report.md](load-eta-report.md), by Claude, package only,
on the branch `qol-load`, merged into `main` with the round (`qol-1114`) without an in-game check, on the user's "Commit and push"
([ADR 0214](../decisions/0214-after-ready-to-play-the-overlay-stays-until-the-game-runs.md),
[ADR 0215](../decisions/0215-the-loads-estimate-learned-from-the-loads-before.md)).
Then the user's requests of 2026-11-14 after that round ("Update the standard, from now on the changelog should also be posted fully to the Steam workshop update log"; noclipping players moving broken glass; the crosshair under frame generation): [glass-crosshair-report.md](glass-crosshair-report.md) (runtime patch 0094, [ADR 0222](../decisions/0222-the-workshop-change-notes-carry-the-changelog.md), [ADR 0223](../decisions/0223-frame-generation-gets-the-frame-before-its-ui.md)).
Then the user's report of 2026-11-14 on the bundled Advanced MMD Animation Player ("very laggy ... the selection, assignment, action like assigning an animation to an NPC always result in a few seconds of hangs", with three requests: keep the flexes a motion does not animate, a long slider in the debug window, ragdoll collision for dancing NPCs): reproduced and timed in the PoC with the user's motion library, fixed (a click asks for its built flags, not every motion's details) and the options checked in the game: [mmd-player-report.md](mmd-player-report.md), by Claude, package only, on the branch `mmd-player-perf` ([ADR 0224](../decisions/0224-the-animation-player-answers-a-click-with-its-built-flags.md)).
Then GitHub issue 3 ("Command poster is disabled for Remix compatibility"; the user: "The command poster allow user to render a screenshot at a resolution higher than their current resolution"): the runtime renders the poster in tiles of the window's size and the engine guard takes the command: [issue3-poster-report.md](issue3-poster-report.md), by Claude, runtime patch 0095, on the branch `issue3-poster` ([ADR 0226](../decisions/0226-the-poster-command-rendered-in-tiles-by-the-runtime.md)).
Then the user's report of 2026-11-15, "the remix Alt+X menu can not be opened in field game and other users ... Alt+X will disable control to the game, but the remix menu is not drawn": with frame generation on, the menu and the HUD were drawn into the HUD-less copy patch 0094 blits last: [altx-menu-report.md](altx-menu-report.md), by Claude, runtime patch 0096, on the branch `altx-menu`.
Then GitHub issue 12, a Radeon RX 9060 XT crashing with 0xC0000005 at the main menu and in maps: `LockImage` resolved every single-sample read-back into itself under MSVC: [issue12-amd-resolve-report.md](issue12-amd-resolve-report.md), by Claude, runtime patch 0097, on the branch `issue12-lockimage`.
Then, found while investigating the field's crashes at a level change (the brief of 2026-11-15): the About tab read the asset replacer's secret replacements while DXVK's command thread rebuilt them, a crash soon after a start or at a level change in a start that had just deployed a new map pack: [secrets-race-report.md](secrets-race-report.md), by Claude, runtime patch 0098, on the branch `secrets-race-0098`.
Then the user's request of 2026-11-15 ("make skybox enhancement, add a sky editor in the tab to allow user to customize how each element in the night sky looks (allow changing brightness of stellar elements). Note if the night sky is a whole picture, don't proceed and report honestly"): the night sky is not one picture, but its constellations were baked into the nebula; each layer now has a brightness and a colour, the constellations a layer of their own, and the companion a Night sky editor page: [night-sky-editor-report.md](night-sky-editor-report.md), by Claude, runtime patch 0099, on the branch `night-sky-editor` ([ADR 0227](../decisions/0227-the-night-sky-editor.md)).
Then the user's go-ahead of 2026-11-15 ("Yes, please translate them") to translate the Remix menu's 98 texts the upstream merge brought, found behind while building patch 0099: [remix-menu-i18n-report.md](remix-menu-i18n-report.md), by Claude, runtime patch 0100, on the branch `remix-menu-i18n`.
Then the user's report of 2026-11-16 (a black region on an imported character's skirt under RTX, "hypothesis is due to clipping", and whether a general fix can be applied): [backface-twins-report.md](backface-twins-report.md), by Claude, the Model Hotloader's natives rebuilt (back-face copies deform with the layer facing outside, ADR 0228), on the branch `backface-twins`.
Then the user's QoL requests of 2026-11-16 (ToPBR on the map's own surfaces by default with a range to choose, marked experimental; a three-second hold before a dance returns to the reference pose; an option for how hard a dancing NPC pushes props): [qol-2026-11-16-report.md](qol-2026-11-16-report.md), by Claude, the fixes' fourteenth native patch and package changes, on the branch `qol-topbr-scope-dance` ([ADR 0229](../decisions/0229-topbr-takes-the-maps-own-surfaces-unless-the-player-widens-it.md), [ADR 0230](../decisions/0230-a-dance-holds-its-last-pose-and-its-bodies-weigh-its-ragdoll.md)).
Then the user's request of 2026-11-16 to ship Linlong's RTX package with the main package: [linlong-pbr-report.md](linlong-pbr-report.md), by Claude, package only, on the branch `linlong-pbr` ([ADR 0231](../decisions/0231-linlongs-rtx-pbr-ships-with-the-model-hotloader.md)).
Then the user's request of 2026-11-16 for a mesh separator (a piece of a vanilla or imported model spawned as a prop with generated physics; the design made with the user through three rounds of questions): [mesh-separator-report.md](mesh-separator-report.md) with its [plan](mesh-separator-plan.md), by Claude, the Model Hotloader's natives and Lua, on the branch `mesh-separator` ([ADR 0232](../decisions/0232-the-mesh-separator.md)); its last section, the selection in the editor only, on `separator-overlay` ([ADR 0233](../decisions/0233-the-mesh-separator-selects-in-its-editor.md)).

Then the user's report of 2026-11-16 on Imported game PBR (a blank list, no word of a character's Remix mod) and the animation player's music (back with an NPC spawned later): [pbr-page-dance-music-report.md](pbr-page-dance-music-report.md), by Claude, package only (the fixes' and the motion importer's Lua), on the branch `pbr-panel-dance-music`.
Then the repository review of 2026-11-16 (30 findings; "The user approved the fixes for the reported list"): [review-fixes-report.md](review-fixes-report.md), by Claude with five subagents, package only (runtime patches 0101-0104, the fixes' fifteenth patch, the Model Hotloader's natives and Lua, the VR module, the engine guard, the fixes' Lua, the material editor, the publisher), on the branch `review-lua-tools` ([ADR 0234](../decisions/0234-what-a-server-a-workshop-item-and-lua-may-reach.md)).
Then the user's request of 2026-11-16 for an uninstallation pop-up (a player who deleted `winmm.dll` and unsubscribed at the same time): [leftovers-popup-report.md](leftovers-popup-report.md), by Claude, package only (the companion's Lua and translations), on the branch `leftovers-popup` ([ADR 0235](../decisions/0235-a-window-when-rtx-is-left-without-its-loader.md)).
Then the user's report of 2026-11-16 on Linlong's RTX PBR (her hair's colour not uniform, the effect too weak): [linlong-pbr-tune-report.md](linlong-pbr-tune-report.md), by Claude, package only (the Model Hotloader part's `mods/mmdhl_pbr_linlong`) and the `mmd-remix-pbr` skill, on the branch `linlong-pbr-tune` ([ADR 0236](../decisions/0236-linlongs-pbr-an-evened-hair-texture-and-stronger-maps.md)).
Then developer debug views from Lua (found in that work: the debug module's `SetDebugView` went through `RemixConfig`'s list since ADR 0234): [debug-views-report.md](debug-views-report.md), by Claude, package only (the debug module 0.2.2, its source patch 0004), on the branch `claude/suspicious-jennings-845d66` ([ADR 0237](../decisions/0237-developers-set-remix-options-through-the-debug-modules-developer-gate.md)).
Then the user's request of 2026-11-16 for a second load speed-up round ("the game usually takes 2-3 minutes to load, if this can be further decreased, we can save a lot of time for the user"), investigated first (the plan with its measurements in the main checkout's `out/load-speedup-2/PLAN.md`), then the four items the user chose ("H1, A2, H2, H3"): [load-speedup-2-report.md](load-speedup-2-report.md), by Claude, package only (the Model Hotloader's Lua, the load accelerator's module and add-on, the companion's menu line), on the branch `load-speedup-2` ([ADR 0238](../decisions/0238-the-hotloaders-map-start-work-once-and-after-the-map-runs.md), [ADR 0239](../decisions/0239-the-load-accelerator-caches-links-junctions-and-character-packs.md)).
Then the user's request of 2026-11-17 for the second plan's remaining items ("Let's also do the remaining 6 points in the plan. Every second matters"; the loader items then rejected): [load-speedup-3-report.md](load-speedup-3-report.md), by Claude, package only (the load accelerator's module and add-on, the companion's load overlay), on the branch `load-speedup-3` ([ADR 0240](../decisions/0240-arc9s-attachment-icons-decoded-when-first-drawn.md), [ADR 0241](../decisions/0241-the-load-overlay-names-the-slowest-lua-callbacks.md), [ADR 0242](../decisions/0242-what-a-load-reads-read-ahead-for-the-next.md)); S1 in `remix-workers-report.md` on its own branch, `remix-workers`.
Then the user's request of 2026-11-17 ("Make invisible models have no collision": other add-ons' invisible entities in imported characters' hair and clothing physics; Enhanced Death Animations the example): the scene capture leaves out what nobody can see: [invisible-colliders-report.md](invisible-colliders-report.md), by Claude, package only (the Model Hotloader's `secondary_collision.lua`, one line of the VR add-on), on the branch `invisible-colliders` ([ADR 0245](../decisions/0245-mmd-hair-and-clothing-leave-out-what-nobody-sees.md)).
Then the user's request of 2026-11-18 (servers that refuse `render.GetDXLevel()` below 90 refused RTX players; "As per our plan", their R24 item 1.1): in multiplayer games the RTX package answers the DirectX level the game was started at, set up before any server's Lua: [multiplayer-dxlevel-report.md](multiplayer-dxlevel-report.md), by Claude, package only (the companion's prelude script and render guard, the RTX client module's prelude hook), on the branch `multiplayer-dxlevel` ([ADR 0246](../decisions/0246-the-directx-level-servers-see.md)).
Then the user's report of 2026-11-19 (the game crashed when they typed `disconnect` to go back to the main menu; the seventh field crash of its kind) and their choice of the guard: before the game leaves threaded rendering, the engine guard drops queued render calls whose object is gone and logs them: [render-queue-check-report.md](render-queue-check-report.md), by Claude, package only (the engine guard), on the branch `render-queue-check` ([ADR 0247](../decisions/0247-queued-render-calls-checked-before-the-game-leaves-threaded-rendering.md)).
Then the user's request of 2026-11-20 ("replace other map's skybox to our own RTX skybox by default, but we also allow user to switch back to the map (3D) skybox if applicable. Display a chat message about this when map join"; the gm_stelliferous confusion; a map's own sky above the RTX sky) and their three answers: the RTX sky by default, the map's own sky with its 3D skybox per map, a map's RTX version's sky (its add-on's or a sky file's) above the RTX sky, one chat line at each map's start: [map-sky-report.md](map-sky-report.md), by Claude, package only (the companion), on the branch `map-sky` ([ADR 0249](../decisions/0249-which-sky-a-map-shows.md)).
Then the user's request of 2026-11-21 ("In the advanced mmd player, camera section, add a convenience function, default on, when in camera motion, hide the player in the world"): the Camera tab's "Hide yourself during camera motion", your body, what you hold and wear, the RTX fixes' body and weapon copies and your RTX flashlight's light left out of the shot while each camera frame draws, on your screen only: [mmd-camera-hide-report.md](mmd-camera-hide-report.md), by Claude, package only (the character motion importer, one hook in the fixes' flashlight), on the branch `mmd-camera-hide-player` ([ADR 0250](../decisions/0250-hide-yourself-during-camera-motion.md)).
Then the user's "Do this task here" of 2026-11-21 for the camera runs' two findings: the RTX fixes' weapon copy no longer draws the held weapon before the frame (with it, third-person views lost their path tracing), and the Model Hotloader's scene capture handles entities without a model scale; then the weapon copy draws only with its private textures, so nothing of you shows in your own first-person view: [shadow-copies-report.md](shadow-copies-report.md), by Claude, package only (one file of the fixes, one of the Model Hotloader), on the branch `local-shadow-fixes` ([ADR 0251](../decisions/0251-the-weapon-copy-draws-nothing-before-the-frame.md), [ADR 0252](../decisions/0252-the-weapon-copy-draws-only-with-its-private-textures.md)).
Then the user's report of 2026-11-21 ("Disconnecting from a map / server still causes fast termination crash, when a session is long / with lots of things spawned"): the check of 2026-11-19 had run and passed every call, and the 660th queued call was written over while the game ran the calls before it; the engine guard now also watches that run, puts written-over calls back, skips changed ones and logs what ran before: [render-run-check-report.md](render-run-check-report.md), by Claude, package only (the engine guard), on the branch `render-run-check` ([ADR 0254](../decisions/0254-queued-render-calls-checked-again-while-the-game-runs-them.md)).
Then the user's report of 2026-11-21 ("the game is laggy for each item" after a fresh subscription to a content pack; "optimize this lag and the speed of installation"): the Model Hotloader installs a pack's models several at once, its asset checks side by side below normal priority, and adds installed models to the library without rebuilding it for each; package only, the Hotloader's natives rebuilt: [pack-install-report.md](pack-install-report.md) ([ADR 0255](../decisions/0255-workshop-models-install-several-at-once.md)).
Then a Workshop report of 2026-11-21 ("What is the "default texture pack is not ready" thing in the middle of my screen?"; another player found DLib, Workshop 1153306104, caused it) and the user's "Please investigate what is the problem and address it": DLib replaces the game's hook library when it loads, after the early render guard, which lost its whole hook layer (MineMod's line of GitHub issue 5 came back); the guard now takes its place inside DLib's own `hook.Reconstruct` and `hook.Call2`: [dlib-hooks-report.md](dlib-hooks-report.md), by Claude, package only (the render guard), on the branch `dlib-hooks` ([ADR 0256](../decisions/0256-the-guard-inside-dlibs-hook-library.md)).
Then the follow-up the DLib check named (2026-11-21): ULib (ULX's library, Workshop 557962238) writes its own hook library over the render guard's `hook.Call` and `hook.Add` from its client autorun, which took the guard's hook layer away in every game with ULib as DLib's takeover did; the guard now works inside ULib's records, watching its priority lists, with its own depth pass and frame hooks at ULib's priorities, and the lag report times what a ULib record holds: [ulib-hooks-report.md](ulib-hooks-report.md), by Claude, package only (the render guard and the lag report), on the branch `ulib-hooks`, built on `dlib-hooks` ([ADR 0257](../decisions/0257-the-guard-inside-ulibs-hook-library.md)).
Then the follow-up the content packs' install report left (with the spawn menu open, each library update of a pack's install still rebuilt the library window's whole list): the window brings the rows of the characters `library.Add` listed up to date alone, new ones and ones a package takes over, as a rebuild would show them; package only, on top of ADR 0255's uncommitted state: [library-rows-report.md](library-rows-report.md) ([ADR 0258](../decisions/0258-the-library-window-adds-rows-for-new-characters.md)).
Then the user's request of 2026-11-22 ("Update the animation player to improve the experience on imported models. Currently, the imported models' animation needs constantly rebuilt between game sessions."): the Advanced MMD Animation Player names a Model Hotloader carrier's builds after the build model of its skeleton, so a character resized, imported again or updated finds the motions built before, in the same session and the next; expression mappings follow; earlier builds adopted once; by Claude, package only, on the branch `mmd-built-keys`: [mmd-shared-builds-report.md](mmd-shared-builds-report.md) ([ADR 0259](../decisions/0259-imported-characters-share-their-builds-across-carriers.md)).
Then the user's request of 2026-11-22 ("during installation, when the payload is being unpacked, there might be risk that the user's disk is nearly full and a full disk will cause a failure. Without modifying the loader, try to handle this situation"): the loader already refuses before it unpacks and keeps the installed versions; the companion's menu now says so with the numbers, and warns before an update would not fit, from the RTX client module's new `disk_space()`; by Claude, package only, on the branch `disk-space-notice`: [disk-space-report.md](disk-space-report.md) ([ADR 0260](../decisions/0260-the-package-says-when-the-disk-is-too-full-for-updates.md)).
Then the user's report of 2026-11-23 ("The game still face a fast termination crash after some playing on disconnect"): three more field crashes after ADR 0254; the queued call was intact and its target gone, a material-variable setter whose variable the RTX fixes' map-exit cleanup had destroyed with `UncacheAllMaterials`; the engine guard runs the main thread's queued calls through the queued context's own flush before the cleanup, skips calls on a material variable that is gone, and logs as events happen; investigated, reproduced and validated by Claude, implemented and reviewed by Opus 5.5 subagents, package only, merged to `main`: [disconnect-uncache-report.md](disconnect-uncache-report.md) ([ADR 0261](../decisions/0261-queued-render-calls-run-before-the-map-exit-cleanup.md)).
Then the user's "Yes, fix it" of 2026-11-23 for the same fault in the `rtx_flush_textures` console command: the RTX fixes' texture cleanup, also reached by the console command and by the Lua global `RTX_CleanupMapTextures`, let the render thread run setters queued before its uncache on destroyed variables in the middle of a game (PoC: exit 0xC0000005); the fixes' sixteenth native patch `cleanup-drain` has the cleanup ask the engine guard's exported flush itself, whoever calls it, and skip the purge when nobody can make sure; the hook calls the cleanup alone again; reproduced and validated by Claude, implemented and reviewed by Opus 5.5 subagents, package only, merged to `main`: [cleanup-drain-report.md](cleanup-drain-report.md) ([ADR 0262](../decisions/0262-the-texture-cleanup-runs-the-queued-render-calls-itself.md)).
Then the user's report and request of 2026-11-24 ("When I forgot to put PBR into the folder of a pmx, and I reimported it in the same session, PBR are not applied." and "allow user to hide all the debug menu (motion and camera) but keep in debug mode, so user can take screenshot or move"): an unchanged PMX imported again keeps its asset id and the RTX fixes kept the first "no maps" answer for the session; a finished import or Reload now has the fixes submit the character's materials again and the module forget that model's folder scans and texture answers (the fixes' seventeenth native patch `game-rescan`); and the MMD animation player's Hide windows keeps debug mode; reproduced and validated by Claude, the native patch by an Opus 5.5 subagent, package only, merged to `main`: [reimport-pbr-debug-windows-report.md](reimport-pbr-debug-windows-report.md) ([ADR 0263](../decisions/0263-a-re-import-looks-at-the-models-folder-again.md), [ADR 0264](../decisions/0264-hide-the-debug-windows-and-stay-in-debug-mode.md)).
Then the user's request of 2026-11-24 ("Investigate and Address https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/14 if this is a problem" and "The most recent dxvk carries a few useful fixes. Please up our package's remix version and test carefully."): GitHub issue 14 not reproduced (a mod in its format applies with ToPBR off and on; a reply on the issue asks for the reporter's Remix log), and NVIDIA's dxvk-remix `main` of 2026-11-23 merged as runtime patch 0106 (Remix API 0.1000.3), with a crash the PoC found in the first build fixed in the patch, tested in the PoC: [upstream-1123-report.md](upstream-1123-report.md), by Claude, package only, on the branch `upstream-1123` ([ADR 0265](../decisions/0265-the-runtime-merges-upstream-main-of-2026-11-23.md)).
Then the open item of that testing (2026-11-24): release QA's `map-glass` and `spawned-glass` failed with every package because their probes counted the entities of Glass-Rewrite-Remix, which G1 replaced on 2026-11-01, while the glass broke; the probes now count what the player sees of G1 and both sessions pass on the PoC and in the field: [release-qa-glass-report.md](release-qa-glass-report.md), by Claude, tools only.
Then the user's report of 2026-11-25 ("the ragdoll's mmd physics, when spawn or reset, started up at an unexpected position far away from the model"): PMX rigid bodies without a bone (skirt lattices, chest helpers) started at the map's origin at every reset and their joints dragged the skirt across the map; each now rides with the bone of the nearest boned body through its joints: [boneless-bodies-report.md](boneless-bodies-report.md), by Claude, the Model Hotloader's natives, package only ([ADR 0266](../decisions/0266-a-body-without-a-bone-starts-with-the-character.md)).
Then the plan's item S1 (the user's request of 2026-11-17 to do the plan's remaining items): Remix's geometry workers sleep when idle instead of keeping two cores busy: [remix-workers-report.md](remix-workers-report.md), by Claude, runtime patch 0105 (fork branch `claude/remix-workers`), on the branch `remix-workers` ([ADR 0243](../decisions/0243-the-geometry-workers-sleep-when-idle.md)).
Then the user's request of 2026-11-14 after the runtime update ("Fix issue #1", and the PBR note: one line, Hide, hidden after ten seconds, a button to hide it forever): Source eyes show their irises (Remix's eye shading on, the fixes' thirteenth patch keeping the eye's TexGen to its draw) and the note as asked, checked in the PoC: [issue1-eyes-report.md](issue1-eyes-report.md), by Claude, package only, on the branch `issue1-pbr-note` ([ADR 0219](../decisions/0219-the-pbr-note-one-line-three-buttons-ten-seconds.md), [ADR 0220](../decisions/0220-source-eyes-show-their-irises.md)).
Then the user's request of 2026-11-14 ("Make the dxvk-remix up-to-date from upstream. Test in game and post to github and workshop."): NVIDIA's dxvk-remix `main` merged as runtime patch 0093, with the fork's API line kept compatible, tested in the PoC: [upstream-runtime-report.md](upstream-runtime-report.md), by Claude, package only, on the branch `upstream-1114` ([ADR 0218](../decisions/0218-the-runtime-follows-upstream-dxvk-remix-main.md)).
Then the user's request of 2026-11-14 ("Enhance the skybox about the moon, the moon should be visible during the day
given correct moon phase"): the moon by day, as bright as the real one at its phase, runtime patch 0090 and the
companion's Moon by day slider: [moon-by-day-report.md](moon-by-day-report.md), by Claude, package only, on the branch
`qol-moon`, merged into `main` with the round (`qol-1114`) without an in-game check, on the user's "Commit and push" ([ADR 0207](../decisions/0207-the-moon-by-day.md)).

On the same branch, the user's request of 2026-11-14 to trace "0xC0000005", the crash most players report: the
investigation's clusters and the runtime's fixes, upstream dxvk-remix `c1a891bf85` ported (patch 0091) and no sent
message handled inside Present (patch 0092): [crash-0xc0000005-report.md](crash-0xc0000005-report.md), by Claude,
package only, merged into `main` with the round (`qol-1114`) without an in-game check, on the user's "Commit and push"
([ADR 0216](../decisions/0216-the-runtimes-pipeline-handle-race-and-in-present-message-dispatch-fixed.md)).

Beside it, the user's report of 2026-11-10 on the Model Hotloader's imports (a static prop's slow physics, no
percentage, a crash once the importer showed a new import): [hotloader-import-report.md](hotloader-import-report.md),
by Claude (no Codex). Its follow-up, the fixes part's Seamless Portals off the same crash path:
[portals-render-mesh-report.md](portals-render-mesh-report.md).

Before it, R27, the user's report of 2026-11-09 (HUD add-ons that turned the screen white under RTX:
HUD Mk.2's "depth-only" colour target and the render guard's refused bindings): [R27-report.md](R27-report.md),
done by Claude with a Claude subagent for the review (no Codex).

Before it, R26, the user's request of 2026-11-09 (the sky without a horizon, for universe and
floating-island maps; faster map loads with hundreds of add-ons, the load accelerator, in RTX starts):
[R26-report.md](R26-report.md), done by Claude with Claude subagents for the sky option and the review (no
Codex).

Beside it, a diagnosis of GitHub issue #2 (lag, high RAM use, a game that lingers after a crash) with a player's 654
Workshop add-ons: [issue-2-memory-report.md](issue-2-memory-report.md), by Claude; R28 made its fixes 1 to 4 and 7,
and says what is left of 5 and 6.

Before it, R25, the user's report of 2026-11-09 (a spawn-menu icon left on the screen by a drag GMod
never ended; ARC9's magnified scopes path traced through a raytraced render target; ARC9's gun path traced, its
screen reads and 2D before the view model skipped): [R25-report.md](R25-report.md), done by Claude with Claude
subagents for two reviews (no Codex).

Before it, R24, the user's follow-up of 2026-11-08 (the multiplayer notice as Lua in the add-on;
ARC9 view models' stickers, gun screens and DirectX warning; view model materials through the pipeline; what a
map load is doing, in an overlay; load time measured): [R24-report.md](R24-report.md), done by Claude with one
Claude subagent for the review (no Codex).

Before it, R23, the user's report of 2026-11-08 (an engine guard and start-up watchdog for
"Starting Lua" hangs, ARC9 under RTX; Wuthering Waves game maps; a PBR progress notice; the material
editor's tabs; the skills; the multiplayer notice on a loader branch awaiting approval):
[R23-report.md](R23-report.md), done by Claude with one Claude subagent (no Codex).

Before it, R22, the user's item 52 (a loading window while the first start unpacks the
package, loader 0.16.0; the frame generation hint also at the top right): [R22-report.md](R22-report.md),
done by Claude alone at the user's request (no Codex).

Before it, R21, the user's two requests after R20's release (Blood Overhaul's resources by
permission; no Hotloader warning after game updates): [R21-report.md](R21-report.md), with its
[plan](R21-plan.md) and the task reports ([A](R21-A-report.md), [B](R21-B-report.md)), then the 4K GPU
timeout during a map load, closed as not reproducible ([R21-C](R21-C-report.md)).

Before it, R20, the user's report of 2026-11-06 (items 44-51), loader 0.15.0:
[R20-report.md](R20-report.md), with its [plan](R20-plan.md) and the task reports
([A](R20-A-report.md), [B](R20-B-report.md), [C](R20-C-report.md), [D](R20-D-report.md),
[E](R20-E-report.md), [Q](R20-Q-report.md)), then the field check of the published package
([R20-F](R20-F-report.md)) and the fix it led to, the toolgun display at night ([R20-T](R20-T-report.md)).

R20-T diagnoses the night field finding and fixes the toolgun's HUD material depth state:
[brief](R20-T-toolgun-night.md), [report](R20-T-report.md), branch `r20-toolgun`. The report keeps
the 4K before/after views, older-runtime comparison, native RTX-off cases and preservation receipts.

Before it, R19: the pre-release review's findings fixed and release v0.14.0: [R19-report.md](R19-report.md), with its [plan](R19-plan.md) and the [verified review](R19-review.md); before it R18, R17's sky limits addressed (thin decks that close, a middle deck with its own patches, sun dogs and the other ice halos, a milky haze, a longer twilight): [R18-report.md](R18-report.md); before it R17, a sky that fits the weather (cloud genera for each weather, a sun disc, a high cloud layer) and the package workflow started by hand: [R17-report.md](R17-report.md); before it R16, the sky at a map's start and the RTX package built on GitHub with every native binary and a hash report: [R16-report.md](R16-report.md); and R15, imported characters' painted shadows and solid hair, then the loader's release candidate: [R15-report.md](R15-report.md).

The latest QoL batch fixes [player bodies, arms and shadows](../decisions/0043-player-body-viewmodel-and-shadows.md).
The previous batch adds legacy Remix migration in loader 0.8.0. GarrysMod_RTX_c now runs our implementation and is no longer the classic baseline.

When a milestone moves to another agent (or person), the giver writes a **brief** here and the
receiver writes a **report** here when done or blocked. Both are committed on the milestone branch,
so the next agent has the full story without the chat transcripts.

R20-B handover: [R20-B-report.md](R20-B-report.md), including the sky migration, startup hint consumer,
and the native live-readback requirement that remains open.

| Milestone | Brief | Prompt | Report | Assignee | Branch / worktree |
|---|---|---|---|---|---|
| GL · Broken glass on large maps | Task GL, 2026-11-28 | | [GL report](glass-big-maps-report.md) | Codex, PoC check by Claude | `glass-big-maps` in `out/worktrees/glbig` |
| M1 inert bootstrap | [M1-handover.md](M1-handover.md) | [M1-codex-prompt.md](M1-codex-prompt.md) | [M1-report.md](M1-report.md), [review](M1-review.md) | Codex | `m1-bootstrap` in `H:\BACKUP_20260815\Modding\!NVIDIA-RTX-Remix\out\worktrees\m1-bootstrap` (user-selected output root); merged into `main` 2026-10-27 |
| M2 core + CLI | (none: Claude, who wrote the plan) | | (none: evidence in the [roadmap](../ROADMAP.md) M2 row) | Claude | `m2-core` in the main checkout; merged into `main` 2026-10-27 |
| M3 deployer | (none: Claude; design in [ADR 0007](../decisions/0007-transactional-deployment.md)) | | (none: evidence in the [roadmap](../ROADMAP.md) M3 row) | Claude | `m3-deployer` in the main checkout; merged into `main` 2026-10-27 |
| M4 activation | [M4-handover.md](M4-handover.md) | [M4-codex-prompt.md](M4-codex-prompt.md) | [M4-report.md](M4-report.md), [review](M4-review.md) | Codex; parts 1-2 and review fixes by Claude | `m4-activation` in the main checkout; merged into `main` 2026-10-28 |
| M5 RTX fixes | [M5-plan.md](M5-plan.md) (no handover: Claude planned and built it) | | [M5-report.md](M5-report.md) | Claude | `m5-rtx-fixes` in the main checkout; merged into `main` 2026-10-28 with M6 |
| M6 Workshop route | (in the roadmap row; Claude) | | [M6-report.md](M6-report.md) | Claude | committed with M5 on `m5-rtx-fixes` (shared files); merged into `main` 2026-10-28 |
| M7 field install | [M7-plan.md](M7-plan.md) | | [M7-report.md](M7-report.md) | Claude | `m7-field` in the main checkout; merged into `main` 2026-10-28 |
| R3 whole-repo review: robustness, stability, bugs | [R3-handover.md](R3-handover.md) | [R3-codex-prompt.md](R3-codex-prompt.md) | [R3-report.md](R3-report.md) (Codex), [triage](R3-triage.md) (Claude) | Codex; triage and fixes by Claude | report on `r3-review` in `H:\BACKUP_20260815\Modding\!NVIDIA-RTX-Remix\out\worktrees\r3-review`; fixes on `r3-fixes` in `out\worktrees\r3-fixes`, from the report; merged into `main` 2026-10-29 |
| QoL updates (from 2026-10-29) | [QoL-handover.md](QoL-handover.md): state, features, limitations, standard, test protocol, pitfalls | (the user's requests) | [QoL-report.md](QoL-report.md) | Codex Astra | one branch and worktree per change under `out\worktrees`, from `main` at the brief's commit |
| R4 review and field QA of the QoL batch | (the user's request, 2026-10-31) | | [R4-review.md](R4-review.md): findings, the user's four reports, field QA, the release run | Claude (lead), seven read-only reviewers and six fix branches | `r4-review-qa` in `out\worktrees\r4`, merged from `r4-legacy`, `r4-startup`, `r4-rtxdebug`, `r4-runtime`, `r4-companion`, `r4-motion`; merged into `main` 2026-10-31 (loader 0.10.1) |
| R5 QoL round | (the user's report, 2026-10-31) | | [R5-qol.md](R5-qol.md): the night sky line, loose broken glass, Workshop packs over own imports, the RTX normals checkbox, the content pack checks, the stability proposal | Claude (lead), a glass agent and stability researchers | `r5-qol` in `out\worktrees\r5`, with `r5-glass` merged |
| R6 performance and stability | [R6-plan.md](R6-plan.md) | six briefs: [T1](R6-T1-loader-layers.md), [T2](R6-T2-evidence-telemetry.md), [T3](R6-T3-companion-docs.md), [T4](R6-T4-runtime-logs.md), [T5](R6-T5-fixes-memlimits.md), [T6](R6-T6-performance-tiers.md) | [R6-report.md](R6-report.md): what was built, the reviews, PoC QA and tier measurements, open issues | Codex (gpt-6.1-sol) through the Claude Code plugin; Claude as project manager | `r6-t1-layers` ... `r6-t6-tiers` in `out/worktrees/` |
| C-16 steady eye-white brightness | [C16-plan.md](C16-plan.md) | two briefs: [C16-A runtime](C16-A-runtime.md), [C16-B content](C16-B-content.md) | [C16-report.md](C16-report.md): what was built, the review, the PoC measurements and tuning, the packs, open issues | Codex (gpt-6.1-sol); Claude as project manager | `c16-runtime`, `c16-content` in `out/worktrees`, integrated on `c16-int` |
| G1 glass overhaul | [G1-plan.md](G1-plan.md) | two briefs: [G1-A Lua](G1-A-lua.md), [G1-B native](G1-B-native.md); fix passes [1](G1-fix-pass.md), [2](G1-fix-pass-2.md) | [G1-report.md](G1-report.md): what was built, the integration findings and fixes, the PoC measurements (old and new system), open issues | Codex (gpt-6.1-sol); Claude as project manager | `g1-lua`, `g1-native` and their fix branches in `out/worktrees`, integrated on `g1-int` |
| R7 the user's report of 2026-11-01 | [R7-plan.md](R7-plan.md) | three briefs: [R7-A MMD alpha under Remix](R7-A-mmd-alpha.md) (after Claude's investigation), [R7-B crash report and diagnostics](R7-B-crash-diagnostics.md), [R7-C glass interaction](R7-C-glass-interaction.md) | [R7-report.md](R7-report.md) (with [R7-A](R7-A-report.md), [R7-B](R7-B-report.md), [R7-C](R7-C-report.md)) | Codex (gpt-6.1-sol); Claude as project manager | `r7-crash-diag`, `r7-glass-interact` in `out/worktrees`, integrated on `r7-int` |
| R11 automatic PBR (2026-11-02) | [R11-plan.md](R11-plan.md) | one brief: [R11-A automatic PBR for vanilla Source materials and imported game characters](R11-A-autopbr.md) | [R11-report.md](R11-report.md) (with [R11-A](R11-A-report.md)) | Codex (gpt-6.1-sol); Claude as project manager | `r11-autopbr` in `out/worktrees`, with the fixes branch `codex/r11-autopbr` in `out/worktrees/r11-fixes` |
| R12 the user's report after R11-B (2026-11-02) | [R12-plan.md](R12-plan.md) | four briefs: [R12-A NPCs after a re-import](R12-A-hotloader-npc.md), [R12-B game PBR by texture features and manual overrides](R12-B-game-pbr-matching.md), [R12-C VRAM](R12-C-vram.md), [R12-D manual eye whites](R12-D-eye-white-assignment.md); a follow-up after review: [R12-B2 straight-alpha decoding and mask evidence](R12-B2-decode-and-masks.md) | [R12-report.md](R12-report.md) (with [R12-A](R12-A-report.md), [R12-B and B2](R12-B-report.md), [R12-C](R12-C-report.md), [R12-D](R12-D-report.md)) | Codex (gpt-6.1-sol); Claude as project manager | `r12-hotloader`, `r12-pbr` (fixes `codex/r12-pbr` in `out/worktrees/r12-fixes`), `r12-vram`, `r12-eyes` in `out/worktrees`, integrated on `r12-int` |
| R14 noclip and glass, the guide (2026-11-03) | [R14-plan.md](R14-plan.md) | one brief: [R14-H the guide and the help wording](R14-H-guide.md) | [R14-report.md](R14-report.md) (with [R14-H](R14-H-report.md)) | Claude (scheduled task r14-after-r13), then the main session: R14-G by Claude, R14-H by a Claude subagent, R14-T (text check and translations) by Codex | `r14` in `out/worktrees/r14`; then `r14-guide`, integrated on `r14-int` |
| R15 painted shadows, solid hair, the release candidate (2026-11-04) | [R15-plan.md](R15-plan.md) | none | [R15-report.md](R15-report.md) | Claude in the main session; Codex translated | `r15` in `out/worktrees/r15` |
| R16 the sky at a map's start, the RTX package built on GitHub (2026-11-04) | [R16-plan.md](R16-plan.md) | none | [R16-report.md](R16-report.md) | Claude in the main session; Codex translated | `r16` in `out/worktrees/r16` |
| R17 a sky that fits the weather, the package workflow by hand (2026-11-05) | none (the request is quoted in the report) | none | [R17-report.md](R17-report.md) | Claude in the main session and a Claude research subagent; Codex translated | `r17` in `out/worktrees/r17` |
| R19 the pre-release review's findings fixed, release v0.14.0 (2026-11-05) | [R19-plan.md](R19-plan.md), from the [verified review](R19-review.md) | seven part briefs in the plan | [R19-report.md](R19-report.md) (with [R19-L](R19-L-report.md), [R19-R](R19-R-report.md), [R19-X](R19-X-report.md), [R19-E](R19-E-report.md), [R19-H](R19-H-report.md), [R19-G](R19-G-report.md), [R19-T](R19-T-report.md)) | Claude subagents; Claude as project manager; Codex reviewed (the user's request) | `r19-loader`, `r19-runtime`, `r19-fixes`, `r19-editors`, `r19-hotloader`, `r19-glass`, `r19-tooling` in `out/worktrees`, integrated on `r19-int` (runtime `claude/r19-review-fixes` in `out/worktrees/r17/out/runtime-src`) |
| R20 the user's report of 2026-11-06 (items 44-51) | [R20-plan.md](R20-plan.md) | four briefs: [R20-A the loader update reminder and the multiplayer warning](R20-A-loader-menu.md), [R20-B the upscaling hint and the sky's new defaults](R20-B-companion-qol.md), [R20-C Dynamic Toolgun Screen and Blood Overhaul RTX, realistic blood impacts](R20-C-blood-and-toolgun.md), [R20-D particle and decal add-ons under RTX, the dupe icon](R20-D-render-compat.md); added during the round: [R20-E a live upscaling readback](R20-E-upscaling-readback.md), [R20-Q integration QA](R20-Q-integration-qa.md) | [R20-report.md](R20-report.md) (with [A](R20-A-report.md), [B](R20-B-report.md), [C](R20-C-report.md), [D](R20-D-report.md), [E](R20-E-report.md), [Q](R20-Q-report.md)) | Codex (gpt-6.1-sol, effort max, priority tier); Claude as project manager | `r20-menu`, `r20-qol`, `r20-blood`, `r20-render`, `r20-native`, `r20-qa` in `out/worktrees`, integrated on `r20-int` in `out/worktrees/r20` (runtime `claude/r20-int` in `out/worktrees/r17/out/runtime-src`) |
| R18 R17's sky limits addressed (2026-11-05) | none (the request is quoted in the report) | none | [R18-report.md](R18-report.md) | Claude in the main session; Codex translated | `r18` in `out/worktrees/r18` (runtime in `out/worktrees/r17/out/runtime-src`) |
| R13-D the option crash (2026-11-03) | (the R13 report's open item) | (none) | [R13-D-report.md](R13-D-report.md) | Claude, a side session of R13's project manager | `r13-option-lock` in `out/worktrees/r13-option-lock` (runtime `claude/r13-option-lock` in `out/worktrees/r12-vram/out/runtime-src`) |
| R13 less RAM and VRAM (2026-11-03) | [R13-plan.md](R13-plan.md) | three subagent tasks: R13-M compact game maps and reuse across versions, R13-A characters on first use and the lag trigger, R13-B the runtime's texture memory; R13-C memory profiles by Claude | [R13-report.md](R13-report.md) (with [R13-M](R13-M-report.md), [R13-A](R13-A-report.md), [R13-B](R13-B-report.md)) | Claude subagents; Claude as project manager (no Codex, as the user asked) | `r13-maps` (fixes `claude/r13-maps` in `out/worktrees/r12-fixes`), `r13-hotloader`, `r13-runtime` (runtime `claude/r13-runtime` in `out/worktrees/r12-vram/out/runtime-src`) in `out/worktrees`, integrated on `r13-int` |
| R13-F material preloads at their first draw (2026-11-03) | ([R13-P-report.md](R13-P-report.md) section 5.1, [ADR 0102](../decisions/0102-character-pbr-maps-stay-preloaded.md)) | (none: a Claude session started by the R13-P session) | [R13-F-report.md](R13-F-report.md): runtime patch 0030 and the A/B, same look, the hitch measured and accepted by the user ([ADR 0103](../decisions/0103-material-preloads-load-at-their-first-draw.md)) | Claude | this session's worktree `.claude/worktrees/vibrant-perlman-d01bce` (branch `claude/vibrant-perlman-d01bce`); runtime `claude/r13-first-draw-0030` (measured as `claude/r13-first-draw`) in `out/worktrees/r10-eyes/out/runtime-src` |
| R13-P streaming character PBR maps (2026-11-03) | (the R13 open item "Preloaded Remix mods", [R13-report.md](R13-report.md#open-items-and-follow-ups)) | (none: a Claude session started by the R13 session) | [R13-P-report.md](R13-P-report.md): the A/B, streaming visible at every first appearance, generators unchanged ([ADR 0102](../decisions/0102-character-pbr-maps-stay-preloaded.md)) | Claude | `r13-preload` in `out/worktrees/r13-preload` |
| R11-B cached imported game maps (2026-11-02) | [R11-B brief](R11-B-cached-game-maps.md) | (the user's request) | [R11-B-report.md](R11-B-report.md) | Codex (gpt-6.1-sol); Claude as project manager | `r11-cache` in `out/worktrees/r11-cache`, fixes `codex/r11-autopbr` in `out/worktrees/r11-fixes` |
| R10 the user's character report (2026-11-02) | [R10-plan.md](R10-plan.md) | two briefs: [R10-E steady eye whites for imported characters](R10-E-eye-whites.md), [R10-H imported NPCs after a map change and VMD expressions](R10-H-hotloader-expressions.md) | [R10-report.md](R10-report.md) (with [R10-E](R10-E-report.md), [R10-H](R10-H-report.md)) | Codex (gpt-6.1-sol); Claude as project manager | `r10-eyes`, `r10-hotloader` in `out/worktrees` |
| R9 the user's glass report (2026-11-02) | [R9-plan.md](R9-plan.md) | one brief: [R9-G realistic fracture, instant breaks, sounds, water, blasts, stable pushes, a clear button](R9-G-glass.md); the CI fixes and the melee error are Claude's | [R9-report.md](R9-report.md) (with [R9-G](R9-G-report.md)) | Codex (gpt-6.1-sol); Claude as project manager | `r9-glass` in `out/worktrees` |
| R8 the user's report after R7 (2026-11-01) | [R8-plan.md](R8-plan.md) | two briefs: [R8-C vanilla graphics add-ons](R8-C-addon-compat.md), [R8-G glass under load, collision levels, follow-up hits](R8-G-glass.md); the character noise is Claude's (runtime patch 0018); [R8-B Backrooms native fixes](R8-B-backrooms-fixes.md) | [R8-report.md](R8-report.md) (with [R8-B](R8-B-report.md), [R8-C](R8-C-report.md), [R8-G](R8-G-report.md)) | Codex (gpt-6.1-sol); Claude as project manager | `r8-compat`, `r8-glass` in `out/worktrees`, integrated on `r8-int` |
| R1 whole-repo review | [R1-handover.md](R1-handover.md) | [R1-codex-prompt.md](R1-codex-prompt.md) | [R1-report.md](R1-report.md) (Codex), [triage](R1-triage.md) (Claude) | Codex; triage and fixes by Claude | report on `r1-review`; fixes on `r1-fixes`, both in `H:\BACKUP_20260815\Modding\!NVIDIA-RTX-Remix\out\worktrees\r1-review`, from `main` after `8f8a540`; merged into `main` 2026-10-28 |

G1-B implementation/offline validation is complete: [G1-B report](G1-B-report.md). G1-A and Claude's
integration/game acceptance remain separate from that native/debris report.

G1-B's post-game fix pass is complete for implementation/offline checks:
[G1-B fix report](G1-B-fix-report.md), branch `g1-native-fix`. Integration/game acceptance remains
with Claude; the report includes real-map import counts and before/after timing limits.

## Rules for briefs

- Self-contained for someone who has read [AGENTS.md](../../AGENTS.md) and nothing else.
- State scope, files the assignee may and may not touch, acceptance criteria, how to test, what to
  report, and when to stop and ask.
- Never rewrite an accepted decision record in a brief; point to it, or ask for a new one.

## Rules for reports

- What was built (files), decisions taken (with any new decision record), test evidence (commands
  and the lines that show success), deviations from the brief, open issues, questions for the user.
- Facts worth keeping also go into [docs/RESEARCH.md](../RESEARCH.md); the report links to them.
- A round goes into [docs/ROADMAP.md](../ROADMAP.md) and, dated, at the top of this file; never into AGENTS.md, whose
  Status changes only when what ships, what is in progress or what is withheld changes.

## Native package addon menu

The 2026-10-30 continuation of QoL adds loader 0.7.0's native-package warning suppression, blue cards
and Workshop descriptions. See [QoL-report.md](QoL-report.md#native-package-addon-cards-2026-10-30)
and [ADR 0039](../decisions/0039-native-package-addon-presentation.md). Source branch:
`codex/native-addon-menu`, worktree `out/worktrees/native-addon-menu`.

## Native map glass

The next QoL batch fixes Modern House glass disappearing without shards. Source branch:
`codex/map-glass`, worktree `out/worktrees/map-glass`. See
[QoL-report.md](QoL-report.md#modern-house-map-glass-2026-10-30) and
[ADR 0040](../decisions/0040-native-map-glass-debris.md).

## Hotloader DepthWrite errors

The QoL shader batch is on codex/hotloader-depth in out/worktrees/hotloader-depth. See
[QoL-report.md](QoL-report.md#hotloader-depthwrite-shader-errors-2026-10-30) and
[ADR 0041](../decisions/0041-hotloader-remix-depth-materials.md).

| R20-D render compatibility | [R20-D brief](R20-D-render-compat.md) | [shared plan](R20-plan.md) | [R20-D report](R20-D-report.md) | Codex | `r20-render` |


- [VR V2/V3/V4 report](VR-V4-report.md): the final state (merged 2026-11-12) first, then the
  rounds' history (Q4's partial results, the door-Use crash and its repair, round 5).
  [Q's hand-over to Claude](VR-V4-Q-resume.md).


- [Q4 reviewed fixes-module crash rule](VR-V4-crash-review.md): exception-context stack
  classification, read-only WER copy and one fresh retry. The authorized retry PID 50548
  reproduced the same known fixes crash; Q stopped without a third run. Complete
  acceptance, Index, measurements, parity and Release gate remain pending.
