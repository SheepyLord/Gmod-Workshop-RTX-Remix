# Roadmap

**2027-01-02 UTC · Surface Material (PBR) v2 on `feat/surface-pbr-v2`.**
Rebuilds automatic Surface PBR end-to-end: strict Source PBR / BFT / MWB detection fixing Silver Palace Alf and ARC9
weapons, full Source Phong/parallax/selfillum extraction, per-texel spatial multi-material PBR with skin protection,
calibrated POM height/emissive/anisotropy/thin-film, 4 GiB / Auto BC4+BC5 cache, `.mdl/.vvd/.vtx` UV-island
segmentation + in-game Sub-Region PBR Editor (`surface_regions.json`), and a cross-GPU ONNX Runtime DirectML
DINOv2-ViT-B/14-reg inference engine (`gpu_pbr/rtx_surface_gpu.dll`, `tools/surface_net_v2/`) with zero idle VRAM
([ADR 0796](decisions/0796-surface-pbr-v2-source-fidelity-and-full-channels.md),
[ADR 0797](decisions/0797-uv-island-segmentation-and-sub-region-rules.md),
[ADR 0798](decisions/0798-cross-gpu-directml-dinov2-surface-pbr-engine.md)).

**2027-01-01 UTC · GMod MCP field game and attach support on `feat/gmod-mcp-field`.**
Adds explicit opt-in (`allow_field=true`) field-game launching to `gmod_start` and live attach/detach (`gmod_attach`,
`gmod_detach`) for already-running games, including Steam-launched field games without `-condebug`, with v2 bridge
`Unload()` cleanup and zero writes to Steam depot files or `config.cfg`
([ADR 0795](decisions/0795-gmod-mcp-field-game-and-attach.md)). Developer tool only; no package change.

**2027-01-01 UTC · Repeated NPCs on `codex/character-identity-on-reuse`.**
Use the [current character record](decisions/0794-send-the-current-character-on-slot-reuse.md)
for a new citizen or Combine. Check the host and guest after the same
slot changes from an NPC carrier to a free ragdoll.

**2027-01-01 UTC · Overlapping contacts on `codex/character-contact-series`.**
Preserve the [strongest accepted landing](decisions/0792-keep-one-response-per-landing.md)
and the outcome of a [hit during a callback](decisions/0793-keep-an-accepted-injury-through-a-pain-listener.md).
Check real server notification order and controller handoff alongside
the repeatable contact and recoil cases.

**2027-01-01 UTC · Sleeping breath on `codex/character-refresh-continuity`.**
Keep the [quiet mix](decisions/0788-keep-quiet-breaths-under-a-partial-load.md)
through partial chest compression. The in-game comparison and the
listener fixture passed. Repeat the comparison on the packaged code.

**2027-01-01 UTC · Character continuity on `codex/character-refresh-continuity`.**
Keep a matching character through a [full client refresh](decisions/0787-keep-a-character-through-a-client-refresh.md).
The focused lifecycle cases passed. Repeat the two-viewer test on the
assembled package and check that a genuine removal still frees the model.

**2027-01-01 UTC · Guest character materials on `codex/character-listen-audio`.**
Keep [one processor per material feature](decisions/0786-keep-the-guests-material-registries.md).
Bound eyes, client-only outlines, alpha lists and texture budgets passed
the targeted checks. Inspect both rendered views on a fresh join.

**2027-01-01 UTC · Guest weather on `codex/character-listen-audio`.**
Keep the [guest's sky clock](decisions/0785-share-the-guests-weather-clock.md)
in step with rain on characters. Standard, Enhanced and local map sky
checks pass. Repeat the two-client shore and renderer test on the package.

**2027-01-01 UTC · Listen-server sound on `codex/character-listen-audio`.**
Restore the [3D controller](decisions/0784-one-audio-controller-per-listener.md)
on a listen host and keep one instance on a guest. The normal, fallback and
repeated startup checks pass, including one opt-in preset replay per
guest. Check the two Sound pages on a fresh join.

**2027-01-01 UTC · Foot contact on `codex/character-contact-refinement`.**
Test [unsupported foot motion](decisions/0783-require-sole-contact-before-adding-height.md)
with the standing controller. Check both rates, the limits of a moving
support and the local joint readout after releasing an elbow.
Both rate checks ran. A separating foot can leave a contact report
above a stationary prop. Check the calibrated surface through the
next full package trial.

**2027-01-01 UTC · Landing groups on `codex/character-support-timing`.**
Preserve the [original contact window](decisions/0779-keep-the-landing-window-open.md)
when a copy or change of controller settles an early injury. Check
repeated contacts on a single support and independent second falls.

**2027-01-01 UTC · Actions during a callback on `codex/character-support-timing`.**
Recheck [queued removals](decisions/0790-stop-a-takeover-on-pending-removal.md)
at each transfer. Keep an [accepted hit](decisions/0789-settle-each-approved-landing-once.md)
through a grip or state choice and account for [rotation](decisions/0791-include-rotation-in-quiet-contact-checks.md)
when measuring a landing. Repeat the affected in-game scenes on the
assembled package.

**2027-01-01 UTC · Crowded supports on `codex/character-support-timing`.**
Check [new loads at the contact limit](decisions/0782-current-contacts-at-the-load-limit.md)
before a faint ends. The sampler keeps the same limit of twelve sources.

**2027-01-01 UTC · Character permissions on `codex/character-support-timing`.**
The controller and Life [check the current player and target](decisions/0781-recheck-permissions-after-damage.md)
after notifying other add-ons about an injury. Exercise both a host and
a non-owner watching the same character.

**2026-12-31 UTC · Landing transfer on `codex/character-support-timing`.**
An immediate change of controller now retains the first contact without
using a rebound to count it again. Compare further drops across a range
of release heights.

**2026-12-31 UTC · NPC transfer on `codex/character-support-timing`.**
Nine unforced transfers across three rigs returned control without a fall
after [setting the carrier owner at creation](decisions/0777-set-the-npc-owner-before-spawning-its-body.md).
Recheck the combined build with real impacts, tools and a second player.

**2026-12-31 UTC · Contact checks on `codex/character-support-timing`.**
Both tick rates passed the travelling platform checks. Check the initial
balance of a stationary NPC separately. Keep accepted injuries through an
immediate state change and retire invalid joint and contact inputs.

**2026-12-31 UTC · Support timing on `codex/character-support-timing`.**
Measure [the platform's travel](decisions/0772-translation-over-game-ticks.md)
across game ticks, including a path that reports zero velocity. Check both
20 ms and 15 ms tick intervals in the game.
Check [forearm clearance](decisions/0773-leave-room-for-the-forearms-in-the-generated-standing-pose.md)
at the start of each trial and during an NPC handoff.

**2026-12-31 UTC · Character effects on `codex/character-rendering`.**
The renderer shares its choice with the game. Impacts keep one colour and
wet prints share the receiving surface. Test the combined package with both
renderers, a second client and a return to the earlier deployment.

**2026-12-31 UTC · Character handoffs under review on `codex/character-sandbox`.**
Keep injuries, the remaining swimming effort and explicit choices with the
current actor through a change of controller. See the
[public build measurements](RESEARCH.md#character-motion-contact-and-sound-31-december-2026).

**2026-12-31 UTC · Character controls and motion integrated on `codex/character-physics`.**
The first [matched trials](RESEARCH.md#character-motion-contact-and-sound-31-december-2026)
cover stance, removal of support, posture discomfort, swim exhaustion and audible contact.
The next step is visual and renderer integration, then a combined deployment check.

**2026-12-31 UTC · [Character physics and rendering](handover/character-physics.md) started on `codex/character-physics`.**
Follow one actor between the NPC, its temporary body and the ground. Check that motion, expression and sound
agree under load, in water and after control returns. Verify the same scene across both rendering modes.

**2026-12-31 UTC · Maps whose compiler left edges unused, on `claude/friendly-bun-f2ac0c`**
([0512](decisions/0512-an-edge-no-face-uses-does-not-cost-the-map.md)). Where NikNaks is not loaded, the RTX fixes' map reader takes
gm_brmovie_complete, gm_gmall_2, gm_br_pitfalls and two Site 19 maps, so their own lamps are RTX lights. Open: Left 4 Dead 2's maps, 59 of 62
refused for their longer light records ([RESEARCH](RESEARCH.md#what-the-rtx-fixes-map-reader-refuses-and-which-real-maps-that-hits)).

**2026-12-30 UTC · A package 40 % smaller with everything in it, on `claude/heuristic-feistel-209af1`**
([0750](decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)). 3.87 to 2.32 GB: shaders, mod textures and sky are
packed, and the renderer unpacks them. Open, both the owner's decision: a loader that unpacks the remaining files (about 650 MB), and
optional content in Workshop items of its own.

**2026-12-30 UTC · A shorter switch on maps with packed files, on `claude/frosty-dubinsky-6633fc`**
([0740](decisions/0740-a-packed-maps-files-are-unpacked-ahead-of-a-switch.md), [0741](decisions/0741-a-switch-computes-no-light-of-props-in-advance.md)).
gm_frutiger_aero stands still for 3 seconds instead of 14 to Source, and for 2 instead of 9 to RTX. Open: the first load of
such a map, which unpacks the same way.

**2026-12-30 UTC · [3D audio](decisions/0690-3d-audio-beside-the-games-mixer.md) built on `claude/ray-traced-audio`.** Measured
in the game without RTX. To do before it ships: listen to it, then a run with the RTX package, on a server and on the dev branch.

**2026-12-30 UTC · [RTX flashlight shadows](decisions/0670-rtx-flashlight-shadows.md) tested.**
Both flashlights cast visible shadows behind spawned models in the Construct test. PR #74 also covers close props and startup without trace results.

**2026-12-30 UTC · Fire, smoke, explosions and blood are simulated under RTX, on `claude/fluid-effects`**
([0700](decisions/0700-fire-and-smoke-are-simulated-in-the-renderer.md) to [0703](decisions/0703-blood-is-a-liquid-beside-the-games-thread.md)).
Seen on gm_construct and measured there; open: servers, the other two branches of the game, an 8 GB card.

**2026-12-29 UTC · GitHub issues 65, 67, 68 and 71 corrected on `codex/compat-65-71`.** With RTX, a map's surfaces are all
drawn ([0662](decisions/0662-every-surface-of-a-map-is-drawn.md)), tints and irises follow the game's materials
([0658](decisions/0658-the-material-says-what-a-tint-is-for.md)), an add-on's own camera no longer makes the map pass for the
sky ([0659](decisions/0659-a-second-camera-is-no-sign-of-a-3d-sky.md)), and a Sobel effect that an add-on draws itself is left
out. See the [handover](handover/README.md). Open: the engine's limit of 128 kinds of decals in one pass.

**2026-12-29 UTC · [PR #64 independent follow-up](handover/pr64-final.md) completed.**
The field client has build `c7fd268e`. The live switches, a private host and guest,
and Agency and Construct at 4K passed. Await owner review before merging or publishing.

**2026-12-29 UTC · PR #64 independent review and fixes, started on `codex/sm3-field-28`.**
Check material restoration, requested profiles, water with manual MSAA, model decals and guest mirrors.
Keep the guest cooldown, the Reflex queue policy and the established clothing settings.

**2026-12-29 UTC · [The live renderer switch reviewed and corrected](handover/pr64-review-report.md) (PR #64).**
RTX no longer depends on the switch, the crash during a switch is explained and its cause removed, and what add-ons,
remasters and players had set comes back after it. RTX needs less memory. The gate and the
[game tests](TESTING.md#game-tests-of-the-pull-request-64-review-28-december-2026) are done. Merging is the owner's
decision. Open afterwards: VR on the new device, Site 19 RTX in Source, a faster switch on maps with compressed files, a
sky that sends only what has changed, new pictures for the guide.

**2026-12-29 UTC · [PR #64 effects follow-up completed](handover/sm3-review-64.md#effects-follow-up-29-december-2026-utc).**
Clothing openings, moving glass and native water ripples reached the screen
in Source. The private field package passed four round trips at 4K. Review
the branch before any merge or Workshop update.

**2026-12-28 UTC · PR #64 effects follow-up started on `codex/sm3-field-28`.**
Check an actual clothing cut, broken glass in motion and a wave over the
map water. [ADR 0632](decisions/0632-source-simulation-draws.md) records
the additional Source drawing paths.

**2026-12-28 UTC · [PR #64 field review completed](handover/sm3-review-64.md).**
The menu controls, separate profiles, MSAA handling, and shared effects
are in the private field build. The three maps passed the 4K checks.
The branch awaits review. No merge or Workshop upload.

**2026-12-28 UTC · PR #64 review, started on `codex/sm3-field-28`.**
Keep RTX first, make the map renderer selectable at startup and check that
separate upscaling settings and live effects survive the round trip.
Use the installed 1.1.1 loader and the user's 4K field client.

**2026-12-28 UTC · [Gameplay and presentation implemented](RESEARCH.md#recovery-dance-playback-and-focus-28-december-2026).**
The RTX package now has a post-processing page and first-person draw filter,
new dance controls, personal audio alignment, and active-body recovery and
death fixes. [0622](decisions/0622-active-recovery-and-death.md) through
[0627](decisions/0627-recover-a-lagging-limb.md) record the decisions.

**2026-12-28 UTC · Gameplay and presentation, started on `codex/dec28-gameplay`.**
Investigate repeat falls and death on an active body (#63), dance tracking, height,
personal audio and collisions (#62), first-person arms (#60) and the most used
Remix post-processing controls in the spawn menu (#59).

**2026-12-28 UTC · [SM3 field follow-up](handover/sm3-field-28-report.md).**
The private branch adds a DLSS-G startup check, restores console and remaster
materials after switching and keeps the current Life changes. Construct,
Flatgrass and Agency passed the 4K field checks. No main or Workshop rollout.

**2026-12-27 UTC · [SM3 held for more testing](handover/main-menu-sm3-report.md).**
The owner requested a revert on GitHub and continued local SM3 use. Development
stays on `codex/agency-sm3`. The startup menu fix is in local build `d99c0767`.

**2026-12-27 UTC · [Agency in the field game](handover/agency-sm3-report.md).**
The 4K office, helipad, menu and two renderer round trips passed on build
`f3abc78e`. The local test package supersedes `eeaf2406`. The Workshop hold remains.

**2026-12-27 UTC · [SM3 in the field game](handover/source-sm3-report.md#field-test).**
The owner is testing build `eeaf2406` as a local override. Workshop uploads are on hold.

**2026-12-27 UTC · [Source shader families on the live device](handover/source-sm3-report.md).**
The package switches between native DX9 materials and fixed-function capture in a running map.
The menu confirms an observed 3.0 shader pair. Level 90 retains native HDR lighting. DLSS,
FSR and both frame generators passed local verification. No loader update or rollout.

**2026-12-28 UTC · [Life release settings](handover/alive-reevaluation.md#corrected-decisions).**
The owner chose default-on reflexes, ordinary fall tension and stumbling.
Sixteen earlier decision records now give the revised behavior in place.

**2026-12-28 UTC · [Life and Feelings approved for distribution](handover/alive-reevaluation.md#distribution).**
The owner approved the nonverbal recovery and standalone EEER after the field
installation. Keep the existing renderer and loader. Publish the two add-ons
to their existing items, with the five recording archives in the RTX package only.

**2026-12-28 UTC · [Private evaluation ready](handover/alive-reevaluation.md#results-from-the-isolated-evaluation).**
The `codex/alive-recovery` product at `033ca8f06` and `codex/eeer-recovery`
at `8d0ffdb10` have separate, reversible local packages. The owner retained
the nonverbal mix. Publication, a future loader update and any installation
outside the private test copies remain separate decisions.

**2026-12-27 UTC · [Life and Feelings recovery](handover/alive-reevaluation.md).**
Local evaluation on `codex/alive-recovery`. Reconnect expression controls, retain quiet
breathing, restore nonverbal performances, separate physical responses from mortality,
preserve saved choices and validate the joint behavior with standalone EEER.
The [decision index](decisions/README.md) lists the package decisions.
Integration and deployment remain separate decisions.

**2026-12-27 UTC · [RTX switch published](handover/renderer-switch-report.md#distribution).**
The signed 1.1.1 loader runs the new Workshop package. Steam delivery and the field installation were verified.

**2026-12-27 UTC · [Renderer update notice](decisions/0598-renderer-update-notice.md).**
The Workshop rollout includes a one-time introduction to the switch in all seven languages.

**2026-12-27 UTC · [The in-game renderer switch](decisions/0597-in-game-renderer-switch.md).**
Local package candidate for [issue 28](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/28).
Switch the current view to Source lighting without recreating the game, with independent upscaling
and interpolation. The existing loader stays in place.
[Evidence and limitations](handover/renderer-switch-report.md).

**2026-12-26 UTC · [Loader 1.1.1](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v1.1.1).**
The release includes [first-launch ReShade](decisions/0592-reshade-startup-and-layer-observation.md),
[missing-layer diagnostics](decisions/0596-explain-unseen-vulkan-layers.md),
[five startup and updater changes](decisions/0593-loader-stability-under-load.md) and
[direct Workshop enhancement reads](decisions/0595-read-workshop-enhancements-in-place.md).
The RTX package delivers the signed pair and the translated menu notice.
[Verification and rollout](handover/loader-111-report.md#release-verification).

**2026-12-25 · Alive 6 published.** The player subsequently approved the
[Workshop release](handover/alive6-field-report.md#publication-status), ending the earlier field-trial hold.

**2026-12-25 · ReShade investigation, issue 57.** [Tests on the default branch](handover/issue57-reshade-report.md)
confirmed a first-launch delay with root settings and a Vulkan path conflict that can leave the status
saying active without a loaded layer. The reporter’s second-launch logs are still needed.

**2026-12-25 · Alive 6, field trial.** The [character response](decisions/0590-expression-through-a-fall.md)
keeps the last look, breath and release together. [Passive motion](decisions/0591-impact-and-rest.md)
follows the contact and decays. GitHub and the player's game only. The Workshop is on hold.

**2026-12-25 · Alive 5 published.** After the field trial the player approved the
[Workshop update](handover/alive5-field-report.md#publication-status). This supersedes the staging hold below.
The original pool corridor opens the README and guide again. Start here comes before New effects.

**2026-12-25 · Alive 5 field build.** Follow-up to the fourth local build. The work covers
[expression capture](decisions/0586-live-face-snapshots.md), [arm range and breathing](decisions/0587-arms-and-breath.md),
[fainting, help and passive reactions](decisions/0588-faint-and-settle.md) and
[client file delivery](decisions/0589-joining-a-host.md). The field trial passed. The player requested a GitHub main merge and local staging only. The Workshop release remains on hold.

**The round "alive", 2026-12-24.** The user's request: better water and glass, characters that are alive and feel what
happens to them, their add-on EEER built in for imported characters, bullet holes and ragdoll joints on by default,
and all of it fast ([report](handover/alive-report.md)). Its parts: who is here, asked once for everybody
([ADR 0529](decisions/0529-who-is-here-and-nothing-runs-without-somebody.md)), and the new defaults
([ADR 0530](decisions/0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md)); faces, looks, breath and
hands made in the natives, uploads of what an expression moves
([ADR 0537](decisions/0537-the-life-of-a-character-is-made-in-the-natives.md),
[ADR 0536](decisions/0536-a-changed-expression-uploads-what-it-moves.md)); one mind for each character, and muscles
for ragdolls ([ADR 0531](decisions/0531-life-and-feelings-of-imported-characters.md),
[ADR 0532](decisions/0532-muscles-for-ragdolls-inside-the-dynamic-joints.md)); sounds of the package's own, bodies and
voices that are heard ([ADR 0538](decisions/0538-the-packages-sounds-are-a-part-of-their-own.md),
[ADR 0539](decisions/0539-imported-characters-are-heard.md)); water that every limb meets by itself, white water,
riding and standing on it, a native core that makes the same waves for less
([ADR 0540](decisions/0540-rtx-water-starts-with-its-own-defaults.md) to
[ADR 0543](decisions/0543-rtx-waters-core-the-same-waves-for-less.md)); glass that breaks like glass
([ADR 0550](decisions/0550-broken-glass-has-a-look-of-its-own.md) to
[ADR 0553](decisions/0553-the-finest-glass-is-no-body.md)); light in the renderer for particles, broken glass, wet
things and water ([ADR 0544](decisions/0544-see-through-particles-are-lit-from-a-grid-of-their-own.md) to
[ADR 0549](decisions/0549-moving-water-has-motion-and-water-behind-something-clear-its-sky.md), ADRs 0554 to 0559,
runtime patches 0163 to 0204); a page of things to try in the guide; and an update of the user's own EEER on the
Workshop. The Dynamic Active Ragdoll has muscles of its own and no longer pushes itself over
([ADR 0533](decisions/0533-active-ragdolls-a-characters-own-muscles.md) to
[ADR 0535](decisions/0535-active-ragdolls-tell-the-life-layer-what-happens.md)). The user twice played the build that
day, and each time a round followed: what one sees never jumps, enemies that stay enemies, last moments, drowning and
rescue, wet things that keep their colours, calm foam, glass that gives way, a switch for everything
([ADR 0562](decisions/0562-what-one-sees-of-a-character-never-jumps.md) to
[ADR 0575](decisions/0575-characters-are-left-out-of-another-add-ons-hiding.md)); then four stages from life to death,
bodies that answer what strikes them, and the Dynamic Active Ragdoll on by default (ADRs 0576 to 0585). Open: the
user's word on the Workshop, on EEER's own upload and on whether the recordings may lie in the public repository; what
each effect costs the card by itself; a game with several players, and what guests of a host get; cards of other
makers and with 8 GB, and VR; hair that does not sleep; the player's coat under automatic PBR.

**The performance round "turbo", 2026-12-23.** The user's request: more frames, no sudden stops, less memory, the same picture or a
difference that is very hard to notice. Twelve parts ([report](handover/turbo-report.md)): a character's
vertices made where they are drawn ([ADR 0519](decisions/0519-a-characters-vertices-are-made-where-they-are-drawn.md)) and sent to
the card beside the picture's work ([ADR 0525](decisions/0525-mesh-uploads-on-the-transfer-queue.md)); a new character's textures
loaded before its first draw ([ADR 0524](decisions/0524-a-new-objects-textures-are-loaded-before-its-first-draw.md)) and the
character loaded once and made in parts ([ADR 0517](decisions/0517-a-character-is-loaded-once-and-made-in-parts.md)); the library
and the saved carriers as briefs ([ADR 0514](decisions/0514-the-library-keeps-briefs-of-its-characters.md),
[ADR 0515](decisions/0515-saved-carriers-are-read-at-their-first-use.md)), dances read in their countdown
([ADR 0516](decisions/0516-a-dance-reads-what-it-needs-in-its-countdown.md)); the renderer's options compiled into its shaders
([ADR 0527](decisions/0527-options-compiled-into-the-path-tracing-shaders.md)); moving characters with a history, micromaps of the
size a triangle needs ([ADR 0523](decisions/0523-moving-characters-keep-their-history-and-micromaps-are-sized-per-triangle.md));
less work for each draw and a busy processor ([ADR 0526](decisions/0526-the-frames-threads-and-a-draws-preparation.md),
[ADR 0513](decisions/0513-what-the-texture-tracker-costs-a-repeated-draw.md)); packed texture copies and memory that goes back
([ADR 0522](decisions/0522-idle-copies-of-game-textures-are-packed.md),
[ADR 0518](decisions/0518-memory-lies-by-how-long-it-stays.md)); the package's Lua only when something changed
([ADR 0520](decisions/0520-the-packages-lua-works-when-something-changed.md)), and a fault of the game's LuaJIT kept from lasting
([ADR 0521](decisions/0521-code-compiled-while-loading-is-thrown-away-once.md)). Runtime patches 0154-0162, the last for the four
long frames of every evening in which the night sky image was read. Measured on a quiet machine against the package before, started
in the user's own game and published on their word. Open: the game's own loading of very large pictures, whose replacement is built and switched off; the light helpers of large
maps, built and not for this round; cards of other makers and with 8 GB, and VR.

**Local performance study, 2026-12-23.** Done on `codex/perf23` and taken into the round above after a review of every commit
([ADR 0466](decisions/0466-bounded-lua-work-on-busy-maps.md), [ADR 0467](decisions/0467-character-loading-and-drawing.md)). It measured
a map alone and with an imported character; its [brief](handover/perf23-plan.md) lists the work areas.

**The user's four points of 2026-12-22, published 2026-12-23.** Done, package only: dances keep the feet on the ground and have a
height offset that works ([ADR 0463](decisions/0463-dances-keep-the-feet-on-the-ground.md)); the MMD player's dance light minds
whoever stands in it ([ADR 0462](decisions/0462-the-dance-light-minds-whoever-stands-in-it.md)); **Recalculate normals for RTX**
moved to RTX Remix > Rendering > Model outlines; bullet holes show the character's own skin where there is no body, and go
deeper (next paragraph). Open: the standalone MMD player has neither the light nor the feet; dancers on slopes are taken as on
level ground.

**Bullet holes in imported characters' clothing, shipped off 2026-12-22, on by default since 2026-12-24
([ADR 0530](decisions/0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md)).** GitHub issue 41's plan, approved by the user
on 2026-12-20 ([plan](handover/issue41-hotloader-damage-plan.md)): runtime patch 0152 lets a game cut and
darken a draw's surface by a mask texture at the surface's own texture coordinates while its material, and the PBR its
albedo's hash finds, stays; plain `rtxmask_*` exports of `d3d9.dll`
([ADR 0443](decisions/0443-a-damage-mask-per-draw-in-the-runtime.md), [report](handover/issue41-phase1-report.md)).
Phase 2, on the user's "Start phase 2": the Model Hotloader's natives find where a shot meets a character's drawn mesh,
paint the hole into a mask per part and draw that part's damaged triangles with it, with test commands behind
`mmdhl_damage_test` ([ADR 0444](decisions/0444-bullet-holes-painted-by-the-hotloaders-natives.md),
[report](handover/issue41-phase2-report.md)). Phase 3, on the user's "Start phase 3": the game's bullets, buckshot and
explosions on a carrier, sent to the players who see it and painted on each one's own pose, with a Bullet holes settings
sub-tab, a right-click clear and a choice of parts per character
([ADR 0448](decisions/0448-bullet-holes-from-the-games-hits.md), [report](handover/issue41-phase3-report.md)). Phase 4, on the user's "Yes, start phase 4": each
character's last hits kept by the server and painted by a game that sees it later, its corpse, copies and saves
([ADR 0450](decisions/0450-bullet-holes-for-later-players-corpses-and-copies.md),
[report](handover/issue41-phase4-report.md)), each traced in the pose it was made in, on the user's "Yes, build it"
([ADR 0451](decisions/0451-a-hit-painted-later-is-traced-in-the-pose-it-was-made-in.md)). The review before the merge, on the
user's "Review and merge all items" of 2026-12-21: no setting saved until somebody changes it, nothing running while the
switch is off, no bullet that stops the game, nails and faces whole
([ADR 0453](decisions/0453-bullet-holes-before-anyone-turns-them-on.md)). Merged on
2026-12-22 with the natives built from both sides' sources. The user tried it that day, and their two points are answered:
a hole shows the character's own skin colour where the model has no body under its clothing, and a cut goes twelve units
deep or as deep as the player sets, ending at the body
([ADR 0464](decisions/0464-a-layer-beneath-holes-and-where-a-cut-ends.md), [report](handover/issue41-beneath-report.md)). The
feature stayed off and unannounced until the user's word of 2026-12-24.

**gm_construct's midday sun (2026-12-22).** Found in the review round below: with the Sun higher than 38 degrees no direct
sunlight reached the ground, and a miniature city hung in the sky. The whole-map drawing of an RTX session took the
sealed room of the map's 3D skybox with it, whose floor lies over the whole map. The RTX fixes' twenty-seventh native patch
leaves that room out on every map that has one, on both engine lines; `rtx_patch_hide_skybox_room` 0 draws it again. It
also closes what ADR 0249 left open. Open: after a visit into the room, Remix keeps its parts until the view passes over
them ([ADR 0457](decisions/0457-the-3d-skyboxs-room-stays-out-of-the-whole-map-drawing.md),
[report](handover/noon-sun-report.md)).

**The review round of 2026-12-21.** The user's request of that day: "Review and merge all items, and also review the
repo's current state". Each item was reviewed by other agents before its merge, and what they found is fixed in it.

- **Ice halos in the Enhanced sky.** Sun dogs, the 22 and 46 degree halos, the arcs and the parhelic circle, where the
  sky has high ice cloud and the light's height allows them, around the Moon too, in reflections and through glass; one
  row in the sky editor turns them off. Runtime patch 0148 ([ADR 0446](decisions/0446-ice-halos-in-the-enhanced-sky.md),
  [report](handover/ice-halos-report.md)).
- **R2 closed.** Its last item, 15 options of the classic layer, needed no mapping: no runtime reads them, the classic
  install's included. They are left out, and every runtime build checks that it knows each option a packaged layer sets.
  The pool rooms' warmer picture stays open ([ADR 0447](decisions/0447-classic-options-no-runtime-reads.md),
  [report](handover/r2-parity-report.md)).
- **The MMD player's music folder.** A player's own music without a file dialog, for the package and the standalone
  item: its own entry below ([ADR 0449](decisions/0449-a-players-music-from-the-music-folder.md),
  [report](handover/mmd-standalone-music-report.md)).
- **FSR 3 frame generation (GitHub issue 49).** An RTX 3060's crash, not reproduced here and not confirmed as fixed. On
  the way a change of the resolution with the feature on froze or crashed the game; that is fixed. The start-up hint no
  longer recommends the feature until a player on such a card confirms it. Runtime patch 0149 and ADR 0452
  ([report](handover/issue49-fsr-frame-generation-report.md)).
- **What a map, an add-on or a server may reach.** A Remix mod's files name no other computer (runtime patch 0150,
  [ADR 0455](decisions/0455-a-mods-files-name-no-other-computer.md); a reviewer attacked the rule before it shipped and
  found a way round it), Remix options take only values of their own kind, and the package's natives hold nothing of
  their state while Lua may run ([ADR 0454](decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md),
  [report](handover/security-fixes-report.md)).
- **Linux (GitHub issues 33 and 48).** Imported characters open under Proton, where the first map had ended the game. The
  fix ran there on 2026-12-10; the finished package has not yet
  ([report](handover/proton-hotloader-report.md)).
- **Size.** Shaders with the same bytes are stored once: `d3d9.dll` is 101 MB smaller (runtime patch 0151,
  [ADR 0456](decisions/0456-shaders-with-the-same-spir-v-stored-once.md)). The review's larger savings need the user's
  choice.
- **The publisher** uploads nothing from a checkout that lacks the item's last upload; the main checkout stood 235 commits
  behind.
- **The documents.** 29 statements that the code contradicted are corrected, among them what the README said about data
  sent and disk space. AGENTS.md is 15 KB instead of 128 KB, and a check keeps it small. The window for a game without
  its loader names both of its files and the one that is missing
  ([ADR 0459](decisions/0459-the-leftovers-window-names-the-missing-loader-file.md)).

**Old API clients' materials read at their own size (2026-12-21).** The user's request of 2026-12-21, from the
"Unshipped work" tracker. The upstream merge of 2026-12-17 read every API client's opaque and translucent material
extensions to their end in Remix API 0.1000.4: 32 bytes past what the package's 0.1000.1 clients write (RTX Water,
the RTX fixes' Lua material bindings, the debug module). Runtime patch 0147 reads them through copies of the client's
own bytes again, and the fields a client lacks take the values it always had
([ADR 0445](decisions/0445-old-api-clients-material-extensions-read-at-their-own-size.md),
[report](handover/old-client-materials-report.md)).

**A lens flare from the sun (2026-12-20).** The user's request of 2026-12-20
("Also, please implement lens flare effect (can be turned off)"): runtime patch 0145 draws the flare of the brightest
distant light while it is in view, ghosts of a six-bladed aperture along the line through the image's centre, a ring
and diffraction rays in the light's colour, fading as geometry or clouds hide it; one compute pass after motion blur
reads how much of the sun shows from the image itself. On by default; the RTX Remix tab's **Lens flare** row turns it
off, the Remix menu has its intensities in six languages
([ADR 0442](decisions/0442-a-lens-flare-from-the-sun.md), [report](handover/zenith-starburst-report.md#the-lens-flare)).

**No starburst at the zenith in reflections (2026-12-20).** Found while testing
ADR 0440: the Enhanced sky's clouds overhead were a starburst of streaks in reflections and refractions. NUMOS's
reflection cloud dome has texels 1.4 degrees tall and 0.017 degrees wide beside the poles, which its B-spline reader
drew as streaks toward the zenith; runtime patch 0144 blurs a copy of the dome's polar rows around their rings as widely
as the rows lie apart, and the ray tracing passes read the copy. Measured on/off in one launch on gm_construct's lake:
the streaks between neighbouring directions 1 to 8 degrees from the zenith fall 2.6 to 10 times; the camera's own sky
never read the dome and is unchanged
([ADR 0441](decisions/0441-no-starburst-at-the-zenith-in-reflections.md), [report](handover/zenith-starburst-report.md)).

**The sky from under RTX Water (2026-12-20).** GitHub issue 46's follow-up (the reporter: "Viewing the sky from
underwater makes it black") and the user's request to investigate and address it: the runtime traced the camera's rays
as starting in air, so RTX Water's surface, seen from below, led into the water and everything above it was dimmed as
water, the sky to black. The fixes fork's RTX Water Version 5 (`SetCameraInWater`, the water material as the camera's
medium) had been held back since R16 by the pin to Version 4; a fifth RTX Water patch carries it onto the package's
core, both module builds, with `rtx_water_underwater_camera` to compare. Measured in the copy of the public build on
gm_construct's lake: the sky through Snell's window, the surface's mirror past it, views from above unchanged
([ADR 0440](decisions/0440-rtx-waters-camera-starts-in-the-water-under-the-surface.md),
[report](handover/issue46-underwater-report.md)).

**Add-ons' labels and HUDs no longer end path tracing (2026-12-20).** The user's report of 2026-12-20 in their game (a white void, a flat character, the Advanced MMD Animation Player's actor assigned) and their request after the cause was found: "Extend the guard to avoid similar situations which broke RTX". The runtime took any draw with a texture of its UI list for the HUD, `gui/corner8` (`draw.RoundedBox`'s corners) among them, whatever its projection, and the tag was drawn in 3D and also in the 3D skybox pass before the world. Runtime patch 0143 (`rtx.uiTexturesScreenSpaceOnly`) path traces a perspective draw with a UI texture; the companion leaves add-ons' 2D drawing in the 3D skybox pass out and composites the path-traced image at `PreDrawHUD`, so a 3D HUD lies over it; `nativeloader_guard_scene_ui 0` turns the companion's part off ([ADR 0431](decisions/0431-ui-drawn-in-the-3d-scene-keeps-path-tracing.md)). In a copy of the public build on gm_construct with its own 3D skybox the user's picture came back with both off and the frame stayed path traced with them on; merged with the round's three other branches and published 2026-12-20. [Report](handover/ui-guard-report.md).

**MW Base's scopes and red dots under RTX (2026-12-20).** GitHub issue 43 (the MWB Extend Attachment 4x on the Hyeon Burst: a pale green disc, no reticle), the user's "my comment is wrong there": MW Base draws every sight with the stencil buffer, which the path tracer does not have. The RTX fixes' MW Base patch now draws a window through the lens to the raytraced render target ARC9's patch uses and MW Base's own rims and reticles after the path-traced image; `rtx_patcher_mwbase_sights 0` turns it off ([ADR 0439](decisions/0439-mw-base-sights-under-rtx.md), package only). Nine sights in the PoC before, after and without RTX. [Report](handover/issue43-mwbase-report.md).

**Model Hotloader: relaxed fingers on ragdolls, the experimental fingers hidden, a player model's body groups
(2026-12-20).** The user's requests of 2026-12-20. Relaxed fingers stayed flat on ragdolls: the server's first change to
any bone of a ragdoll (EEER's eyes, the Eye Poser) puts the client's finger turns back to zero, which the relaxed
fingers took for the Finger Poser's pose; they are posed again at once now, and a tool's hand comes back when the tool
resets it ([ADR 0437](decisions/0437-relaxed-fingers-survive-server-side-bone-changes.md)). Fingers touch surfaces and
the physical fingers moved to an Experimental fingers tab, hidden unless `mmdhl_experimental_fingers` is 1 or one of
them is on, finger contact off by default with a saved old default moved once
([ADR 0436](decisions/0436-experimental-finger-settings-on-a-hidden-tab.md)). GitHub issue 47: the player model keeps the
body-group preset chosen for it, else the default, after Enhanced PlayerModel Selector's and Sandbox's passes, at the
next map and when the preset changes ([ADR 0438](decisions/0438-a-player-model-keeps-its-body-group-preset.md)); package
only. [Report](handover/hotloader-fingers-47-report.md).

**The Advanced MMD Animation Player: your own music from a folder; the standalone item (2026-12-21).** The user's
request of 2026-12-21, item 4 of their "Unshipped work" list: "Today's MMD player fixes in the standalone item, the
music import and replacer." The standalone Workshop item (3718373357) has no in-game importer, and GMod gives Lua
no file dialog: the player puts MP3, OGG or WAV files in `garrysmod/data/mmd_vmd_npc/music_import` and Choose Your
Music… lists and copies them as ADR 0434's own music. A file whose name the game's file functions do not take is
played where it is if the game can, else the player is asked to rename it. A dance already playing switches at once
([ADR 0449](decisions/0449-a-players-music-from-the-music-folder.md)). One `cl_music.lua` for the package and the
standalone item, which also got the round of 2026-12-20 (ADRs 0433-0435); tested in the PoC without RTX. The review
before the merge changed the names' handling, what may be deleted and the window (not run in the game since). The
package's side merged in the review round of that day, above; the standalone item is on its repository's branch, its
upload still the earlier code.
[Report](handover/mmd-standalone-music-report.md).

**The Advanced MMD Animation Player: music in step after a lag, your own music, play from a frame (2026-12-20).** The
user's report of 2026-12-20: a lag (a screenshot) left a dance and its music apart for good; their own music for a
dance; starting a dance's replay at a frame in the debug window. And the lead's finding: the tags over the assigned
actors, drawn in the world with a texture RTX Remix counts as UI, ended path tracing for the rest of the frame. A frame
longer than half a second costs the game's clock (and so the dance and its camera) what the music does not lose;
every client now keeps its song where the dance is, reads no frame after a hitch, learns where its seeks land and
waits through single player's pause menu ([ADR 0433](decisions/0433-a-dances-music-keeps-to-the-dances-clock.md)); a
player's own music for a dance, on their computer only, chosen through the importer's file access
([ADR 0434](decisions/0434-a-players-own-music-for-a-dance.md)); Play From Frame in the debug window
([ADR 0435](decisions/0435-the-debug-window-plays-a-dance-from-a-frame.md)); the tags drawn on the screen. In the
PoC a dance ended 1.49 s off its music after two hitches before, 0.005 s after. Package only, merged
2026-12-20. [Report](handover/mmd-player-sync-report.md).

**RTX Water's grey noise over the water, a guard; calm water by default (2026-12-19).** GitHub issue 46 (an RTX 5070 Ti: RTX Water grey and
noisy on every map) and the user's question after the investigation, which did not reproduce it: "Could we ship some
changes to better guard or avoid this issue?" The player's picture is the map's own water faces drawn as RTX Water's
hide tag over its surface, which happens whenever Remix does not hide that tag's hash (a reset of the runtime's user
layer, a refused call, a tag loaded from another copy). While RTX Water draws the water, the map's faces now also get
the material no-draw flag, so they no longer depend on Remix; refused categories are tried again; a self-check reads
each tag file against its CRC-32 and names other copies, in `rtx_water_status` and the settings panel. In the PoC the
published RTX Water shows the issue's picture once the hidden category is removed or an old copy of the hide tag is
loaded, and this one stays clear ([ADR 0429](decisions/0429-rtx-water-keeps-the-maps-water-faces-undrawn.md),
package only). With it, at the user's request, RTX Water is calm by default: Auto means Calm unless a map's profile
asks for waves ([ADR 0430](decisions/0430-rtx-water-is-calm-by-default.md)); merged and published 2026-12-19.
[Report](handover/issue46-water-guard-report.md).

**Stock Half-Life 2 models in the Advanced MMD Animation Player (2026-12-19).** The user's request while the player
went to its own Workshop item (3718373357, synced from this part the same day without its in-game VMD import): the
player refused citizens (a Reference with the arms hanging down, no Referencef) and every other HL2 NPC (no Reference
at all). A model without a Reference builds from its `ragdoll` sequence, an Idlenoise is a basis only when it is not a
delta layer, arms that hang down are raised by the build, and the build's hidden copy is posed in its reference before
its first bone set-up; a citizen, Alyx, Barney, Kleiner, a Metrocop, a Combine soldier and a ported character danced
side by side in the public build without RTX and in the dev build with RTX
([ADR 0427](decisions/0427-stock-half-life-2-models-dance.md), package only; merged and published 2026-12-19).

**A flat grey picture on AMD Radeon cards (2026-12-19).** GitHub issue 45: without DLSS the runtime upscales with TAA-U
and then runs the fork's RCAS sharpening pass, whose shader declared a combined sampler where its layout has a texture
and a sampler; NVIDIA's driver built it, AMD's refused it, and the effects after it read an image nothing had drawn.
Runtime patch 0142 matches them, and every runtime build checks each shader's bindings against its layout
(`tools/runtime_shader_bindings.py`); reproduced and checked on this machine's integrated Radeon
([ADR 0428](decisions/0428-shader-bindings-match-their-layout-on-amd.md), package and tools). Published 2026-12-19 as
`0.0.0-dev.20261219104744+e0561b44`. [Report](handover/issue45-amd-grey-report.md).

**RTX Water at a lower Texture Detail (2026-12-18).** A player's report relayed by the user: grey, noisy water that is
never translucent on the poolrooms map (gm_poolrooms), the waves still moving. Reproduced in the PoC at Garry's Mod's
Texture Detail Medium (`mat_picmip 1`): the game loaded RTX Water's 16x16 tag textures at 8x8, so Remix no longer hid
the map's own water faces or replaced the tags. No package change caused it: the tags have been the same since the
first import, and at High or Very High the water is clear. The 19 tags of RTX Water and the 11 of the Poolrooms
remaster now carry `TEXTUREFLAGS_NOLOD`, their hashes unchanged, held by a test; clear at Medium and Low in the PoC
([ADR 0426](decisions/0426-tag-textures-keep-their-hash-at-every-texture-detail.md), package only; merged and
published 2026-12-18 with the Texture detail raise below). Also
found: runtime patch 0140 reads an old API client's material past its end (no visible effect found; a follow-up).
[Report](handover/poolrooms-water-report.md).

**Texture detail raised to High in RTX starts (2026-12-18).** The coordinating session's brief after the
gm_poolrooms water report, widened the same day by the user's answer "Only when below High": Garry's Mod's Texture
detail below High (`mat_picmip` 1 or 2) loads every texture without the VTF flag NOLOD without its top mip, so every
Remix replacement keyed by a game texture's hash stops matching (map remasters' PBR, ToPBR, the texture categories),
and GMod's own Problems window has no check for it. An RTX start now raises it to High for the session from the
companion's menu script (the menu realm may set `mat_picmip`; the game saves it only on `mat_savechanges`, so the
saved setting stays the player's), and ADR 0335's RTX Remix tab says so in one line; where it is not raised (a failed
raise, the player's own lower choice, kept for later starts), the tab warns, counted on the warning sign with its own
Dismiss. Checked in the copies of the x86-64, public and dev builds
([ADR 0425](decisions/0425-texture-detail-raised-to-high-for-an-rtx-session.md)). Merged and
published 2026-12-18 on the user's word, with RTX Water's tag fix above. [Report](handover/texture-detail-warning-report.md).

**ReShade in RTX sessions on the main branch (2026-12-18).** GitHub issue 42, the user's "Package now, loader later":
ReShade's setup puts it beside `gmod_win64.exe`, where released loaders never look. The engine guard makes RTX sessions'
ReShade settings from it with the loader's own code, so every released loader enables it from the next start; the
loader's own fix is the row "Next loader release: ReShade beside the running game" below
([ADR 0424](decisions/0424-reshade-beside-gmod-win64-exe-in-rtx-sessions.md), package only).
[Report](handover/issue42-reshade-report.md).

**RTX on Windows 10 again (2026-12-18).** Players' reports relayed by the user: the runtime update's RTX IO 0.6.39557084
library imports Windows 11's I/O ring functions, so the runtime did not load on Windows 10 and every start ran without
RTX. The runtime ships RTX IO 7's library again, and the package build refuses native files with Windows 11-only imports
([ADR 0423](decisions/0423-the-runtime-ships-rtx-io-7-so-windows-10-can-load-it.md), package and tools). Published as
`0.0.0-dev.20261218194956+43c45afa`. [Report](handover/rtxio-win10-report.md).

**Bookmarked: the Model Hotloader in starts without RTX (2026-12-17).** The user's report of 2026-12-17: the Hotloader
said "its binary module is not installed" in a start without the loader, players should be able to use it without the
loader, and a player who subscribed found it gone with RTX off. Reproduced in the PoC: a loader start with RTX off hides
the package's add-on folders, the Hotloader's among them (ADR 0013), so it is gone without a word; with the user's
stand-alone item subscribed too, that item runs there on the package's natives with a "needs attention" notice; starts
without the loader (`-nonativeloader`) stand it down (ADR 0395), and the package's stood-down copy also keeps the
stand-alone from running. The options: A, the loader keeps a marked folder visible without RTX (a loader change); B, the
modules find their runtime themselves so the Hotloader runs without the loader (package only, against ADR 0206's off
switches, the user's call); C, stepping aside for the stand-alone (not recommended); recommended A and B. The user:
"Bookmark this for now, no build." [Report](handover/hotloader-without-rtx-report.md).

**The runtime up to date with NVIDIA's dxvk-remix `main` of 2026-12-17 (2026-12-17).** The coordinating session's
brief of 2026-12-17: catch the runtime up with upstream as patches 0093 and 0106 did. Runtime patch 0140 merges
`58ac72412..17d630c1e` (92 commits: BLAS and VRAM work, a new texture streaming policy, crash and exit fixes, motion
vectors in translated world space, the API sky compositor, Remix API 0.7) onto patches 0001-0139 as the fork's Remix
API 0.1000.4; patch 0141 translates the menus' 344 new texts. The build and the unit suite found eight things to fix;
the package's new runtime passes release QA, the authored mod and character checks in the PoC and starts on the dev
branch's copy
([ADR 0420](decisions/0420-the-runtime-merges-upstream-main-of-2026-12-17.md)). The user approved the merge on
2026-12-17 and kept NVIDIA's texture budget cap; branch `upstream-1217`, merged by the coordinating session.
[Report](handover/upstream-1217-report.md).

**gmod-turbo's optimizations validated (2026-12-17).** The user's request to continue the bookmarked review of
2026-12-16: decide what of gmod-turbo (now v6.3, which supports the public build) is safe for our RTX game and measure
it. Measured under RTX in the copies of the public and dev builds and the PoC: the freeze when leaving a game with a
stalled stream or hung downloads (25.6 s and 3.8 s, under 1.3 s with a prototype in the engine guard's way), spawn
icons over several frames and LuaJIT's trace limits are worth building our own way; SQLite in WAL is the user's call;
the rest measured too small. The user chose all four; built as ADRs 0403-0406 and merged into `main` on 2026-12-17 at the user's word.
[Report](handover/gmod-turbo-validation-report.md).

**Stacked ragdolls come to rest (2026-12-17).** The user's report of 2026-12-17: with the Dynamic Ragdoll Collision
Joint, two stacked ragdolls twitched every 1-3 s and never came to rest. Its freeze put one ragdoll to sleep while the
other lay awake against it, and the engine undid that with a kick to both; recorded tick by tick in the PoC. Ragdolls
that touch are now put to sleep together once all of them have stopped (ADR 0416, package only); merged into `main` on
2026-12-17 at the user's word. [Report](handover/realistic-ragdoll-report.md#stacked-ragdolls-that-kicked-each-other-awake).

**A player without RTX joins without an error notice (2026-12-17).** Found by the GMod MCP server's two-copy check: a
player without the loader who joined a game hosted with the RTX package got "The addon "nativeloader" is creating
errors", the companion's leftovers window having read at load its translations, which the host sends without their
content. It reads them only when it shows now (package only); merged into `main` on 2026-12-17 at the user's word.
[Report](handover/join-without-rtx-report.md).

**Map lights on Garry's Mod's dev branch (2026-12-17).** Found by the dev-branch checks of ADR 0399: the dev build
answers `util.TraceHull` with nil for a while after a map's start, and the RTX fixes' map lights stopped at their first
light, so the map kept none. Every trace of the file now reads nil as no hit and the first pass waits until traces
answer; the dev copy's first pass found gm_construct's 137 lights. Package only, `8ccc0d38`.
[Facts](RESEARCH.md#a-hull-trace-that-answered-nil-on-the-dev-build-2026-12-17-claude-the-merge).

**A player who joins with another version of the RTX package (2026-12-17).** Garry's Mod's server sends no client Lua
file over 64 KB compressed, so the package's four largest went without data to a joiner on another version of the
package. Every client Lua file stays under the limit now, checked by a test, translations one language a file
([ADR 0418](decisions/0418-client-lua-files-stay-under-garrys-mods-64-kb-limit.md), package only); merged into `main` on
2026-12-17. [Report](handover/join-with-rtx-report.md).

**The test copies follow their branches every day (2026-12-17).** The user's two requests of 2026-12-17: steamcmd
refreshes the dev branch's copy at 06:00
([ADR 0417](decisions/0417-the-dev-branchs-test-copy-refreshed-every-day.md)) and the PoC, switched from the x86-64 build
of 2026-11-12 to the public build 27128702, at 06:30
([ADR 0422](decisions/0422-the-poc-follows-the-public-build-every-day.md)), under the shared test lock. Tools only
(`tools/steam/update_branch_copy.py`).

**The package inputs' indexes name no local paths (2026-12-17).** Imports wrote the importing checkout's absolute paths
into `packages/*/files.json`. The 201 places in 11 parts are placeholders now, `tools/inputs.py` writes placeholders
itself, `tools/check_repo.py` refuses local paths there and `inputs.py origins --fix` rewrites an older index. Tools
only, `a5081f0f`.

**Physical fingers for imported characters, P1 (2026-12-17).** The user's request to plan, by discussion, physical
fingers and toes as an enhancement of the Dynamic Ragdoll Collision Joint, approved after five rounds of questions
([plan](handover/physical-fingers-plan.md)), and their "Start P1 here": the fingers of the nearest Model Hotloader
ragdolls simulated on each client in a new part of the Hotloader's natives, resting on everything drawn and pushing
nothing ([ADR 0419](decisions/0419-physical-fingers-for-hotloader-ragdolls.md), package only). Merged into `main` on
2026-12-17 at the user's word and shipped off, not announced until their verdict in their game; P2, the toes set up
per model, on the user's word. [Report](handover/physical-fingers-report.md).

**A GMod MCP server for agents, milestone 1 (2026-12-16).** The user's request of 2026-12-16, an MCP server on top
of the debug module that lets an agent drive and play the game, and their answers: test copies only (to ship with the
RTX package later), changes in single-player and multiplayer with what the player cannot open reported, the standard
library and a project `.mcp.json`, everything in the first milestone. `tools/gmod_mcp`: 23 tools to start a test copy
on a hidden desktop, see the path-traced frame, read the session's console (other players' words never), play as the
player, spawn NPCs with reaction rules the game runs, change convars and Remix options with restore, run Lua in three
realms and write Lua and binary add-ons while the game runs; RTXDebug's developer gate unchanged. Checked in the PoC in
single-player, as a listen-server host, without RTX and with a second copy joining. ADR 0402; merged into `main` on
2026-12-17 at the user's word, which also removed the first version's refusals of chat in multiplayer and of binary
modules on another server. [Report](handover/gmod-mcp-report.md).

**Props cost less CPU under RTX (2026-12-16).** The coordinating session's brief after the user's Frutiger Aero
remaster found the map's frame held by its 3,738 static props under stock RTX; package only. Profiled in the PoC: the
runtime hashed every draw's unchanged geometry again each frame (its two geometry workers the frame's limit in a menu
start), and in a console start Source skinned every prop on the CPU (`mat_softwareskin 1`). Runtime patch 0139 keeps a
draw's geometry hashes and bounds while its static buffers are unchanged (`rtx.reuseGeometryHashes`); the fixes'
twenty-fifth native patch, `rigid-hardware`, draws one-bone models on the hardware path in every start
(`r_hwskin_rigid`). gm_frutiger_aero at 4K in one session: 198 to 72 ms a frame (console start, median of eight
cameras), 109-117 to 36-42 ms (menu start). ADR 0401; merged into `main` and published on 2026-12-16.
[Report](handover/props-cpu-report.md).

**Bookmarked: gmod-turbo's engine fixes (2026-12-16).** The user's request of 2026-12-14 to review Facepunch's
garrysmod-requests issue 3482 for what could speed up our game, and their "Bookmark this, we continue to check this
in the future": nothing built. The project is a `d3d9.dll` proxy with DXVK for the x86-64 branch, inert beside our
runtime; five of its fixes are candidates to measure and then re-implement in the engine guard or the companion (the
freeze when leaving a server with a hung download or stream, "Starting Lua" on servers with many Lua files, LuaJIT's
machine-code area, SQLite in WAL mode, spawn icons over several frames); its culling and D3D9 cache would break path
tracing. [Review](handover/gmod-turbo-review.md). Continued on 2026-12-17: four of them built and merged (above).

**Big rigid models under RTX (2026-12-16).** The coordinating session's brief after the user's Frutiger Aero remaster
found every studio-model mesh of more than 32,767 vertices invisible under RTX; package only. The package's software
skinning refuses a group of 32,768 vertices or more, and ADR 0053's hardware draw of such groups refused every one-bone
(`$staticprop`) model, whose vertices name no bone: gm_frutiger_aero's globe, escalators and sculpture's arms. The
fixes' twenty-fourth native patch, `rigid-groups`, draws a one-bone model's oversized group on the hardware path
without a certificate; models of several bones keep it (the map's fish schools were drawn already).
`tools/qa/oversized_groups.py` tells, offline, which of a model's big groups are drawn. ADR 0400; merged into `main`
and published on 2026-12-16. [Report](handover/big-meshes-report.md).

**The eye-white settings on a page of their own (2026-12-14).** The user's QoL comment, "The eye-white material
selection setting is currently at the model outline tab, please give its own tab"; package only. RTX Remix >
Rendering > Eye whites holds Steady eye whites for imported characters, Eye-white brightness and Choose eye-white
materials; Model outlines keeps the outline, Imported game PBR, painted shadow and solid hair settings. Merged into
`main` and published on 2026-12-14. [Report](handover/eye-white-page-report.md).

**A start without RTX, RTX Water on a map of sea, and water that looks like water (2026-12-13).** The user's report
of 2026-12-13, three issues, given to a side session by the coordinating session; package only, no loader change.
With `-nonativeloader` (or any off switch) every autorun of the package returns at once and its entities, weapons
and tools are not registered, Sandbox's lamp and light the game's again; the map skill's add-ons get the same gate
(ADR 0395). RTX Water's native core takes a map's whole sea: gm_thermae's 379,624 tiles simulated instead of ring
ripples, its start 1.2 s to 0.3 s and its Lua memory 360-525 MB to about 90 MB (ADR 0396, the core's fourth patch).
Its look: the wave layers scroll at water's speeds and Clear spring absorbs as pure water does (ADR 0397; the
user's "Keep the look" after the before and after screenshots). Merged into `main` on 2026-12-13. [Report](handover/rtx-off-water-report.md).

**The QoL round of 2026-12-10.** Ten requests of the user, given by the coordinating session; package only. The Model
Hotloader's library shows heights in metres, keeps each tab's place and puts the player's folders under Users (ADR
0380); the MMD player's light also under RTX Remix > Lights (ADR 0381); a day of up to 24 hours; the main-menu note
on more PBR resources, once more for everyone (ADR 0382); Edit Bones says why it could not start (the engine's
entity limit, ADR 0383); ARC9's attachment icons drawn again (ADR 0384); screen reads moved after the view models and
2D inside them left out, so a gun, its attachments and a magnified scope stay path traced (ADR 0385). The first-scope
lag was seen in 2 of 6 sessions and is not explained. Merged into `main` and published on 2026-12-11.
[Report](handover/qol-2026-12-10-report.md).
**ARC9 gun screens while aiming (2026-12-10).** Found by the QoL round of 2026-12-10 with the user's ARC9 loadout and given to a side session by the coordinating session: under RTX the Basic Clock charm showed twice while aiming. ARC9 draws its gun with a field of view of its own, and the companion's 2D copy of the screen (R24) used the engine's view model field of view, which follows the sight's zoom; a screen provider now names the camera its model was drawn with and the ARC9 patch names ARC9's (ADR 0386). The path-traced gun shows the screen's render target too since runtime patch 0034, but lit by the scene (barely readable at night), so the copy stays. Merged into `main` and published on 2026-12-11. [Report](handover/arc9-gun-screen-camera-report.md).
**ARC9 camos and an aimed red dot under RTX (2026-12-10).** Found by the QoL round's ARC9 checks, given by the
coordinating session; package only. With an ARC9 camo (the user's Desert Tan), an aimed holosight's body was flat black
(Gunsmith Reloaded's Barska and EOTech) or white (its Kobra): ARC9's camo proxies set `$detail` at every bind, and the
fixed-function detail pass broke ARC9's zero-alpha holosight draw, rasterized after the path-traced image. A second RTX
fixes patch, `cl_arc9_camos.lua`, keeps that `$detail` off in RTX sessions (`rtx_patcher_arc9_camos`, ADR 0387); the
camo never showed under RTX. Merged into `main` and published on 2026-12-11.
[Report](handover/arc9-camos-report.md).

**Garry's Mod under Proton (GitHub issue 33, 2026-12-10).** Investigated on a Linux machine under Wine 10 and Proton 11 with an RTX 4090 Laptop GPU: with two DLL overrides in the launch options and three Wine-only fixes (the deployment's folder listing and the command line in the loader, the Model Hotloader's codec), the path-traced game runs under Proton; nothing changes on Windows. Its two loader fixes were released in loader 1.1.0 on 2026-12-13; the Model Hotloader's codec was reviewed again and prepared for the RTX package on 2026-12-21 (GitHub issue 48, [report](handover/proton-hotloader-report.md)). DLSS frame generation, AMD GPUs and the Steam Deck are outside it. Performance measured the same day: `gm_construct` at 42 fps at 3840x2400 and 82 at 2560x1600 with the default settings, 70 and 115 on screen with FSR 3 frame generation; the GPU sets the pace. [Report](handover/proton-report.md), [ADR 0379](decisions/0379-garrys-mod-under-proton.md).

**The map read without NikNaks, and a note about NikNaks in the main menu (2026-12-11).** The user's request of
2026-12-10: keep NikNaks in the package, ask players who do not subscribe to it to subscribe, and put a fallback in the
binary for the NikNaks calls the fixes make. The fixes' twenty-third native patch, `niknaks-fallback`, gives the
module a map reader, `remixlua/niknaks_fallback.lua` stands in for NikNaks where it does not load, `cl_rtx.lua` no
longer stops without it, and a main-menu note asks for the subscription (ADR 0388). Compared with NikNaks 0.73 in a
copy of the public build on gm_construct and gm_flatgrass. Merged into `main` and published on 2026-12-11.
[Report](handover/niknaks-fallback-report.md).

**NikNaks out of the RTX package (2026-12-11).** The user's decisions under NikNaks' licence, which does not allow it
in the Steam Workshop without its author's written permission. Stage one, done: the bundled NikNaks 0.73 leaves the
fixes part and every later package (`RETIRED_ADDONS`), the RTX item lists NikNaks under Required Items, and a NikNaks
loaded after the fixes' reader takes over (ADR 0389). Stage two, done: the fixes' own map interface, NikNaks' public
methods behind it when the player has NikNaks and the fixes' reader otherwise, so nothing shaped after NikNaks ships
(ADR 0390); its two sources compared in game on four maps (one a Workshop map from its archive), on the x86-64 build
and on a listen server that blocks client Lua. [Report](handover/niknaks-unbundle-report.md).

**Loader updates install by default (2026-12-12).** The user's request after the loader update's merge, "by default,
the loader update should install automatically [...] still we give user to not to install update", with a short
changelog in the notice, and their choice "Automatic for everyone now"; package only. The RTX client module records the
consent the loader's own window records on Install, with the loader's own update code (`loader/proxy/update.cpp` in a
consent-only build, byte-identical loader DLLs) for loaders 1.0.4, 1.0.5 and 1.1.0; the companion's notice starts it at
the main menu and shows the version, what is new, Don't install and a tick for automatic installs (ADR 0394). Nobody's
loader changed until the package delivered 1.1.0, on 2026-12-13. Merged into `main` on 2026-12-13 after a check in a game: no box for a
loader newer than the record, the box's two states in screenshots. [Report](handover/auto-loader-update-report.md).

**A guard against a second weapon floating in first person (GitHub issues 39 and 40, 2026-12-12).** The user's
"Address issues #40 and #39 first", then "No, ship the guard"; package only. Two players saw the held weapon's world
model in front of the camera, where the RTX fixes' weapon copy is drawn; a copy of the public build showed nothing in
any configuration tried (two maps, two player models, cheats as a menu start leaves them, Hardware Skinning, a listen
server, the first seconds after a switch). The package's Remix layer counts the player's copies as the player's at any
distance, so the runtime's one distance test cannot put a categorized copy back in view (ADR 0393);
`shadow_copies_session.py`'s `verify` now looks down at the weapon copy. The reporters' trigger is not known.
Published on 2026-12-12 as `0.0.0-dev.20261212235649+055c3e7f`. [Report](handover/issue40-weapon-copy-report.md).

**The duplicator with the Dynamic Active Ragdoll and the Workshop folder at a map's start (2026-12-08).** Two
Model Hotloader bugs the user reported, given by the coordinating session. With the experiment on, a copy of the body
that stands in for a hit character, or of its corpse, was empty and a woken ragdoll's copy pasted floating: copies are
now of the game's own character (ADR 0378). The Workshop folder waited for the end of the Workshop scan's paced
checks; the library now lists the Workshop models as soon as the scan knows the packages (ADR 0377). Branch
`hotloader-dupe-tab`; at the user's "Merge and publish", merged into `main` as `af8a43d5` and published on 2026-12-08
as `0.0.0-dev.20261209041908+369e666c`. [Report](handover/dupe-workshop-folder-report.md).

**GitHub issue 29's remainder: bone scale and a character's own bones (2026-12-07).** After the QoL round's tool
overlays (ADR 0375), the user approved "Part 1 and option A" of the [design](handover/issue29-bone-tools-design.md):
a carrier bone's `ManipulateBoneScale` (Edit Bones' and Ragdoll Mover's scale modes) now scales the part of the
imported character it carries and, as the user asked while it was built, every bone below it; a scale of 0 hides it
instead of stopping the frame's later characters; **Pose bones…** in the context menu poses the PMX bones the carrier
does not drive (hair, clothing, accessories), the bones below a posed bone following it, with an API for other add-ons
(ADR 0376). The Model Hotloader's natives rebuilt. Merged into `main` as `3b405ac2` and published on 2026-12-07 as
`0.0.0-dev.20261207203649+c4a2a46c`.
[Report](handover/issue29-bone-tools-report.md).

**GitHub issues 26, 27, 29, 31 and 32 (2026-12-07, merged into `main` as `3c34f806` and published on 2026-12-07 as `0.0.0-dev.20261207191157+ef4cb62f`).** Given by the
coordinating session as QoL fixes. RTX Water: High and 60 updates by default, a Simulation quality Ultra with a third
native patch built into both modules (ADR 0374; Ultra as the default left to the user). GMod's widgets (Edit Bones)
drawn over the path-traced picture from the main view, Ragdoll Mover's plain discs in RTX sessions (ADR 0375). A
translated Model Hotloader name keeps its original beside it (ADR 0373). The MMD player's hidden debug windows hide
the actors' tags (ADR 0372). Issue 29's remainder, bone scale and a character's own bones for bone tools, needs the
Model Hotloader's natives: its own task, above. PoC runs 01-08.
[Report](handover/qol-issues-26-32-report.md).

**Review before the upload (2026-12-07).** The user asked for a code review of every change since the item's
last upload, its findings fixed, then GitHub and the Workshop. Seven findings: on a server you join the view hid
every file of the search paths it did not know (Sandbox's Games and Addons lists were empty) and its `RunString`
raised errors into the caller, fixed in ADR 0370 with `native/` hidden in the game's search paths and
`package.loaded._G` answered as the view; another player's Static Prop tool and NPC health used the defaults on a
server that runs the Model Hotloader, fixed with a message only such a server gets (ADR 0371); one absolute path
in a record. Left as known limits: edits of what `hook.GetTable()` answers (handing over the game's own tables
was built and taken out: a kept table would show the package's later hooks), a server's own names that contain
one of the package's words, and the package's add-on files under their mounted names. The hip swing end of the Dynamic Ragdoll Collision Joint, handed over by
its session, went in with it as ADR 0369. The hold was released on the user's word and the item updated from
`1f7501c2`: `0.0.0-dev.20261207050551+b03eda7b`.
[Report](handover/review-2026-12-07-report.md).

**`codex/rtx-server-si` merged after a review (2026-12-06).** The work began with the user's request after server
owners' reports of anti-cheat bans ([ADR 0343](decisions/0343-the-rtx-package-is-server-invisible.md)). The user asked
for the branch on `main` and GitHub, not on the Workshop, and deployed in their field game first. The review found that
the filtered server view disconnected players wherever it could not follow a server (any script error, another game
version or Lua packer, a core of its own) and, being made of copies, ran ULX's and DLib's hooks twice a frame, drew server add-ons around the
render guard and kept DarkRP's and ULib's player methods from the game. The user chose to fix the view first: it
stands aside instead of disconnecting (ADR 0363) and is a live window on the game (ADR 0364); single-player no longer
hashes every Lua file. A hold (ADR 0362) keeps the Workshop item as it is until the user releases it.
The user's test on their own server ended in a kick for too many Lua errors: the view's `debug.traceback()`
answered nil, and the gamemode's `hook.Add` read it on every call; fixed. At their word a server script's error now
goes through GMod's own protected call, reported to the server as a vanilla client's (ADR 0366), and servers that
block client Lua no longer load the Model Hotloader (ADR 0365). Their third test: menus that drew white panels and
text as blocks under the view; its DirectX 9 shader answers led interface code to shader effects RTX cannot draw,
and server Lua now sees the real answers again (ADR 0367). At their request a key the server's Lua names now goes
to the server's function: the player's own bind on it gives way unless it is one of GMod's controls (ADR 0368).
[Report](handover/server-view-merge-report.md).

**Physgun console spam follow-up (2026-12-06).** A remote map may never track
one of seven physgun effect materials. The RTX fixes' stopped `Think` hook
could still be dispatched by a replacement hook library, and several timer
chains printed the same terminal message. The package now makes stopped
callbacks inert and keeps one bounded periodic chain per map. The copied
client reproduced 6/7 with one periodic terminal line; the field client
stayed at 6/7 with no repeated lines and zero Lua errors. The user's
gamemode and menu visibility exceptions remain.

**Public-server priority and material follow-up deployed (2026-12-06).** The
prior `si4` package joined a supplied RXBreach server but caused four Srlion
priority errors that named the package bootstrap. A bounded copied-client
probe found 127 package entries in Srlion's real hook table and zero in its
filtered table. The `si5` package keeps the five reviewed server-owned
priority table identities and bounds incomplete model texture reads. On the
same backend, a copied-client run exited with zero Lua and priority errors
and started fixers on 3,463 materials. The exact tracked-input package passed
the full Release gate. The backed-up field game now runs generation 152 with
36 packages: its public-server join reached the Breach menu, loaded LeyHitreg
without the former errors, started fixers on 3,456 materials and quit normally
with zero Lua errors. Field single-player displayed the RTX sky and had zero
Lua errors. Final install status had zero drift and all 2,901 Steam depot files
matched. Next: user field QA and a publication decision; the real gamemode
and synchronized menu remain deliberate server-Lua visibility exceptions.
[ADR 0359](decisions/0359-keep-reviewed-hook-priorities-and-bound-model-textures.md)
· [report](handover/server-invisible-report.md#public-server-priority-and-model-follow-up-2026-12-06).

**Prior packed-Lua field follow-up (2026-12-06).** The
package-only `si4` build was active in the backed-up field game as generation
151 with 36 packages and zero drift. Its Release gate passed 63/63 native
tests and 2,700 Python tests (15 skipped). Field single-player and a Nova
dedicated join had zero Lua errors; Nova verified, four monitored project
channels remained at zero, and both deliberate missing-file probes left zero
package bootstrap paths in the server log. Steam's 2,901 stock files still
match. The successful public GluaPack join was on an earlier test bridge;
the final native include variant and direct Srlion hook-table probe await a
non-reserved slot on the supplied servers. The real gamemode and synced menu
remain deliberate visibility exceptions. Next: user field QA on that backend
and a publication decision; no push, merge or Workshop update. [ADR 0358](decisions/0358-reviewed-packed-lua-startup.md)
· [report](handover/server-invisible-report.md#packed-lua-server-startup-follow-up-2026-12-06).

**Reviewed packed-Lua server follow-up (2026-12-06).** A supplied
`scp_plus+` server sends a GluaPack replacement for `includes/init.lua`
before GMod creates `hook`; field candidate `si2` disconnected with a Lua
error cascade. A loader-off copied client joined with zero errors. The
package-only branch bridge now checks the exact reviewed early transport and
Srlion hook bytes, keeps stock initialization real, and routes later packed
server code through the filtered view. A copied-client live run initialized
that view and had zero Lua errors after the physgun-colour fallback; a
disposable Nova dedicated run, single-player and listen-host runs also passed.
The Release gate and a backed-up field replacement are in progress. A
bounded live hook probe awaits a server slot. [ADR 0358](decisions/0358-reviewed-packed-lua-startup.md)
· [report](handover/server-invisible-report.md#packed-lua-server-startup-follow-up-2026-12-06).

The first backed-up field replacement passed single-player sky and Nova
multiplayer checks with zero Lua errors, but the deliberate missing-file
probe made GMod log the package bootstrap path on the server. A package-only
follow-up suppresses that missing-file traceback while preserving the Lua
answer; its copied-client disposable-server gate saw zero such paths and zero
client Lua errors. Re-run the Release gate and replace the field candidate
after a new backup before considering this follow-up complete.

The next disposable-server probe also covered `include`: its native view
callback kept the missing-file result and the server's own C-shaped error
stack, with zero package bootstrap paths in the server log and zero client
Lua errors. The listed GluaPack servers had no usable slot for this final
callback variant, so its direct live compatibility remains a field QA limit.

**Field server-view candidate deployed for user QA (2026-12-06).** The package-only
filter and bounded remote menu repair are committed on `codex/rtx-server-si` and
installed locally in the backed-up field game as `0.0.0-dev.20261206+si2`, generation
147. The full Release gate passed after the hotfix; field and copied-client Nova
tests had zero Lua errors. The field RTX tab was absent at 12 seconds after a late
add-on reset and visible by the 25-second first-map probe. The user chose to keep
`gmod.GetGamemode()` real, and the server can inspect three guard sources and the
synchronized RTX menu. The user's own remote server, arbitrary probes and future
game builds remain untested. Next: user field QA and a publication decision; no
push, merge or Workshop update. [ADRs 0356](decisions/0356-filtered-server-lua-view-with-gamemode-exception.md)
and [0357](decisions/0357-remote-spawn-menu-survives-late-addon-resets.md) ·
[final report](handover/server-invisible-report.md#field-hotfix-deployment-and-final-qa-2026-12-06).

**Field follow-up for the remote RTX tab:** the pinned `si1` package passed its
Release gate and installed as field generation 146. Field single-player and a
two-map Nova join had zero Lua errors, but the first remote map's spawn-menu
probe found no RTX tab at 12 seconds; it appeared on the second map. The
package-only 30-second menu sync passed the copied-field PoC and awaits a
new pin, Release gate and backed-up field retest. [ADR 0357](decisions/0357-remote-spawn-menu-survives-late-addon-resets.md)
· [evidence](handover/server-invisible-report.md#field-installation-and-first-map-menu-follow-up-2026-12-06).

**The filtered server-Lua field candidate is in its Release and install gate.**
Two checked game builds classify controlled server files and inbound `LuaCmd`;
the pinned stock Lua list and a real oversized-file test cover the early
exception and one disconnect path. Nova/DLib/ULib, a two-map dedicated run,
single-player, a listen host and the remote RTX Remix tab passed selected
checks. The user chose to keep `gmod.GetGamemode()` real, so three guard
callbacks and the menu remain deliberately inspectable; arbitrary probes and
future game builds are not proved invisible. [ADR 0356](decisions/0356-filtered-server-lua-view-with-gamemode-exception.md)
· [evidence](handover/server-invisible-report.md#field-candidate-and-gamemode-exception-2026-12-06).

The Release gate passed after a transient test-cleanup failure and a test
environment correction; the pinned package has the same content digest as
the multiplayer-tested candidate. The next step is the field snapshot and
local installation, with the gamemode and menu visibility limits documented.

**The copied field-build server-view gate is still open.** Exact-hash tracing identified
server files and inbound `LuaCmd` on that build. A delayed root include escaped the first
interceptor and read the real RTX prelude; broadening the PoC interceptor closed that
specific path. The latest selected Nova/DLib run had zero Lua errors and its three shader
capability answers matched the loader-off control, but the view is diagnostic, lacks a
fail-closed disconnect and cannot support a universal invisibility claim. No field install
or publication. [ADR 0355](decisions/0355-field-build-server-view-remains-diagnostic.md)
· [evidence](handover/server-invisible-report.md#field-build-same-interface-filter-gate-2026-12-06).

A later diagnostic forced-failure probe requested a local disconnect before its server
probe ran, but did not classify every unsupported entry or API. Normal operation of the
same copied-build DLL still had zero Lua errors. The deployment gate remains open.

**The same-state filter failed the DLib/ULib compatibility gate.** A PoC package DLL
hid its selected server-Lua traces and made private RTX hooks run, but server-delivered
DLib and ULib callbacks remained in the filtered view while the engine never called
them. Loader-off controls ran 3,728 and 3,828 public `Think` calls respectively;
filtered RTX ran **0/0**. Included-file errors were trapped, not reported as game Lua
errors. No filter shipped. [ADR 0354](decisions/0354-same-state-view-breaks-server-hook-libraries.md)
· [evidence](handover/server-invisible-report.md#same-state-dlib-and-ulib-compatibility-gate-2026-12-05).

**A later same-state view still leaked render-guard functions.** The PoC kept the public hook
table live and repaired a loaded-module identity mismatch, but server-delivered Lua reached
the guard through `hook.Call` and `hook.Add` introspection. A matched late probe confirmed
the private router still worked in the unfiltered view; its engine continuity under the
filter remains unmeasured. No filter shipped. [ADR 0353](decisions/0353-filtered-hook-view-leaks-guard-source.md)
· [evidence](handover/server-invisible-report.md#filtered-hook-view-guard-source-gate-2026-12-05).

**The same-state filtered view reached a second PoC gate and stopped.** Proven server files,
inbound `LuaCmd` and controlled delayed callbacks carried an origin view. Selected name, file,
registry and renderer probes looked clean, and Nova authenticated. A cloned stock
`hook.GetTable` returned a filtered snapshot that did not update when server Lua added a hook;
the same script saw the update without filtering. No filter shipped. [ADR 0352](decisions/0352-same-state-filter-fails-live-hook-semantics.md)
· [evidence](handover/server-invisible-report.md#same-state-filter-live-hook-gate-2026-12-05).

**Same-state filtering of server Lua is stopped at its origin gate.** A PoC package DLL logged
controlled server and local client Lua without changing their answers. Downloaded test files
had an engine `!` prefix, but `SendLua`, `BroadcastLua` and local `lua_run_cl` share `LuaCmd`;
net-compiled Lua missed both observed entry points. The chosen **proven server Lua only** boundary
cannot yet be enforced across those paths, so no filter is in the candidate.
[ADR 0351](decisions/0351-server-lua-result-filter-fails-origin-gate.md) ·
[Evidence](handover/server-invisible-report.md#same-state-result-filter-provenance-gate-2026-12-05).

**Second CLIENT isolation is stopped at its PoC gate.** An early retained Lua interface could
coexist with the real client for a simple script, but it had no GMod client APIs. Calling the
game's library registrar from the package DLL did not populate it and caused 68 Lua errors in
the real client. The previous `codex/rtx-server-si` candidate was restored; a usable isolated
server-Lua realm and authenticated server-code provenance are still open.
[ADR 0350](decisions/0350-second-client-interface-fails-the-poc-isolation-gate.md) ·
[Evidence](handover/server-invisible-report.md#second-client-interface-feasibility-gate-2026-12-05).
**Irises on the default branch** (GitHub issue 1 again, the user's report of 2026-12-06): Source eyes drew as white
eyeballs on the default, prerelease and dev branches, because the RTX fixes' eye shaders look their module up by the
x86-64 branch's name; the engine guard answers that lookup with the default branch's module
([ADR 0341](decisions/0341-the-eye-shaders-find-the-rtx-fixes-on-every-engine-line.md)). Reproduced and fixed in a copy
of the default branch's build, the x86-64 PoC unchanged; published as `0.0.0-dev.20261206221420+24dfa550`.
[Report](handover/issue1-main-eyes-report.md).

**Model Hotloader character behavior** was accepted for distribution on 2026-12-05. The user selected native balance and leg contact, with the later floor reaction and character controls. [Decision](decisions/0342-active-ragdoll-balance-and-contact-ownership.md) and [verification](handover/active-ragdoll-accepted-report.md).

**Every map pack since 2026-12-29** ([ADR 0660](decisions/0660-a-map-packs-reload-command-stays-off-servers.md)): the RTX
package keeps the reload command of all map packs off servers and has the menu entry for each, so gm_construct RTX and the
25 others need no upload of their own.

**Reloading map remasters** has tested builds on `codex/rtx-nova-compatibility`. The main RTX package and
the separate gm_construct RTX package move reloads to the RTX Remix menu bar. Stock Nova verified both map
sessions without either command alert, and both menu actions rebuilt the map lights.
[ADR 0361](decisions/0361-reload-map-remasters-from-the-menu-bar.md) · [Report](handover/rtx-map-reload-menu-report.md).

**RTX multiplayer compatibility** has a tested candidate on `codex/rtx-nova-compatibility`. A stock Nova
Defender 1.12.0 server flags both RTX reload commands. The one-line Nova server patch resolves both alerts in the
dedicated test while the client runs the main package and the gm_construct RTX remaster.
[Report](handover/nova-defender-compatibility-report.md). **The wider audit is on `codex/rtx-server-invisible`**:
the reload actions are on the menu bar (ADR 0361), the debug report and probe commands are registered only in
single-player and on a listen host (ADR 0343), and a test guards every shipped command name against Nova's shared
signature table. [Plan](handover/server-invisible-plan.md) · [Report](handover/server-invisible-report.md).

**Remote RTX signal reduction follow-up** has a tested candidate on `codex/rtx-server-trace`, carrying DeepSeek's
earlier work while leaving its worktree alone. The debug commands now follow the host across late startup, map exit
and a later remote realm; the companion's classic-settings reset no longer calls a server command remotely.
The broader survey records userinfo, files, hooks and rendering values that a server-sent client probe can still
see while RTX and the enhancement packages run. Stock Nova on a disposable dedicated server with
`sv_allowcslua 0` went from six detection lines to zero while both map remasters kept their lights; nine
project-specific userinfo keys remained visible to server Lua in that first candidate. **ADR 0345's next candidate**
keeps the enhancement packages but makes those preferences local until their server-backed action: the same
dedicated probe sees zero package-specific userinfo keys at join, with 63 scripts, no payload errors and the same
116/107 remaster lights; single-player and listen-host probes read the chosen Hotloader values and RTX editor mode.
The final candidate also keeps the Static Prop tool's three settings on a listen host. Its Release gate passed
conventions and 61/63 CTests; the two loader-update junction tests timed out again, and three intermittent
scratch-folder rename failures in the Python suite passed in isolation. The full gate is not green.
[ADR 0344](decisions/0344-debug-commands-follow-the-host-and-server-resets-stay-local.md)
· [ADR 0345](decisions/0345-enhancement-settings-travel-with-actions.md) · [plan](handover/server-invisible-plan.md)
· [report](handover/server-invisible-report.md).

**Native Lua injector feasibility:** the existing client module already installs an early prelude, but a
server-sent client script shares RTX's Lua state and can inspect its registries and deployed files
through other paths. An API-answer filter or second Lua state has no tested route to universal
invisibility while keeping RTX and enhancements active. [Feasibility review](handover/server-invisible-injector-feasibility.md).
The user now requires resistance to deliberate server-provided probes. No current candidate satisfies that
boundary; the residuals must be tested rather than described as invisible.

**Native origin and private-globals candidate** on `codex/rtx-server-trace` now labels top-level verified
package Lua in the package DLL and gives its scripts a shared private global table on another player's server.
The dedicated server's own client probe sees 3 RTX-related real globals instead of 18, while the remasters'
client logs still report 116/107 lights and stock Nova has zero detections. Single-player kept its sky,
menu and reload action. The goal remains open: that probe still sees 226 package-prefixed commands,
155 related hooks, 60 net receivers and deployed files; origin labeling does not yet follow callbacks.
An adversarial server-sent script also recovered 44 private RTX names through a hook callback's environment
and read the package id from the local status file. The candidate fails the user's deliberate-probe requirement.
The same probe on a vanilla PoC client returned zero RTX-matching commands, hooks, receivers and registry
names and no package files; 14 result fields differed from the RTX candidate. This is a direct acceptance
failure, not a missing test. The vanilla fixture's project files are preserved under
`out/server-invisible/vanilla-baseline-backup/` for a later restage.
[ADR 0346](decisions/0346-verified-client-lua-keeps-its-own-global-table.md) ·
[evidence](handover/server-invisible-report.md#native-origin-and-private-globals-candidate-2026-12-05).

**Private command experiment:** the same branch now keeps verified Lua command callbacks out of the
remote engine's public command table. Its dedicated probe saw 226/231 package-prefixed names become
0/0 on Poolrooms/gm_construct, with both remasters' lights and menu reloads working and stock Nova
still passing. A deliberate server script recovered 174 private names through an owned callback and
`debug.getupvalue`; hooks, receivers, files and rendering differences also remain. The user's
deliberate-probe and zero-traffic requirements are still unmet. [Evidence](handover/server-invisible-report.md#experimental-private-commands-2026-12-05).

**Verified remote net silence candidate:** the package's scoped client net adapter now drops its own
messages even on channels a remote server pooled. A disposable server that pooled four enhancement
channels received 9/10 project messages before and 0/0 after on Poolrooms/gm_construct; both maps kept
their RTX lights and stock Nova verified. Single-player and listen hosts retained tested settings.
This covers the verified bootstrap in the tested sessions. Server-backed tools on another player's
server lose the actions that need those sends, and the user's arbitrary-probe and all-traffic goals
remain open. [ADR 0347](decisions/0347-verified-remote-lua-sends-no-project-net-messages.md) ·
[evidence](handover/server-invisible-report.md#verified-remote-net-silence-candidate-2026-12-05).
Its exact-source Release gate passed 61/63 CTests and ran 2,700 Python tests with only three
missing-Pillow errors; the three passed with Python 3.12/Pillow, but the full gate is not green.
The same source commit then passed the full Release gate in the short `out/worktrees/si` checkout:
63/63 CTests and 2,700 Python tests with 15 skips using Python 3.12/Pillow. That green gate does
not resolve the deliberate server-probe traces or the untested remote feature actions.

**Verified remote receiver suppression candidate:** the package Lua now leaves its client net
callbacks out of GMod's shared table on another player's server. The dedicated probe's named
receiver count fell from 60 to 0 on both maps, with 116/107 remaster lights, zero project sends on
the four pooled channels and zero stock Nova detections. Single-player/listen-host checks retained
their settings. The deliberate probe still reached 44 private RTX names, 174 private commands,
288 hook IDs, files and the DX prelude. [ADR 0348](decisions/0348-verified-remote-lua-registers-no-client-net-receivers.md) ·
[evidence](handover/server-invisible-report.md#verified-remote-client-receivers-candidate-2026-12-05).
The exact-source Release gate passed 63/63 CTests and 2,700 Python tests with 15 skips in the short
worktree; the full server-invisibility goal remains open.

**Optional remote debug transport omitted:** the verified remote catalog now excludes the
`rtx_debug` add-on Lua. The dedicated probe's public RTX globals fell from 3 to 2 and its related
hook count by one per map, while Poolrooms/gm_construct kept 116/107 lights and stock Nova verified.
Single-player and listen-host games still loaded RTXDebug. Package files and the deliberate
probe's private tables, hooks and DX evidence remain visible.
[ADR 0349](decisions/0349-optional-rtx-debug-transport-stays-off-other-servers.md) ·
[evidence](handover/server-invisible-report.md#optional-rtx-debug-transport-candidate-2026-12-05).
The exact-source Release gate passed 63/63 CTests and 2,700 Python tests with 15 skips in the
short worktree; the full invisibility goal remains open.
The [full-goal audit](handover/server-invisible-report.md#full-goal-audit-after-the-optional-debug-candidate)
finds independent callback, file and renderer traces on the exact GMA. A universal no-trace
claim needs a bounded detector definition or server cooperation; more name masking alone cannot
establish it while the client keeps RTX active.

**Map packs with thousands of textures in one item** (the user's choice of 2026-12-05, "One item, archives", for the
Site 19 item, over a loader release with a 4 MiB manifest and over two items): a Remix mod may keep its DDS textures
in `.usdz` archives in its folder, which every released loader deploys, and the runtime reads each texture where it
lies (runtime patch 0138, [ADR 0340](decisions/0340-textures-in-usdz-archives.md)); the content-pack skill packs and
checks them (`texture_archives.py`, `check_pack.py`). Site 19's 11,985 textures went into five archives, its manifest
from 1,897,809 to 3,276 bytes. Published as `0.0.0-dev.20261205064303+a5ba69ee`, then the item updated with the archive
build; the field game gets both at its next starts. [Report](handover/usdz-textures-report.md).

**GMall 2's load crash** (the user's field report of 2026-12-04): the cause was wOS DynaBase, whose client reloads
every model (`r_flushlod`) while the game loads; in single player that freed the collision data of the mall's
ragdolls. In RTX starts the package refuses such a reload once a hosted map's objects exist and names the add-on
([ADR 0338](decisions/0338-no-model-reload-from-lua-while-a-hosted-map-runs.md)); the field crash was reproduced
and the fix checked in a copy of the public build; published as `0.0.0-dev.20261205034100+6de271ac`, the field game
loads the mall without a crash, at 18 fps (open: why its server tick takes 15 ms). Before that, coded by Codex and
reviewed and finished by Claude: the Model Hotloader's scene capture skips a collision shape that was destroyed
while its physics object lived on, instead of calling its pure virtual mesh reader, and names its entity on the
console once a map ([ADR 0337](decisions/0337-skip-vphysics-pure-virtual-collisions-in-scene-capture.md)). The
natives were rebuilt with the project's recipe; a copy of the field's public build ran the mall with its own add-on
and a character with no shape skipped. Published as `0.0.0-dev.20261205013043+11ce5559` from `0aafaeac`. The field
game's offending shape was not reproduced; the field load with the published package remains to be checked.
[Report](handover/gmall-pureclass-report.md).

**Performance round 3 and the player model selector's crash** (the user's request of 2026-12-01) is done, package and
runtime patches only: the engine guard refuses a render matrix pop that would empty its stack (the field's "CUtlStack::
EnsureCapacity ran out of memory!" at the selector; ADR 0292), round 1's candidate 3, less runtime work per draw
(runtime patch 0132, ADR 0293: 0.39 ms a frame on gm_csgoagency at the 8 GB settings), and candidate 4, merged
acceleration structures reused while unchanged (runtime patch 0133, ADR 0294: 0.4-0.6 ms a frame at 3840x2160). The
options with a trade-off were measured, and the user chose to keep them as they are (2026-12-01). Codex's two workers were stopped
at the user's word and Claude finished their work. [Report](handover/perf-round-3-report.md)

**Performance round 2** (the user's request of 2026-11-30) is done, package and runtime patches only: the Model
Hotloader's bone capture, the light updater's one-triangle helper, the outline scan's revisits, the game's render
targets' memory at their first real use and the release of the sky not shown, each with a switch back and measured
in the PoC. Not run for the helper: per-thread timing and a comparison of the D3D9 lights draw by draw (same-view
pictures were compared). [Report](handover/perf-round-2-report.md), [F2 handover](handover/perf-r2-lights.md)

**Add-on rendering under RTX** (GitHub issue 18, dynSnow; the user's answer of 2026-11-28 to the plan: "Proceed with issue 18's plan, but make it a more general fix to avoid similar issues") is done, package only:
- A draw that uses a material the RTX renderer cannot run (a custom shader) is left out at that draw. It is
  left out only within the callback that bound the material, so other add-ons' models, views, particles and HUD
  keep drawing.
- What add-ons draw in the sky callbacks is left out while the RTX sky shows; the map's own sky keeps it.
- A console notice and the lag report name the add-on.
- dynSnow r55's face-down CPU snow is the one exception: invisible in vanilla, it blocks the light under path
  tracing.

Coded by Codex (task I18), tested in the PoC (runs 14-20;
[ADR 0279](decisions/0279-omit-unsupported-draws-and-protect-the-rtx-sky.md);
[report](handover/issue18-report.md)). Published as `0.0.0-dev.20261128213619+627cf7f5` from `cf494b95`.

**Workshop character updates** (the user's report of 2026-11-28: "Updates to workshop distributed PBR ... does not
reach users efficiently, I have to resubscribe to refresh it", and Faelynn (Gym Uniform)'s head still forward in game)
are done, package only: an updated pack's model replaces its earlier version in the library and takes the player's
choices with it, saves keep loading, and a same-size file change is detected by its hash. Coded by Codex (task WU),
tested in the PoC in two launches ([ADR 0278](decisions/0278-workshop-character-updates-follow-the-pack-model.md);
[report](handover/workshop-updates-report.md)). Published as `0.0.0-dev.20261128122050+ad5d946b` from `5935a2cb`.

The Enhanced sky's **round 3** (the user's report of 2026-11-26 after the merge) is done: no black circle round the
Sun or the Moon with DLSS (runtime patch 0115), less mist in the default weather and a Mist setting that goes to Off
([ADR 0270](decisions/0270-the-enhanced-sky-draws-its-own-discs-and-has-a-mist-setting.md),
[round 3 report](handover/sky-enhanced-round3-report.md)). **Our night sky on the Enhanced sky** is done as the user
approved it ("Yes, as recommended"): the night sky image with the Night sky editor by default, real stars one choice
away, shooting stars, the Moon's glow and a solar eclipse that darkens the sky (runtime patches 0116, 0117;
[ADR 0271](decisions/0271-our-night-sky-on-the-enhanced-sky.md), [the night](handover/sky-enhanced-night-report.md)).
**The Enhanced sky below the horizon** (the user's report of 2026-11-27, "the horizon looks a bit off") is done: the
library's lit ground under the haze instead of a wall of fog past a map's edge, and No horizon in Enhanced, with the
clouds of the opposite side, the night and the moons below (runtime patches 0118-0120;
[ADR 0272](decisions/0272-the-enhanced-sky-below-the-horizon.md),
[the horizon](handover/sky-enhanced-horizon-report.md)).

The Enhanced sky (the user's request of 2026-11-25: an improved sky, cloud and sun-ray system to switch to, today's
sky kept as the default) was **merged and published on 2026-11-26** (`main` `5ebe20c7`, the Workshop item as
`0.0.0-dev.20261127020943+3057e537`) on the user's "Merge and publish", after two rounds: the NUMOS
library as a second sky, made the default at the merge (the user: "as the default choice, on by default, with
Standard unchanged"), with sun rays across the sky, an editor with looks kept by name, mist choices, a rainbow, the
library's own Remix menu translated and its credit line
([ADR 0267](decisions/0267-the-enhanced-sky-is-the-numos-library-as-a-second-sky.md),
[ADR 0268](decisions/0268-the-enhanced-sky-gets-sun-rays-an-editor-and-mist-choices.md)). What is still wrong:
[round 2 report](handover/sky-enhanced-round2-report.md), after the [round 1 report](handover/sky-enhanced-report.md).

Garry's Mod's main branches (the user's report of 2026-11-25: RTX does not load on the default branch; postponed
then to the next loader release, and approved for it on 2026-12-02, the day the x86-64 branch began to say it will
be removed). **The loader's part is released as loader 1.0.4 (2026-12-03)**
([ADR 0308](decisions/0308-the-loader-on-the-main-branches.md), [report](handover/main-branch-report.md)): the
bootstrap is two files, `bin\win64\winmm.dll` and `bin\win64\wsock32.dll`; the second starts the loader from
`launcher.dll`'s `LauncherMain` in the game whose executable is `<root>\gmod_win64.exe`, whatever that executable is
called (the user: the loader must still work after a game update). The x86-64 branch behaves as before with the new
files, with the released 0.16.0 and with a mix of both. **The package's native modules are ported too**
([ADR 0309](decisions/0309-the-packages-native-modules-on-both-engine-lines.md)): those branches run another engine
build than the x86-64 branch, so the engine guard applies their variants of four render recipes, the load accelerator
finds the file system another way, and the RTX fixes' client module is built a second time for them
(`gmcl_RTXFixesBinaryMain`), each module checking which engine it is in. On copies of the public and dev builds the
new files start RTX and the map is path traced; RTX Water's native module and the debug module are not ported and
stay off there (ported since: ADR 0319). Released with the next loader's features as loader 1.0.4, with the notice
for a player on the x86-64 beta ([ADR 0322](decisions/0322-a-notice-for-players-on-the-x86-64-branch.md)):
[the plan](handover/main-branch-plan.md) and the report list what it took.

The next loader's features (the user's approval of 2026-12-02 of the five designs, "With Codex, please built all
items recorded in the loader-next-designs.md"). **Released as loader 1.0.4 on 2026-12-03**
([report](handover/loader-next-report.md)): render recipes from a file the project signs, so a game update that moves
the patched bytes needs a package update instead of a loader release
([ADR 0320](decisions/0320-signed-project-files.md), [ADR 0311](decisions/0311-render-recipes-from-a-signed-file.md));
faster unchanged starts and package updates
([ADR 0312](decisions/0312-faster-unchanged-starts-and-package-updates.md)); Workshop packages that follow the
signed-in Steam account ([ADR 0313](decisions/0313-workshop-packages-follow-the-signed-in-account.md)); six small
fixes ([ADR 0314](decisions/0314-small-fixes-of-the-next-loader.md)); a known running game that no longer blocks
another install, an optional processor set and the load accelerator without RTX
([ADR 0315](decisions/0315-a-running-game-that-is-known-does-not-block-deployment.md),
[ADR 0316](decisions/0316-an-optional-processor-set-for-the-game.md),
[ADR 0318](decisions/0318-the-load-accelerator-without-rtx-as-an-opt-in.md)); the loader updating itself
([ADR 0317](decisions/0317-the-loader-updates-itself.md)); and, in the package, RTX Water's native module and the
debug module on the default, prerelease and dev branches' engine
([ADR 0319](decisions/0319-rtx-water-and-the-debug-module-on-both-engine-lines.md)). At the release the loader's
updates moved into the RTX package ([ADR 0323](decisions/0323-the-loader-update-delivered-with-the-rtx-package.md))
and the package gained a notice for players on the x86-64 beta
([ADR 0322](decisions/0322-a-notice-for-players-on-the-x86-64-branch.md)). `workshop.account` stays "auto" by default,
the lead's choice, open to the user.

| Item | State |
|---|---|
| Performance round 2, H1 | Merged with round 2 (2026-11-30): the Hotloader's carrier bone capture, compared in one launch (with four characters the slowest 1 % of frames 0.8 ms shorter, the median unchanged) and by the pose probe (0 of 58 bones different). [H1 report](handover/perf-r2-hotloader-report.md), [round report](handover/perf-round-2-report.md) |
| Enhanced sky in the Remix menu | Merged with the sky on 2026-11-26 (runtime patch 0114, seven languages); Graphics Settings' sky sections checked in the PoC in English. [Task M report](handover/sky-enhanced-M-report.md) |
| Next loader release: the main and prerelease branches | Released as loader 1.0.4 on 2026-12-03 (postponed on 2026-11-25, approved for the next loader release on 2026-12-02): the two-file bootstrap (ADR 0308) and the package's native modules on those branches' engine (ADR 0309), with the five designs (next row). The package published as `0.0.0-dev.20261203001206+88cdb30c` from `a0a9cff3`. [Report](handover/main-branch-report.md), [designs](handover/loader-next-designs.md) |
| Next loader release: the five designs and the Water and debug port | Released as loader 1.0.4 on 2026-12-03 (the user's approval of the designs on 2026-12-02): signed render recipes, faster starts and updates, subscriptions per Steam account, six small fixes, a known running game, the processor set, the accelerator without RTX, self-update (ADRs 0311-0318, 0320) and RTX Water and the debug module on both engine lines (ADR 0319, package only), the loader update delivered with the package (ADR 0323) and the x86-64 notice (ADR 0322); the package's next step (the release's files and the record set to 1.0.4) follows the tag. [Report](handover/loader-next-report.md), [designs](handover/loader-next-designs.md) |
| The next loader release: bookmarked changes | Gathered on 2026-12-12 at the user's request ("Gather and Prepare a loader update ... make it to a state that passes CI") on the branch `loader-update` as loader 1.1.0, with two new parts the user asked for the same day: the loader reads Workshop packages in the vanilla layout as well (ADR 0391) and an account switch costs what changed (ADR 0392); merged into `main` and published on 2026-12-12 (`0.0.0-dev.20261213062537+0e9f00e1`; GitHub's build passing, run 49072915753), not released then; the user's word for the release came on 2026-12-13 ("Merge all commits and publish a workshop update and loader release"), and before the tag the real RTX package ran in a game with this loader in both layouts: fresh from each, and the switch from layout 1 to layout 2 `unchanged` with nothing unpacked ([report](handover/loader-update-report.md#in-a-game-before-the-release-2026-12-13)). **Released as v1.1.0 on 2026-12-13** (tag on `34df3f42`, run 49199493472), its update record keeping 1.0.4 and 1.0.5 known ([ADR 0398](decisions/0398-the-loader-update-record-keeps-every-release-known.md)), marked latest after the antivirus checks and game starts on both branches; the RTX package delivers it and the released 1.0.5 updated itself to it in a game on both branches ([release](handover/loader-update-report.md#the-release-2026-12-13)). Items (1)-(4) are in it, (4) without its package side. The items as collected: (1) The main menu's diagnostics name GMod's default branch "main" instead of `BRANCH`'s "unknown" (the user's report of 2026-12-03 and their answer: "Bookmark it and release in the loader update in the future, currently the main label is not causing any issue"): `loader/proxy/ui/mainmenu.js`'s game row maps `unknown` to `main`, checked by `menu_diagnostics_harness.js`; on the local branch `loader-diagnostics-main` (commit `1db57e8a` on `f785f205`, not pushed). (2) `dist/README-native-loader.txt` still names the graphics cards of before ADR 0335. [Report](handover/sky-qol-report.md). (3) A package's manifest up to 4 MiB and 500,000 JSON values (1 MiB and 100,000 now), for content packages of a map's loose textures (the user's request of 2026-12-04, relayed by the Workshop PBR session): ADR 0339 on the local branch `loader-manifest-4mib` (commit `2a8dd4b7` on `305aead1`, not pushed). The Site 19 item 3850506859 went up loose at the user's word the same day (11,994 files, 1.9 MB of manifest): loaders up to 1.0.5 skip it until this release. The RTX package's own manifest stays within 1 MiB. Since ADR 0340 (2026-12-05) Site 19 no longer needs it: its textures are in `.usdz` archives. (4) Proton (GitHub issue 33, investigated 2026-12-10; bookmarked at the user's word of 2026-12-11, "merge everything that does not require a loader update, and bookmark everything else that does"): three paths taken only under Wine, behind ntdll's `wine_get_version` (`nl::wine`, ADR 0379 on the branch): the deployer lists a folder without asking Wine for `FILE_SHARE_DELETE` (the issue's error 32), kernelbase's command line is read as plain pointers, and the Model Hotloader decodes XPRESS itself where Wine has no Compression API; the launch option `WINEDLLOVERRIDES="winmm,wsock32=n,b" %command%` and Linux tips in the player README. On the local branch `proton-compat` (commits `a26a21cf`, `de445ec2` on `b8320937`, not pushed; its report `docs/handover/proton-report.md` is on that branch, with a draft reply to the issue for the user to post). It also changes package parts (the Model Hotloader's natives, the modules that link `nl_core`), so before the release it is rebased onto `main` and those are built again |
| ReShade beside the running game | Planned in [ADR 0424](decisions/0424-reshade-beside-gmod-win64-exe-in-rtx-sessions.md) and implemented in the [1.1.1 candidate](handover/loader-111-report.md). Also preserves a Vulkan layer override and distinguishes a layer request from a DLL mapping. |
| Loader 1.0.5: a wsock32.dll without the loader | Released on 2026-12-03 and marked latest after a local antivirus trial (the user's "go ahead" the same day, after Windows Defender took 1.0.4's `wsock32.dll` for a trojan): `wsock32.dll` a forwarder that hands the start to `winmm.dll`, `tools/av_check.py` before every release, the package carrying 1.0.5 and leaving a whole 1.0.4 unreminded ([ADR 0324](decisions/0324-wsock32-forwards-and-winmm-starts-the-loader.md), [report](handover/loader-next-report.md#loader-105-a-wsock32dll-without-the-loader-2026-12-03)) |
| Performance round 1: higher FPS and less VRAM, the same picture | Done 2026-11-30 (the user's request of 2026-11-29; merged and published at their word): the five picked changes, runtime patches 0125-0127, the fixes' eighteenth native patch, ADRs 0280-0284; eleven candidates recorded as open. Published as `0.0.0-dev.20261130085109+96c83ac9` from `0c29c550`. [Section below](#performance-round-1-2026-11-29), [report](handover/perf-round-1-report.md) |
| Performance round 3: candidates 3 and 4, the trade-off options, the selector's crash | Done 2026-12-01 (the user's request of 2026-12-01): the matrix stack guard (ADR 0292), runtime patches 0132 and 0133 (ADRs 0293, 0294), the trade-off options measured and not changed. Published as `0.0.0-dev.20261201165924+33e113f0` from `7cf07034`. [Report](handover/perf-round-3-report.md) |
| The fixes' client module built with optimisation | Done 2026-12-01 (the user's "Yes, build it" of 2026-11-30, merged at their word "Merge and publish"). The first optimised build was 3 ms a frame slower: a detour of the fixes sat five bytes inside its engine function. With the fixes' nineteenth native patch (`hook-entry`, Codex) gm_csgoagency at the 8 GB settings goes from 14.7 to 13.5 ms a frame. ADR 0291. Published as `0.0.0-dev.20261201060934+53e0a2ff` from `6776b6ef`. [Report](handover/perf-fixes-optimised-report.md) |
| The code validation of 2026-12-01 | Done 2026-12-01 (the user's request for an independent validation of the changes since 2026-11-16, then "All of them"): sixteen findings fixed in the package: the engine guard's run check (a freeze), the fixes' twentieth native patch `bind-pins`, refused rescans asked again, the Model Hotloader's cleanup queue, checks, hashes and replaced characters on old servers, runtime patch 0134, the load accelerator's links, the lag report's names. ADR 0297, [report](handover/validation-fixes-report.md) |
| Realistic ragdoll joints, the Dynamic Ragdoll Collision Joint (on by default since 2026-12-24) | Built and shipped off on 2026-12-01 (the user's request of 2026-12-01: research first, commit on `main`, ship in the package, test later): Model Hotloader ragdolls get passive joint moments from the literature (Riener & Edrich's coupled hip, knee and ankle; hip adduction, elbow, wrist and others), relaxed fingers that follow the wrist and gravity and give way against the world; the switch `mmdhl_realistic_ragdoll`, also in the ragdoll editor's Feel tab. Waiting for the user's validation; its changelog line waits with it. ADR 0295. [Report](handover/realistic-ragdoll-report.md) Round two the same day (the user's feedback: a settings tab, limpness, the calf over an edge): a Realistic Ragdoll tab in the External Models library and on Utilities, limpness 50% by default, a held ragdoll no longer put to sleep where it is let go ([ADR 0296](decisions/0296-realistic-ragdoll-settings-and-rest.md)). Round three the same day (the user's report: out of experimental, a Physics & Performance sub-tab, anatomical body values, heels, rest, fingers): the Dynamic Ragdoll Collision Joint sub-tab, the coloured Character Models and Static Props tabs, rewritten texts, limpness 100% (round two's 50 moved once), real body weights, heels from the foot's shape, later rest, stronger relaxed fingers, a report command, its changelog line in; the build's hard limits and friction left as they are ([ADR 0298](decisions/0298-dynamic-ragdoll-collision-joints.md)). Then anatomical joint ranges, off by default for the user's in-game test: ragdolls spawned while the setting and the joints are on are built with SCMI's hard ranges widened to a body's ([ADR 0299](decisions/0299-anatomical-joint-ranges.md)). Then the user's report on that build (ragdolls moving and sliding by themselves, worst with body weights and the anatomical ranges; joints that felt strained): each joint's moment on its own two bodies, a clavicle's with the chest, instead of the whole torso; round two's rest limits; steadier weighed hands and feet; no axial turn at the wrist; the light joints' anatomical ranges within their soft ends ([ADR 0301](decisions/0301-a-ragdoll-joint-pulls-only-its-own-bodies.md)). Then the user's report of 2026-12-02 (still shifting with the freeze off and when stacked): the joints made passive, Riener & Edrich's terms as elastic elements on every joint they cross, each moment along its angle's gradient, the joints applied in turn ([ADR 0304](decisions/0304-passive-ragdoll-joints.md)). Then the user's "Yes, try it" to stopping a lying ragdoll's last creep: the server's joints act inside the physics step, through a motion controller a hidden scripted entity per ragdoll owns, no native module; lying, dropped and stacked ragdolls stay put with the freeze off and a lone one falls asleep by itself ([ADR 0306](decisions/0306-ragdoll-joints-inside-the-physics-step.md)). Then the user's report of 2026-12-17 (two stacked ragdolls twitching every 1-3 s, never at rest, with the freeze on): the rest's sleep call on one of two touching ragdolls was undone by the engine with a kick to both; ragdolls that touch are put to sleep together once all have come to rest ([ADR 0416](decisions/0416-ragdolls-that-touch-are-put-to-sleep-together.md), merged into `main` on 2026-12-17). **On by default since 2026-12-24** (the user's "ragdoll joint stuff on like this"): limpness 50, real body weights and anatomical joint ranges on, hosts moved once; the four settings measured together for the first time ([ADR 0530](decisions/0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md)). |
| Physical fingers and toes for Model Hotloader ragdolls (off by default) | Planned with the user and approved on 2026-12-17 ([plan](handover/physical-fingers-plan.md)); P1, the fingers, built the same day on the user's "Start P1 here", off by default and not announced until their verdict in their game ([ADR 0419](decisions/0419-physical-fingers-for-hotloader-ragdolls.md), [report](handover/physical-fingers-report.md)); merged into `main` on 2026-12-17 at the user's word and shipped off. P2, the toes, on the user's word. |
| The Dynamic Active Ragdoll: muscles for Model Hotloader characters (on by default and announced since 2026-12-24, [ADR 0578](decisions/0578-the-dynamic-active-ragdoll-is-on-by-default.md)) | Built and shipped off on 2026-12-02 (the user's request of 2026-12-01 for the method of Delirium Physics as a second ragdoll sub-menu, their four design choices, and their instruction of 2026-12-02: nothing on the Workshop page, in the changelog or the README until they decide whether to keep it): a living citizen or Combine soldier that is hit staggers, keeps its balance, falls, is helped up and handed back to its AI, a ragdoll is brought to life from its right-click menu; the engine a GPL-3.0-only server module in the part `delirium-physics`; the switch `mmdhl_active_ragdoll` on the library's third Physics & Performance sub-tab. Published as `0.0.0-dev.20261202095721+d1244e63` from `012ea7c1`. Waiting for the user's in-game test and their choices for the next round (the name, how a character gets up, the defaults). ADR 0303. [Report](handover/active-ragdoll-report.md) |
| The Dynamic Active Ragdoll, round two: body shapes, the game's ragdoll when down, a get-up motion, a blended way back (experimental, off by default) | Built on 2026-12-02 from the user's report on the first round (their three points and their choices "Body shape, always" and "Running into it shoves it"; only characters spawned while the switch is on; still not announced): a character has 18 colliders of its body's own hulls, so props, vehicles and other bodies meet its limbs, and a push, a hit, a player's run into it or the physics gun's pull hands a living NPC to the engine; down, it lies as the game's own ragdoll and gets up by the engine's playroom's stand-in get-up motion; steady, its picture is blended back to its animation before the NPC is put back; the module 0.2.0 (53 functions). Published as `0.0.0-dev.20261202130458+44824d82` from `08b81f71`. Waiting for the user's in-game test. ADR 0305. [Report](handover/active-ragdoll-round2-report.md) |
| The Dynamic Active Ragdoll, round three: the body where the character stood, walls and glass, varied reactions, times that follow the poses, a held weapon and moving fingers (experimental, off by default) | Built on 2026-12-02 from the user's report on the second round (their five points and "also propose your own improvements"; still not announced): the engine's ground is raised by the gap a carrier's animation leaves under its soles, the engine leans as the animation leans, the NPC is put back by its feet and a standing body's feet stay planted; walls, frozen props and panes of glass are the engine's boxes, and a body thrown at a pane breaks it by its weight; reactions follow the weapon, the character and the moment (shots that pass, a dive, a fall over an edge, deep water, a thing thrown); the way back to the animation, the steady time and the wait on the ground follow the poses, the hit and the health; a held weapon rides the body's hand, falls by its size and is fetched, and a body points a kept gun at who hit it; fingers move; seven more settings, the module 0.3.0 (59 functions). Published as `0.0.0-dev.20261202213928+1fa591fa` from `dbb35494`. Waiting for the user's in-game test. ADR 0307. [Report](handover/active-ragdoll-round3-report.md) |
| The Dynamic Active Ragdoll, round four: a ragdoll the game's physics moves, the physics gun's hold, swimming, states that last, and four of the proposals (experimental, off by default) | Built on 2026-12-02 from the user's message on the third round ("a driven source ragdoll is preferred", four points, the proposals accepted; still not announced): with `mmdhl_active_ragdoll_drive` the stand-in ragdoll is simulated by the game, told each tick the hips' velocity, each body's spin and each limb's velocity by its joint, and the engine is told what the game's physics changed (the first version, which exchanged every body's place and velocity, never let a fallen body rest: the module's `tests/hosted.rs` has the jointed game that shows it); the physics gun holds the game's body and the engine hangs as one carried; in deep water a character treads water and swims for the shallows; a character lingers with its hand on the wound, a hit limb stays weak, a hurt one is busy on the ground, a badly hurt one stays down, rests and stirs; a light hit is flinched off on the character's own animation, a running character's shapes are ahead of its stale bones, a body rolls down stairs, a character braces before a vehicle. The grab when falling is left for the next round. On `main` as `1a446f85`, published as `0.0.0-dev.20261203020626+58b1146c`. [ADR 0310](decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md), [report](handover/active-ragdoll-round4-report.md) |
| The Dynamic Active Ragdoll after the user's report on round four: every hit the engine's again, and the physics gun's hold on a character that keeps its feet (experimental, off by default) | Built on 2026-12-02 from the user's report on the fourth round ("currently it is very buggy": a hit was only a lean, a character the gun took dropped to the ground) and their word on the first answer ("more closely be grabbed by physics gun"; still not announced): the flinch is off by default and a game that kept the old default is moved once; the game's physics holds the point the gun is aimed at on the beam's end, a character on its feet keeps its balance there, steps after the beam and loses its feet when the beam outruns it, is carried off its feet and stands again when set down, along the ground only, up and down the engine's but for what the beam is raised or lowered beyond a band, never by its hips; a tie the held trigger does not undo. PoC runs with the development build and with the package as built. On `main` as `61902d25`, published as `0.0.0-dev.20261203075716+a78d9bc9`. [ADR 0321](decisions/0321-active-ragdolls-every-hit-the-engines-and-a-gun-that-holds-a-character-on-its-feet.md); [report](handover/active-ragdoll-round4-report.md#the-users-report-on-the-round-and-the-fix) |
| The Dynamic Active Ragdoll's fifth round: arms at rest, hands that close, hits where they land, a quieter ground, and EEER beside it (experimental, off by default) | Built on 2026-12-03 from the user's report on the fix after round four ("a few more fine tuning": arms "always trying to keep straight", "the palm is always open", "too weak and quite easy to lose balance", damage "too less", "struggle too hard on the ground and keeps rolling") and their request that their add-on EEER (Workshop 3667904171) apply to the characters and their driven bodies; still not announced: every agent made upright gets arms at rest as the engine's zero pose (two functions the build puts into the engine's C interface, module 0.5.0), the arms' own reactions for most characters; a relaxed hand curled, a tense one after a hit, while staggering, carried or lying hurt; a hit's limb and hit group by the part its line meets and the model's own hitboxes (a collarbone the chest), a limb weakened by less a hit; walls, falls and things that hit hurt more; on the ground short stirs before the engine's first roll and stillness between them; a waiting NPC's face on its body; beside EEER its support for a body waits while the engine has it and its death motion is not started for one the engine moves as it dies, EEER's own code unchanged. PoC runs with the development build and EEER. On `main` as `5043e983`, published as `0.0.0-dev.20261203133535+7b9bbc63`. [ADR 0325](decisions/0325-active-ragdolls-arms-at-rest-hands-that-close-hits-where-they-land-and-eeer.md); [report](handover/active-ragdoll-round5-report.md) |
| The Dynamic Active Ragdoll's sixth round: bent elbows, a level head, a look at each hit, and a face and eyes of its own (experimental, off by default) | Built on 2026-12-03 from the user's message on the fifth round (straight elbows "in reactions too"; their add-on EEER's "facial reaction and eye tracking persistent on the character [...] an uncomfortable / painful face"; "the character always point their head down, this needs more variety"); still not announced: an elbow floor of 16 degrees for every agent made upright (the engine's reactions aimed idle elbows straight; in the body the game's physics moves the left elbow still reads nearly straight, open), every agent's neck recentred at the carrier's bind pose (the engine read it as bent, and its head looks came out 25 to 30 degrees low), a shot's reaction that knows the attacker the agent was given, through a fourth change to the engine's source at build time (module 0.6.0); a look drawn at each hit (at whoever hit it, away, or at the wound alone; a citizen turns away more) told to the engine before the reaction; a face of the body's own over its NPC's (pain, strain in the physics gun, fear when carried, effort getting up, a dying face) and eyes on whoever hit or holds it or where EEER's eye tracking has its NPC look (`mmdhl_active_ragdoll_face`, on); EEER's code unchanged. On `main` as `25250677`, published as `0.0.0-dev.20261203205037+612cf80c`. [ADR 0330](decisions/0330-active-ragdolls-bent-elbows-a-level-head-a-look-and-a-face-of-its-own.md); [report](handover/active-ragdoll-round6-report.md) |
| A smooth first minute on a map: no saved character made ready while you play, and the load accelerator kept after a quit from the main menu | Done 2026-12-03 (the user's report of severe stutter in a map's first minute, "especially when walking around", and their choice "When first used"): measured in their game on gm_csgoagency, a freeze of 0.15-0.8 s every 3 s through the first half-minute was the Model Hotloader making its ten kept characters ready while the map ran (ADR 0238); in a game a player hosts none is made ready ahead now (ADR 0326); a quit from the main menu no longer turns the load accelerator off for the next start, which doubled that start's load and its first minute's stutter (ADR 0327); the Model Hotloader's Workshop scan takes 4 ms of each frame instead of every file check in one (0.24-10.7 s in the user's game), and the Character Motion Importer's index prune lists its folders once instead of checking each file (1.3 s; ADR 0328). [Report](handover/first-minute-stutter-report.md) |
| The RTX fixes on the public branch: the Lights pages, ToPBR and the API lights back | Done 2026-12-03 (the user's report "The lights menu went missing in the RTX remix menu"): the fixes' Lua told the 64-bit game by `BRANCH`, which says "unknown" on the public branch the user's game moved to that day; 34 tests now read `jit.arch`, and the light updaters forced on there are reset once (ADR 0329, package only). The Derma error the user reported with it is a race under queued rendering with the fixes' module (`GetTexture` reading nil now and then); at the user's "Fix the GetTexture race in the native module too" the fixes' twenty-second native patch, `render-thread-vars`, finds material variables off the main thread in the material's own parameters, skips materials not precached and loads none there, both module builds rebuilt: 44 misses in 24,095 frames to 2 in 88,106 in a copy of the public build, a remainder not found (ADR 0331); the user's report that the spawn menu still raised it: a nil from `GetTexture` is asked again, at most twice (ADR 0332; [branch-gates-report.md](handover/branch-gates-report.md)) |
| The weather and the sun at night: Weather and the Enhanced sky editor's Preset weather as one choice, no map sun at night | Done 2026-12-03 (the user's report of 2026-12-03 and GitHub issue 22): the Weather setting did nothing after an edit in the Enhanced sky editor, whose Start from is now Preset weather, the same choice (ADR 0333); at night the RTX fixes' map lights kept the map's sun as a light without a time of day, now muted while the RTX sky shows, and the gm_construct remaster's haze sun follows the Enhanced clock through the Standard sun options (ADR 0334); package only. Published as `0.0.0-dev.20261204005643+f5884e8c` from `94949052`. [Report](handover/sky-qol-report.md) |
| GMod's warnings under RTX and the minimum specification: the eight warnings RTX causes left out of GMod's Problems window and its count, an RTX Remix tab comparing the computer with the minimum, and a warning there with Dismiss below it | Built on 2026-11-29 from the user's two requests of that day and their answer "Tab only", left on the branch `menu-spec-notice` uncommitted; brought onto the branch `problems-tab` on 2026-12-03 at the user's request of that day ("the problems menu does not have a description saying the 8 issues are not a problem"), then merged: the companion's menu script `requirements.lua` in six languages, the RTX client module's `system()`, README's and the guide's minimum; checked under LuaJIT and in a copy of the public build 27124575 (ADR 0335, package only; [requirements-report.md](handover/requirements-report.md)). Published with the weather and night-sun round as `0.0.0-dev.20261204005643+f5884e8c` from `94949052` |
| RTX packages' Lua and debugging in multiplayer: map remasters' Lua on servers that block client Lua, read-only debug reports and unsigned probes | Done 2026-12-03 (the user's decision to widen ADR 0052 after the field investigation of the sun on a server, and their answers on which packages and which debug path): the RTX client module runs the add-on Lua of every RTX package from a subscribed Workshop item beside the RTX package's, each file checked, never local or development packages; the companion's `nativeloader_debug_report` and `nativeloader_debug_run`; checked in a test copy of the x86-64 build joining a local server with `sv_allowcslua 0` and `sv_cheats 0`: the remaster's Lua runs there and owns the sky as in single player, and the park is sunlit, where without it the companion's Enhanced sky showed no direct sun; that sky measured its ground on gm_construct's 3D skybox room, a finding left for a later round (ADR 0336, package only; [mp-lua-report.md](handover/mp-lua-report.md)). Published as `0.0.0-dev.20261204023041+2c75aa6b` from `09acf8f6` |
| Performance round 2: the recommended measurements and candidates 6, 7, 8, B, D | Done 2026-11-30 (the user's request of 2026-11-30, merged at their word "After the 4K run"): runtime patches 0128-0131, the Hotloader's bone capture, the one-triangle light helper, the outline revisits; ADRs 0286-0290; benchmark rounds of at most 20 minutes. Published as `0.0.0-dev.20261201035555+9dca0789` from `4d779386`. [Report](handover/perf-round-2-report.md) |
| Enhanced sky, rounds 1 and 2 | Merged on 2026-11-26 (the user), the default sky. Known problems for a later round: [round 2 report](handover/sky-enhanced-round2-report.md) |
| Enhanced sky, round 3: no black circle round the Sun, less mist, a Mist setting with Off | Done 2026-11-26 (the user's report after the merge; runtime patch 0115, ADR 0270). [Round 3 report](handover/sky-enhanced-round3-report.md) |
| Our night sky on the Enhanced sky: the Night sky editor's layers, shooting stars, the Moon's glow, the eclipse's corona | Done 2026-11-27 as the user approved the design ("Yes, as recommended"; runtime patches 0116, 0117, ADR 0271). [The night](handover/sky-enhanced-night-report.md), [design](handover/sky-enhanced-night-plan.md) |
| The Enhanced sky below the horizon: the ground under the haze, and No horizon in Enhanced | Done 2026-11-27 (the user's report; runtime patches 0118-0120, ADR 0272). [The horizon](handover/sky-enhanced-horizon-report.md), [plan](handover/sky-enhanced-horizon-plan.md) |
| The Enhanced ground through window glass and mirrors | Done 2026-12-01 (the user's report of 2026-12-01 on Atmospheric House RTX: dark blotches below the horizon through a window; runtime patch 0135, ADR 0300; merged and published at their word "Merge and publish"); its open item, the ground level under a roof, measured as no visible change (ADR 0302). [Report](handover/sky-glass-report.md) |
| The Enhanced ground's colour | Done 2026-12-01 (the user's choices "Natural ground colour" and "Make a near-sky color for me, with a new setting to adjust", merged and published at their word "Merge and publish"): the plain below the horizon a pale blue-grey near the sky's colour, **Ground colour** in the Enhanced sky editor; runtime patch 0136, ADR 0302. [Report](handover/sky-glass-report.md#the-grounds-colour) |
| Sun dogs and the other ice halos in the Enhanced sky | Built 2026-12-21 on the branch `ice-halos` (the user's request of 2026-12-21, item 1 of the four they picked from their Unshipped work list; left for a separate study by their answer to the night design, 2026-11-26): every halo of the Enhanced sky's cirrus drawn by the runtime from ray optics and a Monte Carlo study of hexagonal crystals, NUMOS's own 22 degree ring off, the camera and mirrors and glass, the editor's **Halos and sun dogs** row; runtime patch 0148; merged in the review round of 2026-12-21 (ADR 0446; [report](handover/ice-halos-report.md)) |

VR V8 (the user's requests of 2026-11-13: the V4 neutral-yaw fixture, precise and two-handed grabbing with one-hand
turning, a freeze key, frame generation in the headset, the desktop's resolution) was **approved by the user on
2026-11-13 and merged to `main`** as `ecb741be`, published as 0.0.0-dev.20261114041031+02be1344. Claude coded it on
`vr8`, tested it offline and ran it in the game (PoC both hands, simulated and Index).
[The V8 report](handover/VR-V8-report.md) says what it holds and what is still untested.

| Milestone | State |
|---|---|
| V8: Grabbing, freezing, frame generation | Done (approved by the user, 2026-11-13) |

VR V6 (Auto quality) and V7 (true stereo) were approved by the user on 2026-11-13 and merged to `main`; V5 (body and
multiplayer) was skipped and VR is single-player only. Claude coded both; merged as `c8eba6d0` and published as
0.0.0-dev.20261113173439+d1cc7cda. [The V6-V7 report](handover/VR-V6-V7-report.md) says what they deliver, what the
Index runs showed and what is still untested.

| Milestone | State |
|---|---|
| V5: Body and multiplayer | Skipped (the user, 2026-11-13) |
| V6: Performance | Done (2026-11-13), tuned at the Index's 90 Hz only |
| V7: True stereo | Done (2026-11-13), with Ray Reconstruction and the physical sky only |

VR V2, V3 and V4 were approved by the user on 2026-11-12 as a deliverable at this stage and merged to `main`;
Claude finished V4 itself at the user's request; merged as `7a149d76` and published as 0.0.0-dev.20261113050849+df868432.
[The V4 report](handover/VR-V4-report.md) says what they deliver,
what the final package's runs showed and what is still untested.

| Milestone | State |
|---|---|
| V2: Hands, movement, menus | Done (2026-11-12) |
| V3: Physical interaction | Done (2026-11-12) |
| V4: Weapons and tools | Done (2026-11-12), with the limits in the report |

The VR entries below are the milestones' history while they were on the branch.

V2/V3/V4 round5: the reviewed queued-draw repair is integrated. Hold/movement/safety
corrections have offline regressions; expanded limited medium proof precedes the now
authorized full simulated and Index acceptance. Milestones still await the user's
approval; [Q's V4 report](handover/VR-V4-report.md) records current evidence.

Q's second independent review adds a passing15-case simulated permanent-world
ladder/water proof on review4, with head-directed movement and no sideways ladder drift.
The full fixed-package simulated/Index acceptance is still awaiting Claude's direction;
V2, V3 and V4 remain branch-only and await the user's approval. See
[the current V4 report](handover/VR-V4-report.md). Earlier performance measurements keep
their own package identities and the Modern House1.00924ms eye-warp limit remains open.

Q4 independent-review update (2026-11-12, supersedes the earlier stop status below):
Claude directed ten retained test/fix items and limited checks while the separate production
fixes-module repair waits for the user's go-ahead. All ten have offline regressions and
mutation coverage. Limited two-cycle hook/menu/movement and 21-role resource compositions
pass in simulation and on the Index, with scripted poses, controllers off and nobody wearing
the headset. This does not accept the complete milestone sequence. Armed timing, flat controls
and the Release gate are recorded in [Q's report](handover/VR-V4-report.md).

V2, V3 and V4 are each **awaiting the user's approval**. The complete simulated and Index
reruns remain blocked until Claude confirms the separate fixes repair; each has one gated
command ready. Earlier self-referential geometry certificates are withdrawn and replaced
by independent mesh/hand-bone tests; no old measurement is transferred to the corrected package.

The permitted review now has six static armed Index measurements across weapons/scenes/
desktop sizes and ten passing alternating published flat controls. House720 mean eye
warp1.00924ms exceeds the unchanged1.0ms reference budget; that and full fixed-package
near-depth/feature acceptance remain open. Controllers-off scripted evidence cannot
approve live finger tracking or human comfort. See the current report for the Release gate.

Latest Q4 resumption: Claude diagnosed the earlier native fault as a pre-existing fixes
queued-render freed-entity crash and authorized one retry. That retry PID50548 reproduced
the exact build/exception-stack signature, so Q stopped without a third run. All A evidence
remains; full B/Index,21-role worst case, timing, flat parity and Release gate are still
pending. V2/V3/V4 remain **awaiting the user's approval**. See the [updated report](handover/VR-V4-report.md).



Q4 integration update (2026-11-12): accepted W/K/T/C and V2/V3 fixes are integrated on
`v2q` after fast-forwarding `vr2` 84b0b8c9. Natural-hold geometry in both hands, armed
noclip flight and one all-module ULib simulation pass on package v4q.3. The full V2/V3
combined sequence then crashed during its door-Use phase; Q stopped under the user's
crash rule. This supersedes earlier Q3 source-integration status, not its historical measurements.

| Milestone | Branch state then (historical) |
|---|---|
| V2: Hands, movement, menus | Awaiting the user's approval; full Q4 simulated/Index acceptance is incomplete. |
| V3: Physical interaction | Awaiting the user's approval; native crash in the combined door-Use phase awaits review. |
| V4: Weapons and tools | Awaiting the user's approval; subset integration passes, complete both-hand/Index, timing and flat controls remain. |

See the [partial Q4 report](handover/VR-V4-report.md) for every Done point, exact artifacts,
retained failures and the stop. Nothing was merged outward, published or approved; the
final Release gate is pending. The following earlier entries remain historical evidence.


Q3c's six second-review corrections pass273 focused offline tests and verify6 combined16/16. The temporal03 startup dump was classified as known NVIDIA nvoglv64.dll+0xe622f8; its one authorized same-package retry04 passes5/5, and fresh CPU02 passes5/5. Source c20df18d is unchanged; Release passes (CTest34/34, Python29+26+1201); operational results are in [the resumption report](handover/VR-V2V3-Q-report.md#q3c-classified-driver-crash-resumption-2026-11-12). C/Index remain open.

Q3b verification on v2q passes combined16/16, temporal5/5 and balanced CPU5/5 on verify5. Heavy lag is14.70221 units against >3; all physical/movement/UI/review cases pass. The prior client.dll+0x5744c crash did not reproduce in the identical-package rerun; its cause remains unknown. Release gate passes (CTest34/34, Python29+26+1191); latest operational results are in [Q's resumed report](handover/VR-V2V3-Q-report.md#q3b-resumed-verification-2026-11-12). C integration and Index/SDK acceptance remain pending.

Q3's independent-review simulated work is complete on `v2q` for review (2026-11-12): combined,
full-rate temporal and stationary CPU controls pass on `v2q.review7`. This is not milestone approval.
C's natural controller frames and the subsequent Index/SDK acceptance remain pending; no merge
of `vr2`'s non-VR main changes was needed in this round.

Q's second V2/V3 integration review is in progress on `v2q`: retained regressions for the independent review,
then fresh combined simulation and measurements. Index acceptance waits for C's reviewed controller frames
on `vr2`; the previous package's scripted results remain a separate historical baseline.

V2/V3 integration started on `v2q` on 2026-11-11 after F/N/H/L/M/P, while R/M follow-ups
and V4's scaffold are reviewed on `vr2`. The user requested V2 and V3 together, then V4.
Q's [integration brief](handover/VR-V2V3-Q-integration.md) requires combined simulated/Index
acceptance, explicit timing/network measurements, five alternating flat pairs against the
published package and a real package-free Python look. Implemented features are branch-only;
this entry does not claim final acceptance, milestone approval or publication.

Q's V2/V3 scripted virtual-pose feature and accounting confirmations now pass on simulation
and the Index (15 checks each); the quiet five-case matrix and two actual no-Pillow looks
also pass. The first ten-game flat batch fails the cold-start bound despite passing steady
frames/images/inventories; the unchanged-limit repetition is retained separately. The old
absolute left-eye ghost guard and natural controller alignment (C) remain open. W and its
report are inbound; the measured V2/V3 artifact predates W, and V4 package acceptance awaits
its remaining work. See [Q's report](handover/VR-V2V3-Q-report.md); no milestone approval is implied.

Q's assigned implementation/evidence round is complete locally: the fresh ten-game replication
passes all unchanged bounds (8.287/8.229 ms frame medians, 25.2/24.4 s cold-start medians), while
the earlier startup failure stays recorded. The final Release gate passes 34 CTests and 1198
Python tests (9 skips). The post-W source snapshot is built/validated separately; it has no
transferred V2/V3 metrics or V4 headset acceptance. Natural alignment, the absolute ghost guard
and cold-start variation remain review limits, not a claimed full milestone approval.

VR V1, "RTX in the headset", is done: the user looked with the headset on and approved it on 2026-11-10, and it
was merged into `main` that day. V2 (hands, movement, menus) starts when the user asks
(**[the report](handover/VR-V1-report.md)**: what works and what does not, the spikes, the costs, how to look with
the headset on, the proposal for V2; [design](handover/VR-plan.md), [work plan](handover/VR-V1-plan.md),
[integration](handover/VR-V1-Q-report.md), [review follow-up](handover/VR-V1-Q-review-report.md)). Start VR in the
RTX tab starts the OpenVR session, follows the head with one path-traced centre view warped to both eyes,
mirrors the left eye on the desktop and shows health, armour and ammunition on the left wrist. Exit restores
the flat settings; Recentre VR resets standing position and yaw. The first review's render-side pacing reached 89 frames a
second on gm_construct at 90 Hz on the RTX 5090, with recommended 2468 x 2740 pixel eyes and zero failed
submissions in a 310 s run; modern_house reached 33 frames a second and reprojected. V1 supports
single-player and the listen-server host, uses mouse/keyboard movement and turning, and cannot recover hidden
surfaces or separate eye-dependent lighting from one centre view. No one wore the headset for acceptance.
The module/add-on review follow-up is accepted. The second runtime review's corrections are accepted and on `vr`
([report](handover/VR-V1-Q-runtime-review-report.md)), and `main` was merged into `vr` (its decision records 0152 to
0155 moved the branch's last three to 0156 to 0158). Claude's own check of the final build, with another game on
the GPU, ran gm_construct at a steady 45 frames a second (half rate, nothing refused or dropped), found no
measurable cost with VR off in 13 launches of each runtime (10.19 against 10.12 ms), and traced the start-up crash
seen in the tests to the old driver crash at `nvoglv64.dll+0xe622f8`, which the published runtime has too. The
second review's final runtime fixes
foreground erosion, startup camera eligibility and recovery. Renewed 310 s/120 s runs reached 85/30 frames
a second at 90 Hz on the same maps, with zero Submit errors or unmatched poses and warp means of 0.56/0.64 ms.
The report keeps earlier heavily loaded 28/17 frames/s runs separately. Phase 1 depth boundaries still leave
small outlines, and the final flat comparison measured a 0.345 ms mean-of-medians increase whose cause is not isolated.

The later milestones remain those agreed with the user. Each ends with its report, independent review and
the user's approval before reaching `main`.

| Milestone | What remains |
|---|---|
| V2: Hands, movement, menus | Finger-tracked and ghost hands; smooth movement, snap turn, blink and shift teleport, comfort options, noclip flight, physical crouch and height calibration; spawn/context menus and the flat-screen panel with a laser; dominant hand. |
| V3: Physical interaction | Physical hands against props, ragdolls and NPCs; one- and two-hand grab, throw, gravity gloves, ragdoll handling, use by hand, climbing and melee. |
| V4: Weapons and tools | Hand-aimed weapons, foregrip, physical and button reload for the HL2 weapons, ammunition on the gun, weapon wheel, physgun and toolgun controls. |
| V5: Body and multiplayer | **Skipped** (the user, 2026-11-13): VR is single-player only for now ([ADR 0197](decisions/0197-vr-is-single-player-only.md)). |
| V6: Performance | **Done**, approved by the user on 2026-11-13 (built on `vr6`): the Auto preset's seven-step ladder moved live by the add-on (runtime patches 0087-0088, [ADR 0199](decisions/0199-vr-auto-quality-ladder.md) to [ADR 0201](decisions/0201-vr-auto-reads-the-gpus-work.md)), tuned on the Index at its current 90 Hz only (the user's choice); the page's setting and readouts. |
| V7: True stereo | **Done**, approved by the user on 2026-11-13 (built on `vr6`): each eye path traced with its own view state behind the existing accessors (runtime patch 0089, [ADR 0198](decisions/0198-vr-true-stereo-by-swapping-the-eyes-state.md)), a switch on the VR page, with Ray Reconstruction and the physical sky only. |

The user's request of 2026-11-16, a mesh separator ("pick a or a part of a mesh on vanilla and imported mmdhl model to allow spawning that part of the mesh as prop with physics model generated"), is **done** on `mesh-separator`: the Mesh Separator tool and its editor select a piece of a Model Hotloader character or a prop, ragdoll or NPC (a connected piece, a material part, a brush, a box or a lasso), and Detach makes it a Static Props library prop with automatic physics, placed where it was or at the aim; the Hotloader's natives gained the worker job `mesh` and the bindings `SeparatorMesh` and `PropFromMesh` ([ADR 0232](decisions/0232-the-mesh-separator.md), [report](handover/mesh-separator-report.md)).

The user's request of 2026-11-16 after testing the separator, its selection in the editor only ("makes it directly open the editor when left click, skip the in world overlay entirely"), is **done** on `separator-overlay`: a left click opens the editor for the model, nothing is drawn on the model in the world (drawn on the screen under RTX it had cost 20-50 ms a frame with a few thousand triangles), right click and reload do nothing ([ADR 0233](decisions/0233-the-mesh-separator-selects-in-its-editor.md)).

Developer debug views from Lua (found on 2026-11-16 during Linlong's PBR work: since ADR 0234 the debug module's `RTXDebug.Remix.SetDebugView` and `SetConfig` went through `RemixConfig`, whose list refuses them) are **done** on `claude/suspicious-jennings-845d66`, package only, merged with the user's approval: behind the debug module's developer gate (local single-player, `sv_cheats 1`, `-insecure`) the module 0.2.2 writes Remix options through the Remix API itself; `RemixConfig`, servers and an ordinary game's add-ons stay refused; checked in the PoC with and without `-insecure` ([ADR 0237](decisions/0237-developers-set-remix-options-through-the-debug-modules-developer-gate.md), [report](handover/debug-views-report.md)).

The user's request of 2026-11-16 for a second load speed-up round ("In field game, the game usually takes 2-3 minutes to load, if this can be further decreased, we can save a lot of time for the user") was investigated first (the plan with its measurements: `out/load-speedup-2/PLAN.md` in the main checkout); the four items the user chose, H1, H2, H3 and A2, are **done** on `load-speedup-2`, package only: the Model Hotloader builds its library once for a burst of catalog messages and not at all for a single-player catalog, decodes each manifest once and each saved rig once a map start, and in a game a player hosts makes the characters kept ready ready once the map runs; the load accelerator also caches links, junctions and the `mmdhl_*` character packs. In the user's field game a modern_house load took 26-30 s instead of 92-96 s, and gm_construct after it 29-31 s instead of 88-92 s ([ADR 0238](decisions/0238-the-hotloaders-map-start-work-once-and-after-the-map-runs.md), [ADR 0239](decisions/0239-the-load-accelerator-caches-links-junctions-and-character-packs.md), [report](handover/load-speedup-2-report.md)); merged and published as `0.0.0-dev.20261117062035+0e16daa5`. The plan's other items (ARC9's attachment icons, a prefetch for cold loads, the loader's start check and deployment, the overlay naming slow hooks, Remix's spinning geometry workers) are not started.

The user's request of 2026-11-17 for the second plan's remaining items ("Let's also do the remaining 6 points in the plan. Every second matters"): F, D2 and E are **done** on `load-speedup-3`, package only: ARC9's attachment icons decoded when first drawn (the server phase of a load 1.0-1.5 s shorter), the load's slowest hooks, timers and net receivers named in the overlay's end line, what a load reads recorded and read ahead for the next (its effect on a cold load not yet measured) ([ADR 0240](decisions/0240-arc9s-attachment-icons-decoded-when-first-drawn.md), [ADR 0241](decisions/0241-the-load-overlay-names-the-slowest-lua-callbacks.md), [ADR 0242](decisions/0242-what-a-load-reads-read-ahead-for-the-next.md), [report](handover/load-speedup-3-report.md)); S1 on its own branch (`remix-workers`, runtime patch 0105). The loader items L1 and L2 were rejected by the user ("All loader change is rejected"). Merged into `main` with S1 and published as `0.0.0-dev.20261117102000+a8e6cb04`.

Invisible entities in imported characters' hair and clothing physics (the user's request of 2026-11-17, "Make invisible models have no collision": other add-ons' invisible ragdolls and helpers, Enhanced Death Animations the example) is **done** on `invisible-colliders`, package only: the scene capture leaves out entities nobody can see (no-draw, render mode none, transparent, scaled to nothing, no model, or a model whose bodygroups show no mesh), a bone follower as visible as its model and the VR hands' spheres kept; in the PoC the add-on's helper and a hidden stock ragdoll in a skirt went from 97-100 and 42-52 contacts to none, and drawn they still collide ([ADR 0245](decisions/0245-mmd-hair-and-clothing-leave-out-what-nobody-sees.md), [report](handover/invisible-colliders-report.md)). Merged into `main` and published as `0.0.0-dev.20261118054812+70191713`.

The DirectX level servers see (the user's request of 2026-11-18, "Some servers uses render.GetDXLevel() to detect users using our addon which reject user with dx level lower than 90. As per our plan, apply fixes to allow players using our addon to join server like this"; their R24 item 1.1, declined then by ADR 0133 §4) is **done** on `multiplayer-dxlevel`, package only: in a multiplayer game an RTX start's `render.GetDXLevel()` answers `mat_dxlevel`, the level the game was started at (90; the engine's is 80 under RTX), visible as `NativeLoaderDXLevel` with `real()`, off with `nativeloader_multiplayer_dxlevel 0`; the RTX client module runs the companion's verified prelude scripts in each client realm before `includes/init.lua`, so before any server's Lua; in the PoC a server check that refused the RTX listen host at 80 admits it at 90, single-player and the rendering unchanged ([ADR 0246](decisions/0246-the-directx-level-servers-see.md), [report](handover/multiplayer-dxlevel-report.md)). Merged into `main` and published as `0.0.0-dev.20261118205912+c15280c0`. Tested afterwards against the official dedicated server on loopback (2026-11-18, the published package): with the switch on the RTX client was admitted at 90 (also at its autorun and through a reference taken at load), with it off it was kicked at 80, a client without RTX was admitted at 95; no change was needed.

The crash when the game leaves threaded rendering (the user's report of 2026-11-19: "I typed disconnect to attempt to go back to the main menu and led to the crash", then "The guard sounds good"; seven field crashes at `map` and `disconnect` since 2026-11-14, exit 0xC0000409, each in a start that had just deployed new RTX content) is **done** on `render-queue-check`, package only: the engine guard wraps `IMaterialSystem::AllowThreading` and, before the game leaves threaded rendering, takes the material system's lock and drops every queued render call whose object's first word is not a vtable in a loaded module's read-only data with its call slot in code; found by machine code only where sure, Remix starts only; each drop logged in `garrysmod/data/native-loader/render-queue-check.log` with the classes of the calls around it. The freed objects came from GMod's own allocator (tier0), not from the Model Hotloader's or RTX Water's calls; the code that frees them is still unknown ([ADR 0247](decisions/0247-queued-render-calls-checked-before-the-game-leaves-threaded-rendering.md), [report](handover/render-queue-check-report.md)). In the PoC a call broken on purpose was dropped at a map change and at `disconnect` and the game went on; the field crash itself never happened there. Merged into `main` and published as `0.0.0-dev.20261120020453+1a7f91a6`.

A fixed sky (the user's answer of 2026-11-20, "Yes, keep orbit sky", for the gm_stelliferous remaster, whose space station showed a pale daytime sky under their own sky setting) is **done** on `main`, package only: a map's add-on whose sky belongs to the place answers `NativeLoaderSkyFixed` from its load, and the companion leaves that sky alone at the map's start whatever "Follow the map's sun" says, until a sky or weather setting changes in the session; `NATIVELOADER_SKY.takenOver()` tells the add-on, and the panel says so in the six languages ([ADR 0248](decisions/0248-a-maps-add-on-keeps-a-fixed-sky.md), supersedes ADR 0105 in part). In the PoC with the user's setting the orbit sky stayed at the start, a change of weather handed the sky to the companion and the add-on dropped its API sun, and `changelevel` brought the orbit sky back. Published as `0.0.0-dev.20261120231913+a3fc2028`.

Which sky a map shows (the user's request of 2026-11-20: "replace other map's skybox to our own RTX skybox by default, but we also allow user to switch back to the map (3D) skybox if applicable. Display a chat message about this when map join"; their answers: the pack's own sky first, remembered per map, ADR 0248's take-over kept) is **done** on `main`, package only: the RTX sky by default; This map (`nativeloader_sky_here`) chooses the map's own sky, with its 3D skybox at scale 16 through `r_3dsky 1` and visibility by the PAS, remembered per map; Other maps (`nativeloader_sky`) for the rest; a map's RTX version's sky above the RTX sky, from its Lua add-on or a sky file in `data_static/nativeloader/sky/<map>/` ([docs/MAP_SKY.md](MAP_SKY.md)); one chat line at each map's start in the six languages ([ADR 0249](decisions/0249-which-sky-a-map-shows.md), supersedes ADR 0031 in part; [report](handover/map-sky-report.md)). Published as `0.0.0-dev.20261121012404+c409f3e0`.

Hide yourself during camera motion (the user's request of 2026-11-21: "In the advanced mmd player, camera section, add a convenience function, default on, when in camera motion, hide the player in the world") is **done** on `main`, package only: the Advanced MMD Animation Player's Camera tab has the option, on by default; while its camera's view is the frame's view, your body, what is parented to you, the active weapon, a death ragdoll and the RTX fixes' body and weapon copies are no-draw from `RenderScene` to `PostRender`, restored every frame, and the RTX flashlight stays on but dark through its new `RTXFlashlightHidden` hook; client-side only ([ADR 0250](decisions/0250-hide-yourself-during-camera-motion.md); [report](handover/mmd-camera-hide-report.md)). Published as `0.0.0-dev.20261122004027+d17b0fb8`.

Local player shadow's follow-up (the user's "Do this task here" of 2026-11-21 for the two problems the camera runs found: frames without path tracing once the RTX fixes' copies were on, and the Model Hotloader's `secondary_collision.lua:111` error) is **done** on `main`, package only: the weapon copy (`rtx_pseudoweapon`) drew the held scripted weapon before the frame, and every third-person view then lost its path tracing; it now only sets up bones, and it draws only with its private textures, so nothing of you shows in your own first-person view (the user's "Do this task here" for that card too). The Model Hotloader's scene capture counts entities without a model scale (gm_construct's spotlight beams) as drawn at their size ([ADR 0251](decisions/0251-the-weapon-copy-draws-nothing-before-the-frame.md), [ADR 0252](decisions/0252-the-weapon-copy-draws-only-with-its-private-textures.md); [report](handover/shadow-copies-report.md)). Published as `0.0.0-dev.20261122004027+d17b0fb8`.

The sky's chat line at a map's start is off by default (the user's request of 2026-11-21, "Make this notice hidden by default") is **done** on `main`, package only: `nativeloader_sky_message` defaults to 0, a saved "on" goes off once, "Say which sky shows" turns it on ([ADR 0253](decisions/0253-the-skys-chat-line-is-off-by-default.md), supersedes ADR 0249 in part). Published as `0.0.0-dev.20261122004027+d17b0fb8`.

The crash at `disconnect` after a long session (the user's report of 2026-11-21: "Disconnecting from a map / server still causes fast termination crash, when a session is long / with lots of things spawned") is **done** on `main`, package only: ADR 0247's check had run and passed every call, and the 660th element of the list being recorded (the 2026-11-19 crash's too) was written over while the game ran the calls before it. The engine guard now keeps every element after its walk and, for the length of `AllowThreading(false)` only, routes `CallQueued`'s per-call dispatch through a step that puts written-over elements back, skips calls whose object changed and never runs a call twice, logging the calls that ran before each event ([ADR 0254](decisions/0254-queued-render-calls-checked-again-while-the-game-runs-them.md); [report](handover/render-run-check-report.md)). Published as `0.0.0-dev.20261122030548+82015679`.

The crash at `disconnect` after playing with imported characters (the user's report of 2026-11-23: "The game still face a fast termination crash after some playing on disconnect"; three more field crashes after ADR 0254) is **done** on `main`, package only: the queued call was intact and its target gone, a material-variable setter (the companion's `ShutDown` restores of imported characters' materials among them) whose variable the RTX fixes' map-exit cleanup had destroyed with `UncacheAllMaterials`; reproduced on the PoC 4 of 4. The engine guard finds the queued context's own flush by machine code and runs the main thread's queued calls through it before the cleanup (`nlengineguard.RunQueuedRenderCalls()`, called by the fixes' `ShutDown` hook, which skips the cleanup when it cannot), skips and logs a call on a material variable that is gone while queued calls run under its watch, and writes the run check's log as events happen; ADR 0254's reading of the crash corrected ([ADR 0261](decisions/0261-queued-render-calls-run-before-the-map-exit-cleanup.md); [report](handover/disconnect-uncache-report.md)). Published as `0.0.0-dev.20261123195551+1732099f`.

The same fault in the `rtx_flush_textures` console command (the user's "Yes, fix it" of 2026-11-23, after ADR 0261) is **done** on `main`, package only: the RTX fixes' `PerformTextureCleanup` is also reached by the console command and by the Lua global `RTX_CleanupMapTextures`, and in the middle of a game the render thread ran setters queued before its uncache on destroyed variables (reproduced on the PoC with exit 0xC0000005: the Lua global 3 of 3, the console command 2 of 2). The fixes' sixteenth native patch `cleanup-drain` has the cleanup, whoever calls it, ask the engine guard's exported flush (`nl_engine_guard_queue_flush_v1`, both copies) before it uncaches and skip the purge with one line when nobody can make sure; the fixes' hook calls the cleanup alone again; with it the mid-game cleanup ran clean on the PoC 6 of 6 ([ADR 0262](decisions/0262-the-texture-cleanup-runs-the-queued-render-calls-itself.md); [report](handover/cleanup-drain-report.md)). Published as `0.0.0-dev.20261123212444+ec7d0621`.

Imported game PBR after a re-import (the user's report of 2026-11-24: "When I forgot to put PBR into the folder of a pmx, and I reimported it in the same session, PBR are not applied.") is **done** on `main`, package only: an unchanged PMX imported again keeps its asset id and material names, and the RTX fixes kept the first "no maps" answer for the session (the Lua's and the module's submitted names, the worker's folder scans and per-texture resolutions); a finished import or Reload now has the fixes' Lua submit the asset's materials again and the module (the fixes' seventeenth native patch `game-rescan`, `ToPBR.RescanGameSource`) forget that model's folder scans and texture answers ([ADR 0263](decisions/0263-a-re-import-looks-at-the-models-folder-again.md); [report](handover/reimport-pbr-debug-windows-report.md)). Published as `0.0.0-dev.20261124082855+6b799cdf`.

Hide the MMD animation player's debug windows and stay in debug mode (the user's request of 2026-11-24: "allow user to hide all the debug menu (motion and camera) but keep in debug mode, so user can take screenshot or move") is **done** on `main`, package only: Hide windows in the debug window, the context menu's key, the player's own key, `mmdvmd_debug_panels` or opening debug mode again ([ADR 0264](decisions/0264-hide-the-debug-windows-and-stay-in-debug-mode.md); [report](handover/reimport-pbr-debug-windows-report.md)). Published as `0.0.0-dev.20261124082855+6b799cdf`.

The runtime brought up to date with NVIDIA's dxvk-remix `main` of 2026-11-23 (the user's request of 2026-11-24: "The most recent dxvk carries a few useful fixes. Please up our package's remix version and test carefully.") is **done** on `main`: runtime patch 0106 merges `2b46bed0c..58ac72412` (25 commits) onto patches 0001-0105, Remix API 0.1000.3, with NVIDIA's VRAM pressure crash fixes, the GPU-instanced draw position, view-model SSS, fewer locks on the draw path and the revert of the GH:1112 decal change. The PoC found a crash in the first build (upstream's new option lock around the D3D9 stage loop met the fork's category refresh, which takes the same mutex), fixed in the same patch ([ADR 0265](decisions/0265-the-runtime-merges-upstream-main-of-2026-11-23.md); [report](handover/upstream-1123-report.md)). GitHub issue 14 (custom RTX weapon mods after the ToPBR update) is investigated and not reproduced: a mod in the issue's format applies with ToPBR off and on, under the published package and the new runtime ([`authored_mod_session.py`](../tools/qa/authored_mod_session.py.md)); a reply asking for the reporter's Remix log was posted on the issue at the user's word (2026-11-24). Published as `0.0.0-dev.20261124104734+42e4e1f8`; in the field, release QA's `session` and `spawnmenu` pass with it.

Release QA's glass sessions measuring the glass players have (the open item of the upstream merge's testing, 2026-11-24: `map-glass` and `spawned-glass` failed on the PoC and in the field with every package) are **done**, tools only: no glass regression; the probes counted the entities of Glass-Rewrite-Remix, which G1 replaced on 2026-11-01, and now count what the player sees of G1 (the window it tracks or the pane it spawned and draws, the opening, the pieces in the client's debris world and the frames that draw them); both sessions pass on the PoC and in the field with the published package ([report](handover/release-qa-glass-report.md)).

A ragdoll's MMD physics starting far from the model (the user's report of 2026-11-25: "the ragdoll's mmd physics, when spawn or reset, started up at an unexpected position far away from the model") is **done** on `main`, package only (the Model Hotloader's natives): PMX rigid bodies without a bone (skirt lattices, chest helpers) were placed at their rest transform in the instance frame, the map's origin for a client carrier, at every spawn, Reset physics and teleport, and their joints dragged the chains they link across the map; each now rides with the bone of the nearest boned body through its joints, else the pelvis, with a C++ test that fails before and passes all 21 checks after; made in a cloud session on Linux and finished on Windows, tested in the PoC with the user's character ([ADR 0266](decisions/0266-a-body-without-a-bone-starts-with-the-character.md); [report](handover/boneless-bodies-report.md)). Published as `0.0.0-dev.20261125084526+82cd43a9`.

Half-Life 2 PBR RTX at 2K in the RTX package (the user's request of 2026-11-26: "I plan to bundle this to the main rtx remix package, but space is a consideration, could you make a separate version where the maximum resolution of the texture is 2048x2048?", then "Yes, bundle it") is **done** on `main`, package only: the new part `packages/hl2-pbr-rtx` holds the Remix mod of the weapons and spawnable items of Half-Life 2 and GMod made with the `remix-map-pbr` skill, every texture at most 2048 (1.03 GB, 644 MB in Git LFS), deployed as `rtx-remix/mods/!hl2_pbr_rtx_shipped_2k`, a folder no standalone copy shares and sorting after theirs, so a game with the full version shows it; no texture hash shared with the package's other mods; the textures derive from Valve's and Facepunch's, the user's exception to rule 7 ([ADR 0269](decisions/0269-half-life-2-pbr-rtx-at-2k-ships-with-the-rtx-package.md); [part README](../packages/hl2-pbr-rtx/README.md)). The loader deployed the combined package into a scratch game root with the part's 283 files byte for byte (`nlctl apply`); the mod itself was tested in game as the standalone 2K package. Published as `0.0.0-dev.20261126215221+6f12aab7` (3,390,555,677 bytes).

The Model Hotloader's frames without a character (Codex's finding, relayed by the user on 2026-11-27: "with zero imported characters present, the Hotloader's pre-render callback still used 0.46 ms per frame") is **done** on `main`, package only (the Model Hotloader's Lua): in every frame the client checked every prop, ragdoll, NPC and player of the map for a character model, searched the whole map three more times for legacy `mmdhl_ragdoll` entities and had the natives prepare a frame for nobody, at a cost that grew with the map's entities. The entity list now checks the entities known to carry a model and any other only when something may have given it one, with the rest in turn as a safety net; the legacy searches run only while a legacy entity exists; the natives rest two seconds after nothing needs them. In the PoC on gm_construct with 600 more props the Hotloader's hooks went from 0.33-0.43 ms to about 0.05 ms a frame with no character, and `MMDHL.Shadows` from 1.75-2.00 ms to 1.42-1.49 ms with three; coded in a side session ([ADR 0273](decisions/0273-the-hotloaders-frames-cost-nothing-without-a-character.md); [report](handover/hotloader-idle-report.md)). Published as `0.0.0-dev.20261127202857+80dac6f3`.

Content packs' models installed several at once (the user's report of 2026-11-21: after a fresh subscription to a content pack "the game is laggy for each item. Please optimize this lag and the speed of installation") is **done** on `main`, package only: the Model Hotloader keeps a few models in hand, runs up to four asset checks side by side (one per six logical threads), moves a shared file once, adds installed models to the library with `library.Add` at most every four seconds instead of rebuilding it per model, and writes its state once for a burst; its natives run commits and asset checks below normal CPU priority ([ADR 0255](decisions/0255-workshop-models-install-several-at-once.md), [report](handover/pack-install-report.md)). Published as `0.0.0-dev.20261122060047+34cd2c57`.

DLib and the render guard (a Workshop report of 2026-11-21: "What is the "default texture pack is not ready" thing in the middle of my screen?", another player found that DLib, Workshop 1153306104, caused it; the user's "Please investigate what is the problem and address it") is **done** on `main`, package only (the render guard): the line is MineMod's (GitHub issue 5); DLib replaces the game's hook library when its autorun runs, after the early guard, which took the guard's whole hook layer away (MineMod's line, the effects' skip, the depth pass's refusal, the protected calls); the guard now takes its place inside DLib's `hook.Reconstruct` and `hook.Call2` ([report](handover/dlib-hooks-report.md), [ADR 0256](decisions/0256-the-guard-inside-dlibs-hook-library.md)). Its follow-up, ULib's hook library, is done too (below). Published as `0.0.0-dev.20261122060047+34cd2c57`.

ULib and the render guard (the follow-up the DLib check named, 2026-11-21) is **done** on `main`, after DLib's, package only (the render guard and the lag report): ULib (ULX's library, Workshop 557962238) runs `module("hook")` in the hook table from its client autorun and writes its own `Call` and `Add` over the guard's, which took the guard's hook layer away in every game with ULib (MineMod's line, the effects' skip, the depth pass's refusal, the protected calls, the slow callbacks' records); the guard now works inside ULib's records, its priority lists watched so every later record is wrapped, with a depth pass answer and a frame count of its own at ULib's priorities; `hook.Call` stays ULib's; the lag report times what a ULib record holds ([report](handover/ulib-hooks-report.md), [ADR 0257](decisions/0257-the-guard-inside-ulibs-hook-library.md)). Published as `0.0.0-dev.20261122060047+34cd2c57`.

The library window's rows for new characters (the follow-up ADR 0255 left: with the spawn menu open, each library update of a pack's install rebuilt the window's whole list, a frame of 52-59 ms with 220 characters) is **done** on `main`, after ADR 0255, package only: `library.Add` records which characters each update listed, and the library window brings their rows up to date alone (new rows, and the rows of characters a package took over, as in the user's own library), each where a rebuild puts it; a row that would have to go and any other change still rebuild the list ([ADR 0258](decisions/0258-the-library-window-adds-rows-for-new-characters.md), [report](handover/library-rows-report.md)). Published as `0.0.0-dev.20261122060047+34cd2c57`.

Imported characters keeping their built motions (the user's request of 2026-11-22: an imported character's motions had to be built again between sessions, its carrier's model path a hash of its whole fit) is **done** on `main`, package only: the Advanced MMD Animation Player names a Model Hotloader carrier's builds after the build model of its skeleton, matched from the rig manifest (bones, offsets divided by the size, Reference pose and morphs; within 1e-4) and kept in `built/_skeletons.dat`, so a resized, re-imported or updated character finds the motions built before; expression mappings follow; earlier builds adopted once ([ADR 0259](decisions/0259-imported-characters-share-their-builds-across-carriers.md), [report](handover/mmd-shared-builds-report.md)). Published as `0.0.0-dev.20261122231627+872153d3`.

The package saying when the disk is too full for updates (the user's request of 2026-11-22: a full disk while the loader unpacks, without changing the loader) is **done** on `main`, package only: the loader already checks the space before it unpacks and keeps the last committed generation, saying so only in `status.json`; the companion's menu now shows a card after a start whose updates did not fit (what was needed and free, nothing changed, how much to free) and a warning when the drive has less free space than the largest package would need, from the RTX client module's new `disk_space()` ([ADR 0260](decisions/0260-the-package-says-when-the-disk-is-too-full-for-updates.md), [report](handover/disk-space-report.md)). Published as `0.0.0-dev.20261123002706+24c6839a`.

The plan's item S1, Remix's spinning geometry workers (the user's request of 2026-11-17 to do the plan's remaining items), is **done** on `remix-workers`, merged with round 3: runtime patch 0105 lets an idle geometry worker poll for 1 ms after its last task and then sleep until a draw needs it. In the PoC the two workers went from two full cores to none in the main menu and to 40 % each at 4K in gm_construct (91 % each at 1280x720, where draws come all the time); frames were not slower ([ADR 0243](decisions/0243-the-geometry-workers-sleep-when-idle.md), [report](handover/remix-workers-report.md)). Published with round 3 as `0.0.0-dev.20261117102000+a8e6cb04`.

The user's report of 2026-11-16 on Linlong's RTX PBR ("the hair's rendering looks off as the color is not uniform"; "the PBR effect is too weak and not obvious") is **done** on `linlong-pbr-tune`, package only: her hair's colour blocks are painted in its texture, so RTX draws an evened copy in one cream tone, and her maps are the stronger variant the user chose from an A/B in their game ([ADR 0236](decisions/0236-linlongs-pbr-an-evened-hair-texture-and-stronger-maps.md), [report](handover/linlong-pbr-tune-report.md)).

The user's request of 2026-11-16 for an uninstallation pop-up ("Sometimes user removed winmm.dll and unsub from the addon at the same time") is **done** on `leftovers-popup`, package only: at the first map of a local game without `winmm.dll` a dismissable window explains, recommends putting the loader back and lists what to delete by hand; after the companion's own removal a short window says so (Garry's Mod runs no add-on code in its main menu without the loader) ([ADR 0235](decisions/0235-a-window-when-rtx-is-left-without-its-loader.md), [report](handover/leftovers-popup-report.md)).

The repository review of 2026-11-16 (a child session's bug, crash and defensive security review: 30 findings, five high) is **done**, every finding fixed in the package as the user approved, on `review-lua-tools` with five subagents' branches: runtime patches 0101-0104 (a mod's option layers, the splash, the startup text's folder, an empty API value), the fixes' fifteenth patch `lua-guards` (the RemixConfig allowlist, ToPBR's source, the model reload), the Model Hotloader's natives and Lua, the VR module's native single-player gate, the engine guard's poster path, the fixes' Lua and the material editor, the publisher; the gate and PoC smoke tests in single-player and a two-slot listen game ([ADR 0234](decisions/0234-what-a-server-a-workshop-item-and-lua-may-reach.md), [report](handover/review-fixes-report.md)). Its follow-up of the same day is **done** on `distant-light-env-mute`: a distant RT light mutes the map's sun for the session only, never through the player's saved map-light Brightness.

The user's report of 2026-11-16 (Imported game PBR "does not work and the information is not useful"; a dance's music came back with an NPC spawned later) is **done** on `pbr-panel-dance-music`: the page names the PBR Remix draws for each material (the Remix mod and its maps, an editor profile, game maps, no PBR, not drawn yet) with its hash, picture and a count per source, and follows the characters while it stays built; a dance's music stops with its dancer on the server and the client, package only ([report](handover/pbr-page-dance-music-report.md)).

The user's request of 2026-11-16 to ship Linlong's RTX package with the main package ("please also merge and ship it with the main") is **done** on `linlong-pbr`: the pack's Remix mod, unchanged, is in the Model Hotloader part as `mods/mmdhl_pbr_linlong` (its own folder name, so a local copy of the private pack cannot overlap the combined package), its model files already the part's own; the user chose to ship it although her terms forbid redistribution ([ADR 0231](decisions/0231-linlongs-rtx-pbr-ships-with-the-model-hotloader.md), [report](handover/linlong-pbr-report.md)).

The user's QoL requests of 2026-11-16 are **done** on `qol-topbr-scope-dance`: ToPBR converts only the map's own surfaces unless the player widens its range, and its page says it is experimental (the fixes' fourteenth native patch, topbr-scope; [ADR 0229](decisions/0229-topbr-takes-the-maps-own-surfaces-unless-the-player-widens-it.md)); the Advanced MMD Animation Player holds a dance's last pose for three seconds before the reference pose, and a dancing NPC's bodies give way, weighing the character's ragdoll times a push strength the player sets ([ADR 0230](decisions/0230-a-dance-holds-its-last-pose-and-its-bodies-weigh-its-ragdoll.md), [report](handover/qol-2026-11-16-report.md)).

The user's report of 2026-11-16, a black region on an imported character's skirt under RTX ("hypothesis is due to clipping ... decide whether a general fix can be applied to the imported characters"), is **done** on `backface-twins`: the cause was a back-face copy layer skinned to other bones than its cloth, standing outside it and blocking its light; the Model Hotloader now gives every copy its outside twin's skinning and morphs at load, for all imported characters (rebuilt natives, `source/backface-twins.patch`, [ADR 0228](decisions/0228-back-face-copies-deform-with-the-layer-facing-outside.md), [report](handover/backface-twins-report.md)).

The Remix menu's translations, the user's go-ahead of 2026-11-15 after the night sky editor found the fork's catalogs behind its sources, are **done** on `remix-menu-i18n`: runtime patch 0100 regenerates the catalogs and translates the 98 menu texts the upstream merge (patch 0093) brought into the six languages, no code changed ([report](handover/remix-menu-i18n-report.md)).

The user's request of 2026-11-15, a sky editor in the RTX Remix tab for how each element of the night sky looks ("if the night sky is a whole picture, don't proceed and report honestly"), is **done** on `night-sky-editor`: the night sky is the image's three textures (the constellations baked into the nebula), the moon, the airglow and the shooting stars; runtime patch 0099 gives each image layer a brightness and a colour, splits the constellations into a layer of their own, frees a layer at 0 and gives the shooting stars a rate and a brightness, and the companion's Night sky editor page sets them with the moon, the simulated stars and the night glow ([ADR 0227](decisions/0227-the-night-sky-editor.md), [report](handover/night-sky-editor-report.md)).

The About tab's secrets race, a crash soon after a start (the field, 2026-11-15) or at a level change (the PoC) in starts that had just deployed a new build of an RTX map pack, is **done** on `secrets-race-0098`: the asset replacer rebuilt the secret replacements on DXVK's command thread while the About tab walked them every frame on the present thread; runtime patch 0098 hands them over whole under a lock ([report](handover/secrets-race-report.md)). The field's other level-change crash (a freed functor in the material system's queue) is still being investigated on `crash-34b9dc`.

GitHub issue 12, a Radeon RX 9060 XT crashing with 0xC0000005 at the main menu, in RTX maps after seconds and at once in other maps, is **done** on `issue12-lockimage`: `D3D9DeviceEx::LockImage` resolved every single-sample read-back into itself under MSVC, which AMD's driver crashes on, and R13's released texture copies made such read-backs common; runtime patch 0097 resolves only a multisampled image ([report](handover/issue12-amd-resolve-report.md)).

The user's report of 2026-11-15, Alt+X opening no RTX Remix menu in the field and for other players, is **done** on `altx-menu`: with DLSS frame generation on, the menu and the HUD were drawn into the HUD-less copy that runtime patch 0094 blitted after the back buffer; runtime patch 0096 blits the copy first ([report](handover/altx-menu-report.md)).

GitHub issue 3 ("Command poster is disabled for Remix compatibility"; the user's request of 2026-11-15: "The command poster allow user to render a screenshot at a resolution higher than their current resolution") is **done** on `issue3-poster`: `poster N` in an RTX start writes a path traced picture of N times the window, rendered by the runtime in tiles of the window's own size (runtime patch 0095; no upscaler or denoiser changes size), the engine guard taking the command in `client.dll` and the sky waiting meanwhile ([report](handover/issue3-poster-report.md), [ADR 0226](decisions/0226-the-poster-command-rendered-in-tiles-by-the-runtime.md)).

The user's report of 2026-11-14 on the bundled Advanced MMD Animation Player ("the selection, assignment, action like assigning an animation to an NPC always result in a few seconds of hangs", and three requests) is **done** on `mmd-player-perf` and published (`d651d7e7`, item 3829070317 0.0.0-dev.20261115072909+2bbbece3), package only, reproduced, fixed and checked in the PoC with a copy of the user's motion library: a click asks for its built flags instead of every motion's details (stalls of 110-390 ms twice per click gone; no click frame over 35 ms at 1600x900), keep expressions the motion does not animate (off by default), dancing NPCs collide with their ragdoll's main bodies (on by default), the debug window's timeline ([report](handover/mmd-player-report.md), [ADR 0224](decisions/0224-the-animation-player-answers-a-click-with-its-built-flags.md)).

The user's requests of 2026-11-14 after the issue 1 round are **done** on `glass-crosshair-1114` and published (`72ce57aa`, item 3829070317 0.0.0-dev.20261115025852+1145e794, its change note the first to carry the changelog): the crosshair and the HUD stay still under DLSS Frame Generation (runtime patch 0094 gives it the frame before its UI, [ADR 0223](decisions/0223-frame-generation-gets-the-frame-before-its-ui.md)); flying through broken glass in noclip no longer moves it (a player's weapon is never an object of the glass's scene); the Workshop change notes carry the changelog in full, a standing rule ([ADR 0222](decisions/0222-the-workshop-change-notes-carry-the-changelog.md); [report](handover/glass-crosshair-report.md)).

The user's requests of 2026-11-14 after the runtime update are **done** on `issue1-pbr-note` and published (`5d6285de`, item 3829070317 0.0.0-dev.20261114214127+c7ab57a1): GitHub issue 1, Source eyes show their irises (Remix's eye shading on in the package's defaults; the fixes' thirteenth patch keeps the eye's TexGen to its draw, so EyeRefract models show both eyes), and the main menu's PBR note as the user asked (one line, Open the collection through `gui.OpenURL`, Hide, Don't show again, hidden after ten seconds), checked in the PoC ([report](handover/issue1-eyes-report.md), [ADR 0219](decisions/0219-the-pbr-note-one-line-three-buttons-ten-seconds.md), [ADR 0220](decisions/0220-source-eyes-show-their-irises.md)). Legacy Emissive by default (for `$selfillum`) is the user's call.

The user's request of 2026-11-14 to bring the runtime up to date with upstream is **done** on `upstream-1114` and published (`a8c4c8b6`, item 3829070317 0.0.0-dev.20261114202835+2055ac88): NVIDIA's dxvk-remix `main` of 2026-11-14 merged as runtime patch 0093 (57 commits past RTX Remix 1.6.1; RTXDI on upstream's commit with the fork's volumetrics; Remix API 0.1000.2, compatible with the package's modules; `usdg.dll` shipped), tested in the PoC ([report](handover/upstream-runtime-report.md), [ADR 0218](decisions/0218-the-runtime-follows-upstream-dxvk-remix-main.md)). The glass add-on's module did not load in the PoC's glass QA sessions, with the published package too: open.

The user's QoL requests of 2026-11-14 are **done** on `qol-1114` (one squashed commit per item) and published (`058f28cf`, item 3829070317 0.0.0-dev.20261114090900+c46c58b9), merged without an in-game check on the user's instruction ("Commit and push after you finish"); each report lists the in-game checks still open: the Moon by day ([report](handover/moon-by-day-report.md), [ADR 0207](decisions/0207-the-moon-by-day.md), runtime patch 0090); the start-up crash "0xC0000005" traced to the runtime's pipeline-handle race and fixed with NVIDIA's upstream change, and no other program's sent message handled inside Present ([report](handover/crash-0xc0000005-report.md), [ADR 0216](decisions/0216-the-runtimes-pipeline-handle-race-and-in-present-message-dispatch-fixed.md), patches 0091-0092); GitHub issue 6, ToPBR kept and publishing past unreadable mods, automatic categorization hardened ([report](handover/issue6-topbr-report.md), [ADR 0212](decisions/0212-topbr-kept-and-publishes-past-unreadable-mods.md), [ADR 0213](decisions/0213-automatic-categorization-hardened.md)); the RTX flashlight's automatic brightness and the dance light's uniform lighting ([report](handover/lights-report.md), [ADR 0208](decisions/0208-the-rtx-flashlights-automatic-brightness.md), [ADR 0209](decisions/0209-the-dance-lights-uniform-lighting-and-options.md)); the load overlay after "Ready to play!" with an estimate learned from earlier loads ([report](handover/load-eta-report.md), [ADR 0214](decisions/0214-after-ready-to-play-the-overlay-stays-until-the-game-runs.md), [ADR 0215](decisions/0215-the-loads-estimate-learned-from-the-loads-before.md)); a main-menu note on demo PBR resources and maps without PBR ([ADR 0217](decisions/0217-a-main-menu-note-on-pbr-for-maps.md)).

GitHub issue 5 ("Default texture pack is not ready: resource_sampling_unsupported", opened 2026-11-13) is **done** on `claude/issue5-texture-pack-7c440f`, merged on the user's approval without an in-game check and published as 0.0.0-dev.20261114002807+a24682df ([report](handover/issue5-report.md), [ADR 0210](decisions/0210-an-add-ons-notice-of-the-guards-refusal-stays-off-the-screen.md)), in the package only (the render guard): the line is MineMod's, whose texture pack probe draws with its own shader, which the guard keeps inert under RTX; the guard now keeps that one line off the screen while that is the failure, with one console note. Tested offline (LuaJIT harness, early and multiplayer routes; the Release gate); not run in a game. Open: an in-game check with MineMod (the user chose to merge without it), the reply on the issue (drafted in the report; the user's to post).

The user's report of 2026-11-11 (unsubscribing did not uninstall RTX, then an uninstall that was not clean) is **done** on `unsub-fix` ([report](handover/unsubscribe-report.md), [ADR 0188](decisions/0188-unsubscribing-with-the-loader-already-installed.md)), in the package only (the user declined a loader release): Steam keeps an item while another Steam account of the computer subscribes, so the companion's menu tells the unsubscribed account why RTX stays and when it goes; the RTX client module moves the earlier RTX installation the package found at its paths (originals at an RTX start, adopted files at the session's end) into `native-loader/backup/former-rtx`, so an uninstall leaves no RTX Lua or module behind. Reproduced and verified on the PoC with the released loader 0.16.0. Its follow-up ([ADR 0189](decisions/0189-steams-per-account-switch-turns-rtx-off.md)): GMod's own Addons list already removed RTX (measured); Steam's per-account switch did not, so the RTX client module now writes a switched-off RTX into GMod's list, which the loaders read. Open: the next start after an unsubscribe is vanilla on a shared computer only with a loader change (the signed-in account's own subscription list).

The user's request of 2026-11-13 (a player's report: after removing the add-on the RTX Remix menu still showed and the sky had a missing texture) is **done** and published (`b7411ff7`, item 3829070317 0.0.0-dev.20261114043600+85469ba3) ([report](handover/uninstall-leftovers-report.md), [ADR 0206](decisions/0206-rtx-a-removed-loader-left-removes-itself.md)), package only: when `winmm.dll` is deleted before the unsubscribe takes effect, the RTX client module runs the loader's own uninstall from the next local game and the player is told to restart; the companion's and the RTX fixes' Lua does nothing in any start where this machine's loader did not activate RTX. Verified on the PoC with the released loader 0.16.0 (the user's go-ahead): RTX, RTX-off, `-nonativeloader`, a removed loader and the restart after it; the first series found the game's own helpers counted as another game and two add-ons loading their modules without RTX, both fixed.

The user's report of 2026-11-12 ("The field game takes a long time to load enhancements each start") is **done** on `mod-load-cache`, merged and published as 0.0.0-dev.20261113003337+9cd6be14 ([report](handover/mod-load-cache-report.md), [ADR 0195](decisions/0195-the-mod-loader-keeps-its-texture-reads-between-starts.md)), in the package only (runtime patch 0086): the runtime's mod load opened every replacement DDS file twice at each start; it keeps each file's headers and smallest mips per mod in `rtx-remix\cache\mod-textures` while the file is unchanged. PoC: 11.5 s to 1.4 s at a start with an empty file cache, 1.8 s to 1.1 s warm, so the box no longer shows there. Open: a field check (the user's call); the field's two duplicated mod pairs.

The RTX fixes' crash on the queued render thread, found by the VR work's crash triage (2026-11-12), is **done** on `claude/admiring-mayer-33a48a` ([report](handover/queued-draws-report.md), [ADR 0192](decisions/0192-the-fixes-never-read-a-queued-draws-renderable.md)), in the package only, merged on the user's approval and published as 0.0.0-dev.20261112210004+ee023f12: the prop lighting hook called `GetModel()` through an entity the main thread had already deleted; it now takes the bone count from studiorender's own state, with the lighting rule unchanged (the fixes' tenth native patch, also commit `e6bc9e4` on the local fork clone's `claude/queued-render-fix`, not pushed). Open: the package's `autoexec.cfg` line `r_forcehwlight 1`, which never applies and contradicts the guard's pin (the user's call).

The user's report of 2026-11-11 on material colours above 1 (`[507 | -1] npc_citizen`) is **done** on `color-cap` ([report](handover/colour-cap-report.md), [ADR 0190](decisions/0190-material-colours-above-1-capped-for-remix.md)), in the package only: `shaderapidx9.dll` turned a tint above 1 into a wrapped 8-bit texture factor (1.5 reached Remix as 0.49, gm_construct's tree cards dark blue-grey), so the engine guard now clamps each component to [0, 1] before that conversion in Remix starts. Reproduced and verified on the PoC, before and after in one session.

R28 (the user's request of 2026-11-10: resolve GitHub issue 2, keep add-ons like HyperReal FX from lagging the game, find and safeguard what else lags it) is **done** on `r28` ([report](handover/R28-report.md)): the engine guard switches Windows Error Reporting's snapshot of a crashed game off (the copy that filled the memory and kept gmod.exe alive), and RTX sessions no longer preload every texture at the end of a load ([ADR 0142](decisions/0142-no-crash-snapshot-of-the-game.md)); the render guard stops periodic screen read-backs (each waits one to two frames for the path tracer: HyperReal FX's 67 ms a frame), makes a repeated font definition once and names slow render hooks, and `nativeloader_lag_report` lists the most expensive hooks with their add-ons ([ADR 0143](decisions/0143-read-backs-font-definitions-and-slow-render-hooks.md)); the light updater draws steady point lights out of view in turns ([ADR 0144](decisions/0144-the-light-updater-draws-what-the-runtime-needs.md)). No loader or runtime change. Open: the RAM the add-ons' textures hold during play (a runtime change), spot lights in the light updater (they need a helper every frame unless the runtime learns to keep them), the first faults behind the issue's crashes.

The user's report of 2026-11-10 on the Model Hotloader's imports is **done** on `hlfix` ([report](handover/hotloader-import-report.md), [ADR 0152](decisions/0152-hotloader-imports-fast-by-default-and-props-drawn-without-render-meshes.md)): static props draw their own meshes (their `GetRenderMesh` proxies crashed queued rendering at `studiorender.dll+0x6603b`, one of the first faults R28 left open; reproduced in the PoC with the published package), detailed collision serves one import instead of being a remembered default (26-54 s for the user's 1,584-triangle flower, 0.08 s with the single hull), and every slow import stage shows a percentage (CoACD's passes from its log, a character's Source materials and their package). Natives rebuilt from the source copy; no loader or runtime change. The fixes part's Seamless Portals, the last package code on that path, draw their frame themselves too ([report](handover/portals-render-mesh-report.md), [ADR 0153](decisions/0153-no-entity-hands-gmod-a-lua-mesh-to-draw.md); reproduced and verified in the PoC), and a test keeps any `GetRenderMesh` that returns a mesh out of the package.

R27 (the user's report of 2026-11-09: HUD add-ons that turned the screen white under RTX) is **done** on `r27` ([report](handover/R27-report.md)): a "depth-only" render target in a colour format is a colour target with its own depth buffer under RTX, as in stock GMod, so HUD Mk.2 draws its HUD and effects; for any add-on, a material whose base texture the render guard refuses draws nothing instead of its placeholder, and the name of a refused target is refused like it ([ADR 0141](decisions/0141-depth-only-colour-targets-and-refused-base-textures.md)). HUD Mk.2's scanlines show faintly over the whole screen under RTX (the runtime's blending in render targets). No loader or runtime change.

R26 (the user's request of 2026-11-09, two items) is **done** on `r26` ([report](handover/R26-report.md)): No horizon in the Sky and weather panel shows the sky in every direction, for universe and floating-island maps: runtime patch 0041's `rtx.atmosphere.noHorizon` shades a direction below the horizon with its mirror's sky gradient and its antipode's clouds and high clouds, every phase term with the true direction, and the stars and moons where they are; the sun still sets ([ADR 0139](decisions/0139-the-sky-without-a-horizon.md)). Map loads with hundreds of add-ons are faster in RTX starts: the load accelerator, a new package part, answers GMod's failed lookups in the loose add-on folders from directory listings and its add-on searches from an index of its add-on table, and the load overlay counts what it answered, a third off a warm RTX load in the PoC (26.2 s to 17.2 s) ([ADR 0140](decisions/0140-the-load-accelerator.md)); the bullet-break simulator no longer rebuilds the spawn menu at every start (also the user's Workshop item 3789611737, 0.19.16). The accelerator does not run in starts without RTX, where the loader hides the package's add-ons: that needs a loader change, not made. No loader change.

R25 (the user's report after R24, 2026-11-09, three items) is **done** on `r25` ([report](handover/R25-report.md)): a spawn-menu icon left painted on the screen (a drag GMod never ended) is ended by the companion; ARC9's magnified scopes are path traced through the RTX runtime's raytraced render targets, its gun is path traced (its screen copies and 2D draws before the view model are skipped, the screen is read right after it), and its sight blur no longer draws a black copy of the scope ([ADR 0136](decisions/0136-arc9-scopes-path-traced.md)). No loader or runtime change.

R24 (the user's follow-up to R23, 2026-11-08, three items) is **done** on `r24` ([report](handover/R24-report.md)): the multiplayer notice is Lua in the companion, run in the menu realm by the RTX client module, its text editable there, the loader's own turned off ([ADR 0133](decisions/0133-the-multiplayer-notice-in-the-companion.md)); ARC9's stickers and gun screens draw under RTX and its DirectX warning is answered, view model and attachment materials go through the material pipeline ([ADR 0135](decisions/0135-view-model-materials-and-arc9.md)); a load overlay of the engine guard module's own shows what a map load is doing ([ADR 0134](decisions/0134-what-a-map-load-is-doing.md)), with the load time measured. No loader change; the R23 loader branch is superseded.

R23 (the user's report of 2026-11-08, seven items) is **done** on `r23` ([report](handover/R23-report.md)): an engine guard and start-up watchdog ([ADR 0130](decisions/0130-an-engine-guard-for-lua-start-up.md)) so ARC9 with Gunsmith Reloaded starts under RTX and a start stuck in an add-on names it; Wuthering Waves characters' game roughness and metalness (the fixes' seventh native patch); a progress notice while imported characters' PBR converts; the material editor keeps the edited material between its tabs; the agent skills brought up to date. No loader change on `main`: the multiplayer notice's new text and button wait on the local branch `r23-loader-mp-notice` for the user's approval.

R22 (the user's item 52, 2026-11-07) is **done** on `r22` ([report](handover/R22-report.md)): a loading
window while the first start after installing or updating the package unpacks it, until the game's own
window appears (loader **0.16.0**, [ADR 0128](decisions/0128-a-loading-window-while-start-up-unpacks.md));
the upscaling and frame generation hint also at the top right for 15 seconds
([ADR 0129](decisions/0129-the-upscaling-hint-also-at-the-top-right.md)). Released as **v0.16.0**: the
GitHub release carries loader 0.16.0, and the package's loader record names it.

R21 (the user's two requests after R20's release, 2026-11-06) is **done** on `r21-int`
([plan](handover/R21-plan.md), [report](handover/R21-report.md)): Blood Overhaul's resources and the PBR
made from them ship in the `blood-overhaul-rtx` part by the author's permission, which the user reported
([ADR 0124](decisions/0124-blood-overhaul-resources-by-permission.md)), so the engine's own blood looks like
Blood Overhaul under RTX and the mixer draws 26 shapes; the Model Hotloader shows no warning about the
game's build, now or after later updates
([ADR 0125](decisions/0125-hotloader-game-build-findings-are-diagnostics.md)). No loader change; the
package update is published to item 3829070317 as a local build.

R20 (the user's report of 2026-11-06, items 44-51) is **done** on `r20-int`, with loader **0.15.0**
([plan](handover/R20-plan.md), [report](handover/R20-report.md)): particle and decal add-ons such as
Physics Blood display correctly under RTX (session-only effect categories, runtime patches 0034 and
0035); a startup hint when upscaling or frame generation is off, from the runtime's live state (patch
0040, `RemixConfig.GetUpscalingState()`); the update reminder for outdated loaders (main menu from
0.15.0, in game before it) and the warning before the server browser; Dynamic Toolgun Screen and the
owned parts of Blood Overhaul RTX in the package with realistic blood impacts and their settings in the
RTX tab; time passes by default with a 20-minute day; no `cam.End underflow` when saving a dupe.
Integration QA in the refreshed PoC passes every item. Released as **v0.15.0** (the GitHub release
carries loader 0.15.0; the package's loader record names it). The field check of the published
package ([R20-F](handover/R20-F-report.md)) found the toolgun's display nearly black at night, from a
HUD material that wrote depth (older than R20); [R20-T](handover/R20-T-report.md) fixed it. The
package GitHub's workflow built for the release commit (run 42265333187) is on item 3829070317 as
0.0.0-dev.20261106182636+169e5e26; the field check then passed every item, and the field runs loader 0.15.0.
After R20, its open item on modules built from this repository is **done**: `tools\check_repo.py` fails
while the client or glass module stored in `packages/` is not what its recorded sources build, and
`tools/ci/repo_builds.py refresh` rebuilds, compares and imports only another image
([ADR 0126](decisions/0126-a-record-of-what-this-repositorys-modules-were-built-from.md)). A commit
of only the part folders' own READMEs (`packages/README.md`, `packages/<part>/README.md`) no longer
ends the release hold and replaces the release on the item
([ADR 0127](decisions/0127-part-folder-readmes-keep-the-release.md)).

R19 (the user's request of 2026-11-05 after the pre-release review: "All real findings, then test and
publish a new release on Github and workshop") is **done** and released as **v0.14.0** with loader
0.14.0 ([plan](handover/R19-plan.md), [review](handover/R19-review.md), [report](handover/R19-report.md)):
every real finding of the review fixed by seven parallel parts, among them content packages only from
subscribed Workshop items ([ADR 0111](decisions/0111-content-packages-only-from-subscribed-items.md)),
bounded DDS readers (runtime patch 0033), the RTX fixes' Lua paths kept in the game
([ADR 0112](decisions/0112-fixes-lua-apis-stay-in-the-game-and-follow-the-player.md)) and the dance
tool limited to the player themself. `r19-int` was merged into `main` as `3b0bed6`; the GitHub release
carries the loader, and the package GitHub's workflow built for it (run 42130241622) is on item
3829070317 as 0.0.0-dev.20261106004558+ad5cf8e8, checked in the field.

R18 (the user's request of 2026-11-05 to address R17's limits) is **done**, merged into `main` from
`r18`, published as 0.0.0-dev.20261105202808+39480017 and checked in the field
([report](handover/R18-report.md)): thin overcast, drizzle and fog decks that close at real
stratus depths; a middle deck with patches and cloudlets of its own; sun dogs, the circumzenithal arc
and the 46 degree halo; a milky haze for hazy; the twilight sky kept to 8 degrees after sunset
([ADR 0110](decisions/0110-thin-decks-a-middle-deck-of-its-own-ice-arcs-a-milky-haze-and-twilight.md),
runtime patch 0032).

R17 (the user's request of 2026-11-05) is **done**, merged into `main` from `r17`, published as
0.0.0-dev.20261105113014+235d458f and checked in the field ([report](handover/R17-report.md)):

- **Numos's sky fits the weather.** Each weather has its own cloud genera: low, middle and high
  clouds, dense enough to shade, with closed decks for overcast, rain and fog. The sun has a disc. A 2D
  high cloud layer adds cirrus, cirrostratus with its halo, and cirrocumulus. The Milky Way waits for
  astronomical twilight ([ADR 0109](decisions/0109-cloud-genera-per-weather-a-sun-disc-and-a-high-cloud-layer.md),
  runtime patch 0031).
- **Package builds.** The RTX package's GitHub workflow is started only by a person, for a release.
  During development the git hooks build it locally again
  ([ADR 0108](decisions/0108-releases-built-on-github-by-hand-development-built-here.md)).

R16 (the user's items 44 and 45, 2026-11-04; [plan](handover/R16-plan.md)) is **done**, merged into `main` from `r16`
([report](handover/R16-report.md)): a chosen time of day and weather apply from a map's start, also on a
map whose add-on sets its own sky ([ADR 0105](decisions/0105-the-players-sky-applies-from-a-maps-start.md));
and the RTX package is built on GitHub with every native binary built or fetched there, a SHA-256 report of
the `.gma` and every file in it, one package artifact, and the Workshop given exactly that `.gma`
([ADR 0106](decisions/0106-the-rtx-package-built-on-github.md)); the Model Hotloader's natives too, from
its source kept here ([ADR 0107](decisions/0107-the-model-hotloaders-natives-built-from-a-source-copy.md)).

R15 (the user's items 43 and 44, 2026-11-04; [plan](handover/R15-plan.md)) is **done**, merged into `main` from `r15` ([report](handover/R15-report.md)):
imported characters' painted shadows (目影, 发影, 陰影) left out of the draw in RTX sessions, and hair whose
texture hides a mask in its alpha drawn solid ([ADR 0104](decisions/0104-painted-shadows-and-solid-hair.md)).
Then the loader's release candidate, `v0.13.0-rc.1` (loader 0.13.0).

R14 (noclip and spectating never fracture glass; the guide redesigned with sharp labeled pictures of
every place a player goes, its English checked against the code and translated into the six languages,
2026-11-03; [plan](handover/R14-plan.md), [report](handover/R14-report.md)) is **done**, merged into
`main` from `r14-int`. Its parts: R14-G (glass, Claude), R14-H (the guide and the help wording, a Claude
subagent; [brief](handover/R14-H-guide.md), [report](handover/R14-H-report.md)) and R14-T (the text
check and the translations, Codex).

R13 (less RAM and VRAM for lower-end computers, with budgets that scale with the computer, 2026-11-03;
[plan](handover/R13-plan.md)) is **done**, merged into `main` from `r13-int`; see
[the R13 report](handover/R13-report.md). Loader 0.13.0.

- R13-C (Claude): memory profiles from the computer's VRAM and RAM (minimum 8 GB / 16 GB,
  recommended 16 GB / 32 GB, high 24 GB / 64 GB), with budgets sized from what the computer has
  ([ADR 0101](decisions/0101-memory-profiles.md)).
- R13-A: the lag report's trigger was the first Combine soldier of a session; saved characters now
  load when first used and the most recently used stay ready ([report](handover/R13-A-report.md),
  [ADR 0099](decisions/0099-saved-characters-load-on-first-use.md)).
- R13-B: one copy of each game texture on small computers, idle game textures leave the GPU over a
  quarter of the VRAM, Remix's own textures give way under real VRAM pressure; runtime patches
  0023-0028 ([report](handover/R13-B-report.md),
  [ADR 0100](decisions/0100-one-copy-and-idle-release-of-game-textures.md)).
- R13-M: imported game maps as BC5/BC4 (about a sixth of the VRAM and disk), reused across versions
  ([report](handover/R13-M-report.md),
  [ADR 0098](decisions/0098-compact-imported-game-maps-and-recipe-keys.md)).
- R13-P (Claude, after R13): character PBR maps stay preloaded. Streaming saves their VRAM but shows
  blurry maps for 0.15-0.9 s whenever a character appears. A runtime load on first draw and the field's
  duplicate mods are left for the user to decide ([report](handover/R13-P-report.md),
  [ADR 0102](decisions/0102-character-pbr-maps-stay-preloaded.md)).
- R13-D (Claude): the intermittent option crash of R13's PoC sessions. The Remix API changed options
  without the runtime's option lock while the render thread resolved them; runtime patch 0029
  ([report](handover/R13-D-report.md)).
- R13-F (Claude, after R13-P): runtime patch 0030 loads a material's preload at its first draw. The
  look is unchanged, start-up holds 2.4 GB less in the PoC (most of 11 GB in the field), and a
  character's first appearance in a session costs one frame of 0.11-0.58 s, depending on the machine's
  state ([report](handover/R13-F-report.md),
  [ADR 0103](decisions/0103-material-preloads-load-at-their-first-draw.md)).

R12 (the user's report after R11-B, 2026-11-02; [plan](handover/R12-plan.md)) is **done**, merged
into `main` from `r12-int`; see [the R12 report](handover/R12-report.md):

- R12-A (item 36): an imported character removed and imported again in the same session spawns as an
  NPC again: prepared carriers restore their metadata before every spawn kind, and deletion forgets
  reusable rig/conversion state ([report](handover/R12-A-report.md),
  [ADR 0094](decisions/0094-reimported-carrier-metadata-and-state.md)).
- R12-B and its follow-up R12-B2 (items 37, 39): renamed character textures pair with the game's own
  maps by their UV features, with name support (146 of 259 canonical pairs agree with names hidden,
  none wrong; 阿芙2.0's clothes, accessories, hair, headwear and stockings pair); game maps decode
  without WIC's premultiplied alpha; an Imported game PBR panel keeps a manual choice per texture
  identity, so it applies to every character sharing the texture ([report](handover/R12-B-report.md),
  [ADR 0095](decisions/0095-texture-features-and-imported-pbr-overrides.md)).
- R12-C (item 40): saved actor registrations made the GPU hold every library character's textures
  (about 12.4 GB of D3D9 app textures); runtime patch 0022 creates a managed texture's GPU image on first
  use (13.51 to 0.91 GB on the copied field library at 4K), and the alpha classifier and game-PBR
  queue wait for real draws ([report](handover/R12-C-report.md),
  [ADR 0096](decisions/0096-demand-loaded-character-classification-and-memory-census.md)).
- R12-D (item 38): a chooser marks or unmarks a spawned character's materials as eye whites, saved
  per character ([report](handover/R12-D-report.md),
  [ADR 0097](decisions/0097-manual-eye-white-materials.md)).

R11-B (cached imported game maps, 2026-11-02) is **done**: after one successful conversion, an
imported game character keeps its maps when its source folder is moved or deleted (successful game
materials persist by hotloader texture identity and restore only while their DDS validate; a damaged
registry is backed up and rebuilt). Release/native/Lua checks pass; on the PoC the missing-source
sessions publish 7/0/7 on/off/restored with zero fresh conversions, including the shipped DLL after
Claude's review fixes. See the [brief](handover/R11-B-cached-game-maps.md), the
[report](handover/R11-B-report.md) and [ADR 0093](decisions/0093-cached-imported-game-materials.md).

R11-B's second review fixes (after Claude's field check of the published R11-B) are **done**: each
live texture resolves once per worker session (Endfield's shared cloth texture had converted twice), and
a durable record of the last published USD stops ToPBR backing up its own output at every start. Native
and Release regressions pass; the source-present/source-hidden PoC pair publishes the same 7/0/7 with
seven distinct conversions / seven cached restorations and no new materials backup.

R11 (automatic PBR, 2026-11-02; [plan](handover/R11-plan.md)) is **done**: imported Wuthering Waves,
Endfield and Silver Palace characters get their own shipped PBR maps automatically ("Imported game PBR",
on by default), the fixes' ToPBR is bounded and closer to the RTX look (still opt-in for world materials),
and real PBR replacements always win over automatic ones (runtime patch 0020). See
[the report](handover/R11-report.md), ADRs [0091](decisions/0091-automatic-pbr-fallbacks.md) and
[0092](decisions/0092-generated-fallback-mods-rank-last.md).

R10 (the user's character report of 2026-11-02; [plan](handover/R10-plan.md)) is **done**, merged into
`main` from `r10-int`: R10-E (steady eye whites for imported characters, a brightness slider, runtime patch 0019;
[report](handover/R10-E-report.md), [ADR 0088](decisions/0088-imported-character-eye-whites.md)) and
R10-H (VMD expressions bound to the model's own PMX morphs, NPC entries ready after a map change;
[report](handover/R10-H-report.md), ADRs [0089](decisions/0089-pmx-identities-and-geometry-checked-vmd-expressions.md)
and [0090](decisions/0090-ready-carriers-before-actor-publication.md)). Claude's PoC check of the merged
package passed; the publish and the field check are in [R10-report.md](handover/R10-report.md).

R9 (the user's glass report of 2026-11-02) is **done**: CI is green again (the glass mirrors' dropped steps
and the exit observer's clock race), `v0.12.1` is released and only `main` remains. Glass breaks
realistically down to tiny pieces, without visible delay, with sounds, in water and under every kind of
explosion, without pieces flying backwards, and the settings can clear broken glass. Each was checked on
the PoC. See [the report](handover/R9-report.md).

R9-G implementation, offline validation and PoC measurements are **complete** on `r9-glass`
(2026-11-02): irregular tiny shards, immediate visible breaks, sounds, water, native/empty blasts,
stable transfer and local/admin clearing. Release passes 26 CTests and 515 Python tests (two
existing skips); the measured 50-pane falling mean/p99 are 12.999/45.023 ms. Claude retains review,
module import, two clients and repeated fully sleeping performance acceptance
([report](handover/R9-G-report.md), [ADR 0087](decisions/0087-glass-shards-and-environment.md)).

R9-G is **in progress** on `r9-glass`: irregular one-unit shards, receipt-frame break visibility,
local contact sounds, BSP buoyancy, empty-space explosions, overlap-safe velocity transfer and
local/admin debris clearing ([brief](handover/R9-G-glass.md),
[ADR 0087](decisions/0087-glass-shards-and-environment.md)). Claude owns integration and field QA.

R8 (the user's report after R7, 2026-11-01) is **done**: the character noise R7's runtime patch caused
is gone (patch 0018); vanilla characters stay out of bind pose (the Backrooms add-on no longer forces
`r_forcehwlight 1`, and the guard pins it); graphics add-ons such as GShader Library get safe fallbacks
instead of guard-made Lua errors, with their screen-space effects inert under RTX; falling glass costs
11-12 ms instead of 26-29 ms; glass has collision levels with living entities off; bullets and melee break
fractured glass at any time; the Backrooms work's native fixes are in the fixes DLL. Each was checked on
the PoC. See [the report](handover/R8-report.md). Afterwards, loader 0.12.1 stops Windows from marking
the game window "Not Responding" during long loads (the user's report from the field).

R8-C's pre-QA review corrections are **complete offline** (2026-11-01):
native material loads/readers, exact bundled-caller exemptions and binding-only shader checks replace
the earlier material preflight. The 1,200-path harness proves zero added VMT reads, including icons
and repeated misses. The [updated report](handover/R8-C-report.md) records modeled costs and source
collision limits. Release passes 26 CTests and 495 Python tests (two existing skips), including
47 guard test methods/49 LuaJIT invocations and a static inventory check. Claude retains game QA;
no game or install is touched here.

R8-C implementation and offline acceptance are **complete** on `r8-compat` (2026-11-01):
non-throwing guard fallbacks, inert screen-space shaders, eight exact archive source inventories,
ADR 0086 and eighteen add-on replay cases. Release passes 26 CTests and 488 Python tests (two
existing symlink skips); the guard has 40 methods/43 LuaJIT scenario invocations. Claude retains
PoC/two-client/tester-machine acceptance; see [the report](handover/R8-C-report.md).

R8-C is **in progress** on `r8-compat` (2026-11-01): reinvestigate GShader and the named graphics
add-ons, replace guard-created errors with safe fallbacks, and document inert effects under RTX.
Eight exact source archives are indexed in [the second audit](audits/R8-C-addon-compat.md); Claude
retains GPU and two-client acceptance. No game or install is changed by this task.

R8-G implementation and offline validation are complete on `r8-glass` (2026-11-01): bounded construction/GPU retirement, exact distant rigid groups, collision categories with living actors off, and renewable bullet/melee routing. The full Release gate passes; Claude's PoC half-cost/real-weapon/two-client acceptance remains pending. See [the R8-G report](handover/R8-G-report.md).

R8-G is in progress on `r8-glass`: falling-load mitigation, client Source collision flags and persistent follow-up bullet/melee hits; offline regression/measurement and Claude's PoC QA are required ([brief](handover/R8-G-glass.md)).

R7 (the user's report of 2026-11-01) is **done** (2026-11-01, loader 0.12.0):

- **Mask.** Columbina's mask renders as in MMD under RTX: runtime patch 0017 adds a texture category
  for Model Hotloader textures, and the companion fills it, soft copies included.
- **Exit report.** An observer outside the game reports why it ended (out of memory, device lost,
  crash), with the evidence folder.
- **Diagnostics.** The memory warning needs a real shortage of map headroom, and the panel counts
  the content add-ons.
- **Glass.** Players, NPCs, props, ragdolls, bullets, blasts and landings push and break broken glass,
  one way.

Each point was checked on the PoC. Integration fixed four things the game found: soft-copy tracking,
the dialog's path style, the body search's frame cost and the boxes of client physics bodies. See
[the report](handover/R7-report.md).

R7-C's fast-body fix is implemented on `r7-glass-fix` from `7b49de9` (2026-11-01): bounded swept
discovery, immediate/prioritized fast boxes, and capped one-way mirror sweeps. The real Lua-to-Jolt
sleeping-pile regression fails before and passes after at 650/3600 units/s and 60/30 Hz. All 31
native glass and 70 glass Python cases pass. The broader run passes 26 CTests/470 Python tests,
but the top-level gate still flags three pre-existing links to the missing R7-A brief; scope
clarification is pending for a minimal redirect. Claude retains PoC drum/frame-parity acceptance.
See [the fix report](handover/R7-C-report.md#r7-c-fast-body-fix-pass-r7-glass-fix).

R7-B implementation and offline acceptance are **complete** on `r7-crash-diag` (2026-11-01):
the embedded external exit observer, seven-language reports/previews, revised commit warning
and content add-on count. Release passes 26 CTests and 455 Python tests (two expected skips);
23 observer scenarios and a real, automatically acknowledged French dialog use synthetic hosts.
Claude retains actual PoC acceptance and integration; see [the report](handover/R7-B-report.md).

R7-B is **in progress** on `r7-crash-diag` (2026-11-01): a post-exit crash report from an
external observer, a map-headroom memory warning and a compact content add-on count. This task
does offline checks only; Claude retains PoC acceptance ([brief](handover/R7-B-crash-diagnostics.md)).

R7-C implementation and offline acceptance are **complete** on `r7-glass-interact` (2026-11-01):
bounded one-way Source mirrors, follow-up damage/fracture, Source-clipped pellet rays, original
descendant expiry, a seven-language per-player switch and the 19-step interaction QA sequence.
Release passes 25 CTests (29 native glass cases) and 468 Python tests (two existing skips), with
68 glass Python cases. Claude retains module import and real contact/two-client/RTX frame-parity
acceptance; no game or install was touched. See [the report](handover/R7-C-report.md).

R7-C is **in progress** on `r7-glass-interact` (2026-11-01): one-way Source mirrors, bounded local
follow-up damage/fracture and bullet rays, a per-player setting and offline tests. Claude owns
package import, integration and PoC contact/performance acceptance; no game is run by this task.

R7-A started 2026-11-01 on `r7-alpha`: scoped MMD alpha texture semantics and transient Model
Hotloader registration ([brief](handover/R7-A-mmd-alpha.md), [ADR 0081](decisions/0081-mmd-alpha-texture-category.md)).
Claude owns runtime import, integration and the mask/ramp/map-glass game acceptance; this worktree
does not launch or deploy to the game.

R7-A implementation and the isolated runtime build finished 2026-11-01: 29 fork unit tests and
16 companion scenarios pass. Release native/Python checks pass; the packaged-runtime provenance
gate remains pending the prohibited import or approval of separate unimported-build validation.
Claude's import/integration and GPU acceptance remain open; see the [R7-A report](handover/R7-A-report.md).

G1 (a glass overhaul) is **done** (2026-11-01): the MIT glass system and the Jolt module replace
Glass-Rewrite-Remix as the package's eleventh part. Game QA on the PoC passed every cause, walking
(whole) and running (broken), map glass on modern_house and the 50-pane scene; integration fixed
walking breaking glass (archived settings of the old add-on, reset once; shadow contact) and made
breaks irregular at the user's request. See [the report](handover/G1-report.md).

G1-A second-pass implementation and offline validation are complete on `g1-lua-fix2`: all four
items are implemented, with 200/300-piece bounds, lit cracks, walking below the 250-unit/s default
and deferred/coalesced client builds. Release passes 25 CTests and 453 Python tests (two existing
skips), including 50 glass cases. Mocked total client break CPU drops from 13.59 to 2.88 ms mean;
the density change lowers prepared topology from 502 to 164 cells. Real crack lighting, body
contact, prediction and the 50-pane comparison with G1-B remain Claude's game acceptance work.

G1-B's second fix pass is **complete offline** on `g1-native-fix2` (2026-11-01): consolidated
settled material areas, pooled/timed rebuilds and staged resource retirement, grouped/cached
individual drawing, current-view/distance/subpixel culling, and per-frame manager timings/calls.
Release passes 25 CTests/448 Python tests (two existing skips), with the documented local guard
output-path workaround; the final Lua harness passes 14,576 assertions. Mocked 2,000-piece piles
draw in four batches, and mixed-visibility individual draws fall from 2,000 to 500. Claude retains
all real-game frame targets and integrated visual acceptance; see [the second-pass report](handover/G1-B-fix2-report.md).

G1-A's integration fix pass is **complete offline** on `g1-lua-fix` (2026-11-01): all eleven
items in [the brief](handover/G1-fix-pass.md) are implemented, with 45 glass tests and before-failing
regressions. Release passes 25 CTests and 448 Python tests (two existing skips). Near-cap fracture
means are 0.84 ms new hit, 0.10 ms repeat, 0.67 ms break; real frame-time acceptance remains open.
Claude still combines G1-B's fixes and checks player contact, map outputs/effects, weak-hit and
tempered visuals, two clients/prediction and the 40/50-pane scene in game. No game was launched,
no install changed, no G1-B file edited and no package, upload, push, merge or tag was made.

G1-B fix-pass implementation and offline checks are **done** on `g1-native-fix` (2026-11-01):
gm_construct imports despite isolated bad hulls, terrain indexing/tags are corrected, preparation
and stepping run on polled workers, active/changed pose queues and staged pile chunks reduce client
work, and cache saturation stays nonfatal. Release passes 25 CTests and 426 Python tests with the
documented local guard-output path workaround. Real map/prop contacts, responsive first breaks and
Remix frame-time acceptance stay with Claude; see [the fix report](handover/G1-B-fix-report.md).

G1-A is **implemented and passes offline acceptance** on `g1-lua` (2026-11-01): original MIT panes,
unified impacts/strength, bounded deterministic annealed/tempered fracture, synchronized growing
cracks, remaining frozen collision/prediction, map input bridging, late join, cleanup, property-only
save/dupe, tool/presets and seven-language settings. The existing companion settings destination is
retained. All 23 new G1 cases pass; Release passes 24 CTests and 425 Python tests (two existing skips).
G1-B integration, package assembly, real engine outputs/weapon tuning/material/prediction checks and
the old/new 50-window/pile performance measurements remain with Claude. No game was launched and no
game install, Steam settings, user.conf or Workshop item was changed. See [implementation](../glass/README.md)
and [the G1 brief](handover/G1-A-lua.md).

G1-B implementation and offline acceptance are **done** on `g1-native` (2026-10-31): Jolt 5.3.0,
the native glass world/module, bounded BSP import, debris rendering/batching and Source fallback,
with generated-fixture native tests and a LuaJIT manager/probe harness. Release passes 25 CTests
and 402 Python tests (two expected fixture skips). Four thousand colliding shards sleep in 11.02
simulated seconds; settled core step/pose cost is 0.091 ms on this machine. Packaging, real-map
collision/material checks and Remix frame-time acceptance remain with Claude; see
[the module README](../glass/native/README.md) and [testing](TESTING.md).

R6 harness failure handling is **done with offline validation** on `r6-harness` (2026-10-31): whole-run crash-prompt
watchdog, device-loss/continuous-hang detection, bounded capture and exit, retained evidence and
explicit release-QA reasons. Validation uses fake games/windows only; game acceptance stays with
the project manager ([testing note](TESTING.md#r6-unattended-harness-failures)).

R6 T3 implementation (companion telemetry, tier display, translated stability guide and 2048 px
publishing guidance) was committed as `a28d6b6` on `r6-t3-companion`; see
[the task brief](handover/R6-T3-companion-docs.md). Its independent-review fix pass covers older-loader
guidance, missing tier layers/hardware, recoverable CSV segments, API back-off and documentation.
The fix pass is complete on that branch: all 37 companion tests, both i18n checks,
skill validation and the full Release gate pass with the user's access (288 tools Python tests,
23 CTests; the unchanged guard passes from a shorter executable path). Integration, human
translation review and game acceptance remain with the project manager; this task started no game.

R6 T6 is **done** (2026-10-31, branch `r6-t6-tiers`, measured in the R6 integration): optional
medium/low runtime payloads, lossless mip removal and 4096-wide sky inputs are implemented.
Tier options have source-pinned validation and the DDS fixtures cover every accepted format.
On the PoC at 4K on an RTX 5090, medium and low run 5-9 % faster than high and use 170-750 MiB
less VRAM; low takes medium's 8 bounces, since 4 measured no faster. An 8 GB card, a zoomed sky
and the class-limited low-memory trade-off remain unmeasured;
[ADR 0064](decisions/0064-performance-tier-defaults.md) records the source-verified consequences
and why medium retains the original skies.

R6 T5 is **implemented and passes offline acceptance** on `r6-t5-fixes`: the fixes DLL drops
unsupported memory-limit writes while keeping its Lua compatibility API
([ADR 0066](decisions/0066-fixes-memory-limits-compatibility.md)); all 83 ToPBR textures use
linear BC7, reducing DDS size from 136.25 to 34.07 MiB. Controlled rebuild/source checks,
compatibility and oversized-skinning regressions, deep input verification, the full Release
suite (23 CTests, 333 Python tests with 2 skips), and the nlctl-validated combined package pass.
Game acceptance belongs to R6 integration: no resource-limit rejections at map load and
unchanged ToPBR appearance. See [T5 validation](TESTING.md#r6-t5-topbr-compression).

R6 T2 implementation and automated validation are **done** on `r6-t2-evidence`: bounded previous-session
evidence, startup/CLI reporting, bootstrap memory history, and seven-language failure/RAM notices.
Release passes 24 CTests and 334 Python tests (two expected skips), with the pre-existing long-worktree
guard-test path workaround documented in [TESTING](TESTING.md#r6-t2-local-evidence-and-telemetry).
No game was launched; integration and game QA remain with Claude ([T2 brief](handover/R6-T2-evidence-telemetry.md)).

C13 graphics-add-on/map-load hardening is **done and published** in loader 0.10.0.
The verified early guard, scoped later multiplayer installation, D3D9 backend normalization and
required-protection vanilla fallback pass Release, actual-package and secure dedicated tests.
Release: 22 CTests/294 Python tests (7 skips); 17 guard cases execute 18 LuaJIT scenarios.
The actual 998-file GMA passes mixed-add-on/fault, toolgun/menu and corrupt-cache controls.
Steam files, user.conf, launch settings and native trust remain unchanged. Distribution item 3829070317 carries `0.0.0-dev.20261031102150+eb483442`; main includes `6e427e52`. Receipts are in [the QoL report](handover/QoL-report.md#c13-graphics-add-ons-and-map-loading-2026-10-31).

The durable audit covers 17 API families, 43 primary URLs (41 wiki), 25 indexed call-site files
(12 stock/13 add-on) and a broader 228-file inventory. Eight snapshots are available: three exact
archives and five author-linked repositories. Seventeen selected sources remain unavailable,
including QuickBloom plus sixteen collection members. The user crash remains unreproduced;
bounded fallback does not establish full graphics-effect compatibility or native-fault recovery.
Multiplayer protection starts after native client readiness, not before remote autoruns.
See [ADR 0054](decisions/0054-rtx-rendering-startup-boundaries.md) and
[TESTING.md](TESTING.md#c13-graphics-add-ons-and-map-loading).

QoL item 24 is **done and published**. Airi's clothing fur,
hair and shoes exceed the 32,768-vertex software-group limit. The final GPL native fix protects
both dynamic and direct hardware entries; a shared scope also preserves smaller weighted meshes
under the existing user-forced hardware mode. Default ordinary draws, rigid props, flex/eyes and
cvars retain their behavior. Oversized groups require complete strip certificates and matching
runtime fingerprints; unsafe static-fallback state fails closed. The earlier dynamic-only and
static-only prototypes are superseded. Final DLL 5e626e34 passes cold default NPC/two-skin and
arms checks; the actual final GMA passes force1 PM skins 0/8 with full body/arms visible, no errors
and exit zero. Final Release passes 20 CTests/277 Python tests (7 skips), including the standalone
GPL policy test. The reviewed 998-file GMA matches final source/DLL, with 28 changes and no
removals. Final client 18232 also passes secure dedicated multiplayer, with Airi and first-person
hands visible, unchanged cslua/cheat restrictions and successful debug rendering/deny probes.
GitHub main includes release 4d9257c; hidden Workshop 3829070317 carries
0.0.0-dev.20261031090927+39890cf1. The published archive matches all 998 tested payload files.
Policy and measured acceptance are in
[ADR 0053](decisions/0053-oversized-hardware-skinning.md) and
[TESTING.md](TESTING.md#oversized-hardware-skinning-item-24).

The requested multiplayer change is **done**: loader 0.9.0 implements a verified RTX-owner
script bootstrap without changing `sv_allowcslua`, removes the shipment's `-insecure` request and
keeps other community scripts under engine permissions. RTXDebug separates local rendering
configuration from commands requiring single-player, cheats and insecure mode. Offline validation
passes 16 catalog cases, 7 config cases, 6 Lua tests covering 14 scenarios and 2 player-body cases.
Prototype 7 joins a genuine 64-bit dedicated server with VAC secure mode active, `sv_allowcslua 0`,
cheats off and no `-insecure`; reconnect and a gm_construct/gm_flatgrass round trip pass. RTXDebug
rendering apply/restore works, unsafe evaluation/cvar changes are denied and unrelated local Lua
remains blocked. Full Release checks pass (19 CTests, 277 Python tests), and the reviewed GMA passes
the same dedicated-server probes and a normal single-player launch. Main 64e9913 and both CI jobs
are green; hidden Workshop 3829070317 carries 0.0.0-dev.20261031074244+74044194. No universal
VAC/server-policy guarantee follows from this controlled session. The helper-bearing shipment
requires loader >=0.9.0; a Workshop-only update cannot replace the installed bootstrap. Policy and acceptance
criteria are in [ADR 0052](decisions/0052-scoped-rtx-multiplayer-bootstrap.md) and
[TESTING.md](TESTING.md#multiplayer-bootstrap-and-rtxdebug).

QoL requests 15 and 23 are **done**: project startup text and loader 0.8.1 main-menu diagnostics.
The source/edit locations and bootstrap requirement are in [ADR 0050](decisions/0050-startup-text-and-main-menu-diagnostics.md).
The latest bounce-default request uses maximum 12/minimum 1 across all default sources
([ADR 0051](decisions/0051-path-bounce-defaults.md)).

QoL requests 17, 19/19.1 and 20 are **done**: optional geometry normals for imported world models, AME original
material labels and workspace selection handoff, and a dedicated motion-importer tab. Offline
behavior checks cover the changes; the user explicitly waived in-game validation for this batch.

Milestones with their acceptance criteria. Mark items here as they start and finish, and log the
change in [CHANGELOG.md](../CHANGELOG.md).

| # | Status | Scope | Done when |
|---|---|---|---|
| M0 | **done** (2026-10-27) | Repo on top of `origin/main`; AGENTS.md, docs, decision records, CHANGELOG; CMake presets + `build.ps1`; `test.ps1` + convention check; Steam depot tools (from the prep scripts); vendored gmapack | `tools\test.ps1` passes: conventions, Python tests, C++ build + CTest |
| M1 | **done** (2026-10-27, Codex, `m1-bootstrap`); [report](handover/M1-report.md), [brief](handover/M1-handover.md) | Inert bootstrap `loader/proxy`: complete System32 forwarding, main-game/Chromium host gate, off switches, EXE entry hook, guarded log; installer and smoke comparison | Debug/Release CTest 4/4, 16 proxy cases, 23 installer checks; all five PoC launches reach gm_construct with matching normalized output; tools unchanged; 2,877 depot files match after install and uninstall; PoC restored/uninstalled |
| M2 | **done** (2026-10-27, Claude, `m2-core`; merged into `main` with M1) | `nl_core`: GMA v1-v3 + LZMA reader (LZMA SDK, public domain), manifest schema 1, path rules, discovery (Workshop folder, `appworkshop_4000.acf`, `addonnomount.txt`, allowlist, local and dev sources), planner; `nlctl` CLI | Unit tests pass: 62 cases, and Debug/Release CTest 6/6 with M1 merged; outputs match `gmapack.py` on the same archives (`nlctl_crosscheck_gmapack`); read-only parse of all installed Workshop archives reports no errors: 753/753 (672 plain, 81 LZMA-wrapped; 104,847 entries); a full `nlctl verify` of the 81 legacy items matches every CRC and footer, one item having 4 bytes of padding after its trailer ([RESEARCH.md](RESEARCH.md) section 5) |
| M3 | **done** (2026-10-27, Claude, `m3-deployer`; merged into `main`); [ADR 0007](decisions/0007-transactional-deployment.md) | Deployer: staging, CRC32 + SHA-256 checks, atomic swap, journal, backups, rollback, `uninstall-loader.ps1` | Fault-injection tests (killed mid-deploy) leave a consistent state: the deployer killed by `TerminateProcess` before each of the 54 + 59 + 26 + 35 changes of a first deployment, an upgrade, a rollback and an uninstall, and the same failed or interrupted in process (with interrupted recoveries), always ends in the old or the new state. Re-runs are no-ops: 0 file-system changes, journal untouched. Uninstall leaves the PoC verifying as vanilla: `poc_deploy_check.ps1` found all 3,113 files and folders identical and 2,877 depot files OK. Debug/Release CTest 12/12, 94 `nl_tests` cases; an independent review's nine findings fixed before the merge |
| M4 | **done** (2026-10-28, Codex with Claude's parts 1-2 and review, `m4-activation`; merged into `main`); [report](handover/M4-report.md), [review](handover/M4-review.md), [brief](handover/M4-handover.md), [ADR 0008](decisions/0008-activation-at-startup.md), [ADR 0009](decisions/0009-startup-deployment-last-good.md) | `package_runtime.py` builds a runtime package from the user's fork build; start-up deployment with keep-last-good; activation: preload, config layers, env vars, launch arguments; status report | On the PoC with local packages: start-up deployed runtime A in 4.8 s and Remix initialised (runtime log, 34 runtime DLLs from the package folder); a config switch deployed and activated B; `nlctl rollback` brought A back and the hold kept it; RTX off used System32's `d3d9.dll` at `mat_dxlevel 95` (`-dxlevel` does not persist). Debug/Release CTest 15/15, 120 core cases. The path-traced frame needs the fixes' fixed-function shader DLL and moved to M5's acceptance |
| M5 | **done** (2026-10-28, Claude, `m5-rtx-fixes`; merged into `main` with M6); [plan](handover/M5-plan.md), [report](handover/M5-report.md), [ADR 0010](decisions/0010-rtx-session-extras.md), [ADR 0011](decisions/0011-lua-addon-folders.md), [ADR 0013](decisions/0013-rtx-only-addons-hidden-without-rtx.md) | RTX fixes on vanilla: `gmcl_RTXFixesBinary` / `gmcl_rtxwater` as `lua-binary-module`, `rtx-remix/mods` as root files, session-scoped console variables, the engine patch sets (`patches64`) applied in memory at module load, `stdshader_dx6` override; Lua companion | On the PoC with two local packages: gm_construct path-traced like `GarrysMod_RTX_c` at a pinned camera (block_diff 0.90, inside capture noise); the user's gm_csgosafehouse save at their camera: 3.18-3.24 against 0.83 between two reference frames, with runtime, fixes, configs and mods byte-identical and the rest on the woven chair backs under a different GMod build (2026.09.15 vs 2026.10.26; [RESEARCH.md](RESEARCH.md) section 13). RTX off: System32 `d3d9.dll`, no patches, override or session variables, and the fixes' add-ons hidden in memory (ADR 0013). Debug/Release CTest 16/16 |
| M6 | **done** (2026-10-28, Claude, on `m5-rtx-fixes` with M5; merged into `main`); [report](handover/M6-report.md), [ADR 0012](decisions/0012-distribution-route.md) | Workshop route: private-visibility upload test of a runtime package, LZMA-wrapped downloads, two-phase update with restart prompt | Route chosen with evidence ([ADR 0012](decisions/0012-distribution-route.md) answers ADR 0002's open question): GMod's `gmad.exe` refuses `native/manifest.json` and DLLs ("Not allowed by whitelist"), so native packages are released as downloads and allowlisted as local sources; the Workshop stays a supported source (LZMA-wrapped items deploy since M3). Two-phase update: `status.json` lists each package's source and Workshop update time, and the Lua companion asks for a restart once when Steam has a newer version (LuaJIT tests). Private upload test run on 2026-10-28 with the user's approval ([ADR 0015](decisions/0015-workshop-route-for-native-packages.md), superseding part of 0012). GMod's `gmpublish` accepted a native package packed with `gmapack`, as hidden item 3829070317. Steam served it back byte for byte, start-up deployed it from the Workshop folder, and an update deployed at the next start. GMod itself will not mount such an item, so its Lua comes through the loader's add-on folders (ADR 0011) |
| M7 | **done** (2026-10-28, Claude, `m7-field`; merged into `main`); [plan](handover/M7-plan.md), [report](handover/M7-report.md) | Field test on the user's install: snapshot and rollback scripts; coexistence with DXVK `d3d9.dll`, GModPatchTool's `vulkan-1.dll`, MMD Hotloader, Jolt | In the field install with the user's 44 add-ons: RTX on loaded the package's `d3d9.dll` (not the user's DXVK) and System32's `vulkan-1.dll` (not `bin\win64`'s), path-traced, with every M5 extra and the MMD Hot Loader; RTX off loaded the user's DXVK, mounted the same 44 add-ons (the fixes' hidden) and matched the no-loader baseline frame (block_diff 0.015); Jolt is not loaded either way. `field_snapshot.py rollback`, one command: clean, 76 kept files and the registry as before, 2,877 depot files OK |
| R1 | **done** (2026-10-28: review by Codex on `r1-review`, triage and fixes by Claude on `r1-fixes`; merged into `main`); [brief](handover/R1-handover.md), [prompt](handover/R1-codex-prompt.md), [report](handover/R1-report.md), [triage](handover/R1-triage.md), [ADR 0014](decisions/0014-r1-hardening.md). Result: 29 findings (12 P0), all triaged; every accepted one fixed with a regression test; one answered by the user (R1-025); in-game RTX on/off checks on the PoC passed | Independent review of the whole repository before the loader goes into the field install for good: the code that runs in `gmod.exe`, deployment and its inputs, the tools that touch real installs, tests, docs and licences | Codex's report gives every finding a severity (P0-P3) and a failure scenario, and covers every file in scope. Claude's triage accepts or rejects each finding with a reason. Accepted P0 and P1 findings are fixed, tested and merged |
| R3 | **done** (2026-10-29: review by Codex on `r3-review`, triage and fixes by Claude on `r3-fixes` and `r3-001`); [brief](handover/R3-handover.md), [prompt](handover/R3-codex-prompt.md), [report](handover/R3-report.md), [triage](handover/R3-triage.md), [ADR 0034](decisions/0034-the-runtimes-build-inputs-recorded.md), [ADR 0035](decisions/0035-restore-automatically.md). Result: 14 findings and the user's R3-015 (the sky's update interval) and R3-016 (limbs in bind pose on Modern House); 13 fixed with tests, R3-010 rejected, R3-002 kept as designed. R3-001 fixed as the user decided: the package's files are put back, what was in their place kept (loader 0.6.0). R3-016 traced in the live game to Modern House RTX's `r_forcehwlight 1`, fixed in that item and confirmed in the field install; R3-017 (a `DXVK_CONFIG_FILE` over 259 characters drops every layer, as the published package's did without an NVIDIA GPU) fixed with short copies of the layers ([ADR 0036](decisions/0036-remix-layers-as-short-copies.md)). The runtime check found the shipped `d3d9.dll` built from more than `runtime/patches`, now recorded | Robustness, stability and bug review of everything since R1: the code in `gmod.exe`, the runtime's sky patch, the build and publish toolchain with `packages/` and Git LFS, the companion, licences, the tools that touch installs | Every finding triaged with a reason; accepted ones fixed and tested; the package differs from the published one only by the fixes |
| R2 | **closed** 2026-12-21, its first measure not reached (from 2026-10-29, Claude: field rounds on the user's install, then the classic layer's last 15 options; the user, 2026-12-21: "Review and merge all items"; [report](handover/r2-parity-report.md), [ADR 0447](decisions/0447-classic-options-no-runtime-reads.md)) | Behaviour and rendering parity with `GarrysMod_RTX_c` in the field install. The last item (the user, 2026-10-31: map the classic layer's 15 options the current runtime no longer has, the old exposure, local tonemap and bloom options, `occluderTextures`, `finalizeWithACES`; [R6 report](handover/R6-report.md)), finished 2026-12-21 at the user's request: neither the runtime of patches 0001-0145 and 0147 nor the classic install's own `d3d9.dll` declares any of them (14 from the RTX fixes' stock `dxvk.conf`, written for NVIDIA's older Remix; one a nightly's texture category), so they did not shape the classic picture R2 measured; none is mapped or brought back, the layer leaves them out with its effective values unchanged in the PoC, and every runtime build checks that each layer key is an option the runtime declares (`tools/remix_layer_options.py`). Bringing back the old auto exposure, local tonemapper or sky-occluder category is the user's choice as new work. Done before: the start-up crash (ADR 0018), settings that reset (ADR 0021), the classic settings as defaults (ADR 0020), the session guard, one RTX menu tab, the guide (ADR 0022), the debug module; round 3: the pseudo player fixed again (classic defaults v3), the Emissives mod shipped (Water has no effect, Poolday stays out), Modern House RTX as its own hidden Workshop item 3829275998, played in the field (ADR 0023); round 4: Model Hotloader 2.3.1 with its natives and the other four add-ons bundled, rebuilt from their sources at every publish, and loader 0.3.0's module dependencies load its runtime from `lua\bin` (ADR 0024); round 5: unsubscribing from the Workshop item uninstalls its package, with no rollback copy left (loader 0.3.1, ADR 0025). Round 6: Model Hotloader's install check accepts the runtime the loader loads from `lua\bin`, fixed in its repository and taken into the RTX package with `package_content.py --addon-file` (ADR 0026). Round 7: content packages from any subscribed Workshop item load without the allowlist, native code still only from it (loader 0.4.0, ADR 0027); Draconic Base's motion-blur line no longer repeats; `poc_session.py --workshop` waits for the Workshop mount before the map. Round 8: ReShade in RTX sessions, a Vulkan layer from the RTX package with settings of its own, the Direct3D 9 ReShade kept out and never written (loader 0.5.0, ADR 0028); the companion in six languages from reviewable gettext files (ADR 0029), and the Remix menus (Alt+X) in the same six from the runtime fork (runtime-b5); FSR and the Neural Radiance Cache load again, and without an NVIDIA GPU Remix picks its own preset (ADR 0030); `poc_session.py --fps`. Sky and weather (branch `sky`): the runtime's physical sky with a time of day from the map's own sun, a clock, a moon and stars, and the runtime's twelve weather presets scaled for GMod's maps, in the RTX Remix tab (ADR 0031); `poc_session.py --lua`/`--lua-shots`. Then the real Moon (NASA maps, lit as a sphere, eight phases), a night sky image (Night Sky HD LE's sharp stars, galaxy and nebulae, or the procedural sky), lunar and solar eclipses by stage, and Remix's fog presets under Remix settings (runtime-b6, ADR 0032). Then one repository builds everything: every part's inputs in `packages/` (Git LFS), the runtime fork's changes as patches in `runtime/`, `build_package.py` and the CI package workflow, no hooks in other repositories (ADR 0033) | The pool rooms render like the classic install at a pinned camera: **not reached**. Last measured on 2026-10-29: 14.90 against 0.60 between repeat captures, a uniform warm cast whose cause was not found ([RESEARCH.md](RESEARCH.md) section 19), and not measured again. Repeating it would take the classic install, replaced on 2026-10-30, rebuilt from its backup (RESEARCH.md, "Classic map mods as content packs"), which lacks the Remix runtime and some of the mods, with the runtime `a8e39d93` it had then. Settings persist: **holds** (ADR 0021). The requested add-ons ship: **holds** (rounds 4-8) |
| QoL | **in progress** (from 2026-10-29: Codex Astra; [brief](handover/QoL-handover.md)) | Translation batch **done** (2026-10-30; [report](handover/QoL-report.md)): audit and localization of every bundled add-on interface ([ADR 0038](decisions/0038-complete-bundled-interface-translations.md)); quality-of-life changes the user asks for, on the state the brief describes (loader 0.6.0, the RTX package `+8beef27e`) | Each change tested (`tools\test.ps1`, the PoC for in-game behaviour), documented, merged and pushed; a report in `docs/handover/QoL-report.md` |
| R4 | **done** (2026-10-31, Claude; loader 0.10.1, [review](handover/R4-review.md), field release run there) | Review of Codex Astra's QoL batch (loader 0.6.0 to 0.10.0, runtime patches 0005-0013, the GPL native changes, the companion and add-on Lua, tools and CI), fixes with tests, a field QA run on the user's install, the agent skills in [skills/](../skills/README.md), a GitHub release | Every finding triaged with a reason, accepted ones fixed and tested; the field install runs the release; `main`, the Workshop item and the release agree |
| R5 | **done** (2026-10-31, Claude, `r5-qol` with `r5-glass` and `r5-stability`, merged into `main` as `cff3c67`; [handover](handover/R5-qol.md), [stability proposal](handover/R5-stability-proposal.md); field QA passed on the published package) | The user's QoL report: the night sky line on modern_house, broken glass that is inert, never breaks again and never goes, Workshop model packs that must always provide their models, the RTX normals checkbox, the content pack skill's checks, and a proposal (not implemented) for stability on machines with little memory | Each item fixed and tested, checked in the game; the stability proposal handed to the user |
| R6 | **done** (2026-10-31, Codex through the Claude Code plugin, Claude as project manager; [plan](handover/R6-plan.md), [report](handover/R6-report.md); loader 0.11.0; PoC release QA, tier measurements and the field map-load check passed) | The stability proposal's 1-6, 8, 9 and 11, and performance tiers for the Remix defaults (the user's request: defaults for performance and stability, not the best consumer GPU) | Each task merged with tests; checked in the game; published |
| C-16 | **done** (2026-10-31, Codex through the Claude Code plugin, Claude as project manager; [plan](handover/C16-plan.md), [report](handover/C16-report.md); measured and tuned on the PoC, [ADR 0069](decisions/0069-tuned-adaptive-eye-emission.md)) | Anime characters' eye whites keep a steady brightness when the light changes: scene-adaptive emission in the runtime, written by the PBR tool | Measured on the PoC across bright, dim and dark scenes; packs updated; published |
| G1 | **done** (2026-11-01, Codex through the Claude Code plugin, Claude as project manager; [plan](handover/G1-plan.md), [report](handover/G1-report.md), [ADR 0070](decisions/0070-glass-overhaul.md); every cause, walking and running, map glass and the 50-pane scene checked on the PoC, the old system measured as the baseline; irregular breaks at the user's request) | A glass overhaul: every cause of a break scatters glass, breaks follow the impact, damage shows cracks, many broken panes and piles cost nothing visible (a dedicated Jolt world for broken glass) | Each case checked on the PoC against the old system; published |
| R7 | **done** (2026-11-01, Codex through the Claude Code plugin, Claude as project manager; [plan](handover/R7-plan.md), [report](handover/R7-report.md); loader 0.12.0, ADRs 0081-0084; each point checked on the PoC) | The user's report of 2026-11-01: transparent materials that render black (Columbina's mask), a report when a crash ends the game, broken glass pushed and broken by players, props, ragdolls, bullets, blasts and falls (one way), and the diagnostics' memory warning and add-on list | Each point checked on the PoC; published |
| R8 | **done** (2026-11-01, Codex through the Claude Code plugin, Claude as project manager; [plan](handover/R8-plan.md), [report](handover/R8-report.md); runtime patch 0018, ADRs 0085-0086; each point checked on the PoC) | The user's report after R7: character noise from the alpha fix, vanilla graphics add-ons under RTX (GShader Library), the falling-glass cost, glass collision levels, follow-up hits on fractured glass, the Backrooms work's fixes, vanilla characters in bind pose again | Each point checked on the PoC; published |
| Later | — | Signed manifests (authenticity), bootstrap self-update, URL + SHA-256 sources, more package kinds | — |

C-16 (2026-10-31): the runtime's scene-adaptive emission (C16-A) and the PBR writer, staged-pack
migration and package preservation (C16-B) are integrated. Measured on the PoC with Robin, the eye
white over the cheek went from 0.52-0.88 by day and 46 at night (fixed emission) to 0.77-1.38 by day,
0.70 at night and 1.04 in a lamp-lit room, with the ratio tuned to 25
([ADR 0069](decisions/0069-tuned-adaptive-eye-emission.md), superseding
[ADR 0068](decisions/0068-adaptive-eye-emission-publishing.md)'s provisional `1/0.18`). The packs:
[report](handover/C16-report.md#packs).

## Risks being watched

QoL requests 21–22 and 3–4 are implemented and validated: explicit diagnostic opt-in and welcome
dismissal, a live toolgun screen after upscaling, and layered model cutouts/outline suppression.
The complete package passes GPU acceptance and repository checks; see the QoL report for evidence.

| Risk | Plan |
|---|---|
| Workshop items with native files | `gmad.exe` will not pack them, but a `gmapack` archive uploaded with `gmpublish` is accepted and served intact, tested privately ([ADR 0015](decisions/0015-workshop-route-for-native-packages.md)). GMod's [Workshop rules](https://wiki.facepunch.com/gmod/Steam_Workshop_Rules) have no rule about file types. GMod itself cannot mount such an item, so its description must say it needs the loader, or it may be flagged as broken. Downloads stay a fallback ([ADR 0012](decisions/0012-distribution-route.md)) |
| VAC and in-memory patches | General patch sets require `-insecure`. Since loader 0.9.0 RTX sessions launch without it so they can join secure servers, and the RTX package's seven reviewed render-only recipes apply there ([ADR 0052](decisions/0052-scoped-rtx-multiplayer-bootstrap.md)); the RTX fixes module patches and hooks the engine in those sessions too. The user's decision (2026-10-31): multiplayer is a must-have, upstream garrys-mod-rtx-remixed runs without `-insecure` as well, and no ban has been recorded. `"patch_sets": {"allow_rtx_render_patches": false}` turns the recipe exception off (RTX then stays off without `-insecure`, R4) |
| Launch arguments cannot be added from inside the process | Fall back to documented Steam launch options |
| `stdshader_dx6.dll` loaded by full path | Redirect hook, else journaled on-disk override with hash checks |
| Remix bound to a non-system `vulkan-1.dll` in the field install | `prefer_system_vulkan_loader` preloads System32's; confirmed in the field install (M7) |
| The Remix runtime crashes on exclusive-fullscreen mode switches | RTX sessions run in a borderless window ([ADR 0018](decisions/0018-rtx-sessions-in-a-borderless-window.md)); the runtime fix belongs in the `dxvk-remix-gmod` fork |
| Redistributing NVIDIA binaries (DLSS, NRC, ...) publicly | Check licences before any public package |

## Native package addon cards (2026-10-30)

Loader 0.7.0 adds the requested warning suppression and blue addon cards for deployed native
Workshop packages ([ADR 0039](decisions/0039-native-package-addon-presentation.md)). The implementation
and PoC evidence are in [the QoL report](handover/QoL-report.md#native-package-addon-cards-2026-10-30).

## Native map glass (2026-10-30)

The Modern House glass batch adds persistent debris for native breakable brush panes, with native
map behavior preserved and bounded mesh synchronization ([ADR 0040](decisions/0040-native-map-glass-debris.md)).
See the [QoL report](handover/QoL-report.md#modern-house-map-glass-2026-10-30) for validation and delivery.

## Hotloader shader compatibility (2026-10-30)

The DepthWrite batch routes material registration and depth views according to the active shader
family ([ADR 0041](decisions/0041-hotloader-remix-depth-materials.md)). See the
[QoL report](handover/QoL-report.md#hotloader-depthwrite-shader-errors-2026-10-30).

## Existing Remix installation migration (2026-10-30)

Loader 0.8.0 archives recognized RTXLauncher leftovers and restores known edited depot files from
verified stock sources in the same transaction as deployment ([ADR 0042](decisions/0042-legacy-remix-migration.md)).
Validation uses a fresh pinned Xenthio install under out; RTX_c is now our implementation.

## Player body, arms and shadows (2026-10-30)

Separate first-person view models from primary-space player bodies, remove captured shared-player
categories from the defaults, and scope self-shadow materials to a private body proxy. The RTX tab
adds translated shadow and render-height controls ([ADR 0043](decisions/0043-player-body-viewmodel-and-shadows.md)).

## Remix settings persistence (2026-10-30)

Prevent unset Common Remix sliders from becoming startup zeros, make GMod startup replay explicit,
and preserve native settings on failed Save or Reload ([ADR 0044](decisions/0044-remix-settings-persistence.md)).
The panel's six translations include the ownership and save guidance. Validation and delivery are
recorded in the [QoL report](handover/QoL-report.md#remix-settings-persistence-2026-10-30).

## R6 T1: loader layers and GPU policy (2026-10-31)

In progress on `r6-t1-layers`: fix loader Remix layer precedence, select performance tiers from
the GPU, and add the opt-in GPU crash-dump switch ([brief](handover/R6-T1-loader-layers.md)).

Implementation finished in this worktree: all R6 T1 tier/layer/diagnostic code and documentation
are ready for review, uncommitted at the project manager's instruction. Release native CTests
pass (23/23); the full Release gate is blocked only by 21 existing field-snapshot tests whose
throwaway HKCU fixture creation is denied by this sandbox. Integration and real-runtime QA remain
with the project manager; see the R6 T1 validation record in TESTING.md.

## R6 T4: runtime memory diagnostics (2026-10-31)

Proposal 8 is implemented on `r6-t4-runtime` as runtime patch 0015: shared VRAM collection, snapshots
at cuts/five-minute intervals/device loss, a local schema-1 crash marker before Sentry and
device-lifetime OMM warning limits ([ADR 0065](decisions/0065-runtime-memory-diagnostics.md)).
Build/import and offline validation are recorded with the runtime in [runtime/README.md](../runtime/README.md).
Camera-cut/driver sampling and induced device loss remain for the project manager's game QA;
T4 does not launch Garry's Mod or modify an install.

The runtime rebuild/import, all 22 runtime unit tests, deep input verification and the combined
package check are done. Repository Release checks pass 333 Python tests (two skips) and 22/23
CTests; the remaining guard-cache long-path failure reproduces on unchanged `7759c43`, while all
22 guard cases pass from a shorter executable path ([TESTING.md](TESTING.md#r6-t4-runtime-memory-diagnostics)).

T1 independent-review fix pass (2026-10-31): all seven findings addressed on `r6-t1-layers`, with
regressions for fallback write failures, forgiving diagnostic config, off-mode rearm, unknown-GPU
overrides, effective menu tiers, malformed adapter descriptions and the combined user-list budget.
The earlier sandbox/HKCU validation limitation above belongs to the initial pass; the fix-pass
validation record below in TESTING.md records the current full-access run. Integration, actual
runtime option checks and GPU fault capture remain with the project manager.

T4's independent-review fix pass is complete on its branch: missing or unsafe runtime build
configurations stop before import; patch 0015 records all six omitted staged test sources, adds
heap locality/driver totals/pending OMM counts and flushes an early crash marker under the existing
single-handler gate. The Release rebuild imports only the changed `d3d9.dll`; all 27 runtime unit
tests and the 1,008-file package check pass. Repository Release checks pass all 23 CTests and 333
Python tests (two skips) with the unchanged guard executable relocated under `out/tmp` for its
known long-path limitation. No game session was run; runtime GPU acceptance remains with Claude.

T4's second-review fix pass is complete: budget-drop logs retain free VRAM, the previous budget,
use and thresholds; crash markers/logs preserve the escaped queue reason, use PID-specific
temporaries and two short replacement retries, and bound heap snapshots. Fresh setup invokes
Python/Meson after the repository's MSVC environment; a configure-only scratch build matches all
95 Release options and was removed. The single Release rebuild imports only `d3d9.dll`.
All 27 runtime unit tests, deep input verification, the 1,008-file package check and repository
Release checks pass (23 CTests, 333 Python tests, two skips; the same short guard-test path).
T2's integration reader ignores the additional I7 fields; loader code remains unchanged.

## C-16 A: scene-adaptive emission runtime (2026-10-31)

Completed on `c16-runtime` as patch 0016: optional opaque `emissive_adaptive_intensity`, the actual
auto-exposure scene Yf through a nonblocking readback ring and shared raytracing constants, unchanged
64-byte material records, fixed fallback, five options, cut/interval observations and the shipped
MDL declaration ([ADR 0067](decisions/0067-scene-adaptive-emission.md)).
The Release runtime is rebuilt/imported; all 28 runtime unit tests, deep input verification, the
1,023-file package check and repository Release checks pass (24 CTests, 376 Python tests, two skips).
Integration, actual GPU readback/log acceptance and Robin eye-white brightness measurements/tuning
remain with Claude under the [C-16 plan](handover/C16-plan.md). C16-A runs no game and touches no
install, user configuration or upstream fork; see [TESTING.md](TESTING.md#c-16-scene-adaptive-emission).

R11-A's fixes/companion implementation and native/Lua/Release checks are **complete locally** on
`r11-autopbr` / `codex/r11-autopbr`; Source conversion stays opt-in and imported game maps default
on. PoC frame inspection now peaks below 1 ms in Construct/Flatgrass/Canals. **Acceptance is partial**:
the unconditional authored-material priority requirement needs a runtime resolution change outside
R11-A's assigned paths. See [the report](handover/R11-A-report.md) and
[ADR 0091](decisions/0091-automatic-pbr-fallbacks.md). Nothing was merged, pushed or published.

## Renderer frame time (2026-11-27)

Published to Workshop item 3829070317 from `d68b753e`. Repeated props can share their ray-tracing geometry, Enhanced No horizon skips covered lower-cloud work, and post effects pass color directly to the next filter. The PoC courtyard gained rendered FPS and the walking hallway sample was slower. [Combined runtime and measurements](handover/repeated-mesh-frame-report.md)

## Broken glass on large maps (2026-11-28)

Task GL imports only the BSP collision needed for broken glass. Agency and nine other Workshop
maps above 256 MiB finished native world construction offline. In the PoC on gm_csgoagency the debris world was Jolt
and one round left 290 pieces, with no error line ([ADR 0277](decisions/0277-read-only-bsp-collision-for-glass.md)).
Published as `0.0.0-dev.20261128112110+264866ef` from `f19183d9`. [GL handover](handover/glass-big-maps-report.md)

## Performance round 1 (2026-11-29)

The user's request of 2026-11-29: higher FPS and less VRAM in RTX sessions, for their own game (an RTX 5090 at
3840x2160 with frame generation) and for players at the minimum of 8 GB, with the same picture and every gain
measured. Step 1, the baseline and a ranked list of candidates, is
[perf-round-1-baseline.md](handover/perf-round-1-baseline.md). The user picked frame time 1, 2 and 5 and VRAM A and C;
they are built on `perf-round-1` (Codex coded the runtime and the fixes' module, Claude the glass loop, the reviews
and every game session) and measured in [perf-round-1-report.md](handover/perf-round-1-report.md): at 1920x1080 on the
low tier, where the processor limits, 1.1-5.4 ms a frame less with all five; at 3840x2160 the GPU sets the frame
once they are in; 67-284 MB less VRAM by day. Merged and published on 2026-11-30 at the user's word.

**Open candidates** (measured cost, nothing built; the numbers and how they were measured are in the baseline):

| # | What | Measured cost | Expected gain (inferred) | Risk |
|---|---|---|---|---|
| 3 | The runtime's own work per draw on Source's render thread: category lookups per texture, queueing hash jobs, copying draw records, texture processing | 1.6 ms a frame on gm_construct, 2.9-3.8 ms on Modern House RTX, 4.1-4.3 ms on gm_csgoagency | 0.4-0.9 ms on the big maps | Medium: every draw passes here |
| 4 | Static geometry's merged acceleration structure is rebuilt in full every frame while nothing moves | 67,316 triangles a frame in Modern House's courtyard, 581,792 on gm_csgoagency; 0.5-0.9 ms of GPU commands at 4K | Up to 0.5 ms where the GPU limits | Medium to high (ADR 0276's code) |
| 6 | The Model Hotloader's per-frame Lua (`MMDHL.Shadows`), 0.44 ms a character | 1.75 ms with four characters | Up to 1 ms; shows only once candidate 1 is in | Low to medium |
| 7 | Light updater helpers on maps with fewer than 256 lights are all drawn every frame | gm_construct: 1.0-1.3 ms of Lua; silenced: median 4.60 to 4.21 ms, 99th percentile 7.6 to 6.4 ms | Drawn from native code: up to 0.4 ms and the long frames. The bounded list measured only 2 % and has ADR 0144's limit | Medium |
| 8 | The outline scan (`nativeloader_model_layers`) reads 256 material slots every frame | 0.25-0.39 ms of Lua, the largest hook in the user's game; silencing it changed no frame time | Main-thread headroom only | Low |
| B | The game's own full-screen render targets get their memory at creation | 685 MB at 3840x2160, 172 MB at 1920x1080 (19 targets) | Up to those figures; count first how many a frame never uses | Medium |
| D | After a switch between the two skies, both keep their targets | 2.07 against 1.85 GB of targets at 4K | 0.2 GB or more, for players who switch | Low |

**Options with a trade-off** (each needs the user's decision and a before/after picture; none is built):
characters' textures compressed on the GPU (they are uncompressed, 45-144 MB a character); a smaller Enhanced sky for
the low tier (its targets are 396 MB of the 681 MB an 8 GB card's settings hold); opacity micromaps off or with a
smaller budget (0.33-0.57 GB in the PoC, 1.2-1.5 GB in the user's session; off costs 3 % where the GPU limits); frame
generation at two presented frames (off altogether: 65.3 to 74.5 rendered FPS, 0.27 GB less); fewer direct-light
samples and less radiance cache training (more noise in motion).

**Seen in passing, not yet checked:**
- The fixes' client module ships without optimisation (`/Od`, the pinned `ReleaseWithSymbols` configuration; an
  optimised build has 69.76 % less code). An optimised build is a separate change to measure alone
  ([report](handover/perf-round-1-report.md#found-on-the-way)). Built and measured on 2026-12-01
  ([report](handover/perf-fixes-optimised-report.md), ADR 0291).
- On this computer's CPU (two unlike halves) the four-character scene ran 20 % faster with the game kept on one half,
  and gm_csgoagency 4 % slower. To be checked again once candidate 1 is in; a setting for the game's processors would
  be a loader idea for the next loader release.
- The long frames that remain on gm_csgoagency after the glass loop (21 ms against a 16.7 ms median) are not
  explained.
