# usd_refs.py

A module, not a command: which files a Remix mod's USD layers reference, read without `pxr`.
[check_pack.py](check_pack.py.md) and [port_classic_mods.py](port_classic_mods.py.md) import it.

| Function | Does |
|---|---|
| `walk(mod, root="mod.usda")` | follows every layer reached from `mod.usda`: sub-layers, references and payloads to `.usd`, `.usda` and `.usdc` files, nested to any depth. Returns a `Walk`: `layers` (mod.usda first), `crate` (the binary ones among them), `files` (each referenced non-layer file and the layers naming it), `missing`, `outside` (leaves the mod), `bare` (neither `./`, `../` nor a shader name), `shaders` (bare `.mdl` names: Remix resolves them itself; a shader file beside the layer that names it counts as used, as USD anchors a bare name there first), `errors` (an unreadable layer); `used()` is every layer and file, lower case |
| `layer_references(path)` | the asset paths one layer names, in file order, without repeats |
| `text_references(text)` | `(start, end, path)` of each `@...@` and `@@@...@@@` in a `.usda` text, skipping strings and comments; `@@` is the empty asset (Remix: "no texture") and is not a reference |
| `prim_spans(text)` | `(name, path, open, close)` of every prim in a `.usda` text: its name, its path of prim names from the layer's root, and the positions of its body's braces. Comments, strings, asset paths and parenthesised metadata (whose dictionaries have braces too) are skipped. A material's inputs are those inside its own braces: a mesh replacement's material that follows a material's block (Country Estate's garden gnome) is not part of it (repbr_map_mod.py, retune_roughness.py) |
| `text_outline(text)` | `(prims, problems)` of a `.usda` text, nested as USD's text parser nests it: `prims` is `(path, line)` of every prim in file order (`/RootNode/Looks/mat_...`), `problems` is `(line, text)`, sorted by line, of what USD refuses that a reader of brackets can see: a `}`, `)` or `]` that closes nothing or the wrong bracket, one never closed, a prim header with no `{ }` body, a string (`"`, `'`, `"""`, `'''`) or asset path never closed, the same prim twice in the layer (USD: `Duplicate prim`). Comments, strings, asset paths and `<prim paths>` are skipped; braces in metadata, dictionaries, time samples and variant sets are counted but open no prim; a variant's prims are listed under the prim that holds the variant set and are no repeats of each other. A stray `}` is reported where the nesting runs out, which is where USD reports it too (`syntax error at '}' ... on line <n>`), not where it was written. `check_pack.py` uses it to refuse a layer USD cannot parse; on 719 text layers of 133 mods it and USD agreed on every one (2026-12-08). It reads 38.8 MB in about 1.4 s |
| `blank_missing(text, layer_dir)` | the text with every relative file reference that resolves to nothing set to `@@`, and the list of those paths; references to layers and bare shader names are left alone |
| `crate_tokens(path)` | the token table of a binary crate layer (`PXR-USDC`, version 0.4.0 or later) |
| `lz4_block`, `fast_decompress` | the decoders `crate_tokens` uses: a raw LZ4 block, and USD's `TfFastCompression` (a chunk-count byte, then one block or that many size-prefixed blocks) |
| `mod_files(mod)` | every file in a mod folder, relative with `/` |

**Why a crate reader.** A map mod made in the RTX Remix Toolkit can hold binary `.usd` layers: the Safehouse
mod's 13 photoscanned furniture models (`ambientmodels/*.usd`) reference their own albedo maps in
`ambientmodels/SubUSDs/textures/`, which no text layer names. A crate stores every asset path, sub-layer
path and reference path as a token, so the token table lists them all. Tokens that end in a Remix data or
layer extension are taken as references. The table is LZ4-compressed; this module decodes it in Python
(the standard library has no LZ4). On the Safehouse mod it read all 16 layers in 0.4 s.

**Why not a regular expression.** `@([^@]+)@` (what `check_pack.py` used before) runs from the second `@`
of an empty asset `@@` across lines to the next `@`, so a layer written by the Remix Toolkit, whose
attributes carry `customData = { asset default = @@ }`, gave nonsense references.

Standard library only; runs under `python -I` (the importing script puts its own folder on `sys.path`).
No side effects. Tests: [test_port_classic_mods.py](test_port_classic_mods.py.md); `text_outline`:
[test_check_pack_usda.py](../../../tools/tests/test_check_pack_usda.py.md).

## Provenance

Written by Claude for this user on 2026-11-12, while porting the classic install's Poolday and SafeHouse
mods. The crate layout (header, table of contents, `TOKENS` section) and `TfFastCompression`'s framing
follow OpenUSD's documented file format; no OpenUSD code is copied. `text_outline` was added on 2026-12-08
(the HSR pack's cut blocks); what it reports was checked against the RTX Remix Toolkit's USD, not taken from
OpenUSD's parser. Not third-party code.
