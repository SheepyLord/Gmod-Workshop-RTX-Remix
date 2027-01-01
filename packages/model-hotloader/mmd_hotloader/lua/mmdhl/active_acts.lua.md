# active_acts.lua

Wall and lean targets now use the shoulder's own reach and a clear path to a verified surface.
Each palm follows a point in the receiver's local frame. Losing the receiver, reach or clearance
releases that target. The wall option applies to both gestures. A free hand may instead accept
the pair controller's brace. Pinned, frozen, weapon and tool-controlled limbs yield immediately.
The stagger checks the predicted centre of mass relative to the support and whether a recovery step
has space. See [active_support.lua](active_support.lua.md).

What a moved character does over the engine's balance, and what it tells of itself, for the Dynamic Active Ragdoll
(on by default since ADR 0578). The server's alone: [active.lua](active.lua.md) includes it and calls it, nothing here
runs by itself.

- **The jolt of a hit (`A.Jolt`)**: before any will, the struck part is thrown the way the shot went, what it hangs on
  follows 25 to 50 ms later, the head lags and comes after; all of it is over in a quarter of a second. The kicks are
  motors of the module's `Lead`, which keeps the joints whole and the body's momentum its own. A burst adds up to a
  limit. Not while it is held, lies or gets up. Strengths: `A.JOLT`, degrees a second for a pistol's push.
- **A thing from above (`A.Bonk`)**: a blow from above turns nothing about the upright, so it has a word of its own: the head
  is knocked down, the back after it, `crown` (both hands over the front of the head, then one that rubs it).
- **Legs that give (`A.GiveWay`)**: drawn at the hit, begun a moment later as the engine's own catch of a fall: with a hand
  on the wound the knees go soft, it sinks on its hands and lies down. Which way is drawn by a small push at its chest
  (`A.GIVE`): two times in three forward, else aside or back; left to the engine it sat down backward nearly every time.
- **Gestures (`A.Gesture(st, what, seconds, how)`)**: the engine stands the character, its arms do something of their own:
  `grip` (hands to what holds it), `wall` (hands out to a wall it is thrown at: `A.Walls`, one trace twelve times a second
  and only while it moves fast), `guard` (before the face: a blast, a near shot, a thing thrown at it), `lean` (a hand on
  a wall beside it), `hug` (arms round itself, shivering, out of the water), `brow`, `sore` (a hand on the wound). The
  stronger wins (`RANK`). `A.Over` gives the jolt's motors for a step's `Lead`; `A.Arms` those of the arms and the head for
  a second one, which starts from what the engine would have done with them ([active_muscles.lua](active_muscles.lua.md)'s
  `U.Arms`). While a gesture has them the arms pass the body. The hand that keeps a gun does no gesture (it may be pointing it), and
  what takes one hand is the other's then. While one hand brushes the brow the other arm may brace, and only
  the first is marked as being at the brow. The guard, cover, rub and brow gestures bend the elbows more
  and meet the forehead from below. On the carrier fixture the 32 fixed arm targets keep at least 12 degrees
  clear of the new stops, with upper-arm elevation below 98 degrees (`arm_poses`). When its time is up
  a hand is brought down before the body (`A.LOWER`) and only then left to the engine.
- **A stagger ends (`A.Stagger`)**: thrown off its balance, a character has it back within a few steps or goes down. After
  `A.STAGGER` units (130 to 175, drawn each time; more for one that was running) without a stand between it gives up its
  feet and puts out its hands, the engine's own catch of a fall. On a thing that moves the way is counted against that
  thing. On the stage all who caught themselves had done so within
  131 units; without this some ran on for 230 to 430. Setting `mmdhl_active_ragdoll_step_limit` (on).
- **The end of a reaction (`A.Coda`)**: steady again, it looks at the wound, then at who did it, and lets its breath go;
  only then is it handed back. Once a hit; anything that happens to it ends it. The way back waits until her hands are
  done with what they do (`A.Busy`, `A.WAITS` seconds at most); a hand on a wound or a wall stays there till then.
- **Getting up (`A.RisePlan`, `A.Rise`)**: the get-up's clip on the character's own clock (the module's `GetUpPace`): slow
  at first, so the body is taken along and not snatched into the clip's first pose; quicker than the clip when fresh,
  slower when hurt; a rest on hands and knees; badly hurt it may sink back once before it makes it. One that is after a player
  takes no breath on the way and is up in some 2.4 s instead of 3.8.
- **What it tells (`A.Tell`, `A.Feed`, `A.Rests`, `A.Forget`)**: the package's life layer (`mmdhl.life`, when it is there) draws
  face, eyes, breath and voice, and is told what happens to the body: `lift`, `drop`, `release`, `land`, `effort`, `rise`,
  `startle`, `sigh`, `death`, and what lasts (strain, tiredness, cold), four times a second and only when it changed. Other
  add-ons hear the same: `hook.Add('MMDHLActiveFeeling', name, function(body, npc, what, strength) end)`, the NPC or NULL,
  the strength 0 to 1; a mistake in it is told on the console and ends nothing. The damage itself the life layer knows.
  Whom she looks at is given with an interest of .6 (what hurts), .8 (who holds her) and .9 (who shot her): below 0 the
  layer reads "she avoids it". Lying as the game's own ragdoll she is said to be limp, with nothing left of what she
  strained (`A.Rests`). Her hands are given back when her body goes back to its animation, and in every other way out.

Tests: `tools/tests/test_hotloader_active.py` (scenarios `acts`, `own_pace_model`).

The short ownership cache also checks the Life revision. A group toggle can now transfer ownership without waiting 50 ms.

Life controls for reaching and injury grips follow a character into a driven reaction. The host can decline a protective reach while keeping the look at the injury.
