# test_check_pack_usda.py

Tests the content-pack skill's [check_pack.py](../../skills/workshop-content-pack/scripts/check_pack.py.md) Remix mod
check and [usd_refs.py](../../skills/workshop-content-pack/scripts/usd_refs.py.md)'s `text_outline`: a mod layer USD
cannot parse, or a material outside `/RootNode/Looks`, is an error. The failure they were made for (2026-12-08): the
HSR pack's packer cut each material block at the previous `over`, the Shader of the material before, so 116 of its
120 layers had braces that do not balance and USD refused them, while `check_pack.py --deep` reported 0 errors.

The tests make the layers themselves: `source_layer` writes a layer as rpai does (`/RootNode/Looks/mat_<hash>/Shader`
with a texture each), `packed_layer` puts its blocks back under `/RootNode/Looks` as a packer does, cut at each block's
own header or, with `cut_at_previous_over`, at the previous `over` (the real failure).

| Test | Case |
|---|---|
| `Outline.test_prims_nest_and_other_braces_open_none` | braces in metadata dictionaries, `"""` and `'` strings, comments, asset paths and time samples open no prim; the prims' paths and lines |
| `Outline.test_variants_are_not_repeats` | the same prim name in two variants of a variant set is no repeated prim |
| `Outline.test_what_usd_refuses` | a `}` that closes nothing, a body never closed, a prim given twice, a prim without a body, an asset path, a string and a `"""` string never closed, a `(` never closed |
| `Outline.test_line_of_a_stray_brace_is_where_usd_stops` | a stray `}` is reported where the nesting runs out (line 11), as USD reports it |
| `Layout.test_materials_where_remix_reads_them` | a 15-digit `mat_` name is its zero-padded hash (the runtime reads it with `strtoull`); a shader named `shader_1f` and a prim of another name under `Looks` are no errors |
| `Layout.test_cut_blocks_out_of_place` | a `Looks` inside `/RootNode/Looks`, a material under it or under `/RootNode`, a `Shader` outside any material |
| `CheckMod.test_a_packed_layer_passes` | a mod whose layer's blocks are cut at their own headers: 0 errors, `prims nested in place` |
| `CheckMod.test_blocks_cut_at_the_previous_over_do_not_parse` | three blocks cut at the previous `over`: one error, `does not parse as USD ... a '}' that closes nothing`, and no `ok layer` line |
| `CheckMod.test_cut_blocks_that_balance_put_materials_out_of_place` | two such blocks balance: one error, the first material at `/RootNode/Looks/Looks/mat_...` |
| `CheckMod.test_only_the_broken_layer_fails` | a good layer beside a broken one keeps its `ok` line |
| `CheckMod.test_usd_itself_agrees` | with the RTX Remix Toolkit: USD opens the good layer and the balanced cut one, refuses the unbalanced one with `syntax error at '}' in </> on line <n>`; `check_pack` shows USD's words without the file path |
| `CheckMod.test_usd_refuses_what_the_outline_refuses` | with the RTX Remix Toolkit: USD refuses every text `Outline.test_what_usd_refuses` refuses and opens the valid ones |

The two Toolkit tests are skipped where `check_pack.find_toolkit()` finds no RTX Remix Toolkit (GitHub's runners).

```powershell
python -m unittest discover -s tests -p test_check_pack_usda.py      # from tools\
```

Writes only temporary folders under `out\tmp` (AGENTS.md rule 9). Exit: unittest's.
