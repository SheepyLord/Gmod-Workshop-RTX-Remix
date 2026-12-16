# oversized_groups.py

Says, offline, what the RTX package does with each big group of a Source model: whether a group (one material's
geometry in one compiled strip group) of 32,768 vertices or more is drawn under RTX, and why not when it is not. The
package draws models with `mat_softwareskin 1`, Source's software draw refuses such a group, and the RTX fixes draw
it on the hardware path when they may ([ADR 0053](../../docs/decisions/0053-oversized-hardware-skinning.md),
[ADR 0400](../../docs/decisions/0400-rigid-model-groups-of-32768-vertices-or-more-drawn-on-the-hardware-path.md)).
Use it before redrawing a missing mesh in a map's add-on, or to explain a character's missing part.

## Usage

```powershell
python tools\qa\oversized_groups.py <model.mdl> [<model.mdl> ...]   # the groups at or over the limit
python tools\qa\oversized_groups.py <model.mdl> --all                # every group of LOD 0
python tools\qa\oversized_groups.py <model.mdl> --json
```

The `.dx90.vtx` beside each `.mdl` is read (a plain `.vtx` if there is none); extract a model from its `.gma` or a
map's pak lump first (`tools/gmapack`).

## Verdicts

| Verdict | Meaning |
|---|---|
| `software path` | Under 32,768 vertices: drawn as any group |
| `hardware, one bone` | A one-bone model's group (a `$staticprop`): drawn on the hardware path without a certificate (ADR 0400) |
| `hardware, certified` | A model of several bones whose every strip assigns the palette slots its vertices use: drawn once the RTX fixes have certified it at mesh creation, which their model reload after a map's start makes happen in a game a player hosts (ADR 0053) |
| `not drawn: flexed` | The group or its mesh has flexes |
| `not drawn: no hardware skinning data` | The strip group is not flagged hardware-skinned (`0x02`) |
| `not drawn: over 65,536 vertices` | More than 16-bit indices reach |
| `not drawn: <n> bones` | No bone, or more than the 256-matrix palette |
| `not drawn: strip <i> ...` | A vertex of no bone (in a model of several) or of more than three, a slot used but not assigned by its strip, or a slot or bone out of range |

## Inputs and outputs

Reads the given files only. Prints one line per model (bones, model flags) and one per group (material, vertices,
strips, VTX group flags, verdict), or the same as JSON with `--json`. Version 48 and 49 models (49's longer strip group
and strip headers) are read; every read is bounded, and a VTX whose version is not 7 or whose checksum is not the
model's is refused.

**Exit codes:** 0 when every model was read, whatever the verdicts; 1 when a file is missing, malformed or mismatched
(the reason on stderr).

Tests: [test_oversized_groups.py](../tests/test_oversized_groups.py.md).
