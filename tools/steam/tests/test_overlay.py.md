# test_overlay.py

The branch case includes a changed fluid add-on and an unshipped Hotloader
patch. Only the deployed Lua file belongs in the copy. Another case changes files in every
`packages/<part>/source/` there is, without a copy or `nlctl.exe`: only the shipped debug add-on gets a place.

Tests [`overlay.py`](../overlay.py.md) on a made-up copy in `out\tmp`, with the built `nlctl.exe` as the loader: changed, new and payload files
stay over two starts and pass `status --verify`; `--undo` gives back every byte and the journal as it was; a newer package replaces them without
saving an edit; a package the copy has not started with is refused and undone; Steam's files, the field install and paths outside are refused; the
files of a branch, compressed and uncommitted ones too, find their places.

```powershell
tools\check.ps1 --only test_overlay
```

About 3 seconds. Skipped without a built `nlctl.exe`.
