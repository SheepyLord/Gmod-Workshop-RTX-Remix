# life_water.lua

The server loads this module with [Life](life.lua.md). Life and the
Dynamic Active Ragdoll call it for actors they already serve. It creates no entity scan
or standing timer. [ADR 0758](../../../../../docs/decisions/0758-water-support-and-breath.md)
covers the changes.

- `Life.Float(ent[,water,controller])` sets a Source buoyancy ratio per physics object and
  returns total mass in kilograms. A false second argument restores prior ratios and
  releases cached references. The cache distinguishes a replaced object from the
  previous object at the same index. An unseen material change supersedes our last write.
- `H.Ratio` uses mass in kilograms and volume in cubic Source units. A fully submerged shape
  displaces its volume times 0.016387064 kilograms at ratio 1. The setting scales the
  target displacement. Chest, limb and retained air factors vary its distribution.
  Source supplies contact, partial submersion, rotation and fluid drag. A generated shape
  with no measurable volume retains the material-based calculation.
- On a branch without a ratio getter, no setter is called. If a body descends faster
  than 12 units per second in water, a shared `MMDHL.LifeDisplacement` tick can add
  a bounded shortfall based on the native volume at ratio 1. This estimate cannot
  identify a third party's custom ratio. It tapers with ascent and ends on exit, sleep,
  removal, zero float, handoff or shutdown. It has no dry or unoccupied tick.
- `H.Airway`, `H.Observe`, `H.Facts` and `H.Passive` sample the physical waterline and
  exposure independently of the water renderer. `H.Support` checks short downward
  traces, upward normals and speed relative to a platform. The airway follows a usable
  mouth attachment, the eyes or the physical head, in that order.
  Both the attachment cache and the lift cache check the previous physics
  object before comparing it with a replacement. Holding, freezing or pinning
  a limb prevents unsupported rest from earning energy.
- `H.Placed` distinguishes an active controller with parked physics bodies from
  player freezes. Partial pins stop swimming while the mouth still determines
  exposure. A load's per-limb restrictions remain available to other controllers.
  `H.Posed` advances only water observations during a bone or face edit, discards
  deferred gestures and applies no impulses or ratio changes. A whole picture
  (at least 12 frozen parts) and a statue retain their previous water clock.
- `H.Park` marks the simulation time of a live handoff in memory. `H.Rebind`
  accepts any later work or recovery from that same actor before Life stores
  its next snapshot. The live owner, active fallback mind and controller all
  share one record. A temporary NPC body uses the NPC's asset and generation.
  A new binding cannot inherit a previous swimmer's exhaustion, and a real
  duplicator restore always starts from the serialized scalar reserve.
- `H.Controller` supplies power to [active_world.lua](active_world.lua.md).
  `H.Stroke` applies a free ragdoll's lift and steering at the belly, ribs and head.
  A new obstacle interrupts the pull. Deliberate revival invalidates any prior reserve
  still held by the controller. `H.Retire(ent)` does that for a body revived without a
  Life actor. `H.Fatal` offers a single ordinary drowning
  damage event to the game for a linked NPC. `H.Publish` updates `Life.AIR` only on change.
  Bits 0–3 hold restriction, bit 4 means a covered airway and bit 5 marks a rescue
  still in progress. The latter remains set after emergence until Wake is eligible.

See [life_drown.lua](life_drown.lua.md) for elapsed effort, air and recovery. Client
appearance and audio settings have no input to the physical calculations.
