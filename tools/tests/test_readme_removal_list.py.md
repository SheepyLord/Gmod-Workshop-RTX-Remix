# test_readme_removal_list.py

Checks that the list in [README.md](../../README.md) of what to delete by hand ("Or remove it by hand", for a player who
deleted the loader while RTX Remix was installed) names every file and folder the RTX package puts into the game folder,
and nothing else.

```powershell
cd tools; python -m unittest tests.test_readme_removal_list
```

The package's side comes from [`tools/workshop.json`](../workshop.json) (each part's packager and its arguments), the
constants of [`package_fixes.py`](../package_fixes.py.md) and [`package_sounds.py`](../package_sounds.py.md) and the parts' `files.json`, so nothing is built and no Git LFS
content is needed.

| Test | Checks |
|---|---|
| the package side is read right | one known name of each kind is found (an add-on, a module, a Remix mod, the data folder), and the retired glass add-on is not |
| every file of the package is named | a missing name is listed in the failure |
| nothing is named that no package has had | `niknaks` stays named: packages up to 2026-12-11 had it ([ADR 0389](../../docs/decisions/0389-the-rtx-package-carries-no-niknaks.md)) |
| the withheld files stay out | the owner keeps one experiment off the GitHub page ([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)); its three files are named only by the in-game window the list points to |

A new part that comes as a finished `.gma` needs its line in `READY`, and a new packager its own case; the test fails
until then. Reads only; exit 0 when every test passes.
