# life_drown.lua

An imported character whose mouth is under water ([life and feelings](life.lua.md), ADR 0565). Arithmetic only, both realms; the mind steps it
(`D.Step`, from `K.Step`) with what the server found (`f.mouth`, `f.hold`, `f.back`, `f.drown`).

1. **She holds her breath**: about `mmdhl_life_drown_hold` seconds of air, less when out of breath, timid, tired or hurt (`D.Hold`). Lips shut, a few
   bubbles; at once she tries to get her face out.
2. **She fights for it**, from 45 % of the air left: in waves of 0.9 to 1.7 s, each a little stronger, with a moment between them. Air bursts out.
3. **One last gulp** when the air is gone: unconscious, a string of bubbles.
4. **Brought back**: out of the water and laid down (not while somebody carries her) she lies still for one to three seconds, coughs up water,
   breathes, coughs again and comes to, weak, cold and out of breath. The use key on her chest three times (`K.HAPPEN.pump`) does it at once.
5. **Too late** after `mmdhl_life_drown_back` seconds: dead, with no nerves left. 0: she only faints.

Where she could kneel and gets no farther (a basin, a pool with a wall), she stays after ten seconds: held with her face out, no strokes.

Whoever comes to on her front lifts herself on her arms with her face to whoever is beside her, and lies on her cheek then (`turn` in an act;
`Life.Pose`). Weak as she is she does it with the force of somebody who is well (`Life.RISES`): with her own two fifths nothing was to be seen.

Out in time she gasps, coughs, wipes her face and looks round. Whoever is unconscious or badly hurt when it begins does not fight. A wave that
frees her mouth for less than 0.22 s is no breath.

`m.held` (0 to 1) is how badly she needs air: it goes to the natives in the place of `joy` (state `under`). Acts carry `bubbles` (`few`, `string`,
`burst`, `last`) and `spit`; the client gives them to RTX Water ([life_client.lua](life_client.lua.md)), or draws the game's own bubbles.
`D.Stage(mind)` names the stage for other files.

How a plain ragdoll gets her face out, per tick: `D.Power` (how much of her strength she has for it: less with time, for about a minute in deep
water; where she could kneel she does not tire, so nobody who is awake drowns in knee-deep water), `D.Lift` (up, until her mouth is a hand's
breadth over the surface, in strokes; it learns what she weighs in the water, whatever the settings are), `D.Ashore` (toward the shore: she
swims, then crawls) and `D.Landed` (the water under her chest is a hand deep and her face is out: she lies on the shore).

Where her mouth is, how high the water stands, where the shore is and what her arms and legs do meanwhile is in
[life_server.lua](life_server.lua.md); a body the Dynamic Active Ragdoll has plays the same stages itself.
