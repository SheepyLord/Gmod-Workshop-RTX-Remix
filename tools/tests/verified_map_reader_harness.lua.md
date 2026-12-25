# verified_map_reader_harness.lua

The [test driver](test_verified_map_reader.py.md) runs this harness with LuaJIT and the path to the packaged
client autorun. It stops at the first call to the map interface. It checks both ways of providing the optional
NikNaks module, an absent or broken installation, existing globals, the ordinary start and the off switch.
The simulated loader counts missing file errors even when Lua catches the exception.

It needs no game or network, reads the autorun and writes only to standard output. Exit 0 prints
`PASS verified map reader`. An assertion or Lua error returns a nonzero status.

The harness also takes the server entry point and a pipe-separated list of expected guest files. It runs the actual host entry point with client-side Lua both disabled and enabled, checks all required dependencies, rejects test files and unrelated files, and confirms that an inactive host sends nothing.
