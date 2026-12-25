# test_runtime_enhancement_mount.py

Checks the Workshop enhancement reader in runtime patch 0205 for [issue 53](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/53).

[The standalone runner](runtime_patch_unit.py.md) reconstructs the fork's C++ fixture and four
headers from the patch series. The fixture writes a sparse file with independent DDS ranges and
a nested USDZ beyond 4 GiB, mounts the open handle, then renames the file. It checks the returned
bytes, lookup within each mod, the caller's file position, invalid paths, duplicates, invalid
ranges and the lifetime of the mapped file. The [archive reader tests](test_runtime_usdz_archive.py.md)
cover the ZIP directory and texture packer separately.

The source checks compare the [loader's](../../loader/proxy/README.md) entry layout and handle
handoff with the runtime's export, shim and read-only mapping. They check how a nested texture
reaches the DDS reader. These checks run even without a GPU or Windows compiler.

From `tools` run `python -m unittest discover -s tests -p test_runtime_enhancement_mount.py`.
The compiled test needs Windows, the MSVC x64 Build Tools and a scratch volume that supports sparse
files. It skips without Windows or those build tools. Temporary files stay under `out/tmp`.
No game, Steam connection, external runtime checkout or published content is needed. Exit status
follows unittest.
