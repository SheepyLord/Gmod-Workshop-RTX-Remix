# 0788. Keep quiet breathing under a partial load

1 January 2027 UTC · Proposed · Character audio

## Observation

The chest kept moving under a 72 kg load. At about 19 Source units, none
of four sleeping breaths reached the mixer's active channel list. The
same thing happened using the headphone output. The resting strokes
before the load and those after removal did play. The listener had the
default level and the mixer was within its channel budget.

## Decision

Shape the pressure fade for sleep only. For a restriction fraction
`r` between 0 and 1, keep `1 − 0.75 × r⁴` of the quiet stroke. At
two-thirds restriction that gives a gain of about 0.58 from a starting
gain of 0.68. The previous linear response gave 0.34. This changes the
level sent to the sound adapter, without changing stroke timing, chest
physics, reach or speaker selection. The existing rest and full-load
endpoints remain 0.68 and 0.17 on a moving chest.

Keep the original linear estimate during speaker selection. At that
point the native stroke depth is unknown. In a two-actor test with
the idle slider at 20 percent, applying the new curve before selection
displaced an audible exertion sound with a silent stroke.

The [quiet mix](0569-breath-is-heard-close-by-only.md)
still applies. Keep the original response while awake, all player level
controls, explicit Off and the existing checks for a stopped chest,
covered airway or terminal state. A minimum gain would undermine a
listener who chose a particularly low volume. Very soft or side-on
breaths can still fall below the engine's threshold.
