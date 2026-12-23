# 0462. The dance light minds whoever stands in it, and goes dark for another camera

- **Status** Accepted 2026-12-22, on the integration branch.
- **Decided by** Claude, after a character that stood in the sun turned out white in the user's game.
- **Scope** The character motion importer's flashlight (`cl_flashlight.lua`). It adds to [0209](0209-the-dance-lights-uniform-lighting-and-options.md):
  what follows holds only where that one has no dancing character to go by. No loader or runtime change, no new setting.

## Context

With Uniform lighting (0209) the light follows its distance to the *dancing* character. With nobody dancing in the beam it
measures what its axis points at and brightens for that, up to sixteen times. An imported character, an NPC or another player
who only stands there is not on the axis when the player looks past them. Seen in the user's game, where the light is left on
between dances: a character stood 105 units before the player, who looked along a street, and was burned white by a light at
its maximum (radiance 173 where 12 is right). A step to the side, with a wall behind the character, the same light was right.

The light also stayed on at the player's eyes while another camera had the picture. The RTX fixes' flashlight goes dark then,
by the hook `RTXFlashlightHidden` ([0250](0250-hide-yourself-during-camera-motion.md)); this one never asked.

## Decision

1. **With no dancer in the beam, whoever stands in the light counts too**: an NPC, a NextBot, a body or another player inside
   its cone whom the player can see. The light is set for the nearest of them if they are nearer than what the axis points at.
   So this can only make it dimmer than before, never brighter. A dancer still comes first, as in 0209.
2. **They are looked for where the dancers are**, in the look into the beam four times a second. Of all it finds, the nearest
   twelve are asked for a free view with one trace each.
3. **In the player's own view the light asks `RTXFlashlightHidden`** and goes out while an add-on answers true. The motion
   player's own camera paths keep their light: it is made for them.

## Consequences

- Somebody close by at the edge of the light now keeps it low while the player looks into the distance, which is then darker
  than before. That is what a photographer would choose, too.
- With Uniform lighting off nothing changes, and nothing is looked for.
- The standalone Workshop item of the motion player holds a copy of this file and does not have the change yet.

## Tests

`tools/tests/test_lights.py`, scenarios `bystander` and `another_camera` of its harness. Without the change the first finds the
light 23 times too strong for somebody at 124 units.
