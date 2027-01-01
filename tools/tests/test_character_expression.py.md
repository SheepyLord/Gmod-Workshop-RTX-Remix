# Character expression checks

Run `python tools/lib/hidden_desktop.py -- python -m unittest discover -s tools/tests -p test_character_expression.py`.
The tests insert the [Life scenes](character_expression.lua.md), including
the loaded single-axis hinge, and
[Active scenes](character_expression_active.lua.md) at each harness's dispatch
point in memory. Each case runs in a new LuaJIT process. Inputs are generated
rigs, fake physics objects, test clocks and the production Lua modules.
The runner writes unittest results and reports failed scenes on stderr.
The grip and timeout cases cover all 18 physical bodies and the loss of
the ordinary physics callback during a transition.
It needs no game, sound bank or native module. An unavailable LuaJIT skips the
cases. Exit status is zero on success and nonzero on failure.
