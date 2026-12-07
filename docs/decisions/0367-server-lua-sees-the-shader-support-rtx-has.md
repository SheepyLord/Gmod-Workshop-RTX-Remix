# 0367. Server Lua sees the shader support RTX has

- Status: Accepted 2026-12-06, after the user's A/B on their own server: with the server view the server's menus drew
  white panels, white icons and text as blocks; with the published package, which has no view, they "look fine".
- Supersedes the renderer answers of [ADR 0356](0356-filtered-server-lua-view-with-gamemode-exception.md) and the
  shader answers in item 3 of [ADR 0364](0364-the-server-view-is-a-live-window-on-the-game.md). Returns to
  [ADR 0246](0246-the-directx-level-servers-see.md): `render.GetDXLevel()` answers 90, shader checks see what RTX
  really supports.

## Context

The runtime takes no game shaders (`d3d9.shaderModel = 0` in the package's Remix defaults): GMod draws with its
fixed-function materials, and `render.SupportsPixelShaders_2_0()`, `_1_4()` and `render.SupportsVertexShaders_2_0()`
answer false. ADR 0246 kept those answers when it made `render.GetDXLevel()` answer 90 in multiplayer. ADR 0356 then
made the filtered server view answer true to all three, so that a server's Lua would see an ordinary DirectX 9 client.

On the user's server (`scp_plus+`, `rx_site19_cn_gamma_final`) the game's interface broke under the view. Once a
menu opened (the inventory, the SCP selection), its item slots and the voice panel drew as white rectangles and much
of the text, the console's too, as solid blocks. With the published package, which has no view and answers false, the
same server and menus looked fine. A longer life for idle textures in the runtime (a test build between the two) did
not change it.

The view gave server add-ons the game's own `render`, `surface`, `cam` and `mesh` except for these three answers.
Interface libraries choose their shader paths by them: DLib's blur, for one, copies the screen into a render target
and draws it back through a blur shader only when `render.SupportsPixelShaders_2_0()` is true (its `blur.Draw`,
`blur.DrawPanel` and `blur.RefreshNow`), and GMod's bloom, sun beams and toy town (`lua/postprocess`, which the server
sends too) draw only when it is true. Under RTX those materials cannot run, and what they draw comes out white, as the
HUD add-ons of [R27](../handover/R27-report.md) did. The user's server runs GMod's post-processing files, sLib, Lounge Chatbox, a voice chat meter
and GmodAdminSuite through the view; their packed code does not reach the disk, so which of them drew the white panels
is not known.

## Decision

The view gives the server's Lua the game's own `render` table. Its shader checks answer what the renderer can draw,
and the render guard's functions in it apply to server add-ons as before. `render.GetDXLevel()` still answers 90
(ADR 0246's prelude).

## Consequences

- Server menus and HUDs that pick effects by shader support take their fallback paths, which draw under RTX.
- A server's Lua can see that an RTX client reports no pixel shader 2.0 support, as it could before the server view
  and with every published package until now. Nova Defender's fingerprint reads `render.GetDXLevel()`, which stays
  90, and no shader check (its `banbypass/fingerprint.lua`, version 1.12.0).

## Verification

[`test_server_view.py`](../../tools/tests/test_server_view.py.md) (`facades`: `render` is the game's table and its
shader check answers false), and the user's field test in the
[merge report](../handover/server-view-merge-report.md#after-the-users-test-on-their-server).
