# instances.lua

The client uses this module to attach, transfer and release native presentations
and to synchronize expressions and manual bone poses. A released instance drops
its reusable capture matrices and visibility state. The next instance on that
entity starts with fresh state. Each presentation reads the current flex scale
and weights, including expressions inherited by a player-model copy.
