# test_mcp_lua.py

Tests of [`mcp_lua.py`](../mcp_lua.py.md), no game needed: The request wrapper run in LuaJIT through lupa (skipped without lupa) against stand-ins for GMod's CompileString, util.TableToJSON, file and entity functions: returned values with a nil hole, vectors and entities, a runtime error, a syntax error, no value, cycles and NaN, a missing bridge file and a bridge loaded from the data file. Also: long strings no code can end early, console lines without ';' or '//' and under the console's 512 and SendLua's 254 bytes, id and token checks, the route matrix for every mode and realm with reasons for refusals, and result decoding (holes, another request's or session's file refused).

Run with the folder's other tests, from `tools/gmod_mcp`: `python -m unittest discover -s tests` (`tools\test.ps1` does, on its hidden desktop).
