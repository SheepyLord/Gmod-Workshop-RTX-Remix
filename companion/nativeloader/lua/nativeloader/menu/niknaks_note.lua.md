# niknaks_note.lua

[ADR 0388](../../../../../docs/decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md): a note on the main menu of an RTX start that asks a player whose Steam account does not subscribe to NikNaks, Nak2's Lua
library on the Steam Workshop (item 2861839844, <https://steamcommunity.com/sharedfiles/filedetails/?id=2861839844>), to
subscribe to it. RTX Remix reads map data with NikNaks: the RTX fixes' light updater, Automatic Categorization and ToPBR
read the map's BSP through it ([ADR 0144](../../../../../docs/decisions/0144-the-light-updater-draws-what-the-runtime-needs.md),
[ADR 0213](../../../../../docs/decisions/0213-automatic-categorization-hardened.md),
[ADR 0229](../../../../../docs/decisions/0229-topbr-takes-the-maps-own-surfaces-unless-the-player-widens-it.md)). Since
[ADR 0389](../../../../../docs/decisions/0389-the-rtx-package-carries-no-niknaks.md) the RTX package carries no copy of
NikNaks, whose licence does not allow it in the Steam Workshop: without a subscription the fixes read maps with their
own reader, and the note invites the subscription. The RTX item lists NikNaks under its Required Items.

## What the player sees

A small panel at the top right of the main menu with the PBR note's look ([`pbr_note.lua`](pbr_note.lua.md)), scaled with
the screen height (1080 lines = 1): the title **NikNaks on the Workshop**, one line ("RTX Remix reads map data with
NikNaks, a library by Nak2. Please subscribe to it on the Workshop."), and three buttons:

- **Open NikNaks**: the item's address through `gui.OpenURL` (Steam's overlay browser when the overlay is on, otherwise
  GMod's prompt to open it in the system browser); Steam's file view (`steamworks.ViewFile`) only where `gui.OpenURL` is
  missing or fails. The console line names the address. The note stays open, and the subscriptions are looked at again
  (below), so a subscription made there closes it within seconds.
- **Hide**: closes the note until the next start.
- **Don't show again**: closes it for good (the menu's cookie `nativeloader.niknaks-note` = `dismissed`); later starts
  do not look at the subscriptions at all.

The panel is as wide as its line (at most the screen less its margins). It hides itself after ten seconds on screen; the
time counts only while the pointer is not over it (`vgui.GetHoveredPanel`). It takes mouse clicks, never the keyboard,
and is never shown while a map loads or runs (`IsInGame()`, `IsInLoading()`; the escape menu over a game is the same
menu). It never shares the screen with the PBR note, which has the same place: it waits while that note is up, and its
ten seconds start when it appears; if the PBR note comes back (`nativeloader_pbr_note`), this one steps aside and
returns afterwards with the time it had left.

## When it is shown

Only to a Steam account known not to subscribe, decided as the unsubscribed notice decides
([`unsubscribed_notice.lua`](unsubscribed_notice.lua.md)):

- **From the menu's own list** of the account's subscriptions, `engine.GetAddons()`, which lists every subscribed item,
  mounted or not (NikNaks switched off in GMod's Addons list still counts as subscribed). The list is empty until Steam
  has listed the subscriptions and fills in steps, so only a list that is not empty and has kept its size across looks
  for at least four seconds says "not subscribed" (the unsubscribed notice takes any two looks; here two looks a second
  apart, after the hooks below, are not enough): a partial list never asks a subscribed player to subscribe. NikNaks in
  the list, or `steamworks.IsSubscribed("2861839844")` where the menu has it, says "subscribed" at once. With an empty
  list (`-noworkshop`) it never decides and never shows.
- **When it looks**: every five seconds for two minutes from the menu's start; a second after each of the menu's
  `WorkshopSubscriptionsChanged` and `GameContentChanged` hooks, then every five seconds for two more minutes; the same
  two minutes again after **Open NikNaks** and after the console commands.
- **"Subscribed" is final** for the session: the note closes, the looks stop and nothing shows it again, the console
  command included. The verdict is printed when it is reached, for example
  `[nativeloader] NikNaks (Workshop item 2861839844): not subscribed on this Steam account`.

A limit: an item switched off in Steam itself for the account ("disabled locally",
[ADR 0189](../../../../../docs/decisions/0189-steams-per-account-switch-turns-rtx-off.md)) is left out of GMod's list and
`steamworks.IsSubscribed` answers false for it, so such an account is asked to subscribe; "Don't show again" ends that.

## How it runs

The RTX client module (`gmsv_nlrtxclient`) runs the companion's menu scripts once in the menu realm of an RTX start, in
name order ([ADR 0133](../../../../../docs/decisions/0133-the-multiplayer-notice-in-the-companion.md)), so the note never
appears without RTX. This script runs before `pbr_note.lua`, so it looks the PBR note's `NativeLoaderPbrNote.Shown()` up
only when it needs it (protected: a PBR note that cannot answer does not keep this one away). A `Think` hook decides each
frame whether the note is wanted (one comparison until the account is known not to subscribe) and counts its time on
screen (each frame's step at most half a second); the screen size and the language (a file read when the companion's
convar is empty) are looked at every two seconds, and the note is rebuilt when either changed. A failed build is said
once in the console and not tried again. The looks at the subscriptions run on the menu's timers (one named
`NativeLoaderNikNaksNote`, made anew for each two minutes).

The text is the English in `TEXT` at the top, marked `N"..."`; its translations are in `companion/i18n/<language>.po`
(`tools/companion_i18n.py update`), read from the companion's catalog (`nativeloader/i18n_data.lua`, through the module's
menu API) as in the other menu notices. "Hide" and "Don't show again" are the PBR note's own texts.

`NativeLoaderNikNaksNote`: `State()` (`shown` or `dismissed`, and whether it is hidden until the next start),
`Verdict()` (`nil`, `subscribed` or `not subscribed`), `Shown()` and `Update` (the `Think` hook).

## Console

- `nativeloader_niknaks_note`: shows the note again for ten seconds, unless "Don't show again" was chosen or the
  account subscribes (the console says which).
- `nativeloader_niknaks_note_reset`: forgets "Hide" and "Don't show again"; the note comes back while the account does
  not subscribe.

## Tests

[`tools/tests/test_niknaks_note.py`](../../../../../tools/tests/test_niknaks_note.py.md) runs this file in a mocked menu
realm ([`niknaks_note_harness.lua`](../../../../../tools/tests/niknaks_note_harness.lua.md)).
