# 0564. The last moments, and what is left of a body

- **Status** Accepted 2026-12-24, in the round "alive": the user's "many effects are not implemented yet, mostly after
  the NPC / ragdoll is killed [...] please better design this part for better experience". How long its parts last and
  what they are called is [0576](0576-four-stages-from-life-to-death.md)'s, what strikes a body
  [0577](0577-what-strikes-the-dead-shows.md)'s.
- **Scope** The Model Hotloader's `mmdhl/life_last.lua` (new), `life_model.lua`, `life_body.lua` and the settings
  section **After a deadly hit**. Package only. Extends [0531](0531-life-and-feelings-of-imported-characters.md),
  which had left these effects of EEER out.

## Context

Each of EEER's effects after a death was crude by itself: kicks in random directions, a wave through fourteen bodies
without an end. Together they told one thing at every moment, that somebody has died here just now. Without them a
killed character lay there like a statue from the second second on.

## Decision

1. **One plan for each death**, drawn from what is known of it (the place, the blow, whether it ran, stood, lay or was
   held) and from its own dice: it gives way, holds on, lets go; its nerves twitch for ten to forty-five seconds; then
   nothing. Arithmetic only, on both sides.
2. **Everything is a wish of the joints' muscles** inside the physics step
   ([0306](0306-ragdoll-joints-inside-the-physics-step.md),
   [0532](0532-muscles-for-ragdolls-inside-the-dynamic-joints.md)); every moment has its counterpart on the next body.
   No kick, no force at a body. Twitches and movements on purpose are led: the wish goes from where the limb lies to
   where it should be, with four to five times the usual stiffness.
3. **Limbs, eyes and small things have a timeline each** while it holds on. With one for all the first game showed a
   single movement in six seconds.
4. **Many at once:** of the dying and the dead the six nearest move by muscles, four of the dead. One that is still
   has no timer turn but every five seconds, no message, a sleeping body.
5. **What is done to a body shows for as long as it lies there** (`hit`, `land`, `lift`, `release`, `press`). A struck
   limb jerks for a minute and a half after the last breath, then there is the push alone.
6. **A ragdoll of the library can be killed**: what it takes adds up and fades with a time of two minutes, a head
   counts three times, a limb half; a hundred kills it (a slider, 0: never). Falls and throws only knock it out.
   **Bring to life** in its menu brings it back.
7. **A second deadly hit ends it**: a shot in the head or a grenade at once, any other takes its share of what is
   left. Who is dead stays so in copies and saves.
8. **With the Dynamic Active Ragdoll on its engine has the fall**, and this begins when it lets go; without it this
   has the fall too.
9. **Switches** for how long they hold on, twitching, reactions, steps, head shots and how much a ragdoll can take.
   EEER's like switches are taken over once if they were off.

## Consequences

- Six who die at once cost 0.06 to 0.14 ms a tick in the first ten seconds and 0.006 when they are still, besides the
  joints' own step (one session on a busy computer; not measured again after the reviews' repairs).
- Players walk through a corpse as before; props rest on it.

## Alternatives considered

- **EEER's own way**: standing dead, a running copy, poses held for eight seconds, a first hit that decides. Not
  taken.
