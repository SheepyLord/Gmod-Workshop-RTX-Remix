# character_performance_scene.lua

[The Python test](test_character_performance.py.md) runs
[the courtyard fixture](../qa/character_perf_scene.lua.md) with generated players,
models, physics objects, clocks and command buttons. Its two arguments are the fixture
path and the realm, `server` or `client`. Use `tools\check.ps1 --only test_character_performance`.

Checks control and crowd counts, delayed bindings, cancellation, refusal, changing selection
tokens, duplicate and late drive requests, sleep and wake requests, handoff and grip statistics,
attack only with the intended weapon, a late completion after cleanup, the player's
restored state and an unrelated entity left alone. It changes memory only. No actual
actor motion or gameplay timing is measured. Success prints `PASS` and the realm.
LuaJIT exits nonzero on a failed assertion.
