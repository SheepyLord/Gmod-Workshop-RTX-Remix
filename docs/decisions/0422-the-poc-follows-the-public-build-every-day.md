# 0422. The PoC follows the public build every day

- **Status** Accepted 2026-12-17 (the user: "like the dev catch up, make PoC catch up with the public build of gmod in
  the future").
- **Builds on** [0417](0417-the-dev-branchs-test-copy-refreshed-every-day.md) (steamcmd and
  `tools/steam/update_branch_copy.py`, the dev branch's copy refreshed every day),
  [0399](0399-releases-checked-on-the-dev-branch-and-scanned-whole.md) (the checks before an upload),
  [0308](0308-the-loader-on-the-main-branches.md) (the main branches' layout: `<root>\gmod_win64.exe`).

## Context

The PoC, the copy every development session and most in-game checks use (AGENTS.md rule 1), was the x86-64 branch's
build of 2026-11-12, made once from the field install and never updated. The field game moved to the public branch
in December, Facepunch announced the x86-64 branch's end on 2026-12-02, and the PoC no longer showed what players
run: its depot files could not be checked against the field's manifests, and every check of the public build needed
the separate copy on the overflow drive.

## Decision

1. **The PoC is the public (default) branch's build**, refreshed every day with the same tool and steamcmd login as
   the dev copy (`update_branch_copy.py update --branch public`), by a second Windows scheduled task, "GMod RTX public
   branch copy refresh", at 06:30 under the user's account, after the dev copy's at 06:00. The shared test lock keeps
   a refresh from changing the PoC under a test; its record is `<PoC>\steamapps\branch-copy.json`.
2. **The switch from the x86-64 build** validated every file with steamcmd and removed the x86-64 build's files the
   public build does not list: its two `gmod.exe` launchers under `bin\`, its engine and game modules in `bin\` and
   `bin\win64\`, and seven default spawn lists, using the x86-64 build's depot manifests of 2026-12-02. What is not a
   depot file stays: the loader's two DLLs in `bin\win64`, `native-loader`, the deployed runtime, the Remix configs and
   the tests' own files. The game is `<PoC>\gmod_win64.exe` now; `poc_session.py`, `smoke_test.ps1`,
   `install-loader.ps1` and `poc_activation_check.ps1` find it by themselves.
3. **steamcmd is always told the branch**, `-beta public` included: without it, steamcmd installed the dev branch it
   had used last for the app into the PoC, which had no app manifest yet (the first try of the switch, caught by the
   tool's branch check and undone by the second run).
4. Checks of the x86-64 branch use its copy on the overflow drive (`GarrysMod_X64`, not refreshed); the x86-64
   branch is on its way out.

## Consequences

- The PoC runs what most players run, and a PoC session's depot check can use the field's manifests whenever both
  are on the same build.
- Tests that relied on the PoC being the x86-64 build (the `winmm.dll` route at the executable's entry point) need
  the x86-64 copy; the loader's own tests do not use a game.
- A GMod update reaches the PoC by the next morning; a test that needs a fixed build pins its own copy.
