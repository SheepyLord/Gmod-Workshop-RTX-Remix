"""The Enhanced sky's ice halos (runtime patch 0148, ADR 0446)."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit

HEADER = 'src/dxvk/shaders/rtx/pass/numos/numos_ice_halos.h'
SKY = 'src/dxvk/shaders/rtx/pass/numos/numos_ice_halos.slangh'
VISIBLE = 'src/dxvk/shaders/rtx/pass/numos/numos_visible_discs.slangh'
HOST = 'src/dxvk/rtx_render/rtx_numos.cpp'
GPU = 'src/dxvk/rtx_render/rtx_numos_gpu.cpp'
COMPOSITE = 'src/dxvk/shaders/rtx/pass/composite/composite_sky.slangh'
MIRROR = 'src/dxvk/shaders/rtx/pass/numos/numos_psr_sky.slangh'
OPTIONS = {
    'strength': ('1', '0', '4'),
    'randomShare': ('0.3', '0', '1'),
    'plateShare': ('0.025', '0', '1'),
    'columnShare': ('0.02', '0', '1'),
    'plateTiltDegrees': ('1', '0.05', '10'),
}


def function(text, start):
    """The function that begins with `start`, to its closing brace at the line's beginning."""
    begin = text.index(start)
    return text[begin:text.index('\n}\n', begin) + 3]


class IceHaloTests(unittest.TestCase):
    def test_halo_physics(self):
        """The fork's own test: radii from ice's index, red inside, sun dogs at Bravais' minimum deviation, the arcs'
        elevations and limits, the parhelic circle and the tangent arc touching the 22 degree halo."""
        output = run_unit('tests/rtx/unit/test_numos_ice_halos.cpp', HEADER)
        self.assertIn('all checks passed', output)

    def test_numos_ring_off_and_the_halo_block(self):
        patch = patches.read(patches.one_patch(148))
        added = patches.added_lines(patch, HOST)
        # The look's halo strength goes to the host's halos; NUMOS's own ring is off.
        self.assertIn('const float lookHalo = settings.cloudCirrusHaloStrength;', added)
        self.assertIn('settings.cloudCirrusHaloStrength = 0.f;', added)
        self.assertIn('night.halo = numosIceHaloArgs(lookHalo);', added)
        self.assertIn('ui.shown.cloudCirrusHaloStrength = lookHalo;', added)
        self.assertIn('static_assert(sizeof(NumosNightArgs) == 144);', added)
        # Only the main renderer's cirrus map is kept, and it is bound for the G-buffer and the composite.
        text = patches.rebuilt(HOST)
        track = text.index('impl.gpu.trackCirrusMap(true);')
        self.assertLess(track, text.index('impl.renderer.beginFrame(impl.gpu, inputs);', track))
        self.assertLess(text.index('impl.renderer.beginFrame(impl.gpu, inputs);', track),
                        text.index('impl.gpu.trackCirrusMap(false);', track))
        self.assertIn('ctx.bindResourceView(BINDING_SKY_CIRRUS_MAP, m_rendering ? m_impl->gpu.cirrusMap() : nullptr, nullptr);', text)
        self.assertIn('ctx.bindResourceView(COMPOSITE_SKY_CIRRUS_MAP, gpu.cirrusMap(), nullptr);', text)
        self.assertIn('TEXTURE2D(COMPOSITE_SKY_CIRRUS_MAP)', text)
        gpu = patches.rebuilt(GPU)
        self.assertIn('"Atmosphere Cloud Cirrus Map"', gpu)
        self.assertIn('if (resource == m_cirrusMap) {', gpu)

    def test_halos_only_where_the_cirrus_is_drawn(self):
        """The camera gets them with the screen clouds, mirrors and glass with the reflection dome."""
        text = patches.rebuilt(VISIBLE)
        self.assertIn('#ifdef NUMOS_ICE_HALOS_AVAILABLE\n#include "rtx/pass/numos/numos_ice_halos.slangh"', text)
        reflected = function(text, 'float3 numosReflectedSky(')
        self.assertIn('if (!ray.lower && args.cloudSecondaryLutEnable != 0u) {', reflected)
        # Behind the clouds: after the sky and its discs, before the dome is laid over a reflected ray.
        self.assertLess(reflected.index('numosSkyBehindCirrus('), reflected.index('sky += numosIceHaloSky('))
        self.assertLess(reflected.index('sky += numosIceHaloSky('), reflected.index('return numosSkyUnderDome('))
        camera = function(patches.rebuilt(COMPOSITE), 'float3 numosHaloPixel(')
        self.assertIn('!cb.skyCloudsValid || skyArgs.cloudRenderRTEnable == 0u', camera)
        self.assertIn('p.noHorizon ? p.view.y < 0.f : (p.hit.coverage >= 1.f || cb.skyHostOverride != 0u)', camera)
        sky = patches.rebuilt(SKY)
        for call in ('enhanced_cirrusShellDistance(', 'enhanced_cirrusColumnShare(', 'NumosCirrusMap',
                     'args.cloudKeyLight', 'exp(-vertical)', 'max(1.f - opacity, .05f)'):
            self.assertIn(call, sky)
        # The binding files are the fork base's own: the lines the patch adds to them.
        patch = patches.read(patches.one_patch(148))
        for bindings in ('src/dxvk/shaders/rtx/pass/composite/composite_bindings.slangh',
                         'src/dxvk/shaders/rtx/pass/gbuffer/gbuffer_bindings.slangh'):
            added = patches.added_lines(patch, bindings)
            self.assertIn('Texture2D<float2> NumosCirrusMap;', added)
            self.assertIn('#define NUMOS_ICE_HALOS_AVAILABLE', added)
        self.assertIn('TEXTURE2D(BINDING_SKY_CIRRUS_MAP)', patches.added_lines(patch, 'src/dxvk/rtx_render/rtx_pathtracer_gbuffer.cpp'))
        generator = patches.rebuilt('scripts-common/numos_host_headers.py')
        self.assertIn("'numos/lib/cloud_cirrus.slangh'", generator)

    def test_reflected_halos_take_the_domes_sheet(self):
        """A mirror's cirrus is the reflection dome's, 1.4 degrees a texel. Read at the screen's pixel, the halos drew
        hard dark strokes and orange threads beside its soft streaks."""
        text = patches.rebuilt(VISIBLE)
        self.assertIn('enhanced_AtmosphereCloudSecondaryLut.GetDimensions(dome.x, dome.y);', text)
        self.assertIn('numosIceHaloSky(ray.view, args, night.halo, 2.f * enhanced_kPi / float(dome.x),', text)
        sky = patches.rebuilt(SKY)
        self.assertIn('const float footprintKm = t * max(pixelAngle, 1e-6f) / slant;', sky)
        self.assertNotIn('args.skyPixelAngle', sky)

    def test_the_dark_ring_darkens_the_clouds_not_the_sky(self):
        """Inside their ring the halos take away light the cirrus brings. The haze keeps the sky's share of a pixel above
        zero, so in the sky behind the clouds that light was cut off, red first, and the streaks turned purple at the
        editor row's 1 and brown at 2. It goes into the clouds' own colour, which the haze takes apart from the sky's."""
        composite = patches.rebuilt(COMPOSITE)
        over = function(composite, 'vec3 compositeOverSkyInternal(')
        light = over.index('const vec3 haloLight = numosHalosInClouds(pixelCoordinate, view, halos, cloudOverPixel);')
        self.assertLess(over.index('numosApplyCloudComposite('), light)
        self.assertLess(light, over.index('radiance += haloLight;'))
        self.assertLess(over.index('radiance += haloLight;'), over.index('cloudOverPixel.rgb += haloLight;'))
        self.assertLess(over.index('cloudOverPixel.rgb += haloLight;'), over.index('applySkyHaze('))
        horizon = function(composite, 'float3 numosHorizonSkyPixel(')
        self.assertLess(horizon.index('cloud.rgb += numosHalosInClouds(pixel, view, halos, cloud);'),
                        horizon.index('float3 radiance = background * (1.f - cloud.a) + cloud.rgb;'))
        # Through what lies in front of the sheet and the fog before it, and never below the clouds' own light.
        joined = function(composite, 'float3 numosHalosInClouds(')
        for part in ('float front = 1.f - cloud.a;', 'enhanced_apFogOpticalDepth(', 'return max(halos * front, -cloud.rgb);'):
            self.assertIn(part, joined)
        # The sky behind the clouds has none, so nothing before the haze can be below zero.
        self.assertIn('return numosVisibleSky(', function(composite, 'float3 numosSkyBackground('))
        self.assertIn('return max(sky, 0.xxx);', function(patches.rebuilt(VISIBLE), 'float3 numosSkyUnderDome('))
        # Never more than the cirrus' own light, whatever the row and the look multiply to.
        self.assertIn('min(halo.random, 1.f / halo.strength)', patches.rebuilt(SKY))

    def test_one_halo_copy_per_shader(self):
        """Slang inlines the halos at every call and keeps the code behind a constant false, so the camera's composite and
        the reflected sky call them once each and the function everyone else uses has none."""
        composite = patches.rebuilt(COMPOSITE)
        self.assertEqual(composite.count('numosIceHaloSky('), 1)
        self.assertEqual(composite.count('numosHaloPixel(p)'), 1)
        self.assertNotIn('numosHaloPixel(', function(composite, 'vec3 compositeSkyLayerOverSky('))
        visible = patches.rebuilt(VISIBLE)
        self.assertEqual(visible.count('numosIceHaloSky('), 1)
        self.assertNotIn('numosIceHaloSky(', function(visible, 'float3 numosVisibleSky('))
        self.assertEqual(patches.rebuilt(MIRROR).count('numosReflectedSky('), 1)
        header = patches.rebuilt(HEADER)
        # In Slang min, max, clamp and select are intrinsics: ?: is a branch there, at every inlined use.
        cpp = header[header.index('#ifdef __cplusplus'):header.index('#else')]
        slang = header[header.index('#else'):header.index('#endif')]
        for name, intrinsic in (('nhMax', 'max'), ('nhMin', 'min'), ('nhMinInt', 'min'), ('nhClamp', 'clamp'),
                                ('nhSelect', 'select')):
            self.assertIn(f'#define {name} {intrinsic}\n', slang)
        code = '\n'.join(line.split('//')[0] for line in header.replace(cpp, '').split('\n'))
        self.assertNotIn('?', code)
        # The sun dogs and the tangent arcs share one evaluation of the prism's density and spectrum.
        phase = header[header.index('inline NumosHaloRgb numosIceHaloPhase('):]
        self.assertEqual(phase.count('nhPrismLight('), 1)
        self.assertNotIn('nhSunDogs(', phase)
        self.assertNotIn('nhTangentArcs(', phase)
        density = header[header.index('inline float nhPrismDensity('):header.index('inline float nhEdge(')]
        self.assertEqual(density.count('nhPrismInvert('), 1)
        self.assertEqual(density.count('nhPrismWeight('), 1)

    def test_options_documented(self):
        options = patches.added_lines(patches.read(patches.one_patch(148)), 'RtxOptions.md')
        for name, (default, low, high) in OPTIONS.items():
            self.assertIn(f'|rtx.atmosphere.numos.iceHalos.{name}|float|{default}|{low}|{high}|', options)


if __name__ == '__main__':
    unittest.main()
