# character_water.lua

[The Python runner](test_character_water.py.md) launches a separate LuaJIT process for each case.

`luajit tools/tests/character_water.lua <case> <mmdhl folder>` reads the Lua sources,
builds synthetic actors and prints `PASS <case>` on success. An assertion or Lua error
exits nonzero. The harness changes no settings, writes no files and opens no game.

| Case | Observation |
| --- | --- |
| `float` | Vertical drop in still water at three sizes and three step rates, settings 50–200%, added load and initial downward motion |
| `ownership` | Zero, invalid and replaced ratios, new mass, changing volume, takeover and exact release |
| `pose` | Placed controller, limb locks, retained load map and a frozen rescue deadline |
| `readonly` | Correction with no getter, ascent taper, dry exit, sleep and zero setting |
| `chest` | Repeated and independent contact, pressure, release, zero available volume, pauses and no underwater refill |
| `exposure` | Wading, intermittent access to air, interrupted rescue, re-entry, a long time gap and drowning disabled |
| `states` | Manual sleep, submerged Wake, passive, terminal, faint, natural death and a vetoed NPC damage request |
| `handoff` | Snapshot round trip, earlier gulp-only episode, elapsed exposure, malformed values and a save without lungs |
| `support` | Walls, undersides, a bank, relative platform speed, elevator recovery, frozen limbs, mouth attachment and clearance |
| `airbits` | Rescue status, pressure and airway coverage change independently and clear on release |
| `stale` | Repeated disposal and replacement of heads and ratio owners with an equality operator that rejects stale objects |
| `toggle` | Life toggled during active work, a rebuilt controller, an explicit copy and a dry handoff |
| `binding` | NPC carrier exchange, asset and generation changes, reused controller and a revival without a mind |
| `dry` | Active-only wet exit, supported recovery, dry re-entry, a submerged mouth and a grip |
| `motors` | 140 seconds at three tick rates, a short hold, controller rebuild and exchange, final power cutoff, supported recovery and deliberate revival |

The drop uses a simple deterministic drag law. It checks the coefficients and response
direction. Real VPhysics contacts, equilibrium, appearance and sound require game tests.
