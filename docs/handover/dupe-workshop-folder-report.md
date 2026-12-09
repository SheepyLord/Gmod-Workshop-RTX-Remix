# The duplicator with the Dynamic Active Ragdoll, and the Workshop folder at a map's start (2026-12-08)

Two Model Hotloader bugs the user reported on 2026-12-08, given to this side session by the coordinating session:

1. With the Dynamic Active Ragdoll on (`mmdhl_active_ragdoll`, the experiment that is off by default and still
   withheld from the changelog, the README and the Workshop page), the duplicator did not work.
2. The library's Workshop folder sometimes needed the window's Refresh before it showed.

Branch `hotloader-dupe-tab` from `origin/main` `5fce871f`, worktree `out/worktrees/dupe`. Package only
(`packages/model-hotloader`). [ADR 0377](../decisions/0377-workshop-models-listed-before-the-scans-checks.md) (the
Workshop folder), [ADR 0378](../decisions/0378-copies-of-what-the-active-ragdoll-has-are-the-games-own.md) (copies).
At the user's "Merge and publish" (2026-12-08) pushed to `main` as `af8a43d5` (a fast-forward) and published from the
worktree as `0.0.0-dev.20261209041908+369e666c` (result "uploaded", one change note: the commit's neutral subject and
the Workshop folder's changelog line).

## What was wrong

### The duplicator

GMod's Duplicator tool, driven the tool gun's way in the PoC (its trace and mask, Sandbox's `CanTool`, the tool's
`RightClick` and `LeftClick`, then `dupe_save`'s `util.TableToJSON`; a server add-on and a client probe, below):

| Case (switch on unless said) | Before (published package) | After (this branch) |
|---|---|---|
| A prop, switch off and on | copied, saved, pasted | the same |
| A Hotloader citizen nothing touched, a Hotloader ragdoll, switch off and on | copied, saved, pasted; on, the citizen's paste carried a `manipulate_bone` (the face module's turned chest) | copied and pasted with no bone turns of the engine's |
| The body the player sees after a hit hands a citizen to the engine | **dupe of 0 entities**, the paste made nothing; the tool still reported a copy | the citizen: copied, pasted alive with its health (35 of 40) |
| That body as the citizen's corpse (killed), at once and 5 s later | **0 entities** | an 18-body ragdoll, loose, pasted lying |
| A ragdoll brought to life (Bring to life) | copied with gravity off on all 18 bodies and the face module's morphs (weights 0.65 in all); **the paste hung in the air** | gravity on, no morphs of the engine's; pasted lying |

Why:

- With the switch on, every hit, push or pull hands a living Hotloader NPC to the engine (the default), and what the
  player sees is a `prop_ragdoll` that stands in for it (`takeNPC`). That body is `DoNotDuplicate`, so that a save
  holds the character once, as its hidden NPC. GMod's duplicator leaves such an entity out of its walk
  (`GetAllConstrainedEntitiesAndConstraints`), and the tool's `RightClick` returns true all the same: a copy of
  nothing. When the NPC dies the same body is its corpse, and it kept the mark.
- The duplicator saves each physics object's frozen state and gravity. The engine holds a placed body frozen, and the
  game's physics moves a driven body with gravity off (`active_drive.lua`): its copy pasted frozen or floating.
- The face module writes morphs, eye offsets and turns, a turned chest and an eye target on the characters it has;
  the duplicator saves them, and a paste kept them for good.

Advanced Duplicator 2 is not installed in the user's game (no Workshop item, no add-on folder) and was not tested.

### The Workshop folder

The library is listed when `library.lua` loads, at the client Lua's start, before the Workshop scan knows any package,
so no entry has a Workshop origin and there is no Workshop folder. The scan starts a second after `InitPostEntity`;
its discovery is short, but it asked for the library to be listed again only when its reconciliation ended, and that
looks at every file of every Workshop model, paced at 4 ms a frame since ADR 0328: more than a minute in the user's
game. The Refresh button listed the library after the discovery, which is why it helped.

## What changed

- **Copies** (`active.lua`, `active_face.lua`; ADR 0378): while the switch is on, two wrappers put in once when
  active.lua loads, after the Model Hotloader's own in persistence.lua:
  - the duplicator's walk copies the body that stands in for a living NPC as that NPC (`M.CopiedAs`), which waits
    under the body's hips; the body itself stays `DoNotDuplicate`, so a save still holds the character once;
  - `duplicator.CopyEntTable` gives a body the engine has its bodies loose and the gravity they had before the engine
    (`st.keep`), and puts the face module's writes into the copy as they were before it (`F.CopyOwn`: its morphs at
    their earlier weights, the eyes' offsets and turns, the chest's turn, the eye target), leaving what another writer
    changed since. The entities themselves are not touched.
  - `died` clears the corpse's `DoNotDuplicate`.
- **The Workshop folder** (`workshop.lua`; ADR 0377): a reconciliation started by a scan that found other packages
  than the libraries list asks for the listing once at its start, after `W.IndexReplacements` and before its paced
  checks, and at its end only when a model became the player's (`adopted`). No timer. A reconciliation from outside a
  scan lists at its end, as before.

## Tests

- **LuaJIT harnesses.** `hotloader_active_harness.lua` has a made-up duplicator (its walk, which leaves out what may
  not be copied, and the table its EntitySaver makes, with the Hotloader's native state) and GMod's `table.Copy`, and a
  scenario `copies`: off, a copy is the body as it is; on, the stand-in body is copied as its citizen, the driven body
  loose with gravity (the body left as it is), the corpse as itself, a woken ragdoll loose, a living character's face
  morph, chest and eye target as before the face module, a morph and a bone another writer changed kept; off again,
  nothing changes. `hotloader_workshop_install_harness.lua` has `scan_lists_first` (the listing asked for in the
  reconciliation's first step, run once while the checks go on, none at the end; outside a scan at the end; none for
  the packages already listed). Each fails on the code before this branch (the first at "a copy of the body the player
  sees is a copy of its character", the second at "no listing asked for before the checks").
  `test_hotloader_active.py` 80 tests, `test_hotloader_workshop_install.py`, `test_hotloader_library_refresh.py`,
  `test_hotloader_library_rows.py`: OK.
- **PoC** (`<PoC install>`, gm_construct, `--addons`, hidden desktop, `out/r10/poc.lock` held; scratch driver,
  probes and QA add-on in the worktree's `out/dupe/`, not tracked):

  | Run | Package | What |
  |---|---|---|
  | base1 | published `0.0.0-dev.20261207203649+c4a2a46c` | the tool on a prop, a citizen and a ragdoll, switch off and on, a woken ragdoll, a taken citizen: all copied and pasted; the switch-on citizen paste carried a `manipulate_bone`; a pasted woken ragdoll hung in the air |
  | base2 | published | the cases of the table above, before |
  | fix1 | this branch, `0.0.0-dev.20261208dupe1` | the same cases, after |
  | wsbase, wsfix | published; this branch | the Workshop folder with each look at a model's file slowed to 150 ms |

  Workshop folder, the library window opened 0.2 s after `InitPostEntity` (seconds after the client Lua's start):

  | Run | `InitPostEntity` | packages known | folder shown |
  |---|---|---|---|
  | base1 | 2.00 | 3.13 | 3.75 |
  | base2 | 7.27 | 10.93 | 12.24 |
  | fix1 | 6.91 | 10.65 | 11.16 |
  | wsbase (slow disk) | 3.29 | 4.85 | 20.04 (the checks ended at 14.15) |
  | wsfix (slow disk) | 2.48 | 4.06 | 10.63 (the checks ended at 17.63) |

  The library was listed once per run (its revision 1 at the start, 2 after the scan) before and after the change.
  The slowed looks also slow the listing itself (two looks at each cached model's manifest): about 6 s of the time
  between "packages known" and "folder shown" in both slow runs. In the user's game the checks take more than a
  minute (ADR 0328), so the folder now comes that much earlier.

- `tools\test.ps1 -Config Release` in the worktree: exit 0 (CTest 64 of 64, Python 2,753 tests, 15 skipped). The report's
  numbers were filled in afterwards; `tools/check_repo.py` passed again on the final text.

## Not tested, limits

- Advanced Duplicator 2 (not installed; its own walk and copy do not go through these wrappers; only what it takes
  from the entities reaches it, the corpse no longer `DoNotDuplicate`).
- A save and load (`gm_save`) with characters in the engine's hands: the same duplicator functions, not run.
- A living character's copy right after a hit that was handed back: in the runs the citizen was still in the engine's
  hands eight seconds after a blow (lingering), and the harness covers the face module's records.
- A multiplayer server; the user's field game and its large library (the slow disk was simulated in the PoC).
- The package built for the PoC carries the Lua before two comment-only edits (ADR numbers); no behaviour differs.

## For the merge

- ADR numbers 0377 and 0378 were free on `origin/main` and in the other worktrees on 2026-12-08; check again.
- Commits: the Workshop folder with its changelog line; the duplicator fix under a neutral subject that does not name
  the experiment, with no changelog line (the user's rule for it).
- `packages/model-hotloader/files.json` re-imported for the changed files, `<repo>` in their entries;
  `python tools\inputs.py verify --part model-hotloader`: 0 problems.
