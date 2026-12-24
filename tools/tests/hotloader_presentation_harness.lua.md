# hotloader_presentation_harness.lua

Loads the Model Hotloader's shipped `mmdhl/instances.lua` (the client's side of a character that comes into view) under
LuaJIT with stubs for the entity and the natives. The stub of `CreateInstance` reads the options it is given with a JSON
reader of its own.

Usage: `luajit tools/tests/hotloader_presentation_harness.lua <mmdhl/instances.lua>`. It checks that

- nothing is written or decoded while the natives still load the model;
- the rig and every setting arrive in the options, with the entity they are for;
- further characters of the same model, and one that comes back into view, write no rig and decode no description;
- another rig, a changed description and a forgotten one are written or decoded again;
- natives that read a carrier from the cache get its key instead of its text; while they read, nothing is made and the
  character is asked about again; without the file the text is given as before;
- a rig whose text is at hand is not written.

Prints `PASS presentation`; a failed check raises `FAIL <why>` (exit code 1). Writes no file.
