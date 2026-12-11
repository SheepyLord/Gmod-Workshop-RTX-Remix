# niknaks_note_harness.lua

Runs the companion's real
[`nativeloader/menu/niknaks_note.lua`](../../companion/nativeloader/lua/nativeloader/menu/niknaks_note.lua.md) in a
mocked menu realm: the account's subscriptions (`engine.GetAddons`, with a count of its calls, and
`steamworks.IsSubscribed` where a scenario sets it), the menu's hooks, GMod's timers on the mocked clock (`timer.Create`,
`timer.Simple`, `timer.Remove`; due timers run at each frame before the `Think` hook), whether a game runs or loads
(`IsInGame`, `IsInLoading`), the PBR note's `NativeLoaderPbrNote.Shown`, the clock (`SysTime`), the screen size,
cookies, the companion's catalog as the RTX client module's menu API reads it, `gui.OpenURL`, Steam's overlay
(`steamworks.ViewFile`), the panel under the pointer (`vgui.GetHoveredPanel`) and Derma (popups, buttons and the text
their labels draw). `run` advances the clock in frames a quarter of a second apart; `restart` is the game's next start
(the cookies stay, everything else is new).

## Usage

```
luajit tools\tests\niknaks_note_harness.lua <repo> <scenario>
```

Scenarios: `shows` (decided only after two looks at an unchanged list; the title, one line and three buttons, kept
frame after frame), `waits-for-the-list` (an empty list decides nothing, 24 looks in two minutes and none after;
`GameContentChanged` starts them again), `growing-list`, `hook-burst` (two looks a second apart after
`WorkshopSubscriptionsChanged` decide nothing; four seconds of the same size do), `subscribed` (NikNaks in the list,
also unmounted: one look, the looks stop, nothing ever shown, the console command included), `steam-says-subscribed`
(`steamworks.IsSubscribed`, and one that fails), `game-and-loading`, `pbr-note` (waits while the PBR note, defined
after this script, is up; ten seconds from when it appears; steps aside when it comes back), `ten-seconds` (the time
stops while the pointer is over it; `nativeloader_niknaks_note`), `hide`, `never` (Don't show again kept at the next
start, no looks then, the console command, the reset), `reset`, `open` (`gui.OpenURL` first, `steamworks.ViewFile`
when it fails or is missing), `later-subscription` (`WorkshopSubscriptionsChanged`, then closed for good),
`open-then-subscribe` (after the first two minutes, Open looks again within five seconds), `french`, `build-fails`,
`once`, `not-menu`. Each prints `PASS <scenario>` and exits 0, or raises an error (exit 1) naming what differed. Its
assertions do not depend on the order of `pairs`: timers are kept in an array in creation order.

Run by [`test_niknaks_note.py`](test_niknaks_note.py.md). No side effects.
