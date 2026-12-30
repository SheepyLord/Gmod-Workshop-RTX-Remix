# menu.lua

Client. The page **Fire, smoke and blood**: RTX Remix tab, group Water and glass (`rtx_fluid_settings`). `RTXFluid.BuildSettings(panel)` draws it.

- The large switch, a line that says what is simulated now and what it costs, or why nothing is; a switch for explosions, fire, and smoke and steam, each with what it covers; quality; five numbers; liquid blood, with a button to the page Blood and
  impacts; Reset to Defaults.
- What does nothing now is grey. That and the line are looked at five times a second while the page is open, and nothing runs while it is closed. Somebody else's change of a setting shows.
- `RTXFluid.LARGE` is the line that the companion's page [New effects](../../../../companion/nativeloader/lua/autorun/client/nativeloader_effects.lua.md) has beside the large switch.

Without the companion the page stands under Utilities, User. Whoever has these files from a server alone gets none. Words: [`fluid/i18n`](../../../i18n/README.md).
