# Model Hotloader: relaxed fingers on ragdolls, experimental fingers hidden, GitHub issue 47 (2026-12-20)

Claude, a worker of the coordinating session, on the branch `hotloader-fingers-47` (from `origin/main` at `cb55c178`).
Decisions: [ADR 0436](../decisions/0436-experimental-finger-settings-on-a-hidden-tab.md) (the experimental finger
settings on a hidden tab, off by default), [ADR 0437](../decisions/0437-relaxed-fingers-survive-server-side-bone-changes.md)
(relaxed fingers on ragdolls) and [ADR 0438](../decisions/0438-a-player-model-keeps-its-body-group-preset.md) (a player
model's body-group preset, GitHub issue 47). Package only: the Model Hotloader's Lua and catalogs; no native change.

## The brief

The user's requests of 2026-12-20, three of them for this branch:

1. "The physical finger function and the finger touch surface function is buggy, please move them to a hidden tab and
   make default off."
2. "The relaxed finger function does not work on ragdoll. The fingers are not moved or in a relaxed state at all.
   Ragdoll still just have flat palm and fingers." Their settings: the joints on, Finger curl 100, finger contact and
   physical fingers off, physical fingers' quality 1 (Relaxed only), anatomical ranges, body weights, limpness 50 and
   sleep on.
3. GitHub issue 47: a body-group preset (the Body groups window, a preset "New" made the default) applied to NPCs, but
   the character used as the player model kept its default parts (a belly marking the preset hides still showed).

## Relaxed fingers (request 2)

**Cause.** Reproduced in the PoC (run A) with the user's settings on Linlong: hung from the chest and lying on the floor,
the fingers curled as ADR 0298 measured, and the carrier's bones and the drawn PMX bones agreed (index MCP 46, PIP 27
at curl 100; 19 and 0 at curl 0). Then one server-side `SetEyeTarget` on the ragdoll (what EEER's eye tracking and the
Eye Poser do) left all 30 finger bones at zero and both hands flat, for good; one server-side `ManipulateBoneAngles` of
the head did the same to the lying ragdoll. The server's first change to any bone of a ragdoll reaches each client as
the entity's whole manipulation table, which puts every bone the client turned back to the server's value, zero for a
finger nobody posed there. `anatomy.lua` read that zero as the Finger Poser's pose and never touched the hand again.
The user's game runs EEER, whose server code turns the eyes and other bones of ragdolls; the PoC, without such an
add-on, never changed a ragdoll's bones on the server, which is why the earlier rounds' runs showed curled fingers. The
suspects in the brief (the physical fingers work, the palm-sized hands, the bone mapping, sleep, the client not seeing
the ragdoll) were each checked in run A and are not it: with physical fingers off `hands.lua` holds nothing, the
fingers were posed on a sleeping ragdoll and the drawn bones followed the carrier's.

**Fix** (ADR 0437): a finger read back at zero where `anatomy.lua` set it was put back by the server, and every finger
of the hand is set again in the same frame, a resting hand too (it is otherwise not stepped); a finger at another angle
is another tool's, the hand is left to it with this file's angles on its other bones put back to zero, and it is this
file's again once the tool puts every finger back to zero. A failed step or a missing bone is a separate, final flag.

**After** (run C, the branch's files over the deployed package): the server's `SetEyeTarget` and a head change leave
both hands curled (the same angles to the degree); 266 server changes of the head in 4 s, every rendered frame checked
(575), drew the index finger's MCP at 45.7 in each and no zero manipulation in any; a finger the server turned to
(0, 40, 0) stayed the tool's. Run C also showed that the server sends later changes bone by bone: the tool's one finger
left this file's angles on the hand's other fingers, which then stayed curled after the switch went off. The rule
that puts them back when a tool takes a hand came from that run; run E (the final code, plain Sandbox) shows it: the
tool's finger alone on that hand (the other 14 bones at zero, the other hand curled), the hand curled again at the
tool's reset, and both hands flat with the switch off; 591 frames drawn during the 266 head changes, none flat.

**With the joints off** the relaxed fingers do not run (they are part of the Dynamic Ragdoll Collision Joint, ADR
0295): the switch's off puts every finger this posed back, and the hand is the model's flat bind pose (runs A and C).
**The wrist and gravity**: the finger model is unchanged; its offline scenarios (tenodesis, gravity's sag palm up and
down, rest, contact) pass as before, and the hanging hand (palm towards the body) and the hand lying palm up differ
as gravity does (index MCP 46 and 43, PIP 27 and 21).

Evidence (untracked, the worktree's `out/hlfb/evidence/`): run A `shot-01-hang_curl100_left.png`,
`shot-02-hang_curl0_left.png`, `shot-03-hang_after_server_eyes_left.png` (flat), `shot-05-floor_after_server_manip_left.png`
(flat), `shot-06-hang_joints_off_left.png`; run C `shot-01-fix_hang_curl100_left.png`, `shot-02-fix_hang_curl0_left.png`,
`shot-03-fix_hang_after_server_eyes_left.png` (curled), `shot-05-fix_floor_after_server_manip_left.png` (curled, palm up),
`shot-06-fix_hang_joints_off_left.png`.

## The experimental finger settings (request 1)

ADR 0436: Fingers touch surfaces and the whole Physical fingers section moved from the Dynamic Ragdoll Collision Joint
sub-tab to an **Experimental fingers** sub-tab of the library's Physics & Performance tab (and a section of that name
on Utilities > Character Models). It shows only while `mmdhl_experimental_fingers` is 1 (each player's own console
variable, archived, 0) or while one of its settings is on (this player's finger contact, the host's physical
fingers), so nobody keeps a buggy setting on without seeing where to turn it off. Fingers touch surfaces now defaults
to 0, and a player whose saved value is still the old default 1 moves to 0 once
(`mmdhl_realistic_ragdoll_client_defaults`); a value set after that stays. Physical fingers were already off by
default. Each tab's Restore Defaults restores its own settings. Run C: the tab hidden by default, shown at
`mmdhl_experimental_fingers 1` (`shot-08-ui_experimental_tab_shown.png`; `shot-07` the hidden state), hidden again at 0
(the library went back to the Dynamic Ragdoll Collision Joint), shown while finger contact is on.

## GitHub issue 47 (request 3)

**How presets reach spawns.** A preset is client data (the library entry's settings). The library panel's spawn buttons
send the preset chosen in its Body group menu (the default preselected) with the request; the server applies it once
(`mmdhl.ApplyBodygroupState`), each part a carrier bodygroup that every player sees. Ragdolls and NPCs keep it.

**Why the player model missed it.** Two causes, both reproduced in run B (the deployed package, Enhanced PlayerModel
Selector (Workshop 504945881) copied into the PoC for the run, and Character A, a placeholder for an imported test
character, whose default preset hides parts 9-11, markings on the belly):

1. Enhanced PlayerModel Selector, which the Hotloader's own client asks to apply the model 0.2 s after Use as player
   model, and Sandbox's player class at each spawn set every bodygroup from `cl_playerbodygroups` ("0": every part as
   authored) after the preset. 0.3 s after Use as player model the client and the server had the authored parts; after
   a respawn the preset was back (the Hotloader's restore runs after the gamemode's pass).
2. A character chosen with a player model selector, or at the next map (the server keeps a player's selection for one
   map), is attached by `AttachRegisteredPlayer` with no preset at all: forgetting the selection and respawning gave the
   authored parts.

**Fix** (ADR 0438): `materials.lua` sees such a pass begin (group 0, the carrier's single-model group, set on a
player) and `actors.lua` puts the chosen preset back the next tick when the parts are what `cl_playerbodygroups`
gives (a tool's single part, or a pass that sets other parts, stays); the server asks the player's client which preset
(`mmdhl_player_parts`) when it attaches a character without parts, and the client answers with the panel's last choice
for the player model (kept in the library entry as `playerBodygroups`; `false` when it was the default) or else the
default preset; the client also says it again when the Body groups window saves the presets of the character that is
its player model. The server takes an answer only for the player's current player-model character, at most ten a
second and 512 parts.

**After** (run C with Enhanced PlayerModel Selector in the PoC, run E without it): the preset's parts on the client and
the server 0.3 s and 3 s after Use as player model, after a respawn, after a forgotten selection and a respawn (the
registered path), and after the default changed in the editor (parts 9-11 shown, 12 hidden at once, and after a
respawn). Run D frames the belly with the weapons put away (the worktree's `out/hlfb/evidence/runD_belly_after_epms/`):
`shot-01-belly_default.png`, the default preset, the markings hidden a few seconds after Use as player model with
Enhanced PlayerModel Selector; `shot-02-belly_probe.png`, the default changed to a preset that shows them (and hides
part 12), at once; `shot-03-belly_probe_respawn.png` after a respawn; `shot-04-belly_default_again.png` back.
Run F is the same with the deployed code (`out/hlfb/evidence/runF_belly_before_epms/`): `shot-01-belly_default.png`
shows the markings the default preset hides, as the issue reports; the changed default did not reach the player model,
and after a respawn the player model showed the preset of the spawn request, not the new default.

## Tests

- `tools/tests/test_hotloader_anatomy.py`: `fingers_wiped` (a whole-table update while the hand moves and while it
  rests; a tool's finger in a whole table and in a one-bone update, the hand released to the tool and taken back at its
  reset; off puts every finger back) and `client_defaults` (the one-time move, the defaults, when the tab shows). The
  harness's convar stub gained `SetString`. Both fail on the code before this branch; the 37 earlier scenarios pass.
- `tools/tests/test_hotloader_player_parts.py` (new, with `hotloader_player_parts_harness.lua`): `sweep`, `pace`,
  `client`, `panel` (materials.lua, actors.lua and bodygroups.lua loaded whole, the panel's `Place` as a slice of
  ui.lua). Each fails on the code before this branch.
- The related suites pass: hands, server, active, bone pose, the add-on catalogs (`test_addon_i18n.py`), the client
  Lua size limit (`test_client_lua_size.py`).
- The offline gate, `tools\test.ps1 -SkipNative -Config Release` (with this worktree's Release build for `nlctl`),
  passed: the conventions and 3,000 Python tests. A last change after it (the client's answer sent even when reading
  its presets fails) passed the player-parts, server, client-size, render-guard and inputs suites.

## The PoC runs

The PoC (`<PoC install>`, the public build), the RTX package deployed there on 2026-12-19
(`0.0.0-dev.20261219090009+e78e1bad`, whose Model Hotloader files equal `origin/main`'s), gm_construct at 1920x1080,
RTX on, under `out\r10\poc.lock`; the driver `out/hlfb/poc_hlfb.py` with a scratch server add-on (`nl_hlfb_qa`), and
for the branch's code a `zz_hlfb_dev` add-on that includes the changed files after the deployed ones (and supplies the
four new English phrases the deployed catalog lacks). Everything it changed was put back after each run: the add-ons,
`native-loader/config.json`, `cfg/client.vdf` and `cfg/server.vdf`, the two characters' library entries and
`recent.json`; `poc_session.py` restored the field's settings in the shared `config.cfg`.

| Run | Code | What |
|---|---|---|
| A | deployed | relaxed fingers: curl 100 and 0, a server change of the eyes and of the head, the joints off |
| B | deployed, Enhanced PlayerModel Selector | issue 47: Use as player model, respawn, the registered path, a changed default |
| C | branch, Enhanced PlayerModel Selector | both, and the hidden tab |
| D | branch (final), Enhanced PlayerModel Selector | issue 47 with the camera on the belly, the weapons put away |
| E | branch (final), plain Sandbox | both, and the hidden tab: the same results, a tool's single finger and its reset |
| F | deployed, Enhanced PlayerModel Selector | run D's steps before the fix |

## Not tested

- Multiplayer: a second client and a dedicated server (the parts message only reaches a server that pools it; the
  player's own view and other players' view read the same networked bodygroups).
- EEER itself in the PoC (its effect was simulated with the server-side `SetEyeTarget` and bone changes it makes); the
  Finger Poser tool itself (simulated with server-side bone changes).
- The Utilities page's Experimental fingers section in the game (the library's tab was checked; the section follows
  the same rule from the page's own Think).
- The Dynamic Active Ragdoll's own finger file (`active_hands.lua`), which has the same weakness (any changed bone ends
  its hand for good); it is experimental and was not changed.

## Draft reply to the reporter (GitHub issue 47)

Written by the lead at the merge; posted only on the user's word.

> Thanks for the report and the screenshots. The Model Hotloader put your body-group preset on ragdolls and NPCs, but
> when you used the character as your player model, Enhanced PlayerModel Selector (and Sandbox at every respawn) set
> every body group again from your `cl_playerbodygroups` setting a moment later, so the preset was gone. The next
> update of the RTX package keeps it: your player model shows the preset you chose on the panel when you clicked Use
> as player model, otherwise the character's default preset, after a respawn, at the next map, and as soon as you
> change the preset in the Body groups window.

## Questions for the user

1. **The hidden tab.** It shows with `mmdhl_experimental_fingers 1` in the console, or while one of its settings is on.
   Is a console variable the way you want to reach it? The changelog names only Fingers touch surfaces (physical
   fingers stay unannounced, ADR 0419) and does not name the console variable.
2. **Relaxed fingers without the joints.** They run only while the Dynamic Ragdoll Collision Joint is on (ADR 0295).
   Should Relaxed fingers work on their own?
3. **NPCs from the spawn menu's NPC tab** still get the authored parts: only the library panel's buttons send a preset.
   Should they get the character's default preset too (the server would ask the spawning player's client, as for the
   player model)?
4. **The Dynamic Active Ragdoll's hands** (`active_hands.lua`) give a hand up when any of its bones changes, so EEER's
   server changes end them too. Apply the same rule there?
