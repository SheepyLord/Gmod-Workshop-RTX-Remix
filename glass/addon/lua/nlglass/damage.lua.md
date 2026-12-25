# damage.lua

Every cause of damage as one impact in the pane's own frame; a client uses `Touching` alone. `FromDamage`, `FromCollision`,
`FromBody`, `FromTouch` and `Fallback` return a quantized point, direction, energy, kind (`sharp`, `blunt`, `blast`), speed, seed, and for things that
come through their shape.

- **Energies.** Things and people: half of mass times speed squared; damage times 12,000 (bullets, buckshot, crush), 16,000
  (blows), 20,000 (blasts). A bullet that does a point of damage or more counts 150,000 at least: it is steel at 300 m/s,
  however little it hurts. On tempered glass bullets count six times and blows with a tool four times: whatever goes through
  its skin lets all of it go.
- **`Parts`**: up to eight discs where the limbs of a ragdoll, a player's hull or a prop will cross the pane's plane, so the
  hole has their shape. Two that lie together are merged until the message holds them.
- **`BodyMass`**: behind the part that hits stands the rest of the body, each part by how much of the blow's speed it has.
- **People** break glass only when they come towards it at `rtx_glass_player_break_speed` or faster, with their middle over
  glass that is still there and within reach of the pane; hulls stay axis aligned.

- **What is left in a frame** (ADR 0567): `Touching` answers what a moving hull meets within two ticks, with 6 kg, or with all of a
  person from the break speed on, and whether something gives way; `FromTouch` adds up what somebody leans with (100,000 at
  most). A club, a fist or the gravity gun reaches the nearest shard within 14 units of its point, a bullet within 2 (`Onto`).
  Damage without a place falls where the attacker looks. The gravity gun's one point of damage counts 200,000, over 7 units.
  Buckshot brings each pellet that met the pane (`r.grains`).

Points outside a pane are moved to its edge. Changes nothing but the record's seed.
