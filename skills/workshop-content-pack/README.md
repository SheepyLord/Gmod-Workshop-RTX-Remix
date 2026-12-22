# workshop-content-pack: the record

[SKILL.md](SKILL.md) has the procedure, `references/` the depth, `scripts/` the tools, each with a `.md`. This page
records the items made with it, where their builds are and what is open.

## Items

Sizes and dates are those of Steam's record on 2026-12-21. `nlctl plan <field install>` shows each item's package id and
version, and packs that are not in this table. All items were uploaded hidden except the two marked public.

| Item | Pack | Archive (bytes) | Last upload (UTC) and what to know |
|---|---|---|---|
| 3829348717 | one character | 695,563,467 | 2026-11-02. The user kept its non-ASCII display name (2026-11-01): updates pass `check_pack.py --keep-name <id8>` |
| 3829347093 | the first build of the same pack | | 2026-10-29. The duplicate that stays (pitfall 12) |
| 3829892354 | one character | 452,591,874 | 2026-11-01. The page still has the title of its creation, with the PMX's rating tag: only the owner can rename it |
| 3830769477 | two characters | 1,222,848,498 | 2026-11-01. The terms of one model forbid redistribution: it stays hidden |
| 3843907092 | ten characters of one game | 4,527,731,369 | 2026-12-07, the package of 2026-11-22. The first upload was a demo pack (pitfall 37) |
| 3829275998 | Modern House RTX, `modern-house-rtx` (map 3495468649) | 3,323,148,850 | 2026-10-30, ADR 0023 |
| 3836505482, 3836505733 | The Backrooms - Complex RTX (map 2821179466): `gm-br-complex-rtx` with the add-on, `gm-br-pitfalls-rtx`, which needs the first | 3,845,663,403 and 3,842,173,711 | 2026-11-09 |
| 3840675944 | lestnicha3 RTX, `lestnicha3-rtx` (map 3756151906) | 648,811,424 | 2026-11-16 |
| 3850506859 | Site 19 RTX, `rx-site19-rtx`, textures in `.usdz` archives (ADR 0340) | 5,708,112,034 | 2026-12-08 |
| 3797839157 | Cathedral of Mercury RTX, `gm-cathedral-of-mercury-rtx` (map 3797706957) | 2,207,392,338 | 2026-11-09, **public** |
| 3803057911 | Korolevskiy Theater RTX, `gm-korolevskiy-theater-rtx` (map 3798883815) | 1,101,303,302 | 2026-11-09, **public** |
| 3838671223 | Pool Day RTX, `pool-day-rtx` (map 3096281917) | 347,191,703 | 2026-11-14, with `tune_displacement.py` |
| 3838671355 | Safehouse RTX, `safehouse-rtx` (map 944959992) | 2,818,224,776 | 2026-11-12 |
| 3839835474 | BigCity RTX, `bigcity-rtx` (map 105982362) | 3,848,266,837 | 2026-11-15, with `retune_roughness.py`; the user made the item |
| 3840655317 | Valley View Mall RTX, `valley-view-mall-rtx` (map 3624445216) | 3,849,358,511 | 2026-11-16, with `repbr_map_mod.py` |
| 3840655643 | Funkis RTX, `funkis-rtx` (map 3380651069) | 3,849,371,569 | 2026-11-16, with `repbr_map_mod.py` |
| 3840656009 | Country Estate RTX, `country-estate-rtx` (map 3394600058) | 3,849,341,493 | 2026-11-16, with `repbr_map_mod.py` |

**Built on 2026-11-13, no upload recorded:** seven packs from HamzaPOPO's Map Pack RTX, after `tune_displacement.py`:
Jupiter Underground (map 2381557019), Abandoned Mall (2878375438), Alley Triste (3289201411), Gold Dust (214281320),
Old Russian Sauna (2847541813), Backrooms (2732733089), Dark Forest (3284067939).

## Where the builds are

- The main checkout's `out\packages`: the character packs of before 2026-11-08 (each with a `pre-c16` copy of the
  archive before its last update), Modern House and most of this project's remasters. It is a junction to a backup
  drive, which may be unplugged.
- `out\packages` of three worktrees under the main checkout's `.claude\worktrees`:
  `gmod-pbr-maps-packaging-b6de9c` (the classic install's and the other authors' mods, with the ports, reports and the
  earlier uploads beside them), `pbr-enhancement-workshop-upload-73b6af` (the Backrooms) and
  `addon-migration-optimization-44b7dd` (the Astra companions).
- Any other pack: the archive that Steam holds, `<SteamLibrary>\steamapps\workshop\content\4000\<item id>\*.gma`.

Each build folder keeps the archive with its inventory, the icon, the description and gmpublish's logs.

## Open

- **For the user to decide or do:** making anything public (R18 models, terms, other authors' maps); renaming the page
  of 3829892354; pasting the page descriptions and setting Required items.
- **At the next update of 3829348717, 3829892354 and 3830769477:** their descriptions still name the game the characters
  come from, which `check_pack.py` reports as an error. The first two were built with `--requires-remix` (pitfall 22).
- **At the next update of a map pack:** take its `<prefix>_reload` command out (pitfall 38). On 2026-12-22 the 23 map
  packs of this project that register one had it still in the archives Steam holds, gm_construct RTX (3837739056) among
  them: the patch of ADR 0361 was never uploaded.
- **Not tried:** a character pack made public; whether `gmpublish create` sets the page's description (its log shows no
  such step); packs uploaded with the public build's `gmpublish.exe`.
- **Follows from the code, not seen in a game:** pitfall 6 (`ai_pbr` hides the packaged layer on the author's machine),
  pitfall 22 (a standalone Model Hotloader removes and installs the model again around starts without RTX), and the
  library's missing Workshop page button for loader-deployed packs.
- **The offline packer** needs Windows (`cabinet.dll`) and does not carry VRM licence records.

## Provenance

Written by Claude for this user from 2026-10-31 on, out of the sessions that made the packs. The code is this
repository's (MIT).
