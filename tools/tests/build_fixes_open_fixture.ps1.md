# build_fixes_open_fixture.ps1

The engine-lines test passes the corresponding source’s `tests/open_fixture` directory and an empty temporary directory. The script builds a Windows x64 host and three local provider stand-ins there, using MSVC and the vendored Lua interface declaration. It exits with the compiler’s status. The Python test runs each module-open case in a fresh process. [Test driver](test_engine_lines.py.md)

With -OptionalModules the runner also compiles optional_provider.cpp and fixture_context.asm, then the same GPL host
with optional_behavior.h and NL_TEST_HOOKS. The host calls the actual linked Lua callbacks in test-only providers.
Cases cover flags, privacy, overrides, owners, surfaces and cleanup. No game or renderer runs.
