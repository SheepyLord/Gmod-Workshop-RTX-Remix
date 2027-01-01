# blood_impacts.lua

PoC tuning uses droplet drag .9–3.5, mist drag 20 and reverse-cone mist, with longer droplet flight.
World collision traces are accepted through HitWorld even when their entity fails IsValid.
Diagnostics also retain landing/trace-miss and ragdoll-impact counts.

Ragdolls use existing Impact/Impact_GMOD/RagdollImpact dispatches, preserving native physics,
sounds/decals and previously registered Lua effects. Known ragdolls use the event's surface property;
world rays can hit cached client ragdolls (`hitclientonly`), with at most 160 extra traces/checks/s.
Living NPC/player events are left to BloodImpact, mechanical/bloodless/non-flesh bodies stay dry,
and only bullet/buckshot damage qualifies. A weak client ragdoll map retains its source's blood
colour and creation ID. A current code, including explicit no-blood, takes priority. If the
game reports no code, the donor and surface remain usable. A donor never turns metal or an
unknown surface into flesh. An imported ragdoll without its own colour can read its former
actor's colour, including no-blood, only through the existing matching Model Hotloader
generation. An unbound body falls back to flesh, alien and chitin surface colours. A 160-entry
window of 25 ms matches the same entity, creation ID, contact and shot direction. This fits
the full surface-check budget, including culls, with no change to the 80-event limit. Each effect
name can match a pellet once, in the order the pellets arrived. Another pellet, shot from
another place or nearby contact counts separately. Impact supplies
no blood amount, so a missing/unit scale uses 12. Off forwards the original dispatch without extras.

Client `BloodImpact` override, with the engine's normal observer dispatch (no new networking).
Off/master off/amount 0 forwards the same CEffectData using `allowOverride=false`; mechanical/unknown
colours also use the engine. Source uses that dispatch and adds no ragdoll spray. An existing Lua
`BloodImpact` provider keeps its registration. A claiming `NativeLoaderBloodImpact` hook gets
one query and can consume the whole impact. Re-entering the query with the same hit does nothing.
A failed hook or liquid call logs its first error and allows the remaining providers to run.
The sprite burst has one error boundary outside the loop. Even if an emitter fails, its finish
call is attempted once. An unfinished particle is retired. Any completed sprite or admitted
liquid still counts and prevents a second stock burst.
Explicit bloodless actors and the game's own particle and blood filters remain respected.
Turning off `violence_hblood` or `violence_ablood` retires that family's active particles,
pending callbacks and liquid. Turning off `r_drawparticles` stops both kinds. A later
re-enable permits fresh hits and leaves outstanding admissions charged to the ordinary budget.
No PCFs, shared effects materials or bullet/damage hooks are changed.
The documented stock red/yellow/green/antlion/zombie/worker colours use the chosen blood scheme.

An engine `BloodImpact` can lack the actor. Bind the first matching `Impact`, `Impact_GMOD`
or `RagdollImpact` in that frame, at the same position, in the same direction and family.
Each subsequent report must match the bound actor, creation ID and carrier generation. The
same 160 records retain external claims, culls and stock fallback decisions even when there
is no palette sample. Only a successful owned spray supplies a model sample to `Impact`.
A model with a different stock blood family
or a rainbow palette gets the corresponding model mark from the same stain budget. For that
successful projection, or an explicitly bloodless flesh target, only the native call runs with
the model's render mode temporarily set to `RENDERMODE_TRANSALPHA`. That skips its default decal.
Restore the mode immediately, even on error. Other modes, earlier add-on handlers, other
surfaces, unavailable patterns, Source and ordinary matching palettes retain native handling.

The optional client module can also report a world blood subrect after both dispatches.
The original burst, surface impact and world mark must share a rendered frame.
Simulation time alone can stay fixed while the client submits another view.
An anonymous burst belongs only to its own frame. The violence filters use
the matching blood family. A declined projection spends a rate-limited
attempt and returns its reserved live slot, even on a delayed texture load.
After a clear, late callbacks have no claim on the new budget.
Match only one current actor and forward cone in the same frame. Confirm the world position
with a brush trace and require a differing palette, the expected stock material, an already
loaded pattern and a successful immediate projection. Otherwise the game draws the decal.
The same impact may supply up to four such marks. A separate 48 checks per second limit
bounds the traces. The marks share the ordinary stain budget. The status command includes
world decals seen, replaced, ambiguous and rejected for readiness or budget.
See [ADR 0769](../../../../docs/decisions/0769-match-the-world-blood-decal.md).

`nativeloader_blood_impacts` defaults on. `nativeloader_blood_amount` is 0–2, default 1. Effect scale
(stock blood amount, clamped .5–255 and square-root normalized around 12, gain bounded .4–2.8)
is a damage proxy, not a damage measurement. This preserves differing pistol/rifle amounts even
when the engine scales multiplayer blood amount up. Detail reduces after 768/2048 units,
and effects beyond 4096 units are culled. The impact direction comes from the event, never the
observer's camera. A wider, slower reverse cone and narrower forward cone approximate spatter; the
event cannot identify an exit wound. Every fifth particle is low-opacity mist lasting .10–.22 s;
other droplets last .75–1.8 s, with several sizes, gravity, size-dependent drag and one collision
stamp each. Collision traces reject sky/solid starts; all stains use `util.DecalEx` and owned maps.

One sample sets the palette for liquid, mist, fallback drops and their marks. The drops of one
colour share a material, the mist another. Rainbow varies between hits. A palette change reaches
the colour of each live material at its existing family and index. An impact has the patterns of
its drops loaded while they fly (`BO.Prepare`). A drop that lands on
the world before that leaves its stain with its pattern, some frames later; on anything else, which could move away, the
pattern is loaded at once.

**As a liquid.** Where the add-on part `fluid` is there and can (`BloodOverhaul.Liquid`, set by
[`nlfluid/blood.lua`](../../../../fluid/addon/lua/nlfluid/blood.lua.md)), a hit goes to its simulation: `Ready` is asked once the distance, the events a second
and the water are settled, and `Hit` stands for the droplets that the budget has room for. Only the
accepted drop equivalents count. The mist, every fifth, is still drawn here. If either call declines,
the same hit uses sprites within the existing budget. A cleanup, the clear command and each
off switch clear the liquid too. Entering Source retires live sprites and invalidates pending
stain callbacks. The command `nativeloader_blood_status` adds a line for the liquid,
and an impact found on a ragdoll names it, because that is solid and in its own blood's way.

`BloodOverhaul.Stamp(code, index, size, position, normal, found, along, longer, model)` is the stain that a landing droplet leaves, for the liquid as well: the same
settings, budgets and patterns. `found` is a trace the caller has already made; with `along` and `longer` the stain is drawn out that way on the map. It
answers true for a placed or reserved mark, false after a trace miss and nil when unavailable.
The optional `model` flag requires a compatible model material before replacing a native mark.
On brushes and the map `util.DecalEx` takes its direction as the way of the decal's width, on models as where the
surface faces ([facts](../../../../docs/RESEARCH.md)), so on models a long stain is larger instead.

Hard limits: 80 accepted events/rolling second; 640 particle admissions/rolling second, 512 live
(conservative expiry count), 42 per impact; 48 stains/rolling second, 384 per map/explicit-clear
epoch. A saturated budget suppresses extra work. Engine decals have no individual retirement API,
so the total stops growing until map cleanup or `bloodoverhaul_clear` (which explicitly clears all
engine decals). Toggles do not reset budgets. Turning the effect off also kills its live particles;
stains already on walls stay until cleared. External add-ons retain their own budgets.

`nativeloader_blood_status` prints dispatch, stock/cull, particle, stain and denied counts. Its
second line gives accepted hits, liquid, fallback, mist, add-on claims, suppressed stock bursts,
duplicate reports, disabled settings, failures and the latest provider and palette. Only an actual
`BloodImpact` without a working provider goes back to the engine on failure. A culled hit stays
culled. A ragdoll's original `Impact` has already run and never needs a synthetic stock burst. Reads
client settings, event data and world collision traces; writes in-memory materials/particles/decals.
No disk writes or exit code. See ADRs 0119 and 0760 and the Lua harness.
