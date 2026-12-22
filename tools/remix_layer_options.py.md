# remix_layer_options.py

Checks that every option the RTX package's Remix layers set is one the runtime declares (R2,
[ADR 0447](../docs/decisions/0447-classic-options-no-runtime-reads.md)).

The runtime reads a layer's `key = value` lines into the options it declares and passes over every other key. No
message says that a key is unknown, and the start-up list "Effective Combined Config for DXVK Options" in its log
prints such a key among the rest. An option that a runtime update drops or renames therefore stops counting unseen: the
classic install's layer held 15 such keys (R2). This reads the declarations of a runtime source tree and lists every
key of the packaged layers that none of them names.

```powershell
python -I tools\remix_layer_options.py --tree <runtime source tree>
python -I tools\remix_layer_options.py --tree <runtime source tree> --conf <some rtx.conf> --conf <another>
python -I tools\remix_layer_options.py --tree <runtime source tree> --list > <names.txt>
```

[`runtime/build_runtime.ps1`](../runtime/build_runtime.ps1.md) runs the first form on the tree it builds, after it
has checked the tree against `runtime\base.json` and before anything is compiled, so a runtime merge that drops or
renames an option a layer sets stops the build. GitHub's package workflow builds with the same script, but skips it
when it takes the runtime from its cache, whose key covers neither the layers nor this tool.

**After changing a layer without building the runtime, run the first form by hand.** Nothing else checks its keys then:
the tests have no runtime source, so [`test_runtime_tiers.py`](tests/test_runtime_tiers.py.md) pins the classic layer's
bytes and holds the tiers against a table of its own.

| Option | Meaning |
|---|---|
| `--tree` | the runtime source tree: a worktree of the fork with `runtime\patches` applied (what `build_runtime.ps1 -Worktree` names). Only its `src` folder and two files of its NUMOS clone (`settings_fields.inl`, `settings.h`) are read; nothing needs to be built |
| `--layers` | the folder whose `*.conf` files are checked; default `packages\runtime\layers` |
| `--conf` | a conf file to check instead of the folder; may be given more than once |
| `--list` | print the declared names instead of checking |

**`--list`** prints the names sorted, one a line and nothing else, so the lists of two trees can be compared or counted
line by line to see what a merge removed or added. The count, and the prefixes whose names are not in the list (such as
`rtx.gpuOverride.graphicsPreset.*`), go to the error output.

**What counts as declared** (from `<tree>\src`, every `.h`, `.hpp`, `.inl`, `.cpp` and `.cc` file):

- each `RTX_OPTION`, `RTX_OPTION_ENV`, `RTX_OPTION_FLAG`, `RTX_OPTION_FLAG_ENV`, `RTX_OPTION_ARGS` and
  `RTX_OPTION_FULL` call: its category (the first argument) and name (the third) give `<category>.<name>`. The
  category may be adjacent string literals, a named string constant (`enhancedSky::weatherCategory`, defined as
  `weatherCategory[] = "rtx.atmosphere.numos.weather"` anywhere in the tree), or a literal followed by a macro
  parameter (`"rtx.atmosphere.moon" #N`), which gives one name for each invocation of that macro in the same file
  (`DECLARE_MOON_OPTIONS(0)` to `(3)`: `rtx.atmosphere.moon0` to `moon3`). A call on a `#define` line is the macro's
  own definition and is skipped;
- the DXVK and D3D9 settings read with `getOption<T>("name", ...)` (`d3d9.*`, `dxvk.*`);
- a dynamic namespace: a `k...Prefix = "rtx....."` constant handed to `registerNamespace` or
  `registerDynamicNamespace` (`rtx.gpuOverride.graphicsPreset.` and the like) makes every key under it declared;
- the Enhanced sky's settings, which the runtime registers at start-up from the NUMOS library's table
  (`src/dxvk/rtx_render/rtx_numos_settings.cpp`): each row of `submodules/numos/include/numos/settings_fields.inl`, in
  the clone `runtime\base.json` names, gives `rtx.atmosphere.numos.<its key without "rtx.atmosphere.">`, a moon row one
  name for each of the library's moons (`kMaxMoons` in `settings.h` beside it). A row marked `NUMOS_SETTING_NO_SAVE` is
  deprecated and not registered: a layer key that names it is undeclared, and its line says so.

**Only what the compiler sees counts.** Comments are blanked before anything is read, and so are the branches a literal
condition leaves out (`#if 0`, the `#else` of `#if 1`), each up to its own `#else`, `#elif` or `#endif`; string literals
and line numbers stay. No other condition is evaluated: a declaration under `#ifdef WITH_RTXIO` counts. Folders linked
into `src` are not read (packman links the USD kits in below `src\usd-plugins\_external`: 7,772 headers beside the
runtime's own 1,212 files).

**Unchecked** (reported, never a failure): keys under a prefix whose names this does not list. These are the names a
macro pastes together (`"rtx.weather.preset." #presetName` with `presetName##_##fieldName`), and the NUMOS settings when
the tree has no clone of the library (an extracted commit) or its table has a row this cannot read, which a `NOTE` names.

**Output:** an `UNDECLARED <layer>:<line> <key>` line for each key no declaration names, an `UNCHECKED ...` line for
each key under an unchecked prefix, a `NOTE <file>:<line>` line for each declaration this could not read, then a summary
line.

**Exit:** 0 when every key is declared or unchecked; 1 when a key is undeclared; 2 when the tree has no
`src/dxvk/rtx_render/rtx_option.h` or no declaration, or there is no conf file to check. Reads only; writes nothing.

On the runtime of patches 0001-0145, and with 0147, it reads 1,912 option names in under a second: 1,691 from the
source and 221 from the NUMOS table. They hold every name of the tree's own generated `RtxOptions.md` except the weather
presets', which stay unchecked. The packaged layers' 247 keys before ADR 0447 gave the classic layer's 15 undeclared keys
and nothing else; after it, all 232 keys are declared. On the classic install's own runtime source (the fork's
`a39434bb3`, the snapshot of patch 0001: 1,391 names) the same 15 come out undeclared, and the low tier's three star-map
keys, which patch 0004 added after it.

Tests: [test_remix_layer_options.py](tests/test_remix_layer_options.py.md).
