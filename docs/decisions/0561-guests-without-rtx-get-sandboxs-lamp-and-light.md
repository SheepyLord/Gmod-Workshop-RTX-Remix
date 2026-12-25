# 0561. A host with RTX sends guests without RTX Sandbox's own lamp and light

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** The RTX fixes' `gmod_lamp.lua` and `gmod_light.lua`. Package only. Completes
  [0395](0395-without-rtx-the-whole-package-stands-down.md) for multiplayer.

## Context

- The package's lamp and light stand in the place of Sandbox's files. Without RTX they include Sandbox's own
  `sandbox/entities/entities/gmod_lamp.lua` and `gmod_light.lua` and do nothing else (ADR 0395).
- A guest of a server gets its Lua from the server, and a file is sent when it runs there and says `AddCSLuaFile()`. On a
  host with RTX Sandbox's two files never run. So a guest without RTX was told to include a file nobody had sent: two
  errors in the console, no lamps, no lights. Found by running every Lua file of the package as host and as guest
  outside the game; it had been so since ADR 0395.

## Decision

The package's two files send Sandbox's, by name, beside themselves.

## Consequences

- Guests without RTX have the lamp and the light they have on any server. Guests with RTX receive two small files they
  do not use.
- What a guest sees of the package's other parts is not changed by this.
