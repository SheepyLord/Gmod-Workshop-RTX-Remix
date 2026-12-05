# Nova Defender and RTX reload commands

The [client-side follow-up](rtx-map-reload-menu-report.md) resolves both alerts with stock Nova by moving
the remasters' reload actions into the RTX Remix menu.

`codex/rtx-nova-compatibility` is based on published `main` at `8332eef8`. The renderer package candidate is
`0.0.0-dev.20261205072500+nova`, with 2,430 payload files and digest `c363b5e8025a2410`. The branch adds the
single-player probe gate from [ADR 0341](../decisions/0341-rtx-debug-probes-are-single-player-only.md) and a
[patch for Nova Defender 1.12.0](nova-1.12.0-x-reload.patch).

## Dedicated server and separate client

Four loopback sessions used the Windows x86-64 GMod build 10253 on `gm_construct` with `sv_allowcslua 0` and
`sv_cheats 0`. Nova Defender 1.12.0 used its public payload and default anticheat actions, with debug logging
enabled. RTX sessions used the main package and the gm_construct RTX Workshop item, with ReShade disabled.

| Client and Nova build | Nova verification | Command detections | RTX scripts |
| --- | --- | --- | ---: |
| Plain client, stock Nova | Passed | None | 0 |
| Published RTX, stock Nova | Passed | `cfrtx_reload`, `poolrtx_reload` | 63 |
| Candidate RTX, stock Nova | Passed | `cfrtx_reload`, `poolrtx_reload` | 63 |
| Same RTX candidate, patched Nova | Passed | None | 63 |

All four clients loaded the map and exited normally. The dedicated server's test addon could still read the
ordinary test command and, on RTX clients, `poolrtx_reload` through GMod's command table. Both reload commands
were flagged without being invoked. The RTX bootstrap recorded zero script errors in each RTX run and the
remaster created 107 lights. Both candidate runs produced read-only reports and refused a fresh unsigned probe
before it could execute. The server patch was applied to the disposable Nova copy and its original bytes were
restored after the run. The tested server used the public Nova code.

## Cause and operator patch

Nova's shared signature `x_reload` matched the suffix of both legitimate RTX commands. The server patch
anchors that single pattern to the whole name. An offline test with Nova's actual signature table confirmed
that `x_reload` and `X_RELOAD` still match and every other signature is identical. The live comparison kept the
same client package and changed only the Nova signature on the dedicated server.
[Nova signature list](https://github.com/Freilichtbuehne/nova-defender/blob/1.12.0/lua/autorun/nova_sh_init.lua#L63)
· [Nova's public command check](https://github.com/Freilichtbuehne/nova-defender/blob/1.12.0/lua/nova/modules/anticheat/anticheatpayload.lua#L330-L337)

An operator running that Nova version can review and apply the patch at the root of their Nova addon, then
reload the server. The patch was checked with `git apply --check` against the 1.12.0 archive before the test.
Deployment to community servers and review by Nova's maintainer remain separate from this local test.

## Build checks and evidence

- `nlctl` validated the complete candidate archive. Compared with the published archive, the manifest and
  `nativeloader_debug.lua` differ, and `nativeloader_model_reload.lua` differs only in line endings.
- All 18 focused Lua tests passed, including the multiplayer bootstrap and the debug commands.
- The Release build compiled and 60 of 63 CTests passed. The Windows former-RTX directory cleanup case and
  the two loader-update junction tests failed. The former-RTX failure repeated when run by itself.
- The broad Python runs hit a missing Pillow dependency and two Windows rename errors. All five cases passed
  when rerun on their own. The three image tests used the installed Python 3.12 environment with Pillow.
- The evidence is in `<repo>/out/nova-compatibility`. `results.json` summarizes the four cases with player
  identifiers omitted, `dedicated-tests` contains per-run logs and `candidate` contains the validated package.
