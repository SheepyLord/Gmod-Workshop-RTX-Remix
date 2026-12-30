# 0741. A switch computes no light of props in advance

- **Status** Proposed 2026-12-30.
- **Scope** The engine guard (`prop_light.cpp`) and the switch's client script, package only.
- **Goes with** [0740](0740-a-packed-maps-files-are-unpacked-ahead-of-a-switch.md), which leaves this as the largest part of a
  switch on a map with many props.

## Context

The engine keeps the light that reaches each static prop of a map: up to 162 rays through the map for one prop. On
gm_frutiger_aero, with 3,204 props, computing all of it takes 1.1 seconds. A switch to Source did that four times
([where](../RESEARCH.md#the-light-of-static-props-in-a-switch-30-december-2026)):

1. in the frame before the reload, because the client's script had changed `r_radiosity`;
2. in the reload, because the engine empties its light cache there;
3. right after that once more, by the model renderer, with nothing changed in between;
4. up to a second later, because the menu's script had changed `r_worldlights`.

The way back did it twice. The first picture after a reload asks for the light of every prop once more, as the engine loads
all lightmaps again then. It finds the light there, or computes it. So one time is enough, and that one comes by itself.

## Decision

1. **The engine finds no props during the reload of a switch.** The guard marks the light of every prop as not computed, as
   the engine does, and hides the head of the engine's list until the reload is over. Each prop gets its light when something
   asks for it, all of them at the latest in the first picture.
2. **The two variables change right before the reload.** As the engine empties its light cache it takes note of their
   values, so their change costs nothing then. For Source the guard raises both to 4, the engine's own defaults. Before the
   next reload for RTX it puts the session's values back, unless somebody has chosen another one meanwhile.
3. **The scripts stay as the second line.** The client's script sets `r_radiosity` when Source's materials are in place, and
   the menu's looks after `r_worldlights`. Both find the values there and do nothing, unless the guard could not set them.
   The menu's asks which materials are in place, not whose picture is on the screen, for that comes later on the way back.
4. **Only what is recognised.** The list comes from the code of two engine functions, compared byte for byte, and the
   variables from the engine's console by their class, name and layout. The public, the dev and the x86-64 build have the
   same code. Without the one the light is computed in the reload as before, without the other the scripts set the values.
   The console says which.

## Alternatives considered

- **Leaving out only the repetition** in the model renderer: 1.1 of 4.4 seconds. This was the first version.
- **Changing the variables in the scripts at a better moment.** There is none: the engine compares the values at the start
  of each frame, before the reload, and computes everything at once when one has changed.
- **Hiding the list for longer,** from the script's request to the end of the reload: a map that ends meanwhile would leave a
  list of props that are gone.
- **Spreading the one time that is left** over the pictures that follow, two milliseconds in each. It would save the last
  second to Source on such a map, but needs the layout of the engine's props as well, and marks on props would have the light
  of the other renderer for some seconds. Not now.
- **Computing the light on several threads.** The engine's code for it is not made for that.

## Consequences

gm_frutiger_aero, public build, 1920x1080. "In all" counts the pauses right before and after the longest one as well:

| | before both records | with 0740 | with this record too |
|---|---:|---:|---:|
| to Source, the first time on a map, longest | 13.5 s | 5.9 s | 3.8 s |
| to Source later, longest | 11.2 to 11.8 s | 3.8 to 4.0 s | 2.9 to 3.2 s |
| to Source later, in all | 13.8 to 14.2 s | 6.1 to 6.2 s | 3.1 to 3.4 s |
| to RTX, longest | 9.1 to 9.5 s | 3.6 to 4.0 s | 1.6 to 1.7 s |

- Twenty round trips more in the same game: no crash, every switch within these times, and the game's memory in Source
  between 10.4 and 10.6 GB from the first to the last.
- The Source picture of the map is the same to the pixel but for clouds and what moves.
- With path tracing the one time that is left costs 0.03 seconds, for `r_radiosity` is 0 then and no rays are needed.
- Another reload than a switch's, for a changed video setting for example, computes the light as before.

Maps without packed files, three round trips each, the longest pause before both records and with them. The first switch on
a map stays at 1.7 to 1.8 seconds:

| | to Source later | to RTX later |
|---|---:|---:|
| gm_construct | 0.45 to 0.47 s, now 0.37 to 0.43 s | 0.39 to 0.43 s, now 0.29 to 0.30 s |
| gm_csgoagency | 0.65 to 0.66 s, now 0.54 to 0.57 s | 0.57 to 0.60 s, now 0.40 to 0.45 s |
