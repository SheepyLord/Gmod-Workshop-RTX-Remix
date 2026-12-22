# add_hashes.py

Adds Remix texture hashes to an rpai layer, and checks which live hashes a layer or a whole mod covers.

Remix keys a replacement material by the hash of the texture the game uploads (`over "mat_<HASH>"`). The same sheet can
upload with another hash in another session or install, and then has no PBR until the packaged layer has that hash too.
Adding copies the sheet's block under the new hash, right after the old one, and keeps the old block.

Prefer the upstream fix when the game is running: spawn the model, `rpai hashes`, `rpai publish`, stage the mod again
(rpai keeps every hash it has seen). Use this script on a layer that is staged already.

```powershell
$L = "$B\pbr_<n>\models\<key>.usda"; $H = "$env:USERPROFILE\.rpai\work\<key>\hashes.json"
python -I scripts\add_hashes.py $L A35D6E8412838268=37B3BC9B48184AA9 --dry-run     # OLD=NEW, repeatable
python -I scripts\add_hashes.py $L A35D6E8412838268=37B3BC9B48184AA9

# which live hashes rpai recorded does the package cover?
python -I scripts\add_hashes.py "$B\pbr_<n>" --check-json $H
# and which of them only another character's layer covers, on this machine (every mod of the install):
python -I scripts\add_hashes.py <field install>\rtx-remix\mods --check-json $H
```

## Modes

| Mode | What it does |
|---|---|
| `<layer> OLD=NEW ...` | for each pair: when the layer has no `mat_NEW`, copy the `over "mat_OLD"` block (from its line to the closing brace at the same indentation) as `mat_NEW` right after it. `--dry-run` reports only; `--backup FILE` copies the layer to FILE first (FILE must not exist). Writes through a temporary file, LF line ends |
| `<layer or mod> --list` | every material hash with the first texture it references |
| `<layer or mod> --check HASH ...` | for each hash, the layers that have it, or `MISSING`; exit 1 if one is missing |
| `<layer or mod> --check-json hashes.json [--key KEY] [--strict]` | reads rpai's `work\<key>\hashes.json` (live and predicted hashes per texture) and `generated.json` (which sheets got PBR maps: beside it, or in `work\<KEY>\` for a re-import's hashes). For each live hash: `ok` (in the model's own layer), `only in <other layers>`, `MISSING: the sheet has maps but no material for this hash` (a defect: add it), or `left to Remix (no maps)` (body skin, or a sheet rpai left to another character). Textures with predicted hashes only are listed with the layers that have those. Exit 1 on a MISSING (with `--strict`, also on `only in`) |

Hashes may be written `0x37B3BC9B48184AA9`, `37b3bc9b48184aa9` or `mat_37B3BC9B48184AA9`. A mod
folder means every `models\*.usda` in it; a mods folder (`<game root>\rtx-remix\mods`) every
`<mod>\models\*.usda` below it, reported as `<mod>:<key>` (rpai's `ai_pbr` and the deployed packs
alike). `--key` names the model's own layer (default: the folder name of `hashes.json`, which is the
rpai model key); in a mods folder any `<mod>:<key>` counts as its own.

## Side effects

Adding rewrites the given layer only (and writes `--backup` if given). It refuses a layer inside a game
install (rpai owns `ai_pbr` and overwrites edits at the next publish) unless `--allow-game-install`.
The other modes only read. Standard library only; runs with `python -I`.

## Exit codes

0 done (checks passed); 1 refused, failed, or a check failed as described above; 2 bad command line.

Checked on a published layer: adding its two pairs gave a file byte-identical to the one that was fixed by hand, and a
second run reports `already there`. Written by Claude for this user; not third-party code.
