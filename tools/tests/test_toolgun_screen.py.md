# test_toolgun_screen.py

Runs fifteen GPU-free LuaJIT scenarios in [toolgun_screen_harness.lua](toolgun_screen_harness.lua.md),
including the screen as the first HUD draw and after another UI draw, screens from providers, and a provider's own
camera (ADR 0386).
Included in tools/test.ps1's discovery; skips if LuaJIT is absent. No game, files or network changes.
Exit 0 on success, nonzero on failure.
