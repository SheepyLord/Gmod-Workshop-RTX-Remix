# test_seed_shaders.py

`python -m unittest discover -s tests -p test_seed_shaders.py` from `tools` tests
[`runtime/seed_shaders.py`](../../runtime/seed_shaders.py.md) and the option `-ShadersFrom` of
[`runtime/build_runtime.ps1`](../../runtime/build_runtime.ps1.md)
([ADR 0721](../../docs/decisions/0721-a-new-renderer-tree-takes-over-shaders-that-would-come-out-the-same.md)). No part of
the runtime is built. The test makes small trees: the outline of the fork's shader script, two compilers of a few lines that
write their lists of inputs as `slangc` and `glslang` do, a generated header and five shaders. A few seconds.

- **Equal trees:** all shaders are taken, the code is the same, the fork's script then has nothing to compile, the other tree
  is unchanged, and the lists are byte for byte what the compilers write in this tree.
- **What is left to the compiler:** only the shaders of a changed include, of a changed source of the generated header, of a
  missing input or output, of a list that names another tree (what happened to two trees on 30 December 2026), of an output
  that is older than its input, of a file that the compiler would find first; everything that was just written.
- **Times:** one time for all files, that of the start; an edit afterwards is compiled.
- **Names:** drives written `H\:` and `H:`, forward and doubled backslashes, spaces and dollar signs, trees given by a
  junction.
- **Nothing at all is taken** and nothing is left behind when an argument, a compiler, a library beside it or a script
  differs, for a Debug build, an unconfigured, unknown, moved or unfinished tree, when the shaders compiled for comparison
  differ in one byte or do not compile.
- **A step that packs the shaders:** a command that Meson wraps and keeps in a file of its own is read from there; the packer is built
  first and packs the shaders of the comparison; nothing is taken when the file cannot be read or the packer is missing.
- **`--undo`** deletes what is still the other tree's and keeps what was compiled here since. The command's output and exit
  codes.
- **The build script:** the option without `-NoImport`, with `-Verify` or with a missing folder stops it at once; the order of
  its steps; an importing build runs `--undo`. The package workflow does not use the option.

With `NL_RUNTIME_TREE` set to a built tree of the fork, one more test asks the fork's real script for its list of shaders and
compares it with that tree's; it writes nothing there. Scratch under `out\tmp`, removed afterwards. Exit 0 when all pass, 1
otherwise.
