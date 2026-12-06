# library.lua

Client library of imported static props: selection, preview, sharing and placement requests. The saved collision,
gravity and surface choices are local-only ConVars. Library placement already sends those values in the explicit
`mmdhl_prop_action` request; the Static Prop tool's own per-tool protocol remains separate.

Loaded by the Model Hotloader client. Inputs are imported assets, local settings and player actions. Outputs are
client UI/cache state and requested server actions on its pooled channel. It has no standalone command-line exit code.
