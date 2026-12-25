# active_ground.lua

Server part of the Dynamic Active Ragdoll ([active.lua](active.lua.md)), `mmdhl.active.Ground`: what one does on the ground that wants
something, in the floor phase, before the ordinary lying there ([active_muscles.lua](active_muscles.lua.md), `U.Lie`) has the limbs.

**No room to get up.** When something was in the way of a get-up once, when she has just thrown somebody off, or when somebody stands where
she would rise (`Ground.Taken`), the get-up is preceded by a look for room
(`Ground.Room`). The engine's clip takes her toward her feet, 40 inches from her front and some 20 from her back (`Ground.Lands`): that is
where there has to be room, 1.85 hip heights high, and over her knees on the way. Where there is none she looks for the nearest place
that has it, in twelve directions up to 90 inches off, rolls onto her front, turns her head that way and crawls as far beyond it as the
clip will take her back, one arm pulling while the other one reaches, some 15 to 20 units a second (`Ground.Crawl`), for 11 s at most, and
gets up there. Nowhere: she lies there for 3 to 5.5 s and looks again. She is never put anywhere.
Along a wall she first pushes herself off it (`Ground.Aside`, a goal of the state: `st.goal.aside`): the heel and the elbow on that side against the floor, the
other knee standing, a hand's breadth at a time, at most 46 units a second and no longer than 2.6 s, until there is `N.CLEAR` (36) inches
between her hips and it, and gets up where she is. Once; again only after 12 s, or 5 s when a get-up was stopped there (then she waits no longer
than 0.8 to 1.4 s for it). On the offline stage, a wall 18 to 26 inches beside her hips: 17 of 24 stand within 10 s (5 before), the median 8 s (15 s before).
What does not help is not tried again, and what follows is the way of before.
Along a wall (`Ground.Beside`: something within 26 inches of the middle of her hips) she does not get up from her back, for the clip
takes her over one side there: she rolls over away from it, pushing off, or the other way round after 2 s, and crawls where there is
room for her legs behind her too. Where a get-up was stopped (`st.stuckAt`) she goes elsewhere first, once, and looks for a place seven
inches wider on each side.

**One that hates a player** ([active_will.lua](active_will.lua.md)) goes on:

| What | When |
|---|---|
| It fires at him from the floor | It still has a gun that one hand can point (a hostile one holds on to it far longer than another one, `M.HoldsOn`), `mmdhl_active_ragdoll_aim` is 2 and the way to him is free. It turns off that arm when it lies on it, turns its feet toward him on its back and its head on its front, and props its chest up on the other elbow; for 1.1 to 2.3 s from when the gun is on him, then it gets up |
| It crawls to a weapon | Its own that it dropped, or another one that nobody holds, within 170 units; it takes it when a hand is 13 units from it, and fires |
| It takes his ankle | He walks on the ground within 1.12 of an arm's length of its shoulder. For 1.3 to 2.4 s he goes at little more than half his speed, at any tick rate; then a pull makes him stumble; a third of an arm's length further off he has torn himself loose. As strong as `mmdhl_active_ragdoll_push` says (0: he does not feel it) |
| It strikes at that leg | It has his ankle and no gun in the other hand: drawn back for 0.3 s, then a blow at his shin (6 points of damage at most 1.2 times, less the weaker it is), one in 0.8 to 1.4 s |

Add-ons: `MMDHLActiveGrabbedLeg(ragdoll, player)`, `MMDHLActiveStruck(ragdoll, player)`.

Test: `on_the_ground` in [hotloader_active_harness.lua](../../../../../tools/tests/hotloader_active_harness.lua.md).
