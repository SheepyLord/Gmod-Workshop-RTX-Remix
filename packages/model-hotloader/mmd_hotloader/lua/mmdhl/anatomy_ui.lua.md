# anatomy_ui.lua

The realistic ragdoll joints' settings (experimental; [ADR 0295](../../../../../docs/decisions/0295-realistic-ragdoll-joints.md),
[ADR 0296](../../../../../docs/decisions/0296-realistic-ragdoll-settings-and-rest.md)). Client only: the add-on's autorun
sends it to clients and includes it after [anatomy.lua](anatomy.lua.md).

- **Where:** the Model Hotloader library's **Realistic Ragdoll** tab (`ui.lua` builds it with
  `mmdhl.BuildAnatomySettings` the first time the tab is shown) and the Utilities page **User, Realistic Ragdoll
  (experimental)** (`ui.lua`'s `PopulateToolMenu` calls `mmdhl.BuildAnatomySettingsForm`). Both draw the same rows
  through `physics_settings.lua`'s `mmdhl.SettingsTab` and `mmdhl.SettingsForm`, as the Physics & Performance tab does.
  The ragdoll editor's Feel tab keeps the on/off switch and names this tab.
- **Rows:** a status line (on or off, and whether this player may change the body settings); the switch
  `mmdhl_realistic_ragdoll`; the body settings, which are the server's (`anatomy.lua` `A.SETTINGS`, replicated):
  limpness, joint stiffness, joint damping, two-joint muscles, letting resting ragdolls sleep, and per body part (legs,
  arms, spine and neck) in a collapsed section; this player's finger settings (`A.CLIENT_SETTINGS`): relaxed fingers,
  finger curl, fingers resting on surfaces; Restore Defaults.
- **Who changes what:** only the game's host (single player, or the listen server's host) can set a server console
  variable from its client, so the body rows are greyed for everyone else. Restore Defaults puts this player's finger
  settings back and, for the host, the body settings; the switch itself stays as it is.
- **Texts:** the `anatomy.*` keys, `ui.tab.anatomy`, `ui.status.anatomy_tab` and `physics_editor.anatomy.more` in the
  seven `resource/localization/<language>/mmdhl.properties` catalogs.
