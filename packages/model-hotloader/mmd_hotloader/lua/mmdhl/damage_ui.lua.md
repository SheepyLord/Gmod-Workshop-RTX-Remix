# damage_ui.lua

The bullet holes settings and a character's own parts that tear ([damage.lua](damage.lua.md); GitHub issue 41,
[ADR 0448](../../../../../docs/decisions/0448-bullet-holes-from-the-games-hits.md)). Client only: the add-on's autorun sends
it to clients and includes it after `damage.lua`.

- **Where:** the Model Hotloader library's **Physics & Performance** tab, its **Bullet holes** sub-tab (`ui.lua` builds it
  with `mmdhl.BuildDamageSettings` the first time it is shown), and a collapsed section of the same name on the Utilities
  menu's **Character Models** page (`mmdhl.BuildDamageSettingsForm`), the same rows on both through
  `physics_settings.lua`'s `mmdhl.SettingsTab` and `mmdhl.SettingsForm`.
- **Rows:** what the feature does; a status line (on or off, whether RTX Remix's masks are there, whether this player may
  change the server's settings); the switch `mmdhl_damage`; who takes holes (ragdolls, NPCs, players, corpses) and
  explosions, which only the game's host changes; this player's own look (show holes, hole size, ragged edge, cut
  through inner layers, parts that tear, holes per character, hole texture); Clear all holes (`D.ClearAll`, for everyone in
  a game this player hosts); Restore Defaults (this player's settings and, for the host, the server's; the switch stays).
  The corpses' tooltip says that only corpses the server keeps take new holes and names the game's own switch for it, **Keep
  Corpses** in its NPCs menu, as each language's game does.
- **Parts that tear, per character** (`mmdhl.damage.OpenParts(ent)`, the right-click entry): every part of the
  character with its name, ticked as the player chose before or as the default rule says (`DamageParts`), marked when the
  rule lets it tear; Save keeps the ticked parts for the character's asset (`D.SaveParts`), Use the default forgets them.
  Used while Parts that tear is Each character's own choice.
- **Texts:** the `damage.*` keys and `physics.subtab.damage` in the seven `resource/localization/<language>/mmdhl.properties`
  catalogs.
