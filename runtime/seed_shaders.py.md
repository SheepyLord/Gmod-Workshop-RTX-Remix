# seed_shaders.py

Takes over the compiled shaders of another built tree of the runtime fork, so that the first build of a new tree compiles
only the shaders that differ. The 744 shaders are most of such a build: 5 to 15 minutes, against 3 for the C++.
[`build_runtime.ps1 -ShadersFrom`](build_runtime.ps1.md) runs it. Whoever builds with Ninja directly calls it before the
build. [ADR 0721](../docs/decisions/0721-a-new-renderer-tree-takes-over-shaders-that-would-come-out-the-same.md)

```powershell
python runtime\seed_shaders.py <tree> --from <other built tree>
python runtime\seed_shaders.py <tree> --undo
python runtime\seed_shaders.py <tree> --status
```

| Argument | Meaning |
|---|---|
| `<tree>` | The tree that is about to be built. Its build folder is configured, its shaders need not be there |
| `--from` | Another tree of the fork whose shaders are built. It is only read |
| `--undo` | Deletes what was taken over and is still the other tree's, so that the next build compiles it here |
| `--status` | Says how many shaders of the tree came from another one |
| `--build` | The build folder in both trees (default `_CompRelease_x64`) |
| `--sample` | How many shaders are compiled here to compare (default 8, at least 1) |
| `--jobs` | How many of them at once (default 8) |

## By hand, with Ninja

```powershell
python runtime\seed_shaders.py <tree> --from <other built tree>
Remove-Item <tree>\_CompRelease_x64\src\dxvk\_built_shaders.txt -ErrorAction SilentlyContinue
ninja -C <tree>\_CompRelease_x64 src/d3d9/d3d9.dll
```

A new tree has no stamp yet. In one that was built before it has to go, as always, and Ninja runs twice: the C++ notices
newly compiled shaders only on the next run ([RESEARCH.md](../docs/RESEARCH.md) section 29).

## When a shader is taken

The build step for the shaders has to be the same in both trees, or nothing is taken:

- a configured Release build with the fork's `compile_shaders.py`, and the last shader build of the other tree came to its
  end;
- the same arguments in `build.ninja`, with the tree's own folder set aside, and the same Python. Since patch 0264 Meson wraps the
  step, because it needs a program of the build, and keeps its arguments in a file beside `build.ninja`; they are read from there;
- the same bytes in each compiler with everything beside it (`slang.dll` and its libraries), in `compile_shaders.py` and in
  the scripts it names.

Then each shader is judged by the list of files its compiler wrote (`<shader>.d`). It is left to the compiler when

- one of these files is missing here or has other bytes;
- the list names a file outside the other tree, so it does not say what that tree's shader was made from;
- one of the outputs is missing there, is older than an input or a compiler (that tree was edited and not built since), or
  was written less than five seconds ago;
- a file that only this tree has bears the name of an input: the compiler might find it first.

A commit is not compared: trees of different commits share what is equal. The generated headers most shaders include
(`numos_host`) are written first, by the step `build.ninja` has for them, and so is the program that packs the shaders for their
headers (`spirv-pack`, [ADR 0750](../docs/decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)). It is each tree's own: its
bytes are not compared, the headers it makes are.

**The comparison.** While the files are copied beside the output folder, a few shaders of different source files are compiled
here with the fork's own commands. Their code, their C++ header and their list of inputs must be the other tree's byte for
byte. One difference, or one that does not compile, and nothing is taken.

**Then** the copies are moved into place. Their lists name this tree, spelled as the compilers spell it, and their time is
that of the start. An edit made since then is newer, so the build notices it. The program asks the fork's script once more
and prints how many shaders the build still has to compile.

## Not for a `d3d9.dll` that is stored

Shaders with equal inputs came out equal in every comparison: 2,346 pairs from eight trees that were built separately, in
other folders and on two drives, 551 of today's 744 shaders among them. That cannot show that the other tree was in order in
every respect: a source file put back with an old time looks compiled and is not. The DLL in `packages\runtime` goes to every
player, so each of its shaders is compiled in its own tree. `_CompRelease_x64\seeded_shaders.json` remembers what was taken
over, `build_runtime.ps1` refuses `-ShadersFrom` without `-NoImport`, and an importing build runs `--undo` first. Before a
DLL is imported by hand (`tools\inputs.py import runtime --file ...`), run `--undo` and build again; `--status` and
`build_runtime.ps1 -Verify` tell whether that is needed.

## Reads, writes, exit codes

**Reads** both trees. **Writes** in `<tree>\_CompRelease_x64` only: `src\dxvk\rtx_shaders`, `src\dxvk\rtx_shaders.taking`
while it runs, the generated headers and `seeded_shaders.json`; and a scratch folder under this repository's `out\tmp`, which
it deletes. 3.4 GB for all shaders. **Runs** the fork's script and shader compilers. No network.

**Exit:** 0 when it did what was asked, also when every shader was up to date; 3 when nothing was taken over or an error
stopped it, with the reason in one line: the build then compiles its shaders itself; 2 for wrong arguments.

Eight shaders compiled for the comparison included, taking over all 744 took 10 to 16 seconds (30 December 2026, a busy
computer). [Tests](../tools/tests/test_seed_shaders.py.md)
