# bake_morph.py

Writes a **copy of a PMX with one morph applied for good**: an outfit or form switch that Garry's Mod
cannot play. MMD models often switch outfits with a group morph that slides UVs across an atlas (a UV
morph) and shows or hides parts (material morphs); the Model Hotloader plays neither, so such a switch
cannot be turned on in game. Found on Denia (2026-12-01): her `[Morph2]` (the second form) slides
42,792 vertices half a sheet right onto the atlases' second outfit and toggles ten material morphs.

What it applies, group morphs expanded and weights multiplied:

- vertex morphs (positions) and UV morphs (base UV);
- material morphs: diffuse (whose alpha hides or shows a part), specular, ambient and edge values,
  multiplied or added as MMD does.

Bone, additional-UV, flip and impulse morphs are reported and skipped. The group's own entries are set to
weight 0 in the copy, so turning the morph on there changes nothing. Both model names become the new name.
Everything else stays byte for byte the source.

```powershell
& $py bake_morph.py "<model.pmx>" "[Morph2]" "<model>_SecondForm.pmx" "Denia (Second Form)"
```

Write the copy beside the source (its texture paths are relative), then import it as its own character
in the Model Hotloader. Its sheets are the same files, so a texture layer made for the source covers it;
give the source's per-model preset `"uv_morphs": ["<morph name>"]` so rpai rasterises both forms' UV
regions (tool README, "Outfits switched by UV morphs").

## Inputs and outputs

| Argument | Meaning |
|---|---|
| source PMX | read only |
| morph name | the morph to apply, often a group such as `[Morph2]` |
| output PMX | written; refused if it is the source |
| new model name | both name fields of the copy |

Prints each applied and skipped morph and reads the copy back. Run with the rpai venv's Python (or any
Python 3.10+): it needs only the standard library. Part of the `mmd-remix-pbr` skill ([SKILL.md](../SKILL.md)).

## Exit codes

| Code | Meaning |
|---|---|
| 0 | written |
| 1 | no morph of that name |
| 2 | wrong arguments, or the output is the source |
