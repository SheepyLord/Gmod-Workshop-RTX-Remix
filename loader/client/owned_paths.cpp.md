# Owned file paths

The journal index also projects package add-on files below `addons/<name>/lua/` into
GMod's virtual `LUA` search path, so `file.*`, `CompileFile` and `include` probes of
those virtual paths can recognize package ownership. A server-provided file with the
same virtual path is still an unresolved collision case; do not ship this view until
that precedence is proved in game.
The index also keeps exact Workshop item IDs for the verified package owners in the
journal, plus the project's distribution item when a local package is used beside a
subscription. It does not classify unrelated subscribed content.

Builds a per-generation file and directory index for the RTX package and the subscribed RTX packages accepted into the verified client catalog. GMod `GAME`, `LUA`, `DATA` and `BASE_PATH` names are normalized separately. The PoC server-view filter uses it to answer file-library queries without matching name fragments. Unknown realms and unsafe paths are treated as hidden in this experimental view. It does not alter files on disk.
