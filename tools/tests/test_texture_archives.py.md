# test_texture_archives.py

Tests the content-pack skill's [texture_archives.py](../../skills/workshop-content-pack/scripts/texture_archives.py.md)
and its use in [check_pack.py](../../skills/workshop-content-pack/scripts/check_pack.py.md)
([ADR 0340](../../docs/decisions/0340-textures-in-usdz-archives.md)), on mod folders it makes in a temporary folder:

- `pack` puts every DDS in a `.usdz` that Python's `zipfile` reads as stored members with matching CRCs, a USD layer
  first; each member's data starts on 64 bytes and holds the source file's bytes; other files are copied as they are;
  `verify --against` finds nothing to report;
- a mod larger than `--max-bytes` is cut into archives by size (a larger texture alone), and archives are searched
  in natural order;
- the lookup key is the runtime's (case, separators, `./` segments);
- `verify` reports a changed byte (the CRC and the comparison with the mod);
- `pack` refuses an output that is not empty or overlaps the mod, a path that is not ASCII, a file named like the
  archives and an empty mod, and leaves no output behind;
- `read` refuses ZIP64 counts, several disks, a cut file and a file that is no zip, and leaves a compressed member
  out, as the runtime does;
- the command line;
- `check_pack.py`'s mod check counts archived textures as present, reports a texture in no archive as missing, and
  counts archived textures no layer references.

```powershell
python -m unittest tests.test_texture_archives      # from tools\
```

Writes only temporary folders. Exit: unittest's.
