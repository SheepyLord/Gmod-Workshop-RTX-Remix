# 0576. Four stages from life to death

- **Status** Accepted 2026-12-24: the user's "Make the ragdoll hold much longer before completely went out. To make
  analogy, there should be 4 stages: Living NPC -> ragdoll (laying down but havn't died) -> ragdoll without voluntary
  actions -> passive ragdoll."
- **Scope** The Model Hotloader's `mmdhl/life_last.lua`, `life.lua`, `life_server.lua`, `life_client.lua`, its
  natives, and the active ragdoll, which asks. Package only. Extends
  [0564](0564-the-last-moments-and-what-is-left-of-a-body.md).

## Context

- 0564 gave the last moments about seven seconds. In the game it was less: the hit that struck somebody down was
  counted as a further hit upon them in the same moment.
- Who was down, who was out and who was dead was known to the life layer alone, in words of its own.

## Decision

1. **Four stages, decided by one mind** (on a client for corpses of that game alone):

   | Stage | Who | What one sees and hears | How long |
   |---|---|---|---|
   | 1 living | an NPC, or a ragdoll that is awake, asleep or has fainted | as before | |
   | 2 down | struck by a deadly hit, not dead | still themselves: breath, eyes that look for whoever is there, a hand on the wound, a try to raise themselves, a little crawling, a hand held out; words few and quiet | about 45 s, 30 to 70 by the wound and the dice |
   | 3 out | without a will of their own | breath with longer and longer gaps, a nerve now and then, one long breath at the end | about 35 s, 20 to 55 |
   | 4 passive | dead | what strikes the body ([0577](0577-what-strikes-the-dead-shows.md)) | as long as it lies there |

2. **Everybody else asks**: `Life.Stage(ent)` answers 1 to 4, or nothing where the layer has nobody, and the hook
   `MMDHLLifeStage(ent, stage, before)` tells each change, on both sides. The stages are the same for an NPC with the
   active ragdoll on or off, for ragdolls of the library and for the drowned, whose own times stay.
3. **Longer is calmer, not crueller**: about one movement a second for twelve seconds, then more and more time
   between, but something every six seconds as long as somebody still lives.
4. **A shot in the head that strikes somebody down takes the will, not the breath**: stage 3 at once, for 10 to 25 s.
   A grenade close by does the same.
5. **Every further hit takes its share of what is left**, of both stages alike; one of the burst that struck them down
   a tenth of that. What they strike themselves against while they fall and crawl is no hit. Another shot in the head,
   a blast or a hit as hard as a death ends stages 2 and 3 at once. Whoever is unconscious when they are shot dead
   goes straight to stage 3.
6. **Bodies are not taken away before stage 4.**
7. **The limits of 0564 stay**: six bodies by muscles, four of them without a will. The others lie, breathe and come
   to stage 4 in their own time.
8. **Two sliders** in the section **After a deadly hit**: `mmdhl_life_dying` (0 to 180 s, 45) and `mmdhl_life_out` (0
   to 120 s, 35). At 0 a stage is left out.

## Consequences

- In the game an enemy was down for 54 s and then lay without a will to the end of 95 s; a friend was down for 39 s,
  to be seen alive in every second of it (two films, the user's settings).
- Somebody struck down needs a minute and more until the body is only a body. Whoever wants it quicker has the
  sliders, a second shot and **Clean up**.
