# menu_choices.lua

Embedded by the loader and run through the stock main-menu Lua bridge. Takes a quoted
session token, reads the process acknowledgement and the bounded ignored-release cookie,
and sends them to `NativeLoaderReceiveMenuState`. A missing panel ends the read.
It writes no preferences and has no command-line exit code.

The menu state includes `can_review_update` when the verified native module exposes its zero-argument review method. Testing for the method has no network or installation side effect.
