# cl_23_backend.lua

Client Advanced Material Editor backend choice (`auto`, `vanilla`, `rtx`). The saved `advmat_backend` ConVar is now
client-local: its value is not sent as player userinfo on every join. The existing RTX HELLO protocol tells a
cooperating server when the RTX backend is active.

Loaded by the editor's client autorun. Inputs are the local ConVar and callable Remix capabilities; outputs are
the next editor session's backend and change hooks. It sends no network message itself and has no exit code.
