# player_copies.lua

Included on the client by the Model Hotloader. The entity `DrawModel` adapter recognises
copies of a player's imported character, gives each copy a presentation, and releases it
when the player leaves or changes model. It leaves model preview panels to their own code.
It has no standalone command or exit code.

A client-only render helper that will never represent a player may set
`MMDHLNeverPlayerCopy = true` before its first draw. The adapter reads this once and forwards
those draws directly to the previous method without repeatedly asking for the model path.
Ordinary client models still get checked after model changes.
