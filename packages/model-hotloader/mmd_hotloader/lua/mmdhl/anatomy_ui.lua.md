# anatomy_ui.lua

The Dynamic Ragdoll Collision Joint settings ([ADR 0295](../../../../../docs/decisions/0295-realistic-ragdoll-joints.md),
[ADR 0296](../../../../../docs/decisions/0296-realistic-ragdoll-settings-and-rest.md),
[ADR 0298](../../../../../docs/decisions/0298-dynamic-ragdoll-collision-joints.md)). Client only: the add-on's autorun
sends it to clients and includes it after [anatomy.lua](anatomy.lua.md).

- **Where:** the Model Hotloader library's **Physics & Performance** tab, its **Dynamic Ragdoll Collision Joint**
  sub-tab (`ui.lua` builds it with `mmdhl.BuildAnatomySettings` the first time the sub-tab is shown), and a section of
  the same name on the Utilities menu's **Character Models** page (`ui.lua`'s `PopulateToolMenu` calls
  `mmdhl.BuildAnatomySettingsForm`). Both draw the same rows through `physics_settings.lua`'s `mmdhl.SettingsTab` and
  `mmdhl.SettingsForm`, as the Hair and Clothing sub-tab does. The ragdoll editor's Feel tab keeps the on/off switch
  and names the sub-tab.
- **Rows:** a status line (on or off, and whether this player may change the body settings); the switch
  `mmdhl_realistic_ragdoll`; the body settings, which are the server's (`anatomy.lua` `A.SETTINGS`, replicated):
  limpness, joint stiffness, joint damping, two-joint muscles, real body weights, anatomical joint ranges (ADR 0299,
  for ragdolls spawned after it is turned on), letting resting ragdolls sleep, and
  per body part (legs, arms, spine and neck) in a collapsed section; this player's finger settings
  (`A.CLIENT_SETTINGS`): relaxed fingers and finger curl; Restore Defaults.
- **The Experimental fingers tab ([ADR 0436](../../../../../docs/decisions/0436-experimental-finger-settings-on-a-hidden-tab.md)):**
  a sub-tab of Physics & Performance (`mmdhl.BuildExperimentalFingerSettings`) and a section of the Utilities page
  (`mmdhl.BuildExperimentalFingerSettingsForm`), which `ui.lua` shows only while `mmdhl.ExperimentalFingersShown()`
  (anatomy.lua's `A.ExperimentalShown`: `mmdhl_experimental_fingers` is 1, or one of these settings is on): a line
  saying they are still being fixed and off by default, fingers resting on surfaces, the physical fingers
  ([hands.lua](hands.lua.md), ADR 0419): the host's switch, then this player's fingers on their screen (Physical or
  Relaxed only), range, how many ragdolls and Show hand shapes; its own Restore Defaults.
- **Who changes what:** only the game's host (single player, or the listen server's host) can set a server console
  variable from its client, so the body rows are greyed for everyone else. Each tab's Restore Defaults puts back the
  settings it shows (`A.EXPERIMENTAL` tells which): this player's own and, for the host, the server's; the switch
  itself stays as it is.
- **Texts:** the `anatomy.*` keys, `physics.subtab.ragdoll`, `physics.subtab.fingers` and
  `physics_editor.anatomy.more` in the seven `resource/localization/<language>/mmdhl.properties` catalogs, written in
  short, plain sentences (ADR 0298 names the rules: an animate subject for an action, no stacked noun phrases, the
  setting's effect first).
