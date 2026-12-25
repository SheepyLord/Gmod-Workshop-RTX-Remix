# test_hotloader_handover.py

Runs every scenario of [`hotloader_handover_harness.lua`](hotloader_handover_harness.lua.md) on the shipped files: whoever is
alive and in sight is drawn, while a character's NPC and the body that stands in for it change places. Each scenario runs for a
client that hears nothing more of an entity it is not sent, and for one that does; the random one with two dice. It also reads
that every entity that is given a character gets a number no other life has (`mmdhl.NewGeneration`).

Usage: `python -m unittest tools.tests.test_hotloader_handover` (skipped without LuaJIT). Side effects: none.
