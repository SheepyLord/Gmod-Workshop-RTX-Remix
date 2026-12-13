# 0394: Loader updates install by default

- Status: Accepted 2026-12-12. The user: "In the addon side, by default, the loader update should install automatically
  (not requiring user to click install update), still we give user to not to install update. The loader update notice
  should also give a short changelog about what is new, the writing must be understandable and short." Asked how, given
  that released loaders install only from their own window, the user chose "Automatic for everyone now": the package's
  own module gives the consent released loaders honour, also for the step from 1.0.x.
- Package only: the RTX client module (`gmsv_nlrtxclient`, `loader/client/update_consent.cpp`) and the companion's menu
  script `lua/nativeloader/menu/loader_update.lua`. No loader change: `loader/proxy/update.cpp` gains compile guards only
  (`NL_UPDATE_CONSENT_ONLY`), and the loader's own build of it is unchanged (its DLLs' code sections are byte-identical
  with and without them).
- Amends [ADR 0317](0317-the-loader-updates-itself.md) (where authority to replace the bootstrap needed "a separate
  decision by the player": now the player's standing choice, on by default) for the updates the RTX package delivers
  ([ADR 0323](0323-the-loader-update-delivered-with-the-rtx-package.md)). Everything else of ADR 0317 stands: the signed
  record, the checks, the saved helper, the swap after the game closes, the two-start trial and the rollback.

## Context

Loader 1.0.4 and later update themselves (ADR 0317): the RTX package delivers a released loader's signed record and its
two DLLs (ADR 0323), the loader's main-menu reminder offers **Review update**, and the loader's own native window
records the player's consent when they click **Install**. Nothing else can give that consent: the released loaders
(1.0.4, 1.0.5) export only the window (`NativeLoaderReviewUpdate`, `NativeLoaderCheckForUpdate`) and the helper's
entries, and their reminder is part of the loader's own main-menu page, which no add-on changes.

What a consent is, though, is plain files: the staged DLLs and record under `native-loader/updates/stage/<digest>/`, a
copy of the running loader as `native-loader/updates/helper-<sha256>.dll`, and the journal
`native-loader/updates/journal.json` in phase `pending`. The loader's next steps read only those: the helper the consent
starts waits for the game to close, checks everything again with the loader's own compiled keys and swaps; a start that
finds a `pending` journal with the old pair starts that saved helper itself. The update code that writes them did not
change from v1.0.4 to the loader on `main` (1.1.0), so the same source writes what each of those loaders writes.

The loader's review also needs both DLLs: a 1.0.4 whose `wsock32.dll` Windows Defender removed is "an installed loader
that cannot update itself" and is never offered a self-update; its players keep the loader's own reminder and its
download page.

## Decision

1. **The RTX client module gives the consent.** `loader/client/update_consent.cpp` compiles the loader's own
   `loader/proxy/update.cpp` with `NL_UPDATE_CONSENT_ONLY` (its review, consent and withdrawal; none of its start-up,
   helper or window code) with `update_package.cpp` and `update_image.cpp`, into a library of its own that only the
   module and its tests link. It runs them in the game for the loader that started it, on a thread of its own: the
   review of the update the RTX package delivered (never GitHub's), then the same `install` the window's Install calls:
   the two DLLs checked against the signed record and staged, the running loader copied as the helper, the journal
   written, the helper started to wait for the game to close. The log says "Automatic loader updates approved the two
   verified DLLs for installation after exit (ADR 0394)." The withdrawal is the loader's own too: "The player withdrew
   the approved update. Nothing was replaced."
2. **Only where the module's code is the loader's.** The module takes part only for a start whose own report
   (`status.json`) is this process's, active, with the `self-update` capability, from a loader version in
   `kKnownLoaders` (1.0.4, 1.0.5, 1.1.0), whose DLL is loaded from `bin/win64` and offers its review. It installs only
   the version the start itself found offered by the RTX package (`loader_update`, source `package`), and refuses when
   the review finds another one (M8). A digest of the update code in `test_loader_update_notice.py` fails when that code
   changes, until someone checks the list again.
3. **By default, and the player decides.** The companion's notice (`loader_update.lua`) starts the consent at the main
   menu unless the player turned **Install loader updates automatically** off or declined the version, and says so with
   the release's What's new lines. **Don't install** withdraws a waiting approval and declines the version; with
   automatic installs off the notice offers **Install**, **Not now** and **Skip this version**. The choices live in
   `native-loader/update-choices.json`, which only the module writes (no Lua reaches outside the game's `data` folder);
   the loader reminder's own "Don't remind me" cookie counts as declined too, so the release 1.0.5, which a whole 1.0.4
   does not need (ADR 0324's notice sets that cookie), is never installed by itself. The module's update functions
   exist only in the API table the companion's menu scripts get while they run.
4. **One notice.** While the companion's notice handles an update, the loader's own reminder stays away for that start
   (its session flag, which the companion's menu scripts set before it asks). Loaders the module does not take part for
   keep their own reminder unchanged.
5. **What is new, briefly.** Each release the RTX package delivers gets at most four short lines in the companion
   (`WHATS_NEW`), translated into the companion's six languages with the rest of its text.

## Consequences

- From the package that carries this, a released loader the RTX package delivers installs when the game closes after
  the start that sees it, with no click; the next start runs it on trial, and two failed starts bring the old loader
  back, as after a click on Install. With the package delivering 1.0.5 today nothing changes for anyone: a whole 1.0.4
  does not need it, a 1.0.4 without its `wsock32.dll` cannot update itself, and 1.0.5 is current. It takes effect when
  the package delivers 1.1.0.
- The project's release signature is now the only authority a default install waits for. A release that should not
  reach players must not reach the package: the release checklist (`docs/releases/README.md`, the antivirus check)
  comes before the package delivers a record, and a signed withdrawal or revocation still cancels a waiting approval.
- The package module carries a copy of the loader's update code; a loader release that changes a consent must update
  `kKnownLoaders` and the digest, or the module stops taking part for that loader (it never writes a consent a loader
  does not know).
- The loader's own window, **Review update** and **Check for a loader update** are unchanged; a declined version can
  still be installed from them.
- Not tested in a game with release-signed files: loader 1.0.4's `wsock32.dll` is quarantined by Windows Defender
  (it took 1.0.4's file for a trojan), so the end-to-end run with real releases is 1.0.5 to 1.1.0, before the package
  delivers 1.1.0. The machinery is tested with the loader's test builds in `loader_update.py` on both start-up routes.

## Not chosen

- **Automatic only from 1.1.0** (a silent export in the loader, players on 1.0.x clicking Install once): the user
  chose automatic installs for released loaders too.
- **Pressing the window's Install button for the player** (the module opening the loader's own window and sending it
  the click): the window would show or steal the focus at the main menu, and it would depend on the window's layout;
  running the same code without the window records the same consent.
- **Keeping the click**: the user asked for the opposite.
