# test_oversized_groups.py

Tests [oversized_groups.py](../qa/oversized_groups.py.md) with synthetic version 48 models it writes itself (one body
part, model, mesh, strip group and strip, a `.dx90.vtx` beside the `.mdl`):

- `test_a_rigid_group_takes_the_hardware_path_without_a_certificate`: a one-bone model of 38,095 vertices that name no
  bone (gm_frutiger_aero's globe) is `hardware, one bone` (ADR 0400).
- `test_several_bones_need_every_used_slot_assigned`: a 61-bone model whose strip assigns the slots its vertices use is
  `hardware, certified`; one that misses a slot, one with vertices of no bone and one of 300 bones are not drawn.
- `test_flexed_and_software_only_groups_stay_refused`: a group without the hardware-skinned flag, a flexed group and a
  mesh with flexes are not drawn.
- `test_the_limit_and_the_listing`: 32,767 vertices is the software path; without `--all` such a group is not listed,
  with `--all` it is.
- `test_a_malformed_or_mismatched_file_fails`: a truncated `.vtx` and one whose checksum is not the model's exit 1.

Usage, from `tools`: `python -m unittest discover -s tests -p test_oversized_groups.py -v`. Writes its models in a
scratch folder under `out/tmp` and removes it. Exit code 0 when every test passes; 1 otherwise.
