# test_runtime_water_bank.py

Checks which ground the cover grid of the water measures for its bank, in `water_cover.comp.slang` as the runtime's patches
make it (0266 and 0270). A beach beside water that ends at the waterline asks what kind of water lies beside it and
measures its own ground. A ray beside a cell starts once more from higher up only after it met nothing next to ground that
stands out of the water. Both failed up to patch 0269.

Run `tools/check.ps1 --only test_runtime_water_bank`. It reads the patches using
[runtime_patch_text.py](runtime_patch_text.py.md), writes nothing and exits with the unittest result. The runtime's
`test_water_optics` exercises the numbers: beaches that rise past the band, quays, walls, decks, deep water, and the first
cell of a beach where the water of a map ends. Neither needs a graphics card.
