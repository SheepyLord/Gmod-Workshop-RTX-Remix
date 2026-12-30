# test_fluid_sprites.py

[`tools/fluid_sprites.py`](../fluid_sprites.py.md), against a small install that the test makes under `out/tmp`: two archives and a loose file, a particle file with children and a circle, pictures of known colours. Checks which file wins, what
a system draws, what is left out, the two lists, every frame, the hash of an uploaded picture without alpha, `--check`, `--systems` and an install that lacks a file. Of the shipped list: only hashes and names, none twice, no more than the renderer
takes, and at least 24 of them in the lists of the runtime's classic layer, which were read in the running game.

`python -m unittest tools.tests.test_fluid_sprites`, or as part of `tools\test.ps1`. The install's tests need `xxhash`.
