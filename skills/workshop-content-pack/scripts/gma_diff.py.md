# gma_diff.py

Compares the members of two `.gma` archives by name and by the SHA-256 of their bytes.

It tells whether two Model Hotloader imports of one PMX carry the same textures: their generated archives
(`<cache>\assets\<id>\materials-v5.gma`) name members after the asset (`materials/mmd/<first 16 hex digits of the
id>/...`), and that folder is replaced by a placeholder by default, so two imports compare by content. It also compares
any two plain GMAD v1-v3 archives, such as two builds of a pack (for a build and Steam's copy the whole file's
`Get-FileHash` is quicker).

```powershell
$c = '<game root>\garrysmod\data\mmd_hotloader\assets'
python -I scripts\gma_diff.py "$c\<id a>\materials-v5.gma" "$c\<id b>\materials-v5.gma"
# names A: ['materials/mmd/<id a>/arm_2.vmt', ...]
# names B: ['materials/mmd/<id b>/arm_2.vmt', ...]
# members 77/77; same bytes (folder stripped) 77; vtf 14, vtf same 14
```

## Options

| Option | Meaning |
|---|---|
| `a`, `b` | the two archives (read only) |
| `--no-strip` | compare member names exactly |
| `--all` | list every differing member (default: the first 20 of each kind) |

## Output

The first three member names of each archive, a summary line (`members A/B; same bytes N; vtf V,
vtf same S`), then `differs:`, `only in A:` and `only in B:` lines.

## Side effects

None: it only reads. It streams the archives (several GB are fine). It does not read the LZMA-wrapped
Workshop `*_legacy.bin` form. Standard library only; runs with `python -I`.

## Exit codes

0 the same members with the same bytes; 1 they differ; 2 bad command line, unreadable file or not a
plain GMA.

Written by Claude for this user; not third-party code.
