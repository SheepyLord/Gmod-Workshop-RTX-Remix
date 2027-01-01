# 0784. Start one audio controller per listener

1 January 2027 UTC · Proposed · Companion

## Observation

The client sound page includes `nativeloader/audio.lua`. The host sent the
page without its controller. Its own client could therefore reach the menu
without the settings or a controller to read. Ordinary character sounds and
lip movement still worked. A joining player could also have a working local
copy from the verified package.

## Decision

Send the controller with the other companion includes. A client without
that include leaves the page unregistered. Its verified local scripts can
still start the controller. If the normal scripts already created one,
the private replay leaves its hooks and page in place. This includes the
Off setting and the working status page for an unavailable native module.

The two hook sets have different identities. Registering the same hook
name twice would leave two readers feeding the same map job. The test
runs the sender, both client entry paths and a missing-module case and
counts the menu, device and map calls.

The same hook separation affects the main settings tab. Record that its
registration completed before letting a verified replay skip it. Otherwise
both copies can wrap the panel builder and replay each opt-in setting on
startup. The guest still builds the tab if the normal menu did not run.

No server supplies a native module, recording or listener setting. The
existing native opt-in and verified script loading rules remain in force.

See [the audio harness](../../tools/tests/audio_lua_harness.lua.md)
and [the page](../../companion/nativeloader/lua/autorun/client/nativeloader_audio.lua.md).
