# loader_update_notice_harness.lua

Runs the companion's real `companion/nativeloader/lua/nativeloader/menu/loader_update.lua` (the loader update notice,
[ADR 0394](../../docs/decisions/0394-loader-updates-install-by-default.md)) in a mocked menu realm under LuaJIT: the RTX
client module's `__NATIVELOADER_MENU_API.loader_update_*` functions (state, install, withdraw, choices, choose), the
loader's `status.json` (its session token), cookies, timers, convars, the menu page's `Call` and `NativeLoaderRTXClient`.

```text
luajit tools/tests/loader_update_notice_harness.lua <repo> <scenario>
```

Scenarios: `automatic` (installs by itself, the box, the reminder's session flag, OK), `declined` (the module's list
and the reminder's cookie), `manual` (automatic installs off: Install, Skip this version), `unreadable` (choices the
module cannot tell, or says nothing about: the offer, nothing by itself, a choice that is not saved said on the console,
ADR 0454), `pending` (an approval waits;
Don't install withdraws and declines), `dont_while_preparing` (the withdrawal waits for the consent), `failed` (the
loader's sentence and Review update), `not_eligible`, `choice` (the tick), `language` (a catalog; a version without
lines), `preview` (the screenshot command: the box whatever the start decided, nothing installed or stored).

Prints `PASS <scenario>` and exits 0, or raises with what differed (exit 1). Reads the script; writes nothing. Run by
[test_loader_update_notice.py](test_loader_update_notice.py.md).

`offer111` checks all four news lines, the new title and the install choice for a
player on 1.1.0 with automatic installs off. A previous decline stays specific to
that version. Declining 1.1.1 prevents its notice and approval.
