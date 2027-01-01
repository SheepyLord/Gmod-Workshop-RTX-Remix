# 0785. Give the guest's sky and wet characters one weather clock

1 January 2027 UTC · Proposed · Sky and RTX Water

## Context

On a server with the package a guest can run the sky first normally and
then through the verified client scripts. These have separate globals but
share timer names. The private clock replaced the timer that updated the
first sky. Water still read the original table. Characters could stay dry
under visible rain.

## Decision

Keep the normal controller when the guest can see a complete sky with
its Enhanced panel. Leave the verified startup path available when that
sky is absent. An ordinary Lua reload can still start a new sky.

The old Modern House add-on names its sky through its own settings table.
When only the guest has it, the normal sky cannot see that table. Let
the guest answer the existing sky ownership hook on that map. Follow
the add-on's settings function so a change made by the player can take
effect again that tick, even if the add-on replaced the function.

This keeps one panel set, one weather timer and one clock. Discovery
uses the existing map hook. No second weather poll or network traffic
is required.
