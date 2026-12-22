# account_switch_bench.py

Measures what a Steam account switch costs the deployer
([ADR 0392](../../docs/decisions/0392-an-account-switch-costs-what-changed.md)). It compares `nlctl` builds on the
same replica: a game folder whose two "accounts" (A and B) each want their own content packs.

For each build given, in a fresh copy of the game folder:

1. install A (`nlctl apply`, A's packs allowlisted);
2. switch to B and back to A, `--switches` times (only the allowlist changes: the plan withdraws one account's packs
   with their rollback copy and wants the other's, as `workshop.account` does when the signed-in account changes);
3. give A's deployed files a new time with the same bytes, as a copy tool or a restore does, and start twice.

Each step records the `nlctl` process's wall time, the bytes it read and wrote (Windows' process I/O counters, which
count file reads and writes whether or not the cache served them), and, from builds that report them, `verified_bytes`
(read back to check SHA-256) and `unpacked_bytes` (unpacked from packages) from its JSON report.

```powershell
python -I tools\qa\account_switch_bench.py --work <overflow>\nl\acctswitch --nlctl old=<main checkout>\out\build\win64-release\loader\cli\nlctl.exe --nlctl new=out\build\win64-release\loader\cli\nlctl.exe --packs 4 --pack-mb 1024 --files 1024
```

| Option | Default | What |
|---|---|---|
| `--work` | (required) | A folder on the volume to measure. The packs go to `<work>\packs` (made once, reused when the sizes match); each build's game copy to `<work>\<label>\game`, deleted afterwards unless `--keep` |
| `--nlctl label=path` | (required, repeatable) | An `nlctl.exe` to measure, under a label |
| `--packs` | 4 | Content packs per account |
| `--pack-mb` | 512 | Size of each pack |
| `--files` | 256 | Files per pack (each `pack-mb / files`) |
| `--switches` | 3 | Round trips B and back to A |
| `--keep` | off | Keep the game copies |

The packs are layout-1 content packages (`native/manifest.json`, root files under `rtx-remix/mods/<pack>/`) written
directly as GMAD version 3 with every CRC32, their files incompressible bytes from a seeded generator. The game copies
link the archives (hard links), so no second copy of the packs is written.

Output: one line per step and `<work>\results.json` (per build, the steps' outcome, seconds, `read_mb`,
`written_mb`, `verified_mb`, `unpacked_mb`, `operations`, `error`). Exit 0, or a message and exit 1 when an `nlctl`
gives no JSON. Side effects: only under `--work`.

Times depend on the machine's other work (other builds and tests skew them); the bytes do not.
