# 0446. Sun dogs and the other ice halos in the Enhanced sky

- **Status** Accepted 2026-12-21 (the user's "Review and merge all items"), with the review's changes of the same day
  (decision 2, 5). The user's request of 2026-12-21, item 1 of the four they picked from their Unshipped work list ("Sun dogs and the other ice halos in
  the Enhanced sky", which their answer to the night design of 2026-11-26 had left for a separate study).
- **Scope** Runtime patch 0148; the Enhanced sky editor's **Halos and sun dogs** row (the companion, package only).
  No loader change. The Enhanced sky only: the Standard sky's halos of R18 ([ADR 0110](0110-thin-decks-a-middle-deck-of-its-own-ice-arcs-a-milky-haze-and-twilight.md))
  stay as they are (the user's rule of 2026-12-20, sky fixes for the Enhanced sky only).
- **Report** [ice-halos-report.md](../handover/ice-halos-report.md).

## Context

- The Enhanced sky is the pinned, unmodified NUMOS library ([ADR 0267](0267-the-enhanced-sky-is-the-numos-library-as-a-second-sky.md)).
  Its cirrus (`lib/cloud_cirrus.slangh`) is a textured sheet at 9.5 km (`rtx.atmosphere.cloudCirrusBaseHeightMeters`)
  whose opacity along a view is `1 - exp(-tau)`, the optical depth times the sheet's column share over the slant.
  Its phase function is two Henyey-Greenstein lobes (0.8 at g = 0.75, 0.2 at g = -0.2) and a third of an isotropic
  lobe, with one halo of its own: a ring at 21.8, 22.0 and 22.2 degrees in red, green and blue, a 4 degree tail, a
  peak of 0.2 per steradian and 30 % less light from 15 to 21.9 degrees (`cirrusPhase`, `rtx.atmosphere.cloudCirrusHaloStrength`).
  No sun dogs, arcs, 46 degree halo or circle.
- Of the companion's weathers only Partly cloudy turns the cirrus on (coverage 0.45, optical depth 0.33); the
  Enhanced sky editor's looks can turn it on and set its **Ice halo** strength, which is NUMOS's ring strength.
- **What makes halos.** Sunlight refracted and reflected by hexagonal ice crystals, at angles set by ice's index of
  refraction and the crystals' orientation (Greenler 1980; Tape 1994):
  - crystals in random orientation: the 22 degree halo, the minimum deviation of a 60 degree prism,
    `2 asin(n / 2) - 60`, 21.66 degrees at 670 nm to 22.49 at 410 nm, so red is on the inside, and the faint 46 degree
    halo of the 90 degree prism, `2 asin(n sin 45) - 90`, 45.2 to 47.6 degrees; no ray turns by less than the
    minimum deviation, so the sky inside the 22 degree ring is darker;
  - plates falling with their large faces level: the sun dogs at the light's height, at the minimum deviation of
    Bravais' effective index `n' = sqrt(n^2 - sin^2 e) / cos e` (Bravais 1847), 21.95 degrees of azimuth from a light
    on the horizon, 25.3 at 22 degrees, none above 60.7; the circumzenithal arc (in through the top face, out through
    a side face) at the elevation `asin(sqrt(n^2 - cos^2 e))`, 46 degrees above a light at 22 degrees, none above 32
    degrees and brightest near 22; the circumhorizontal arc (in through a side face, out through the bottom face) at
    `asin(sqrt(1 - n^2 + sin^2 e))`, none below 58 degrees; the white parhelic circle at the light's height, from
    reflections off the side faces;
  - columns lying level at every azimuth: the upper and lower tangent arcs, touching the 22 degree halo above and
    below the light and joining into the circumscribed halo once the light is above about 29 degrees.
- **How often, how bright.** Sassen, Zhu and Benson (2003, 1,561 hours of mid-latitude daytime cirrus): some 22
  degree halo in 37.3 %, bright and lasting in about 6 %, sun dogs in 8.5 %, the upper tangent arc in 8.6 %,
  complex displays rare. Van Diedenhoven (2014): the 22 degree halo shows once pristine crystals take more than about
  10 % of the scattering cross section of compact crystals or columns, so frequent halos agree with clouds of mostly
  distorted crystals; the 46 degree halo is seen far less often.
- Ice's index: Warren and Brandt (2008), JGR 113, D14220, 1.3185 at 410 nm to 1.3076 at 670 nm.

## Decision

1. **A halo model of our own** (`numos_ice_halos.h`, plain floats compiled both as Slang and by the fork's C++
   test): three populations, each a phase function in 1/sr per unit of its population's geometric-optics light, at
   nine wavelengths from 410 to 670 nm weighted into RGB as the rainbow's are:
   - **random**: the 22 and 46 degree halos as double exponentials from each wavelength's minimum deviation, fitted to
     the Monte Carlo profile, and the darker sky inside the 22 degree halo (from 12 degrees, where the crystals'
     diffraction stops filling it, to each wavelength's edge) as less of the cirrus' own lobes;
   - **plates** (tilt a Gaussian of 1 degree): the sun dogs as the 60 degree prism's density at Bravais' index, the
     tilt across the light's plane widening it; the circumzenithal and circumhorizontal arcs at each wavelength's
     elevation, their light along the arc from the face angle that sends it there, `tan(alpha) = sin(psi) / (k -
     cos(psi))`, and the two Fresnel transmissions; the parhelic circle from Fresnel reflection outside and total
     reflection inside;
   - **columns**: the tangent arcs and the circumscribed halo, through the one level axis across `v - s` and the
     Jacobian of (axis azimuth, deviation) to the sky.
   The prism's density comes from Newton's inversion of the deviation in the incidence angle, averaged over the
   light's disc and the crystals' spread, weighted by the face's width, both transmissions and the share of the face
   whose rays reach the second face on. The light each path takes against the light's elevation was measured with a
   Monte Carlo ray tracer of hexagonal crystals (rays sampled by projected area, unpolarised Fresnel, the sun's disc;
   columns twice as long as wide; plates 0.05 to 0.3 as thick as wide, evenly in the logarithm, each weighted by its
   cross-section toward the light, since plates grow thinner as they grow (the power laws of Auer and Veal 1970)) and
   is kept as tables in the header, so formula times table is the population's phase function. One plate thickness
   alone is wrong for the sun dogs: light that enters a side face leaves the second face on after an even or an odd
   number of reflections off the large faces, the odd ones going below the horizon, and with plates 0.2 as thick as
   wide the sun dogs dipped to 3.8 % of the plates' light at 15-20 degrees and rose again to 9 % at 30; with the
   spread their share falls with the light's elevation, 43 % at 0 degrees, 7.2 % at 15, 4.8 % at 30, as observers
   describe. The tracer's maps and the model agree within 1-3 % along the circumzenithal arc and 5-15 % at the sun
   dogs; the tangent arc's 7.5 % shortfall is folded into its table.
2. **The runtime draws them, NUMOS's ring off.** While the halos are on, the host passes NUMOS a halo strength of 0
   (its ring would double the 22 degree halo) and gives the look's value to these halos. In the camera's sky (the
   composite) and in a mirror's or a pane's sky (the G-buffer's PSR misses) the halos lie behind the lower clouds,
   where the cirrus does: NUMOS's own sheet, column share and optical depth along the view from its
   cirrus map ("Atmosphere Cloud Cirrus Map", bound to both passes), the clouds' key light (the Sun, or the Moon that
   lights them at night) at the sheet through the air, the halo light single scattering that fades as the sheet
   thickens (`exp(-vertical depth)`), divided by the sheet's own transmittance, which the composite and the reflection
   dome lay over the sky with the cirrus. Only where the screen clouds (camera) or the dome (reflections) draw the
   cirrus, never from above the sheet. They are the cirrus' own light, more of it or less:
   - **the camera** adds them to the clouds' colour, before the haze. Added to the sky behind the clouds, the light the
     halos take away inside their ring was cut off at zero by the library's haze step (`numosApplyAir`), red first,
     and streaks there turned purple at the setting's 1 and brown at 2;
   - **a reflection** samples the sheet with the reflection dome's footprint, 1.4 degrees a texel, not a screen pixel's.
     Read finer than the dome, the halos drew hard dark strokes beside the dome's soft streaks in water and windows;
   - **the darkening** never takes more than the cirrus' own light, whatever the setting and the look multiply to.
3. **Defaults** (`rtx.atmosphere.numos.iceHalos.*`): `strength` 1 (0 to 4), `randomShare` 0.3, `plateShare` 0.025,
   `columnShare` 0.02, `plateTiltDegrees` 1. Pristine random crystals at 0.3 of the cirrus' light are past van
   Diedenhoven's 10 % threshold, so every cirrus sky has its 22 degree halo, a good display rather than the faint,
   broken one most cirrus shows: what a player who looks for halos expects. Plates and columns at 2.5 and 2 % make the
   sun dogs the brightest spots and the arcs fainter: at these shares a sun dog's peak is four to ten times the upper
   tangent arc's (2.40 against 0.24 per steradian with the light at 5 degrees, 0.32 against 0.09 at 30). Sassen's
   climatology has the two about as often as each other and both rarer than the halo; it says nothing of their strength.
4. **A setting turns them off**: the Enhanced sky editor's **Halos and sun dogs** (Light and mist, 0 to 2, default 1,
   translated into the package's six languages like the rows beside it) sends `strength`; 0 turns the halos off and
   gives NUMOS's ring nothing either. A look's **Ice halo** stays the look's own scale.
5. **Small shaders.** Slang inlines every function at each call (it does not keep a `[noinline]` function) and keeps the
   code behind a constant false, and a shader reaches the sky from several sites: `min`, `max`, `clamp` and `select` are
   Slang's intrinsics in the header (its `?:` is a branch), the sun dogs and tangent arcs share one prism evaluation, the
   composite and the reflected sky call the halos once each, and the function everyone else uses has none, instead of a
   flag that says so.

## Alternatives

- **NUMOS's own ring with more terms.** The library is pinned and unmodified (ADR 0267); its ring has no colour
  physics to extend, and the other halos need the light's elevation and the view's azimuth.
- **The Standard sky's R18 halos** (ADR 0110): primary view only, and the user's rule keeps sky work on the Enhanced
  sky.
- **A baked map of the halos per frame.** One texture lookup per copy, but sharp features (the red edge, the sun dogs)
  need a fine map around the light and another for the arcs and circle; formulas cost only the pixels that need them.
- **Off by default.** The request asks for halos that appear; the setting turns them off.

## Consequences

- Wherever the Enhanced sky's cirrus is drawn, its halos are: Partly cloudy's cirrus by default, a look's cirrus, the
  developer options. With no cirrus there is nothing to draw, a sheet thicker than about 1.5 straight up fades them,
  and lower clouds cover them.
- Reflections and refractions get the halos per ray, on the reflection dome's soft cirrus.
- Measured in the PoC: the halos where ray optics puts them (the 22 degree halo's red, green and blue half-rise at
  21.7, 21.85 and 22.15 degrees; where cirrus lay on the predicted point, sun dogs within 0.01-0.70 degrees of it and
  arcs within 0.11-0.63); on cirrus streaks the 22
  degree ring adds 2-9 % to the displayed value at its median and the sky inside loses 1-7 % (measured before the review;
  the inside loses more since, 9 to 17 % of the streaks' linear value at the setting's 1, 18 to 39 % at 2): the halos are
  there to be seen, not bold, since the cirrus round the sun is bright and the tonemapper compresses it.
- Cost: +0.039 ms a frame at 3840 x 2160 on the RTX 5090 with nearly the whole frame sky, +0.02 ms at 1920 x 1080.
  `d3d9.dll` grows by about 6 MB, each shader that reaches the sky by a copy of the halos.
- A VR session renders the Enhanced sky as the Standard one (ADR 0267, point 8): the headset shows the Standard sky's
  own halos ([ADR 0110](0110-thin-decks-a-middle-deck-of-its-own-ice-arcs-a-milky-haze-and-twilight.md)), not these, and this setting has no effect
  there.
