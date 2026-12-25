# 0589. Joining a game loads only the client code it needs

Accepted for the local Alive 5 build on 2026-12-25. Package only.

## Why

The shared active ragdoll script exceeded the repository's client transfer margin. Its largest section contained
the host's controller. Separately, the verified multiplayer client attempted to load an optional map library even
on servers that never sent it. The missing module printed an error before the existing fallback ran.

## Decision

Keep settings, properties and client hooks in `active.lua`. Only the server includes `sv_active.lua` after the
client returns. The controller uses the same shared settings and actor tables. Both paths are known to the
companion. The size check still measures every script that may reach a guest.

Both add-on entry points check for the optional Lua module before requesting it. An existing NikNaks
global still works. Without either supported module path, the package uses its built-in reader. An active
RTX host sends its autorun dependencies with the normal AddCSLuaFile calls, including the map interface and
patcher files. A test compares the list with the package. The server setting sv_allowcslua still governs local
scripts. The loader's switches are unchanged.

## Consequences

A host that starts without RTX continues to leave the package's server features inactive. It has no imported
characters to share through that system. A guest can still run its own permitted local effects. This resolves
the outstanding host test in [ADR 0584](0584-a-guest-fetches-the-characters-that-stand-there.md).
