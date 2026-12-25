# life_ui.lua

The settings of [life and feelings](life.lua.md): a sub-tab of the library's Physics & Performance tab (`mmdhl.BuildLifeSettings`) and a
section of the Utilities Characters page (`mmdhl.BuildLifeSettingsForm`), the same rows on both through
[physics_settings.lua](physics_settings.lua.md); and the right-click menu "Life and Feelings" of a character.

- At the top: what it is (EEER, built in for these characters), a live line with how many characters live near the player and what they
  cost a frame, and the switch.
- **The character in front of you**: its name, voice, temper, and buttons to try (greet, startle, a light hit that takes no health,
  comfort, a photo).
- **How they feel** (with "Breathing", how much one sees of it, 0 to 200 %) and **how loud they are**: few sliders and boxes. The rest is folded away under "More": who is brought to life, what ragdolls weigh and how they float, and what this screen shows.
- **After a deadly hit** ([life_last.lua](life_last.lua.md)), in the order it happens: how long they hold on (0 to 180 s), how long they lie
  unconscious (0 to 120 s), twitching, how much the dead answer what is done to them (0 to 200 %), steps of a runner,
  a shot in the head, how much a ragdoll of the library can take.
- **Under water** ([life_drown.lua](life_drown.lua.md)): whether ragdolls can drown, how long they hold their breath, how long they can be
  brought back.
- **Sound Muffler Extended comes last** (`nlsounds_muffler_last`, the part `sounds`), only for whoever has that add-on.
- What the server decides only its host changes; everyone else sees it greyed.
- The menu: greet, startle, comfort; for a ragdoll asleep, awake or lifeless; its voice, temper and what its falls sound like.

Nothing here runs while the page is closed. Texts are in the seven catalogs under `resource/localization/`.

The context menu offers Wake up for a temporarily fainted ragdoll. A lifeless spawn still offers Bring to life.
