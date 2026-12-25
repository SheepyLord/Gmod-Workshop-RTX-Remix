# classic_exports.py

Run `python tools/ci/classic_exports.py --game <public-game-root> --out <scratch-folder>`. The script reads the AMD64 PE export directory from tier0.dll and vstdlib.dll under the game's `bin/win64`. It preserves decorated names, marks exports in non-executable sections as DATA and sorts by name. A forwarded, ordinal-only or unrepresentable export needs manual review.

It prints the two source hashes and writes or replaces tier0.def and vstdlib.def in the selected output directory. It reads the images on disk without loading them. Exit 0 indicates success, 1 indicates an input or filesystem error and 2 indicates invalid arguments. [Recorded definitions](classic-exports/README.md)

The `exports` helper accepts both a byte string and a read-only memory map.
[The runtime builder](../package_runtime.py.md) checks the texture reader's export on its
staged DLL without copying the whole image into memory. This use writes no files.
