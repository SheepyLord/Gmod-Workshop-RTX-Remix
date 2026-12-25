# 0567. What is left in a frame is loose glass that everybody knows

- **Status** Accepted 2026-12-24, in the round "alive": the user's "Leftover glass on the window frame can not be
  shoot or collide off".
- **Scope** The glass add-on (`server.lua`, `damage.lua`, `debris*.lua`). Package only. Amends
  [0553](0553-the-finest-glass-is-no-body.md) (shards that hold in their frame) and extends
  [0552](0552-what-breaks-glass-goes-on.md).

## Context

After a whole break the client drew shards in the frame by itself. No server knew them: nothing hit them, nobody else
saw them, and a window that belonged to the map lost its entity.

## Decision

1. **What a whole break leaves are cells of the pane itself**: solid, in every snapshot, the same for server and
   clients.
2. **A pane with a hole is open.** From then on a blow is not a crack but takes the cells it meets. How much a cell
   holds goes by its size and by how much of its outline the frame holds, and falls with what still stands, so corners
   come off last but come off. Struck cells split through the point; neighbours loosen by chance 0.06 to 0.68 s later;
   what no frame holds falls.
3. **Bodies that brush an open pane take glass along** and lose 4 % of their speed. With **A touch knocks loose glass
   out** off only who runs does: a frame may hold nobody up for good.
4. **A window the engine owns hands its record to an entity of ours** a tenth of a second after it broke. One that is
   only removed leaves nothing.

## Consequences

- A blow is one small message. More than one empties a frame, one shot never does. In the game: seven pistol shots for
  ten shards, ten of buckshot for twelve, eight punts of the gravity gun for twelve.
- A save holds none of it: a pane of ours comes back whole.
- A guest without our client side meets shards they do not see.
