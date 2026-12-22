"""The runtime's per-draw damage mask (runtime patch 0152, ADR 0443; GitHub issue 41, phase 1)."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches

REPO = Path(__file__).resolve().parents[2]
API = 'src/dxvk/rtx_render/rtx_damage_mask_api.h'
# The Model Hotloader's natives call the exports with a copy of the C types (phase 2, ADR 0444).
HOTLOADER_COPY = REPO / 'packages' / 'model-hotloader' / 'source' / 'mmdhl' / 'native' / 'rtx_damage_mask_api.h'
EXPORTS = 'src/dxvk/rtx_render/rtx_damage_mask_exports.h'
MODULE = 'src/dxvk/rtx_render/rtx_fork_damage_mask.cpp'
HEADER = 'src/dxvk/rtx_render/rtx_fork_damage_mask.h'
MATERIALS = 'src/dxvk/rtx_render/rtx_materials.h'
SURFACE = 'src/dxvk/shaders/rtx/concept/surface/surface.h'
MATERIAL = 'src/dxvk/shaders/rtx/concept/surface_material/opaque_surface_material_interaction.slangh'
EXPORT_NAMES = ('rtxmask_GetApiVersion', 'rtxmask_Create', 'rtxmask_UpdateRect', 'rtxmask_Destroy',
                'rtxmask_SetForDraws', 'rtxmask_GetStats')


class DamageMaskTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.patch = patches.read(patches.one_patch(152))

    def hunk_text(self, path):
        """The patch's hunks of an upstream file, context and added lines in order (removed lines left out)."""
        return '\n'.join(line[1:] for _, body in patches.hunks(patches.file_block(self.patch, path))
                         for line in body if line[0] in (' ', '+'))

    def test_plain_exports(self):
        """Six exports of d3d9.dll outside the Remix API's table, declared, listed in the .def and forwarded by the shim."""
        declared = patches.rebuilt(EXPORTS)
        listed = patches.added_lines(self.patch, 'src/d3d9/d3d9.def').split()
        shim = patches.added_lines(self.patch, 'src/d3d9/d3d9_rtx_shim.cpp')
        defined = patches.rebuilt(MODULE)
        for name in EXPORT_NAMES:
            self.assertIn(f'REMIXAPI_CALL {name}(', declared)
            self.assertIn(name, listed)
            self.assertIn(f'LOAD_SHIM_EXPORT({name});', shim)
            self.assertIn(f'REMIXAPI_CALL {name}(', defined)
        self.assertNotIn('remixapi_', declared + defined)
        api = patches.rebuilt(API)
        for line in ('#define RTXMASK_API_VERSION 1u', '#define RTXMASK_SIZE_SMALL 512u', '#define RTXMASK_SIZE_LARGE 1024u',
                     '#define RTXMASK_MAX_MASKS 512u'):
            self.assertIn(line, api)

    def test_the_hotloaders_copy_of_the_c_types(self):
        """The header the Model Hotloader's natives include is byte-identical to the one the patch creates."""
        self.assertEqual(HOTLOADER_COPY.read_bytes().decode('utf-8'), patches.rebuilt(API))

    def test_the_draw_carries_the_threads_mask(self):
        """Attached where a draw is committed to ray tracing, bound before the draw reaches the scene."""
        d3d9 = self.hunk_text('src/d3d9/d3d9_rtx.cpp')
        self.assertLess(d3d9.index('assert(status == RtxGeometryStatus::RayTraced);'),
                        d3d9.index('fork_hooks::damageMaskAttachToDraw(m_activeDrawCallState);'))
        # Right before internalPrepareDraw returns CommitToRayTracing (the line after the hook's context).
        self.assertLess(d3d9.index('fork_hooks::damageMaskAttachToDraw(m_activeDrawCallState);'),
                        d3d9.index('const bool preserveOriginalDraw = needVertexCapture;'))
        context = self.hunk_text('src/dxvk/rtx_render/rtx_context.cpp')
        self.assertLess(context.index('fork_hooks::damageMaskResolveForDraw(*this, drawCallState);'),
                        context.index('getSceneManager().submitDrawState(this, drawCallState, overrideMaterialData);'))
        module = patches.rebuilt(MODULE)
        self.assertIn('thread_local uint64_t t_mask = 0;', module)
        self.assertIn('drawCall.damageMaskHandle = handle;', module)
        # The mask is read at the mesh's own texture coordinates, never with texgen.
        self.assertIn('if (!drawCall.getGeometryData().texcoordBuffer.defined()) {', module)
        scene = patches.added_lines(self.patch, 'src/dxvk/rtx_render/rtx_scene_manager.cpp')
        self.assertIn('legacyMaterialIdentityHash = XXH64(&input.damageMaskTextureIndex', scene)
        self.assertIn('newDrawCallState->damageMaskTextureIndex = kDamageMaskInvalidTextureIndex;', scene)

    def test_surface_record_agrees(self):
        """The slot in the high half of the texcoord bounds buffer's word, the flag in flags0 bit 8, on both sides."""
        cpp = patches.added_lines(self.patch, MATERIALS)
        self.assertIn('(texcoordBoundsBufferIndex & 0xFFFFu) | ((damageMaskTextureIndex & 0xFFFFu) << 16)', cpp)
        self.assertIn('flags0 |= hasDamageMask() && alphaState.damageMaskReplacesAlpha ? (1 << 8) : 0;', cpp)
        self.assertIn('constexpr uint32_t kDamageMaskInvalidTextureIndex = 0xFFFFu;', cpp)
        slang = patches.added_lines(self.patch, SURFACE)
        self.assertIn('get { return uint16_t(data15.y >> 16); }', slang)
        self.assertIn('get { return packedFlagGet(data0b.z, 1 << 8); }', slang)
        # The bounds index's setter keeps the mask's half.
        self.assertIn('set { data15.y = (data15.y & 0xFFFF0000u) | uint32_t(newValue); }', slang)
        # The alpha state keeps its 14 bytes: the flag took the padding byte.
        self.assertIn('bool damageMaskReplacesAlpha = false;', cpp)
        self.assertIn('uint8_t padding = 0;', patches.removed_lines(self.patch, MATERIALS))

    def test_shader_order(self):
        """Read beside the albedo; its alpha before the alpha test and blend; the cut after every opacity override; its
        colour on the linear albedo."""
        text = self.hunk_text(MATERIAL)
        read = text.index('surfaceMaterialInteractionTextureReadHelper(surface.damageMaskTextureIndex')
        alphaOp = text.index('chooseTextureOperationAlpha(opacity, surface.textureAlphaOperation')
        multiply = text.index('opacity = (surface.damageMaskReplacesAlpha ? float(1.0f) : opacity) * float(damageMaskSample.a);')
        camera = text.index('opacity = saturate(opacity * cameraOpacityMask')
        cut = text.index('if (hasDamageMask && float(damageMaskSample.a) < kDamageMaskCutoff)')
        gamma = text.index('albedo = gammaToLinear(albedo);')
        darken = text.index('albedo *= damageMaskSample.rgb;')
        self.assertLess(read, alphaOp)
        self.assertLess(alphaOp, multiply)
        self.assertLess(camera, cut)
        self.assertLess(gamma, darken)
        self.assertIn('static const float kDamageMaskCutoff = 0.5f;', text)
        # A dissolving surface that was opaque has no material alpha to keep.
        self.assertIn('surface.damageMaskReplacesAlpha ? float(1.0f) : opacity;', text)

    def test_like_a_dissolve(self):
        """Opaque geometry flags kept, every hit sent to the material, no opacity micromap, the alpha state kept."""
        instances = patches.added_lines(self.patch, 'src/dxvk/rtx_render/rtx_instance_manager.cpp')
        self.assertIn('applyDamageMaskAlphaState(out, drawCall.damageMaskTextureIndex != kDamageMaskInvalidTextureIndex);',
                      instances)
        self.assertIn('cutOnlyByDissolve || cutOnlyByDamageMask ? VK_GEOMETRY_OPAQUE_BIT_KHR : 0', instances)
        self.assertRegex(instances, r'if \(surface\.hasDamageMask\(\)\) \{\s*flags \|= VK_GEOMETRY_INSTANCE_FORCE_NO_OPAQUE_BIT_KHR;')
        self.assertIn('if (instanceToModify.surface.hasDamageMask()) {', instances)
        self.assertIn('materialData->getType() == MaterialDataType::Opaque', instances)
        omm = patches.added_lines(self.patch, 'src/dxvk/rtx_render/rtx_opacity_micromap_manager.cpp')
        self.assertEqual(omm.count('hasDamageMask()'), 3)
        self.assertIn('!instance->surface.hasDamageMask()', patches.added_lines(self.patch, 'src/dxvk/rtx_render/rtx_accel_manager.cpp'))
        rule = patches.rebuilt(HEADER)
        self.assertIn('state.alphaTestType = AlphaTestType::kGreater;', rule)
        self.assertIn('state.isFullyOpaque = false;', rule)

    def test_released_slots_wait_for_their_surfaces(self):
        """A destroyed mask's slot is freed only once no surface samples it, its image some frames later."""
        module = patches.rebuilt(MODULE)
        self.assertIn('constexpr uint32_t kReleaseFrames = 4;', module)
        self.assertIn('instance->surface.hasDamageMask()', module)
        self.assertIn('textures.releaseTexture(released.mask->texture);', module)
        self.assertLess(module.index('for (const RtInstance* instance : scene.getInstanceTable())'),
                        module.index('textures.releaseTexture(released.mask->texture);'))
        scene = self.hunk_text('src/dxvk/rtx_render/rtx_scene_manager.cpp')
        self.assertIn('fork_hooks::damageMaskUnregisterDevice(m_device);', scene)
        self.assertIn('fork_hooks::damageMaskOnFrameEnd(ctx.ptr(), *this);', scene)

    def test_fork_records(self):
        """The fork's own unit test is registered and its touchpoint list names every upstream file."""
        self.assertIn("test('test_damage_mask', exe, env: test_env)", patches.added_lines(self.patch, 'tests/rtx/unit/meson.build'))
        self.assertIn("'rtx_render/rtx_fork_damage_mask.cpp',", patches.added_lines(self.patch, 'src/dxvk/meson.build'))
        notes = patches.added_lines(self.patch, 'docs/fork-touchpoints.md')
        self.assertIn('## Damage masks (GMod)', notes)
        upstream = [path for path in patches.file_blocks(self.patch)
                    if 'new file mode' not in patches.file_block(self.patch, path).split('@@', 1)[0]
                    and path != 'docs/fork-touchpoints.md']
        for path in upstream:
            self.assertIn(Path(path).name, notes, path)
        self.assertRegex(patches.postimage(self.patch, 'tests/rtx/unit/test_damage_mask.cpp'), r'checks passed')


if __name__ == '__main__':
    unittest.main()
