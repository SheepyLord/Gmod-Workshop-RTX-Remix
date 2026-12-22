# Sun dogs and the other ice halos in the Enhanced sky (2026-12-21)

Claude, a side session of the coordinating session, on the branch `ice-halos`: runtime patch 0148, the Enhanced sky
editor's **Halos and sun dogs** row, [ADR 0446](../decisions/0446-ice-halos-in-the-enhanced-sky.md). Merged on
2026-12-21 at the user's "Review and merge all items", after a review by four agents whose findings changed the shaders:
[What the review changed](#what-the-review-changed). The runtime fork's commit is on its local branch `claude/int-1222`,
not pushed; `runtime/patches/0148-*.patch` is what the build applies.

**The builds.** The work was built and measured on 0145, rebased onto 0147 (git's union merge kept both additions but
lost one line of `tests/rtx/unit/meson.build`, which took 0147's test out of the fork's `unit_tests` target; the review
found it) and checked again there. The review's build has patches 0147 to 0150.

The brief: the user's request of 2026-12-21, item 1 of the four they picked from their Unshipped work list. Halos
where the Enhanced sky's high ice cloud is and the sun's height allows them, at least the 22 degree halo and sun dogs,
the others where they can be justified, around the Moon too; radii, colours and brightness from the literature; in
reflections and through glass; a setting that turns them off; measured in the PoC.

## What the Enhanced sky had

NUMOS's cirrus is a textured sheet at 9.5 km with a phase function of two Henyey-Greenstein lobes and one halo of its
own, a 22 degree ring with red, green and blue edges at 21.8, 22.0 and 22.2 degrees (the facts and line numbers are
in [RESEARCH.md](../RESEARCH.md#the-enhanced-skys-cirrus-and-its-ice-halos-slangs-inlining-2026-12-21-claude-adr-0446-report)).
No sun dogs, arcs, 46 degree halo or circle, and the ring's colours are a fixed offset, not ice's dispersion. Of the
companion's weathers only Partly cloudy turns the cirrus on; the built-in looks Cirrus streaks, Mackerel sky, Towering
cumulus, Humid summer and High cirrus have it too. The Standard sky's halos of R18 (ADR 0110) stay as they are: sky
work goes to the Enhanced sky only (the user, 2026-12-20).

## The halos

Three crystal populations, each a phase function per unit of its own geometric-optics light at nine wavelengths
(410-670 nm, Warren and Brandt's index, weighted into RGB as the rainbow's), in `numos_ice_halos.h`:

| Population | Halos | Position (540 nm) | Limits |
|---|---|---|---|
| random orientation | 22 degree halo, the darker sky inside it, 46 degree halo | 21.95 and 46.04 degrees; red inside (21.66 at 670 nm, 22.49 at 410) | the 46 degree one an eighth of the 22 degree one's peak |
| plates, level within 1 degree | sun dogs | 21.95 degrees of azimuth with the light on the horizon, 25.33 at 22 degrees, 28.85 at 30 | none above 60.7 degrees |
| | circumzenithal arc | 68.0 degrees of elevation for a light at 22 | none above 32.0 degrees, brightest near 22 |
| | circumhorizontal arc | 26 degrees for a light at 73 | none below 58.0 degrees |
| | parhelic circle (white) | the light's elevation, all round | |
| columns lying level | upper and lower tangent arcs, the circumscribed halo above about 29 degrees | touching the 22 degree halo above and below the light | |

Positions are exact ray optics (minimum deviation, Bravais' effective index, the arcs' elevation formulas); profiles
are the prism's density over the deviation, averaged over the light's disc and the crystals' tilt, with both Fresnel
transmissions and the share of a face whose rays reach the second face on. How much light each path takes, against
the light's elevation, comes from a Monte Carlo ray tracer of hexagonal crystals written for this (scratch, under
`out/halo/study`, not kept): rays sampled by projected area (one ray per orientation had left the tangent arc 0.69 of
its light), unpolarised Fresnel, the sun's disc. The model against the tracer: sun dogs within 0.3 degrees and 5-15 %
of the light, the circumzenithal arc within 1-3 % along it, the tangent arc 7.5 % short (folded into its table).

**Plates of several thicknesses.** The first tables came from plates 0.2 as thick as wide. Their sun dogs took 44 %
of the plates' light with the light on the horizon, 3.8 % at 15 degrees and 9.3 % at 30: light that enters a side
face leaves the second face on after an even number of reflections off the large faces (a sun dog) or an odd number
(below the horizon), and for one thickness the parity turns over with the elevation. Real plates vary, thinner as
they grow (Auer and Veal 1970): averaged over plates 0.05 to 0.3 as thick as wide, each weighted by its cross-section
toward the light, the share falls with the elevation, 43, 21, 11, 7.2, 5.6, 5.0 and 4.8 % from 0 to 30 degrees, as
Atmospheric Optics describes sun dogs (brightest with a low sun, hard to make out above 40 degrees). The arcs and the
circle lost 20-28 % with the thinner plates. The sun dogs' peak, against the cirrus' own lobes there: 6.0 times at 5
degrees, 2.2 at 15, 1.5 at 22, 1.2 at 30 (1.3 and 2.1 at 15 and 30 with the single thickness).

**Shares.** Random 0.3, plates 0.025, columns 0.02 of the cirrus' light (geometric optics takes half of it, the rest is
diffraction within a degree of the light). Van Diedenhoven (2014): the 22 degree halo shows once pristine crystals
take more than about 10 % of compact crystals' or columns' scattering; Sassen, Zhu and Benson (2003): some 22 degree
halo in 37 % of cirrus hours, bright and lasting in 6 %, sun dogs 8.5 %, the upper tangent arc 8.6 %. At 0.3 the ring's
peak is 0.40 times the cirrus' lobes at 22 degrees (0.76 only straight above a light at 5 degrees, where the tangent
arc lies on it) and the sky just inside loses 30 % of them: a 22 degree halo in every cirrus, with sun dogs the
brightest spots and the arcs four to ten times fainter than they are.

## In the runtime (0148)

- `rtx_numos.cpp` gives NUMOS a ring strength of 0 and passes the look's value to the halos (a look's **Ice halo**
  scales them), keeps the handle of NUMOS's cirrus map while the main renderer bakes it, and binds it for the G-buffer
  pass (418) and the composite's sky variant (103). `NumosNightArgs` carries the five options (144 bytes).
- `numos_ice_halos.slangh` finds the sheet along a view with the library's own functions, reads its column share and
  optical depth from the map at the view's footprint, lights it with the clouds' key light (the Sun, or the Moon that
  lights them at night) through the air, and returns the halo light, fading as the sheet thickens
  (`exp(-vertical depth)`), divided by the sheet's transmittance, since the composite and the reflection dome lay the
  cirrus over the sky with it. Only where the screen clouds (camera) or the dome (mirrors and glass) draw the cirrus,
  never from above the sheet.
- The camera: the composite calls it once a pixel (`numosHaloPixel`) and adds it to the screen clouds' colour
  (`numosHalosInClouds`), before the haze.
- Mirrors and glass: `numosPsrSky` calls `numosReflectedSky` for every PSR miss, so reflected and refracted rays get
  the halos per ray, sampled with the reflection dome's footprint, on the dome's soft cirrus.

## The setting

`rtx.atmosphere.numos.iceHalos.strength` (1, 0-4) and the population options (`randomShare`, `plateShare`,
`columnShare`, `plateTiltDegrees`), five rows in the fork's `RtxOptions.md`. The companion: **Halos and sun dogs** in
the Enhanced sky editor's Light and mist (0-2, default 1), saved per player like the rows beside it
(`nativeloader_sky_style_ice_halos_strength`), sent as `iceHalos.strength`, kept across weathers; its name and help
in the six languages (`companion/i18n`, French "Halos et parhélies", Japanese "暈と幻日", Korean "무리와 환일",
Russian "Гало и ложные солнца", Chinese "晕与幻日" / "暈與幻日"). The look field **Ice halo**'s help now says it scales
the look's halos.

## Keeping the shaders small

The first build grew `d3d9.dll` by 23.1 MB (635,486,720 to 658,608,128 bytes): 23.06 MB more SPIR-V in 285 shaders.
Slang (2025.10.4) inlines every function into its entry point, `[noinline]` included, and turns `?:` into a branch
with a variable; the shared header's `nhMin`, `nhMax` and `nhClamp` were written with `?:`, and the composite's sky
variant reached `numosVisibleSky` 8 times (two calls of `applySkyContribution`, each with the primary and the layer
sky, each with two calls), a G-buffer variant 2-3 times. Measured with the build's own `slangc` on a one-call shader:

| Change | The halo phase alone |
|---|---|
| as first written | 97,772 bytes |
| `min`, `max`, `clamp`, `select` as Slang's intrinsics | 70,256 |
| one prism evaluation for the sun dogs and tangent arcs, the density's ends and branches in loops | 46,212 |

The results are the same to 1e-7 relative over a sky grid at 11 light elevations. The first merge candidate then called
`numosVisibleSky` once in the composite's pixel function and passed a constant `iceHalos = false` where no halos were
wanted. That removed nothing: Slang keeps the code behind a constant false, and 92 of the 200 copies in `d3d9.dll` could
never run (found by the review, in the built SPIR-V). Since then the functions are split instead, and only the composite
and the reflected sky name the halos:

| | 0145 | as first merged | after the split |
|---|---:|---:|---:|
| the composite's sky variant | 4,030,004 bytes | 3,854,280 | 3,568,616 |
| all shaders, with patches 0149 and 0150 in the last two | | 615.65 MB | 610.01 MB |

`[loop]` changed nothing (Slang keeps loops rolled).

## Measured in the PoC

Six launches of the PoC (the copy of the public build) on gm_construct, each installing a package built from this
branch and uninstalling it with the PoC's own manifests, under `out\r10\poc.lock`, with the PoC's `client.vdf` and
`server.vdf` put back after each (the companion's settings live there). A probe (scratch, `out/halo/halo_probe.lua`,
at 1920 x 1080) sets the Enhanced sky, stops the clock, puts the camera 150 units under gm_construct's sky brush
(above the walls, so a low sun and its sun dogs are in the open), turns the game's weather off and sets a still
cirrus veil through `RTXDebug.Remix.SetConfig` (coverage 1, optical depth 0.4, no wind), aims at the light with a
4:3 field of view of 100 degrees, and captures each view with the RTX Remix tab's row at 1 and at 0 (and at 2 for
four views). Before each capture it logs the frame time and where the light and every predicted halo point land on
the screen (`ToScreen`); `out/halo/analyse_halos.py` finds the halos in the difference of each pair against those
points.

- **Launch 1** stopped at its first capture: the probe hid every HUD element, `CHudGMod` too, which runs the
  `HUDPaint` hooks the captures wait on. **Launch 2** (the first tables) found the halos where predicted, and the sun
  dogs too faint at a 15-22 degree sun, which led to the plates' thickness spread. Its zenith-arc views had looked 40
  degrees below the sun (GMod's pitch is negative upward); fixed. **Launch 3** is the branch as committed (`d3d9.dll`
  SHA-256 `558b5ae2...`); launch 4 (the same package, a second probe) took Partly cloudy, a thick sheet and the
  lake, and a cost launch measured the frame time at 3840 x 2160.
- **Positions** (launch 3, the light at the screen's centre, focal length from the probe's 22 degree points):

| View | 22 degree halo, half-rise R / G / B | its peak | 46 degree halo's peak | Sun dogs, off the prediction | Arcs, off the prediction |
|---|---|---|---|---|---|
| sun 5 degrees | 21.70 / 21.85 / 22.15 | 22.30 | 46.6 | left 0.08 | |
| sun 15 | 21.75 / 21.85 / 22.15 | 22.50 | 46.6 | 0.25, 0.70 | upper tangent arc 0.44 |
| sun 22 | 21.70 / 21.85 / 22.10 | 22.25 | 46.5 | 0.35, 0.01 | upper tangent arc 0.63; circumzenithal arc 0.13 (view 40 degrees higher) |
| sun 30 | 21.70 / 21.85 / 22.15 | 22.60 | 46.8 | no cirrus on either point | upper tangent arc 0.25 |
| sun 45 | 21.75 / 21.85 / 22.15 | 22.50 | 46.7 | none | circumscribed halo 0.15 |
| sun 73 (summer noon) | 21.75 / 21.90 / 22.20 | 22.30 | 46.5 | none | circumscribed halo 0.34; circumhorizontal arc 0.11 (view 40 degrees lower) |
| full moon, 32 degrees | 21.75 / 21.90 / 22.15 | 22.25 | 48.2 | left 0.27 | |

  Ice's minimum deviations put the 22 degree halo's edge at 21.66 degrees (670 nm), 21.95 (540) and 22.49 (410): red
  inside, as measured, every launch. The peaks sit just outside the edge as the profile's tail and the sun's disc
  have them. The table gives a halo only where a streak of cirrus lay on its predicted point. Not found, for lack of
  one: the right sun dog and the upper tangent arc at a 5 degree sun, both sun dogs at 30, the circumzenithal arc at 15
  and the Moon's right sun dog; the arc was measured at a 22 degree sun only. At 5 and 30 degrees the arc is faint, as
  its share (1.4 and 1.2 % of the plates' light) says.
- **How it shows**: in display values on cirrus streaks (the brightest 40 % of a circle around the light), the 22
  degree ring adds 2-9 % at its median and 5-12 % at its 90th percentile, the sky just inside loses 1-7 %; the ring is
  plainer with a higher light, where the cirrus round the sun is less bright. A sun dog's or arc's own pixels change
  more: at a 22 degree sun the right sun dog 203 to 232 of 255 in green, the circumzenithal arc 152 to 171. At the
  row's top, 2: the ring 3-8 % at its median and 9-15 % at its 90th percentile. The halos are there to be seen, not
  bold: the shares are those of a good display, the forward-lit cirrus round a low sun is bright, and the tonemapper
  compresses it.
- **Partly cloudy** (the weather with cirrus): its clouds change between the paired captures, in launch 4 even with
  its wind and evolution set to 0, so the pairs' difference is the clouds and nothing was measured there; the veil
  views stand for it. At a 22 degree sun its cumulus covered the sky round the sun.
- **A thick sheet** (launch 4, the veil at optical depth 1.5 instead of 0.4, a 22 degree sun): the ring adds 3.4 % at
  its median (8.1 % at the 90th percentile), as much as the thin veil, its half-rise at 21.75 / 21.9 / 22.15 degrees.
  The halo light goes as the sheet's opacity times `exp(-vertical depth)`, largest at a vertical optical depth of
  about 0.7: the streaks' column share keeps most of this sheet below that, so the halos fade only where the ice is
  thicker than about 1.5 straight up.
- **In the lake** (launch 4, mirrors' path): gm_construct's lake under RTX Water (calm by default), the camera 150
  units over its middle looking 22 degrees down at the sun's mirror image, which the far wall hides. The reflected 22
  degree ring's lower arc and the 46 degree halo's left side lie on the probe's mirrored points: half-rise 21.7 (R) and
  21.85 (G) degrees, the 46 degree peak at 46.7, as in the sky.
- **The runtime rebuilt on 0147** (a sixth launch, after the rebase, `d3d9.dll` SHA-256 `236d681a...`): the 22
  degree sun and zenith-arc views again give the ring's half-rise at 21.7 / 21.85 / 22.1 degrees, the sun dogs within
  0.16-0.54 degrees, the circumzenithal arc within 0.06 and the upper tangent arc within 0.6, and the same console as
  launch 3 (no Lua error).
- **Cost** (the RTX 5090 of [ENVIRONMENT.md](../ENVIRONMENT.md)): the cost launch at 3840 x 2160, looking at a 22
  degree sun through the veil (nearly the whole frame sky), the row at 1 and 0 in turns, eight pairs of 8 s phases,
  the last 5 s of each kept: frames 7.17 ms with the halos off, +0.039 ms with them on (standard error 0.014 over the
  pairs). At 1920 x 1080, the 14 views of launch 3: +0.02 ms on 4.97 ms, within the frames' noise. Other sessions may
  have been running; the pairs alternate within one launch.

## What the review changed

Three reviewers and a verifier read the branch, and the coordinating session's own pictures decided. The probe and the
views are the same as above (gm_construct, the still veil); the measure is the display-linear value with the halos over
the value without them, on the brightest 30 % of the streaks 17 to 21.4 degrees from the sun, inside the ring.

| Sun, row | Before: R / G / B | After: R / G / B |
|---|---|---|
| 22 degrees, 1 | 0.885 / 0.863 / 0.901 | 0.819 / 0.855 / 0.907 |
| 22 degrees, 2 | 0.888 / 0.800 / 0.805 | 0.615 / 0.693 / 0.807 |
| 45 degrees, 1 | 0.928 / 0.883 / 0.907 | 0.833 / 0.867 / 0.913 |
| 45 degrees, 2 | not captured | 0.639 / 0.713 / 0.817 |

- **Streaks inside the ring turned purple at 1 and brown at 2.** They should thin out: less of the cirrus' white light
  over the blue sky, so red falls most and blue least, as the right column has it. The light the halos take away had
  been subtracted from the sky behind the clouds, and it was cut off at zero twice: by the sky function itself, and by
  the library's haze step (`numosApplyAir` keeps the sky's share of a pixel above zero). The first fix took only the
  first cut away and changed nothing in the picture. The halos now go into the clouds' colour, before the haze.
- **Hard dark strokes in water and windows.** The halos read the cirrus as finely as a screen pixel, the reflection dome
  1.4 degrees a texel, so what they took away did not lie on what the dome had drawn. They now read it with the dome's
  footprint. The lake shows soft streaks only.
- **A false dot at the zenith** with the light at 31 to 32 degrees, where the circumzenithal arc's formula divided by the
  cosine of the view's height, and the same for the parhelic circle.
- **The darkening is bounded.** The editor's row times a look's Ice halo can reach 6; the crystals never take more than
  the cirrus' own light now.
- **No horizon**: the halos fade with the clouds over the last half degree above the horizon.
- **The unit test** compares sun dogs with azimuths computed apart from the header (21.95, 22.59, 24.70, 28.85, 36.50 and
  51.78 degrees for lights at 0, 10, 20, 30, 40 and 50 degrees), not with the functions under test.

## Tests

- [`tools/tests/test_runtime_ice_halos.py`](../../tools/tests/test_runtime_ice_halos.py.md): the fork's unit test
  compiled from the patches, NUMOS's ring off and the halo block, the bindings, where the halos are added, one copy per
  sky call, the options' rows. `test_companion_sky.py`'s `test_ice_halos_are_a_saved_style_sent_to_the_runtime`.
- The fork's own unit tests (`test_numos_ice_halos`, `test_enhanced_sky`, `test_numos_ground_clouds`,
  `test_documentation`) and `runtime_shader_bindings.py` (718 declarations, no mismatch) in the build.
- The Release gate (`tools\test.ps1 -Config Release`) on the branch before the rebase (3,063 tests in `tools`) and
  after it, on `main` at 0147: the repository's conventions, CTest 64 of 64, the Python suites (3,069 tests in
  `tools`, 15 skipped; `gmapack`, `gmod_mcp`, `steam`), all passing.

## Not tested

- The user's field game, the copies of the dev and x86-64 builds, an AMD GPU and VR (a VR session renders the
  Enhanced sky as the Standard one, ADR 0267).
- Glass was not captured: the review's probe could not place a pane. A pane's transmitted ray takes the same
  `numosReflectedSky` as the lake's mirrored one.
- No horizon in the game: the taper and the half below the horizon, where there are no halos, are from the code.
- The built-in looks with cirrus (Cirrus streaks, High cirrus and the others) were not captured one by one; the veil
  stands for them.
- Partly cloudy's pairs could not be compared (its clouds change between captures).
- The frame cost on a slower GPU than this machine's.

## Files

Runtime: `runtime/patches/0148-Draw-ice-halos-where-the-Enhanced-sky-has-cirrus.patch`, `runtime/base.json`,
`runtime/README.md`, `packages/runtime` (`d3d9.dll`). Companion: `enhanced_editor.lua`, `companion/i18n` (the
template and six catalogs). Tests: `tools/tests/test_runtime_ice_halos.py` and its `.md`,
`tools/tests/test_companion_sky.py`. Docs: ADR 0446, `CHANGELOG.md`, `docs/ROADMAP.md`, `docs/RESEARCH.md`,
`docs/TESTING.md`, this report, `docs/handover/README.md`.
