# loader_update.lua

[ADR 0394](../../../../../docs/decisions/0394-loader-updates-install-by-default.md): the loader update notice. When the
RTX package delivers a newer loader than the one that started this game
([ADR 0323](../../../../../docs/decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)), the update installs
by itself by default, and this box in the main menu says so, with a few short lines on what is new. The player can turn
automatic installs off and decline a version.

## What the player sees

The 1.1.1 notice explains the space saved by reading Workshop downloads in place,
the first verification, ReShade discovery and reliability on busy PCs. A player who
declined 1.1.0 can still decide on 1.1.1. Existing automatic update preferences apply.

On the main menu (the home page, not over a game), in the menu's right-hand column, placed as the x86-64 notice
([branch_notice.lua](branch_notice.lua.md)) places its box and above it when both show: a pale green box with a green
frame.

- **RTX Remix loader update: 1.1.1**, the version.
- A status line: *Getting the update ready...* while the RTX client module records the consent, then *It will be
  installed when you close Garry's Mod.*; with automatic installs off, *A new loader is ready to install. It is installed
  when you close Garry's Mod.*; when the consent could not be made, *The update could not be prepared:* and the loader's
  own sentence.
- **What's new**: the release's lines from `WHATS_NEW` (at most four, each short); a version without lines shows none.
- Buttons. Preparing: **Don't install**. Approved: **OK** (hides the box until the next start) and **Don't install**.
  Automatic installs off: **Install**, **Not now** and **Skip this version**. Failed: **Review update** (the loader's
  own update window, when the RTX client module offers it) and **OK**.
- A tick box, **Install loader updates automatically**, on by default.

**Don't install** withdraws an approval that waits for the game to close (through the loader's own withdrawal, also
when the click comes while the consent is still being written: a timer waits for it) and declines the version for
good: it is neither installed by itself nor shown again, and the loader's own reminder is told the same (its "Don't
remind me" cookie). The box then says *Not installed. You can install it later with Check for a loader update in the
RTX Remix diagnostics.* **Skip this version** declines without anything to withdraw.

While this box handles an update, the loader's own reminder (the loader's main-menu modal, `loader/proxy/ui/mainmenu.js`)
does not show in this start: the script sets `_G.NativeLoaderUpdateSession` to this start's session token (from
`status.json`) before the reminder asks for its state (`loader/proxy/ui/menu_choices.lua`).

## When

Decided once when the script runs, from the RTX client module's `loader_update_state()`:

- **Not this module's loader** (`why_not`: no self-update, an inactive start, another start's report, a version outside
  `kKnownLoaders` such as 0.16.0): no box, nothing set; the loader's own reminder as before.
- **An approval waits** (`journal` is `pending`): the approved box for the journal's version. No second consent.
- **An update is being installed or tested** (another journal phase): no box.
- **Nothing to install** (`can_install` false: the start reported no delivered newer loader): no box.
- **Declined**: the version is in the module's declined list or in the loader reminder's cookie
  `nativeloader.loader-update-ignored` (the x86-64 notice sets it for a release a loader does not need, 1.0.5 for a
  whole 1.0.4): no box, nothing installed.
- Otherwise, with automatic installs on (the default): `loader_update_install()` and the preparing box; off: the offer.
  They count as off, and the status says why, when the file with the choices is there and does not say what the player
  chose (`known` false: locked, or not in the module's format), or when the module says nothing about them
  ([ADR 0454](../../../../../docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)).

## Where the choices live

`native-loader/update-choices.json` in the game folder, written only by the RTX client module
(`loader_update_choose(automatic[, version])`): `{"schema":1,"automatic":true,"declined":["1.1.0"]}`, at most sixteen
declined versions. No Lua can write outside the game's `data` folder, so neither a server's Lua nor another add-on can
turn the player's choice back. The loader itself never reads the file; only this script decides. Without the file the
choices are the defaults. A file that cannot be read stays as it is, and the console says that a choice was not saved; one
that was read and is not in this format gives way to the player's next choice.

## The module's API

The RTX client module (`loader/client/module.cpp`, `update_consent.cpp`) gives the companion's menu scripts, while they
run, `__NATIVELOADER_MENU_API.loader_update_state`, `loader_update_install`, `loader_update_withdraw`,
`loader_update_choices` and `loader_update_choose`; the script keeps them as upvalues. Nothing else in the game can call
them.

## Text and languages

Edit the English in `WHATS_NEW` and `TEXT`; translations are in `companion/i18n/<language>.po` (fr, ja, ko, ru, zh-CN,
zh-TW), extracted with `python tools/companion_i18n.py update`. Add a release's lines before the RTX package delivers
it, at most four, each a sentence a player understands at a glance (`test_loader_update_notice.py` holds them to four
lines of at most 160 characters).

## Console

`nativeloader_loader_update_status` prints what the notice does in this start and why, the module's state, the journal,
the loader and offered versions and the player's choices. `nativeloader_loader_update_preview [version] [approved|preparing|offered|failed]`
shows the box in this start for a screenshot, whatever the start decided (the delivered version, else 1.1.1, approved by
default); a preview installs, withdraws and stores nothing, and each of its buttons only hides it.

Tests: [test_loader_update_notice.py](../../../../../tools/tests/test_loader_update_notice.py.md) (a LuaJIT harness of
this script, its six translations); the consent itself in `loader/proxy/tests/loader_update.py` (`pkg-auto`,
`pkg-auto-withdraw`).
