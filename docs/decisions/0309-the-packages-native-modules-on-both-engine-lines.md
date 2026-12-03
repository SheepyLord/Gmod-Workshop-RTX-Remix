# 0309: The package's native modules on both of Garry's Mod's engine lines

- Status: Accepted 2026-12-02. The user, asked that day whether the package's native hooks should be ported to the
  default branch's build in the same round as the loader ([ADR 0308](0308-the-loader-on-the-main-branches.md)): "In
  this round". The technical choices below are Claude's, from research on the three builds and a build spike; coded
  by Codex workers, reviewed and tested by Claude.
- Package only: the engine guard, the load accelerator, the RTX fixes (their twenty-first native patch and a second
  build), the package's build inputs in `tools/ci`. No loader change. Nothing a player reads changes, and the
  changelog gets no line, until a loader exists that reaches the default branch.
- Report: [main-branch-report.md](../handover/main-branch-report.md).

## Context

Garry's Mod's x86-64 branch and its default, prerelease and dev branches are two engine lines. The second, "the classic
line" here, is not the first one moved to other folders:

| | x86-64 branch | classic line (default, prerelease, dev) |
|---|---|---|
| The base of the engine's interfaces (`IAppSystem`) | 9 functions | 5 |
| Material system, file system, model cache, studio renderer | tables of 151, 148, 50, 57 | 147, 144, 46, 53: every function after the fifth four places earlier |
| Console variables | `VEngineCvar007`, 43 functions, numbers stored encoded, virtual number getters | `VEngineCvar004`, 36 functions, plain numbers, no such getters |
| `tier0.dll` | 495 exports | 403, of which 106 the other line lacks |
| The same engine functions | one compilation | another: other prologues, registers, sometimes other splits into functions |
| What both share | GMod's Lua interface (the 55 functions modules use), `lua_shared.dll`'s C exports but two, `IMaterial`, `ITexture`, the render contexts, the engine client's first 70 functions, most structures' offsets |

A module built against the x86-64 branch's headers that calls a shifted interface calls another function on the
classic line. The first session there showed it: the RTX fixes' client module could not find `lua_shared.dll`,
created its ToPBR folder two folders above the game (it took the game's root from the executable's place), and
crashed.

Two things outside the modules limit the choices. Released loaders (0.14.0 to 0.16.0) parse the package's manifest
strictly and apply its render recipes without `-insecure` only when each module's set has the exact digest they
were built with ([ADR 0052](0052-scoped-rtx-multiplayer-bootstrap.md)): the manifest can carry no new key, no second
set for a module and no changed recipe. And the x86-64 branch must behave as it does today for as long as it exists.

## Decision

1. **Every native module is right on both lines, or stays off on the line it does not know.** A module that talks to
   the engine checks which engine it is in before it touches it.
2. **The game's root comes from the module's own place**, `<root>\garrysmod\lua\bin\<module>`, in the engine guard,
   the load accelerator and the RTX fixes. No path is built from the executable's place any more, and none above
   that root.
3. **Modules that only use GMod's Lua interface are unchanged**: the RTX client module, VR, glass, Delirium, the
   material editor's bridge. The Model Hotloader's natives already choose the classic line's table positions for
   what they call.
4. **The engine guard applies the classic line's variants of four render recipes.** Of the loader's seven, three
   occur on the classic line as they are. The other four (`mod_loadworldlights_hdr`, `zero_size_buffer_returns_4`,
   `skip_invalid_vertex_format_error`, `zero_size_buffer_guard`) are the same fixes on differently compiled code;
   the manifest cannot hold them (above), so the guard applies them when it is opened, in RTX sessions only and
   only where the engine registers `VEngineCvar004` and not `VEngineCvar007` (a short pattern of one line's code can
   occur once in the other's by chance), with the loader's rule that the pattern occurs exactly once, with every
   other thread stopped for the write and no thread's instruction pointer inside the bytes, and it reports each
   recipe's outcome in its status. Two of them
   move a function's last instructions into the padding behind it, laid out so that Windows's unwinder is right at
   every instruction.
5. **The load accelerator asks the file system's factory** (`VFileSystem022`) where the x86-64 branch's exported
   variable is missing.
6. **The RTX fixes' client module is built twice from one source.** `gmcl_RTXFixesBinary_win64.dll` stays what it
   is, for the x86-64 branch. `gmcl_RTXFixesBinaryMain_win64.dll` is the same source compiled against headers of the
   classic line: garrysmod_common's and sourcesdk-minimal's main branches at pinned commits, with patches that make
   them build for 64-bit Windows and correct the declarations that differ from the game's binaries, and with import
   libraries generated from lists of the classic `tier0.dll`'s and `vstdlib.dll`'s export names.
   - The source knows its line from the headers it is compiled with (the console-variable interface's version), with
     no build switch, so a binary can only hold the tables of its own headers.
   - What the module knows about the engine privately (signatures, byte patches, raw table positions and offsets) is
     kept per line, side by side, from the research's tables.
   - At open, before anything else, each binary checks that the engine registers its line's console-variable
     interface and that the material system's table has its line's length, and otherwise raises a Lua error that
     starts "RTXFixesBinary: engine line mismatch". The table must lie in `materialsystem.dll`; an entry counts when
     it points to executable memory anywhere in the process, because other modules replace entries (the engine guard
     replaces one before the fixes open: the first session showed it, both binaries refused the right engine).
   - The add-on's Lua asks first for the binary of the layout it finds (`garrysmod/bin/win64/lua_shared.dll` exists
     or not) and, at that error, for the other. The `BRANCH` global is no guide: it says "x86-64" in the default
     branch's 64-bit game too.
7. **RTX Water's native module and the debug module stay off on the classic line** until they are ported, without a
   message: Water has its Lua mesh; the debug module is a developer's tool.

## Alternatives not taken

- **One binary that adapts at run time** (tables that translate positions). It would cover calls into the engine,
  not the objects the module builds and hands to the engine to call back (its console variables and commands have
  the x86-64 branch's layout), nor inline header code compiled into the module (an x86-64 `ConVar` read calls a
  virtual getter the classic object does not have). The spike that settled it: the same source links against both
  sets of headers with a shared patch of eight files and no per-line `#if`.
- **Recipes for the classic line in the manifest**, as more patches of a set or as a second set: released loaders
  would drop the whole set, or the whole package.
- **Recipes for the classic line in the loader**, as more compiled-in digests: every game update that moves those
  bytes would need a loader release. The user asked for the opposite. A signed recipe file the loader would trust is
  proposed for the next loader ([designs](../handover/loader-next-designs.md), 5).
- **Waiting for upstream headers.** garrysmod_common has no 64-bit classic build yet; its module loader gained the
  classic folder on 2026-11-22. The patches here are small and can go upstream.

## Consequences

- The package carries one more module file. Released loaders deploy it like the others; on the x86-64 branch the
  Lua does not ask for it (and were it asked, its own check would refuse that engine).
- The package's build has two sets of pins for the fixes, and the classic headers' corrections are this
  repository's to keep until upstream has them. When the x86-64 branch is removed, its build and pins go and one
  line remains.
- A game update on one line needs that line's tables only. `tools/qa/hook_signature_audit.py` audits each line's
  tables against that line's DLLs without starting a game.
- The check at open is exact. A game update that changes the length of the material system's table, or the
  console-variable interface's version, makes that line's binary refuse its own engine until a package update
  follows: it refuses rather than call through a table it does not know. Measured on 2026-12-02: 151 entries on the
  x86-64 branch (the PoC's build and that day's build 27098851), 147 on the public and the dev build.
- The guard's recipes are applied when the menu's Lua opens the guard, not when the DLL is mapped as the loader's
  are. In the first classic session the game ran from process start into a map without them; a start that needs
  one earlier would need the loader to apply it (the proposal above).
