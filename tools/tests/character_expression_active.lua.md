# Active release fixtures

[The Python runner](test_character_expression.py.md) loads these cases into
the Active Ragdoll harness. One scene drives the alternate server writer on
a generated face, tests a burst and then captures the face with the pose tool.
The other scene changes ownership of a limb during a gesture and a release.
The tests use the harness's simulated clock and engine. They write only the
normal harness result. Failure ends the LuaJIT process with nonzero status.
