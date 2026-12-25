# second_copy_harness.lua

Runs the first lines of an add-on's autorun file on a made-up game in which everything can be called, and counts the files it loads. An add-on
that keeps one global table for all of its files must not run twice in one game: on a server whose host has the RTX package, the server's copy
runs already when the RTX client module starts this computer's own (ADR 0584).

Usage: `luajit second_copy_harness.lua <autorun file> <the name of its global table>`. Prints `PASS <name>`, or fails with what was expected. It
loads in an ordinary start, also a second time, and on a server that has not sent it; it stands down beside a copy the server sent and in a
start without RTX. Writes no file. Run by [test_second_copy.py](test_second_copy.py.md).
