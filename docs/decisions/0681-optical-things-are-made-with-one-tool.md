# 0681. Glass, lenses and mirrors are made in the game with one tool, and the renderer learns their materials from it

- **Status** Proposed 2026-12-30. Part of the user's order: "We need some tool to make glass / semi transparent like props".
- **Scope** The tool "Glass & Optics" ([`optics.lua`](../../glass/addon/lua/nlglass/optics.lua.md) and its neighbours), the native module of
  [`glass/`](../../glass/README.md) (`nlglass.SetOptics`), and the renderer's export `rtxoptics_SetMaterials`.

## Context

- The package had flat panes of glass only. Every material of glass or metal needed an entry in a Remix mod, made outside the game, so a player could not
  make one.
- Light that bends right needs closed bodies whose faces look outwards, with true normals on round faces. The game's own props are often neither.
- A look has to reach other players, saves and duplicates, and a server must not trust what it is sent.

## Decision

1. **The bodies are made in code**: prism, lenses, ball, cut gem, magnifying glass and others, closed, with exact normals, at any size within limits.
   Existing props can be given a look as well.
2. **A look is one short line of text** with checked numbers (refraction, dispersion, colour, clearness, roughness or a metal). It travels with the entity
   through the network, saves and duplicates.
3. **Ninety-six small textures are slots.** The client tells the renderer what the slot's texture stands for; no mod file is written. A slot in use never
   changes its meaning. When all are taken, a new look gets the nearest one there is.
4. **A prop keeps a stock glass or metal of the game on the server**, and each player's computer draws it with the slot's material laid over that. So the
   server needs to know no slots, and nothing of the prop is changed for good. The package's fixes draw every prop themselves (`DrawFix`); such a prop
   opts out with `RTXCustomDraw` and gets their drawing back with its old look.
5. **Without RTX** the same things are drawn as plain glass or metal by the game.

## On servers

It is a tool with server code, like the rest of [`glass/`](../../glass/README.md).

| | The server has the package | It does not |
|---|---|---|
| **The player has it** | Everything: the tool, true glass, its light. The server's copy of the add-on is used ([ADR 0584](0584-a-guest-fetches-the-characters-that-stand-there.md)). | The tool is not there and nothing can be made. Light through glass works for what is glass by a Remix mod's material. |
| **The player does not** | The Lua comes from the server. The bodies stand there and can be walked into, in the game's own glass or metal; a prop has a stock glass or metal material. The tool can be used where the server lets players use tools. | Nothing of it. |

The server checks every line of text it is sent, counts bodies towards the limit for props, puts down at most five a second for each player, and asks prop
protection (`CPPICanTool`) before it changes a thing.

Tried in the game: a server with two players, the second joining later; a saved game and a duplicate with drum, cone, ragdoll, gem and lens; a map change with
seven bodies in the world.

## Consequences

- A prop with holes in its surface may throw odd light. The tool says which shapes are made for it.
- More than 95 different looks at a time share slots.
- A prop with a look costs one small Lua call for each picture it is in, as a pane of the glass tool does. Garry's Mod leaves no way without: it ignores
  a client's `SetMaterial` on what is the server's.

## Alternatives

- **A mod entry for each look.** Slow to write, needs a reload, and cannot be sent to others.
- **Drawing the bodies from Lua each frame.** The renderer would lose track of them, and it costs processor time for each one.
