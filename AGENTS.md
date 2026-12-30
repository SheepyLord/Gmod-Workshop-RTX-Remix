# AGENTS.md

Every session loads this file. Keep it under 15 KiB. Put history in the handover.

## What this repo is

A **native loader for vanilla 64-bit Garry's Mod**. Install `winmm.dll` and `wsock32.dll` in `bin\win64\`.
At startup the loader reads local and Workshop `.gma` packages, deploys their payloads and loads
RTX Remix before the engine creates its Direct3D 9 device.

[Architecture](docs/ARCHITECTURE.md) · [Components](docs/COMPONENTS.md) · [Installs and toolchain](docs/ENVIRONMENT.md)

## Status (2026-12-29 UTC)

- Loader 1.1.1 supports default, prerelease, dev and x86-64. Workshop item 3829070317 follows `main`.
- RTX/Source switch (PR 64, ADRs 0597–0651). Dynamic Active Ragdoll is on and announced (ADR 0578).
- **Physical fingers** ship off. Keep out of the changelog, README and Workshop page until the user decides (ADR 0419).
- Keep `sounds` recordings out of git pending the user's decision. Package builds use `out\inputs-alive\sounds` (ADR 0538).
- VR V1–V4 and V6–V8 merged, V5 skipped ([V4 report](docs/handover/VR-V4-report.md)). See rule 11.
- Read the latest [handover](docs/handover/README.md) for your task. See [roadmap](docs/ROADMAP.md),
  [decisions](docs/decisions/README.md) and [research](docs/RESEARCH.md).

## Repo map

- `loader/` contains the C++20 core, bootstrap proxies, RTX client, render guard, `nlctl.exe` and tests.
- `companion/` supplies Lua and translations. `packages/` holds package inputs. `runtime/` patches `d3d9.dll`.
- Native modules live in `engine_guard/`, `fs_accel/`, `glass/`, `vr/`, `audio/` and `delirium/`.
- `tools/` covers builds, checks, publishing, CI, test copies and GMod MCP. `skills/` covers PBR and content packs.
- `dist/` holds bundle files, `third_party/` vendored code and `.github/` workflows and issue forms.
- `fluid/` holds the game's side of simulated fire, smoke and blood, with a native module.

## Rules

1. **Develop against the PoC install**, `<SteamLibrary>\steamapps\common\GarrysMod_PoC`: a byte-exact vanilla copy of the public build, refreshed every day ([ADR 0422](docs/decisions/0422-the-poc-follows-the-public-build-every-day.md)); a session there holds the main checkout's `out\r10\poc.lock`. The field install `...\common\GarrysMod` is the user's real game: change it only when the user asks in this conversation, after backing up what you will touch. Never write in `GarrysMod_RTX_c` (our implementation since 2026-10-30, no classic RTX baseline) or `GarrysMod_RTX_c_backups`; prepare a fresh legacy fixture under `out` for migration tests.
2. **Never write Steam's files on disk.** Depot files in any install stay byte-identical ([`verify_install.py`](tools/steam/verify_install.py.md) proves it); what we need differently happens in memory or through a declared, journaled override. The user's one exception: restore recognized RTXLauncher modifications to hash-verified stock bytes, the old bytes archived first in the deployment transaction ([ADR 0042](docs/decisions/0042-legacy-remix-migration.md)). Never patch an otherwise vanilla depot file.
3. **Never touch Remix `user.conf`**, and never destroy a file the user edited (compare hashes first). A package's `replace-owned` file that changed is put back, what was in its place kept (`native-loader\backup\edits`, or `backup\originals`, put back when the package goes); a `create-only` file the user changed stays theirs ([ADR 0035](docs/decisions/0035-restore-automatically.md)).
4. **Native code is opt-in.** Only allowlisted packages may deploy or load it ([ADR 0003](docs/decisions/0003-native-trust-allowlist.md)); a package from any other subscribed Workshop item may hold content only ([ADR 0027](docs/decisions/0027-content-packages-from-any-subscription.md)). Subscribed means Steam's record names a subscriber, not merely installed: any server can make the game download an item ([ADR 0111](docs/decisions/0111-content-packages-only-from-subscribed-items.md)). Do not loosen the allowlist, the path rules or the off switches without a new decision record the user agreed to. Never commit a private key the loader trusts (ADR 0320).
5. **Ask before external actions, changing Steam settings or launch options, or deleting user data.** The following permissions apply.
   - **Only a person merges to `main`** ([ADR 0661](docs/decisions/0661-only-a-person-merges-to-main.md)). Once the [scoped checks](#build-and-test) pass, push your own branch and open the PR without further approval. Report what changed, what ran and any gaps. Never push `main`, merge a PR or enable auto-merge. Ask before force pushes or tags (`v*` publishes a release).
   - **Standing permission** ([ADR 0019](docs/decisions/0019-agents-push-main-and-update-workshop.md)): with the tests passed, agents update the project's Workshop items (3829070317 from `main`) and upload hidden test items ([ADR 0023](docs/decisions/0023-content-packages-and-modern-house-item.md)) without asking.
   - **Never remove or delete anything on the Workshop until the user says the project is done**, test items included ([ADR 0015](docs/decisions/0015-workshop-route-for-native-packages.md)). Making an item public, or publishing another real package, needs the user's go-ahead.
   - **Item 3829070317 is the distribution item** ([ADR 0016](docs/decisions/0016-one-workshop-item-kept-current.md)). At each commit, merge and push of `main`, git hooks run [`publish_workshop.py`](tools/publish_workshop.py.md), which builds the package here and uploads it when its content changed: every change to its inputs (`packages/`, `companion/`, the add-ons in `fluid/`, `glass/`, `fs_accel/` and `vr/`: `REPO_INPUTS`) goes out, so test it on a branch first. An add-on's own repository never reaches the item. Install the hooks once per clone (`--install-hooks`; they run Git LFS's too, and refuse a push without git-lfs). The checkout that publishes needs a Release build of its own (`tools\build.ps1 -Config Release`): the package is checked with its `nlctl.exe`. A checkout that lacks the item's last upload publishes nothing. When a round has landed on `main`, fast-forward the main checkout (`git merge --ff-only origin/main`): that uploads it.
   - **A hold** (`publish_workshop.py --hold "<reason>"`, [ADR 0362](docs/decisions/0362-a-hold-keeps-the-workshop-item-as-it-is.md)) stops every upload, from any checkout, until `--unhold`. Release a hold only on the user's word.
   - **Only a person starts GitHub's package workflow** (`package.yml`), for a release; never start it yourself ([ADR 0106](docs/decisions/0106-the-rtx-package-built-on-github.md), [ADR 0108](docs/decisions/0108-releases-built-on-github-by-hand-development-built-here.md)). `publish_workshop.py --from-ci` uploads that run's `.gma` within two days, before it expires ([ADR 0113](docs/decisions/0113-every-actions-artifact-expires-after-two-days.md)). Start `build.yml` only for a release being prepared or when the user asks (ADR 0114); change its tag-only lines only with `test_build_workflow.py`.
   - **Before an upload or a loader release** ([ADR 0399](docs/decisions/0399-releases-checked-on-the-dev-branch-and-scanned-whole.md)): start the package on the dev branch's test copy too (content packs: default branch only, ADR 0657) and report a break there to the user; have Windows Defender check the `.gma` and its unpacked files, or the release's `.zip` and its unzipped files ([`av_check.py`](tools/av_check.py.md), [steps](docs/TESTING.md#before-an-upload-or-a-loader-release-the-dev-branch-and-windows-defender-2026-12-14), [docs/releases/](docs/releases/README.md)).
   - **Every upload's change note carries the changelog in full** ([ADR 0222](docs/decisions/0222-the-workshop-change-notes-carry-the-changelog.md)): each `CHANGELOG.md` entry added or reworded since the last one, in Steam's markup and ASCII, in further notes past 8000 characters. `publish_workshop.py` writes it (`--show-notes` previews).
6. **No binaries in git, except the RTX package's inputs in `packages/`** ([ADR 0033](docs/decisions/0033-one-repository-package-inputs-in-git-lfs.md)): xz-compressed in Git LFS, only through `tools\inputs.py import`, our own modules only through `tools\ci\repo_builds.py refresh` (ADR 0126), but `delirium/`'s (GPL-3.0-only as built) as `packages/delirium-physics/README.md` says. No game files, build outputs or `.gma` packages anywhere else; tests generate their fixtures. Mind the LFS quota (10 GiB of storage and of downloads a month; a pushed object is never freed): import only what a part ships.
7. **Licences.** This repo is MIT. `garrys-mod-rtx-remixed` is GPL-2.0: read it for behaviour, do not copy its code into this repo's code; its shipped files and our interface changes stay in `packages/fixes` under that licence, a separate part the package aggregates. The translated interface data in `companion/i18n/addons` is GPL-2.0 too; the package carries its catalogs and `COPYING` ([ADR 0038](docs/decisions/0038-complete-bundled-interface-translations.md)). Third-party code goes in `third_party/<name>/`, byte-identical, with its licence file; a part in `packages/` keeps its source's licence beside it. The repo is public: a part holds only what may be redistributed.
8. **Parallel milestones stay apart.** Each runs on its own branch in its own git worktree and only touches the paths its brief in `docs/handover/` assigns. Shared docs (CHANGELOG, ROADMAP, COMPONENTS, RESEARCH, TESTING) get additive edits only.
9. **Temporary and build files stay inside this repo, under the git-ignored `out\`** (the user's instruction): builds in `out\build\<preset>`, extra git worktrees in `out\worktrees\<name>`, test scratch in `out\tmp`, evidence in `out\<purpose>\`. Never the system temp folder or a sibling folder: Windows Defender blocked builds and test hosts there. Never change a Defender setting or add an exclusion.
10. **No account names or absolute local paths in tracked files**, commit messages, change notes, Workshop text or briefs for other agents: the repo is public. No `C:\Users\<name>\...`, no drive path to a checkout, its sibling folders, a Steam library, a game install or a model folder. Write a path relative to the repo or a placeholder: `%USERPROFILE%` (or `~`), `<repo>`, `<modding>` (the folder above a checkout), `<SteamLibrary>`, `<PoC install>`, `<field install>`, `<models>`; put it in before you quote tool output. `check_repo.py` fails on account names and on local paths in a `packages/<part>/files.json` (`tools\inputs.py origins --fix` rewrites those). Some files (docs/ENVIRONMENT.md, some tools' defaults) still hold such paths: add none, and replace them in the lines you touch.
11. **VR** is single-player only. A VR milestone reaches `main` only when the user approves it, and the next one starts only when the user asks. VR test runs leave SteamVR running and unchanged and take both shared locks (rule 1's and `out\vr\vr.lock`).

## Build and test

**For ordinary PRs, run the smallest check that can catch the regression.** This overrides blanket
"run before every change" instructions in `tools\test.ps1` and its docs. Respect the user's test limits.
Aim for under two minutes for small edits. Once relevant checks pass, open the PR without waiting
for unrelated suites or asking permission to skip them. For big tasks, the test, build process must
be optimized to avoid wasting compute, time and token. 

- **Docs, comments or wording** — review the diff, links and any formatting or translation placeholders.
- **Lua, defaults, config or tools** — run the relevant harness, test case or module. For a toggle, check
  the initial value and explicit override. If no test exists, do a focused static check and say what it covers.
- **Package inputs** — update the affected index with `tools\inputs.py import` (rule 6 applies) and verify that part only.
  Related docs, tests and index updates keep the same scope. No C++ build for a Lua-only fix.
- **Native changes** — reuse the Release build. Build affected targets with
  `cmake --build --preset win64-release --target <target>` and run matching tests with
  `ctest --preset win64-release -R <pattern>`.
  For shared code, trust, updates or deployment, cover affected callers and failure paths.

Expand coverage only for a concrete risk. Reuse valid results. Fix regressions and rerun
only affected checks. Report unrelated failures separately. Never treat skipped checks as passes.

Reserve **full suites, whole-package builds and game runs** for explicit requests and required
release or upload checks. `tools\test.ps1 -SkipNative` still runs every Python suite. Before uploads and
releases run `tools\test.ps1 -Config Release` once and keep all rule 5 and [release checks](docs/TESTING.md).

Use [hidden desktops](docs/TESTING.md#tests-on-a-hidden-desktop) for tests. Example from the repo root
for an MMD light change in PowerShell with Python 3.10+. Native builds use VS 2022, CMake and Ninja.

```powershell
python tools\lib\hidden_desktop.py -- python -m unittest discover -s tools/tests -p test_lights.py
tools\check.ps1  # the checks above for what the branch changed; repeats no pass (tools\check.py.md)
```

**A crash counts only on a quiet machine** (the user, 2026-12-23): one whose session record does not say so
(`crash_evidence`) is logged as inconclusive, without a cause ([rule](docs/TESTING.md#a-crash-counts-only-on-a-quiet-machine)).

## Documentation duties (every change)

[Repository conventions](tools/check_repo.py.md)

- Every script (`.ps1 .psm1 .py .bat .cmd .lua .sh`) has `<script file name>.md` beside it: what it does, usage,
  inputs/outputs, side effects, exit codes. Update it with the script.
- Every C++ module folder (one with a `CMakeLists.txt`) has a `README.md` naming each source file.
- `docs/COMPONENTS.md` lists every folder under `loader/` and `tools/`. Relative Markdown links resolve.

Keep these records current as well.

- A line under `## [Unreleased]` in `CHANGELOG.md` for every user-visible or design-relevant change (new
  component, changed behaviour, fixed bug, new rule), the player's side first: the next upload posts it in full.
- A new file in `docs/decisions/` for each design decision; never rewrite an accepted one, supersede it.
- `docs/ROADMAP.md` when a milestone item starts or finishes; for each round, a dated entry at the top of
  `docs/handover/README.md` (branch, evidence, next step).
- `docs/RESEARCH.md` for facts you had to dig for (file:line, measured numbers).

## Glossary

| Term | Meaning |
|---|---|
| Field / PoC | User's Steam install / vanilla test copy |
| Bootstrap | `winmm.dll` on x86-64. On root `gmod_win64.exe` branches `wsock32.dll` hands off to it (ADR 0324). |
| [Package](docs/PACKAGE_FORMAT.md) | `.gma` with `native/manifest.json` or layout 2 under `data_static/native-loader-package/<id>/` (1.1.0+) |
| Payload | Files deployed outside GMod's virtual file system |
| Runtime | The user's Remix `d3d9.dll` fork and dependencies |
| [Journal](docs/ON_DISK_LAYOUT.md) | `native-loader\state.json` records deployments, hashes and backups |
| Capability | Check `status.json`'s `capabilities` array, never the version. Missing means none. |
| Signed file | Loader verifies `<file>.sig` with purpose-specific keys for `render-recipes` or `loader-update` (ADR 0320) |
