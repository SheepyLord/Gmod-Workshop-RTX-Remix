# nativeloader_toolgun.lua

RTX-only client screen redraw. `nativeloader_toolgun_screen` defaults to 1; set 0 to disable.
Captures the stock toolgun screen mesh, current skeletal pose and viewmodel projection after the
viewmodel draw. The original tool and custom screen add-ons (Dynamic Toolgun Screen) retain ownership
of the live texture.

HUDPaint draws the screen as screen-space triangles: each captured screen vertex is projected with the
view's origin, angles and view model field of view (CViewSetup's horizontal field of view, already
scaled to the aspect ratio), or with the camera a provider names (below), and each mesh triangle is cut into 8 x 8
smaller ones so the texture
follows the perspective. Remix rasterizes such 2D HUD draws after its upscaling, so scrolling text stays
sharp. Review R4 (2026-10-31) replaced the earlier redraw, which rendered the screen through a 3D camera
into an offscreen target: Remix takes every perspective draw into its path-traced scene, even one made
in HUDPaint into a render target, so that layer never reached the screen and the scrolling text kept
Remix's temporal smear. The 2D layer has no depth test; the screen sits in its bezel, and parts of the
model in front of it (none on the stock toolgun) would be drawn over.

R20-T also sets `$ignorez` on the private material: its opaque UnlitGeneric defaults otherwise write
depth, so Remix's orthographic-UI test does not recognize it when it is the first HUD draw. The screen
then enters the lit, temporally reconstructed scene and becomes nearly black at night; an earlier
ordinary HUD draw or a screen preview can accidentally hide the defect. Disabling depth on this HUD
material makes the same live texture rasterize after upscaling regardless of hook order. Screen art,
backlight, colours, and the original model/add-on materials remain the original renderer's choices.

It does not stop animation, edit model materials, change upscaler/frame-generation preferences, write
Remix categories or modify Steam files. Unsupported models, non-main views and a screen behind the
camera keep their original rendering. One error disables the redraw until its ConVar is changed or the
session restarts.

Resources: one private UnlitGeneric material. No disk, network or server changes.
`nativeloader_toolgun_status` prints capture/draw counts, current texture, triangle count and a failure
if any. No process exit code; errors go to the game's console.

## Other screens (R24)

Other live screens on the view model come from providers: `NativeLoaderScreens.Register(id, provider)`, where
`provider(player, weapon)` returns a list of `{model = <entity>, screen = function(material name) -> bool,
texture = function(material name) -> ITexture}` for models posed for this frame. The RTX fixes' ARC9 patch
(`patcher/addons/cl_arc9.lua`, [ADR 0135](../../../../../docs/decisions/0135-view-model-materials-and-arc9.md))
registers ARC9's gun screen charms (kill counter, clock): their screen shows a render target ARC9 draws text into
while it draws the gun. The path-traced gun shows that target too, but lit by the scene like any surface; the copy
keeps the text bright and sharp. Their screen meshes are captured and drawn the same way, after the toolgun's.
Templates are cached per model, skin, bodygroups and screen test (a provider passes the same function every frame;
at most 16).

An item may also name the camera its model was drawn with this frame
([ADR 0386](../../../../../docs/decisions/0386-arc9-gun-screens-redrawn-with-arc9s-own-camera.md)): `origin` (a
Vector), `angles` (an Angle) and `fov` (the horizontal field of view in degrees, as `cam.Start3D` takes it, between 0
and 180). What it leaves out, or gives as something else, is the frame's view: its origin, angles and view model field
of view, as for the toolgun. ARC9 draws its view model inside `cam.Start3D(EyePos(), EyeAngles(),
WidescreenFix(vmfov))` with a field of view of its own that does not follow an aimed sight's zoom, while the engine's
view model field of view does (Source takes the world's zoom off it): projected with the view's, the clock landed
beside the gun's screen, larger and lower down, while aiming, and showed twice. The ARC9 patch now names ARC9's
camera. `nativeloader_toolgun_status` also prints the field of view each screen of the last capture was projected
with (`fov`).
A `NativeLoaderScreens` table that is already there is kept with its providers (the patch may apply before this file
runs). A provider, its screen test or its texture callback that fails, or a texture that is not one, only leaves that
screen out; the toolgun's screen goes on. `nativeloader_weapon_screens 0` (archived) turns the provided screens off;
`nativeloader_toolgun_status` also prints how many screens the last capture had.

Only in this machine's RTX starts ([ADR 0206](../../../../../docs/decisions/0206-rtx-a-removed-loader-left-removes-itself.md)): its first line of code returns when `NativeLoaderRTXStart()`, set by `!!!!nativeloader_engine_guard.lua`, says the loader did not activate RTX (a start through an off switch, a removed loader, files a loader left behind).

**What a frame costs.** How a screen is cut (the small triangles' weights and texture coordinates) belongs to the model
and is made once; a frame poses the screen's corners and works out where the small ones' corners land, in plain numbers
and in tables it uses again. A screen goes to the game as one mesh with the small triangles in their old order: the picture
of a draw for each of them, pixel by pixel (seventy-two polygons, tried in between, moved some sixty pixels at their edges),
at half the time. A capture fills a table of its own and takes
the last one's place only when it is whole. With new tables and vectors for all of it a toolgun in hand made 90 KB of
garbage in every frame.
