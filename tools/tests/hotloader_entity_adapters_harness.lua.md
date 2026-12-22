# hotloader_entity_adapters_harness.lua

Takes the block "Engine Entity methods take precedence over SENT methods" out of the Model Hotloader's shipped
`autorun/mmdhl.lua` and runs it with a stub of the entity's metatable that counts questions. The adapters send 20 bone and
flex functions of a `mmdhl_ragdoll` to its own methods and everything else to the engine.

Usage: `luajit tools/tests/hotloader_entity_adapters_harness.lua <autorun/mmdhl.lua>`. It poses a skeleton of 69 bones in one
frame (one question for validity, one for the class, not 138), checks that arguments and results pass unchanged, that
the special class still answers itself, that an entity which learns its class later is asked again in the next frame, and
that removed entities, no entity and a second reading of the file behave as before. Prints `PASS entity adapters`; a
failed check raises an error (exit code 1). Reads only the given file and writes nothing.
