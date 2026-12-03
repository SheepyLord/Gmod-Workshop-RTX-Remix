# build_delirium.ps1

Builds `gmsv_nldelirium_win64.dll`, the engine of the Model Hotloader's Dynamic Active Ragdoll
([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md),
[ADR 0305](../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md)): this repository's module
[`delirium/native`](../../delirium/native/README.md) linked with Delirium Physics at the commit `pins.json` names.
GitHub's package workflow runs it in its `delirium` job; for development it is run here and the result stored in
[`packages/delirium-physics`](../../packages/delirium-physics/README.md).

```powershell
tools\ci\build_delirium.ps1 [-Test] [-RunUrl <run>] [-Work <folder>]
tools\ci\build_delirium.ps1 -Source <a clone at the pinned commit> -RustRoot <folder with rustup\ and cargo\> -Test   # without fetching
tools\ci\build_delirium.ps1 -UpdateLock        # after a change of the crate's dependencies
```

| Parameter | Meaning |
|---|---|
| `-Out` | Where the file goes, as `<part>\<path in the part>` (default `out\ci\built`) |
| `-Work` | The engine's source, the crate's copy and the build (default `out\ci\work-delirium`); `TEMP`/`TMP` point to its `tmp` |
| `-Source` | A clone of the engine already at the pinned commit, with no change in the pinned paths, instead of fetching it |
| `-RustRoot` | A folder holding a Rust install as `rustup\` and `cargo\` (`RUSTUP_HOME`, `CARGO_HOME`), instead of the one on `PATH` |
| `-RunUrl` | Recorded with the file |
| `-Test` | Also runs the crate's tests: the engine with no game (a made-up carrier stands, is shot, falls, is pushed through its colliders, pulled, gets up from its front and its back, is stepped beside others) |
| `-UpdateLock` | Resolves the crates again and writes the new `Cargo.lock` back into `delirium\native`; without it the lock file is used as it is (`--locked`) |
| `-Jobs` | Parallel compiler jobs (default 4) |

Relative `-Out`, `-Work`, `-Source` and `-RustRoot` folders are taken from where the script is started.

## What it does

1. **The engine at the pin** (`pins.json`, `delirium`: repository, commit, paths): fetches that one commit with git
   (which checks every object against the commit's hash) into `<Work>\clone`, or checks that `-Source` is at it
   and clean. Only the pinned paths are copied to `<Work>\upstream`: the engine, its data readers, its C
   interface, the two stand-in data files the interface embeds, and of the playroom its `getup.rs` with the two
   recorded get-up motions beside it. The rest of the playroom, its assets and the plugins stay out. A workspace
   file is written beside them with just those crates and the engine's own `[workspace.package]` values.
2. **The four changes to the engine's source.** First (`pins.delirium.zero`, ADR 0325; one place, or the build
   stops) two functions are put into the C interface before `nm_agent_keyframe`: `nm_agent_zero_angles`, which reads
   and sets the zero pose of an agent's joints (the angles its behaviours bring a joint back to when they have
   nothing else for it), and `nm_agent_zero_from_incoming`, which sets it for a mask of joints from the pose the
   agent was given, read as the engine reads such a pose. The engine takes the zero pose from the pose its agent is
   made in, a carrier's bind pose, and has no other way to set it. Next the exact edits of `pins.delirium.edits`
   (ADR 0330), each text replaced in as many places as its `count` says, or the build stops: `recentre-at` and
   `recentre-at-cm` (the engine's recentring of a joint at the turns a given pose has, the parts left as they are),
   `elbow-floor` (an agent's elbows aimed no straighter than a floor it is given), `elbow-floor-c` (the C functions
   `nm_agent_elbow_floor` and `nm_agent_recentre_from_incoming`) and `shot-look` (a shot's reaction knows the attacker
   the agent was given). Then, in the C interface's files (the new functions among them), `extern "C" fn` becomes
   `extern "C-unwind" fn` (`pins.delirium.unwind`; at least 191 entry points, or the build stops). A fault inside
   the engine then unwinds into the module, which catches it and ends that one body, instead of aborting the
   game. And in the C interface's step (`pins.delirium.relay`, ADR 0310; one place, or the build stops) the
   engine's extra behaviours' follow-up lines are sent on at the next step, with the engine's own function for it
   (`delirium::learned::send_line`), as the engine's playroom does: its injured-on-the-ground, smart-fall and
   other extras write the lines that keep them going into a list (`agent.extras.outbox`) that only the playroom
   read, so through the C interface each stopped after its first step. The shipped notice says all four.
   **And one cut from its playroom** (`pins.delirium.getup`, ADR 0305): the stand-in get-up motions (from the
   comment that opens them to `impl Clips {`), their key poses (wrapped as `fn own_keys()`), and the four methods
   of `Clips` that lay a motion onto a body (`pose`, `place`, `start`, `end`) are taken out of the playroom's
   `getup.rs`, as they are, into `<Work>\upstream\getup_own.rs`, which the crate's `src/getup.rs` includes. The
   playroom itself is not built: the rest of that file reads a game's archives and draws a window. A start or an
   end that is not found exactly once, or a method that is, stops the build. The shipped notice says this too.
3. **This repository's crate** is copied to `<Work>\native` (its `target` folder left out), beside `upstream`,
   where its `Cargo.toml` expects the engine.
4. **The toolchain:** the Rust release `pins.delirium.toolchain` names (installed with rustup when another is
   active), inside the Visual Studio build environment (`tools\lib\VsDevEnv.psm1`) for the linker.
5. **The build:** `cargo build --release --locked` with the C runtime linked in (`+crt-static`, so the module needs
   no redistributable), no instruction set beyond x86-64's own, and the work folder and the Rust homes mapped out
   of the paths in the module's messages; `cargo test` with `-Test`.
6. **Checks of the result:** it exports `gmod13_open` and `gmod13_close`, depends on no C runtime DLL, and holds no
   folder of this machine.
7. Copies it to `<Out>\delirium-physics\bin\gmsv_nldelirium_win64.dll` and writes
   `<Out>\provenance-delirium.json`: for the file's SHA-256 its part and path, the engine's repository and
   commit, what was changed, how it was compiled and the run.

**Needs:** git, Rust (rustup, or the pinned release on `PATH`), Visual Studio 2022 Build Tools, and network for
the engine's commit and the crates unless both are already there (`-Source`, a filled `CARGO_HOME`).
**Writes:** `-Work` and `-Out` only; with `-UpdateLock` also `delirium\native\Cargo.lock`. **Exit:** 0 when the
file and its record are written; a failed step stops it with an error.

The module is conveyed under GPL-3.0-only, the engine's licence
([packages/delirium-physics](../../packages/delirium-physics/README.md)). Two links of the same sources differ in
their bytes (the linker's time stamp and debug record), so the stored module is recorded by its own hash
(`pins.json`, `delirium.packaged`).
