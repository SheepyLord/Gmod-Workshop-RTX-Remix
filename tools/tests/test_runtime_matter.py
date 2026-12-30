"""Light on sprites, closed bodies of glass, lamps in mirrors, wet things, the switch for them and the flashlight (runtime patches from 0163, ADRs 0544 to 0548,
0559, 0573, 0581)."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit

SHADERS = 'src/dxvk/shaders/rtx/'
RENDER = 'src/dxvk/rtx_render/'
SWITCH = 'cb.glassLight.enableMatter != 0'


def live(path: str) -> str:
    """The lines of a file that the patches add and no later one removes, in no order that matters here."""
    return '\n'.join(line for line, count in patches.live_added_lines()[path].items() for _ in range(count))


class MatterTests(unittest.TestCase):
    def test_light_of_sprites(self):
        self.assertIn('all checks passed', run_unit('tests/rtx/unit/test_particle_light.cpp', SHADERS + 'pass/particle_light/particle_light_grid.h',
                                                    SHADERS + 'concept/surface_material/dust_color.h'))

    def test_closed_bodies_of_glass(self):
        self.assertIn('all checks passed', run_unit('tests/rtx/unit/test_solid_glass.cpp', SHADERS + 'concept/surface_material/solid_glass.h'))

    def test_light_through_glass(self):
        self.assertIn('all checks passed', run_unit('tests/rtx/unit/test_glass_light.cpp', SHADERS + 'algorithm/glass_light.h'))

    def test_glints_on_glass(self):
        output = run_unit('tests/rtx/unit/test_glass_glint.cpp', SHADERS + 'algorithm/glass_glint.h')
        self.assertIn('all checks passed', output)
        white = int(re.search(r'at most (\d+) percent of it white', output)[1])
        self.assertLess(white, 45, 'a piece of glass in the sun flashes in streaks and is no white plate')

    def test_wet_look(self):
        self.assertIn('all checks passed', run_unit('tests/rtx/unit/test_wet_look.cpp', SHADERS + 'concept/surface_material/wet_look.h'))

    def test_scenes_without_them_do_not_pay(self):
        """Every part but the lamps in mirrors asks the one switch first, and the switch has a name that is compiled in (ADR 0527)."""
        self.assertIn('uint enableMatter;', patches.rebuilt(SHADERS + 'algorithm/glass_light_args.h'))
        for path, asks in ((SHADERS + 'algorithm/geometry_resolver.slangh', 3), (SHADERS + 'algorithm/resolve.slangh', 1),
                           (SHADERS + 'algorithm/visibility.slangh', 3),
                           (SHADERS + 'concept/surface_material/opaque_surface_material_interaction.slangh', 1)):
            self.assertEqual(live(path).count(SWITCH), asks, path)
        parts = ('surface.wetSlot != 0', 'cb.particleLight.active != 0', 'cb.glassLight.active != 0', 'evalParticleLight(')
        for path in (SHADERS + 'algorithm/geometry_resolver.slangh', SHADERS + 'algorithm/resolve.slangh', SHADERS + 'algorithm/visibility.slangh',
                     SHADERS + 'concept/surface_material/opaque_surface_material_interaction.slangh'):
            for line in live(path).split('\n'):
                if line.lstrip().startswith('if (') and any(part in line for part in parts):
                    self.assertIn(SWITCH, line, f'{path}: {line.strip()}')

    def test_smoke_is_in_no_shader_without_smoke(self):
        """The loops of simulated smoke stand behind bits of their own of the switch: lit foam or rough glass do not bring them into the shaders (ADR 0700)."""
        for path, bit in (('geometry_resolver', 'GLASS_LIGHT_SMOKE'), ('visibility', 'GLASS_LIGHT_SMOKE'), ('integrator_indirect', 'GLASS_LIGHT_SMOKE_BOUNCED')):
            lines = [line for line in live(f'{SHADERS}algorithm/{path}.slangh').split('\n') if 'cb.fluid.' in line]
            self.assertEqual(len(lines), 1, path)
            self.assertIn(f'(cb.glassLight.enableMatter & {bit}) != 0 && cb.fluid.count != 0', lines[0], path)
        bits = re.findall(r'#define GLASS_LIGHT_\w+\s+(\d+)u', patches.rebuilt(SHADERS + 'algorithm/glass_light_args.h'))
        self.assertEqual(sorted(map(int, bits)), [1, 2, 4, 8], 'each a bit of its own')
        frame = live('src/dxvk/rtx_render/rtx_context.cpp')
        self.assertIn('(isSmoke ? GLASS_LIGHT_SMOKE | (constants.fluid.bounced != 0 ? GLASS_LIGHT_SMOKE_BOUNCED : 0u) : 0u);', frame)
        # The switch holds for half a minute after the last smoke. What it holds must not change in that time, or every shader is compiled again.
        fill = live('src/dxvk/rtx_render/rtx_fork_fluid.cpp').split('void RtxFluid::fillShaderParams(')[1].split('\n  }\n')[0]
        self.assertLess(fill.index('args.bounced = '), fill.index('if (!m_isActive)'))

    def test_glass_in_water(self):
        """A path that is in water already goes straight on through a closed body of glass: it cannot count the faces of two media."""
        resolve = live(SHADERS + 'algorithm/resolve.slangh')
        self.assertIn('void resolveSetPathMedium(bool insideMedium, uint mediumMaterialIndex)', resolve)
        self.assertIn('if (cb.glassLight.enableMatter == 0 || !insideMedium)', resolve)
        self.assertIn('if (g_isPathInWater && resolveVertexState.continueResolving &&', resolve)
        for path, vertices in ((SHADERS + 'algorithm/geometry_resolver.slangh', 2), (SHADERS + 'algorithm/integrator_indirect.slangh', 1)):
            self.assertEqual(live(path).count('resolveSetPathMedium('), vertices, 'before each vertex: ' + path)
            self.assertIn('g_isPathInSheet && isSolidGlass && rayInteraction.frontHit', live(path), 'behind a window of one sheet the path is in the air')

    def test_glare_is_no_black_dot(self):
        """Ray Reconstruction gives numbers below -1 for what is brighter than the end of its scale."""
        text = live(SHADERS + 'pass/tonemap/tonemapping_apply_tonemapping.comp.slang')
        for channel in 'xyz':
            self.assertIn(f'color.{channel} < -1.0f ? kPastTheScale : color.{channel}', text)

    def test_no_pixel_without_a_number(self):
        """Tested on the bits, which no compiler leaves out, before anything remembers it."""
        self.assertIn('(asuint(value) & 0x7fffffffu) < 0x7f800000u', live(SHADERS + 'utility/common.slangh'))
        self.assertIn('holdsNumbers(', live(SHADERS + 'algorithm/integrator_helpers.slangh'))
        self.assertIn('finalOutput.rgb = storableRadiance(finalOutput.rgb);', live(SHADERS + 'pass/composite/composite.comp.slang'))
        for path in (SHADERS + 'pass/particle_light/particle_light.comp.slang', SHADERS + 'algorithm/glass_glint.slangh'):
            text = patches.rebuilt(path)
            self.assertIn('holdsNumbers(', text)
            self.assertNotIn('isfinite', text)

    def test_sky_beside_the_primary_rays(self):
        """The clouds' shadow, which glints ask for, is made before the dome and so before the primary rays."""
        text = live(RENDER + 'rtx_numos.cpp')
        self.assertIn('if (slot == BINDING_SKY_CLOUD_SHADOW_MAP || slot == BINDING_SKY_CLOUD_NOISE_SAMPLER) {', text)

    def test_sprites_keep_their_color(self):
        """The game makes dust as dull as its ground and smoke as dark as it is. Taken for a wall's baked light, dust from grass was neon yellow.
        On a sprite the flag of baked light means the dust of bullets, and only that is put right."""
        manager = '\n'.join(patches.live_added_lines()['src/dxvk/rtx_render/rtx_instance_manager.cpp'])
        self.assertIn('spriteTexture == kBulletDustTexture : drawCall.getMaterialData().isVertexColorBakedLighting;', manager)
        surface = live(SHADERS + 'concept/surface_material/opaque_surface_material_interaction.slangh')
        self.assertIn('if (surface.isVertexColorBakedLighting && surface.isParticle) {', surface)

    def test_wet_things(self):
        """There is no film under water, a drop that runs has a motion of its own, and nothing gets darker unless a player asks for it."""
        surface = live(SHADERS + 'concept/surface_material/wet_surface.slangh')
        self.assertIn('entry.zones == 0) || g_wetIsUnderWater)', surface)
        resolve = live(SHADERS + 'algorithm/resolve.slangh')
        self.assertLess(resolve.index('g_wetIsUnderWater = false;'), resolve.index('g_wetIsUnderWater = g_isPathInWater;'))
        self.assertEqual(live(SHADERS + 'algorithm/geometry_resolver.slangh').count('surfaceInteraction.motion -= wetTakeSlide();'), 2)
        rows = '\n'.join(patches.live_added_lines()['RtxOptions.md'])
        for row in ('|rtx.gmod.wetStrength|float|1|0|1.5|', '|rtx.gmod.wetLight|float|1|0.25|3|', '|rtx.gmod.wetDrops|float|1|0|2|',
                    '|rtx.gmod.wetDarkness|float|0|0|1|'):
            self.assertIn(row, rows)

    def test_flashlight_and_eye(self):
        """What is too near for the exposure gets less of the player's lamp, and only of that one (ADR 0581): the numbers, the 16 bits on both sides,
        the option at 0 that leaves every lamp alone, and the flashlight's Lua that asks for it."""
        self.assertIn('all checks passed', run_unit('tests/rtx/unit/test_lamp_eye.cpp', RENDER + 'rtx_fork_lamp_eye_math.h',
                                                    SHADERS + 'concept/light/lamp_near.h'))
        lamp = live(RENDER + 'rtx_fork_lamp_eye.cpp')
        self.assertIn('if (light->getType() != RtLightType::Sphere || !light->ignoreViewModel) {', lamp)
        self.assertIn('if (lampBrightness() > 0.0f && light->getSphereLight().getShaping().getEnabled() && away < nearest) {', lamp)
        self.assertIn('writeGPUHelper(data, offset, glm::packHalf1x16(nearLimit));', live(RENDER + 'rtx_lights.cpp'))
        light = live(SHADERS + 'concept/light/sphere_light.slangh')
        self.assertIn('sphereLight.nearLimit2 = square(float(uint16BitsToF32(data03.y)));', light)
        self.assertEqual(light.count('lampNearShare(lightDistance2, sphereLight.nearLimit2)'), 2, 'the sample and its weight')
        self.assertIn('|rtx.gmod.lampBrightness|float|0|0|16|', '\n'.join(patches.live_added_lines()['RtxOptions.md']))
        lua = patches.REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl/remixapi/cl_remix_flashlight.lua'
        self.assertIn('RemixConfig.SetConfigVariable("rtx.gmod.lampBrightness", value)', lua.read_text(encoding='utf-8'))

    def test_view_model_is_not_kept(self):
        """Anti-culling keeps what the game stops drawing outside the view, but no view model: one from the time the shaders compiled followed the
        camera as a second gun."""
        self.assertIn('replacementInstance->isViewModel ||', live(RENDER + 'rtx_draw_call_tracker.cpp'))
        self.assertIn('replacementInstance->isViewModel = input.cameraType == CameraType::ViewModel;', live(RENDER + 'rtx_scene_manager.cpp'))

    def test_bullet_holes_of_2048_texels(self):
        """The renderer takes damage masks of 2048 texels, and the Model Hotloader carries the header that names them."""
        mine = patches.rebuilt(RENDER + 'rtx_damage_mask_api.h')
        self.assertIn('#define RTXMASK_SIZE_HUGE 2048u', mine)
        for copy in sorted((patches.REPO / 'packages').rglob('rtx_damage_mask_api.h')):
            self.assertEqual(copy.read_bytes().decode('utf-8'), mine, copy.relative_to(patches.REPO).as_posix())

    def test_copies_of_the_wet_interface(self):
        """The Model Hotloader and RTX Water carry the header of the exports they call, to the byte."""
        mine = patches.rebuilt(RENDER + 'rtx_wet_api.h')
        copies = sorted((patches.REPO / 'packages').rglob('rtx_wet_api.h'))
        self.assertGreaterEqual(len(copies), 2)
        for copy in copies:
            self.assertEqual(copy.read_bytes().decode('utf-8'), mine, copy.relative_to(patches.REPO).as_posix())
        for name in ('rtxwet_GetApiVersion', 'rtxwet_Set', 'rtxwet_SetZones', 'rtxwet_SetForDraws', 'rtxwet_SetBody'):
            self.assertRegex(live('src/d3d9/d3d9.def'), rf'(?m)^\s*{name}\b')

    def test_options(self):
        rows = '\n'.join(patches.live_added_lines()['RtxOptions.md'])
        for row in ('|rtx.gmod.particleLight|bool|True|', '|rtx.gmod.solidGlass|bool|True|', '|rtx.gmod.glassLight|bool|True|',
                    '|rtx.gmod.lampGlints|float|1|', '|rtx.gmod.glassEdgeGlints|float|2|'):
            self.assertIn(row, rows)


if __name__ == '__main__':
    unittest.main()
