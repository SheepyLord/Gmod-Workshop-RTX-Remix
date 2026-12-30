"""Check packaged performance tiers against source-pinned RTX option names, types and bounds."""
import hashlib
from pathlib import Path
import re
import unittest


REPO = Path(__file__).resolve().parents[2]

# Pinned on 2026-10-31 from the PM's read-only, patched T4 runtime-src, HEAD
# 29546f3566a676a1318b799fb8ddd01b2a110058 (base c6b48ed1 + this project's patches).
# Paths below are relative to src/dxvk/rtx_render/. RtxOptions.md is a useful cross-check:
# SHA256 4a457a8d1e3bb6dbf00efe05720fd9c8c4ea8621509fa72c6621313eb685cc57.
# Refresh these entries from RTX_OPTION declarations/enums when runtime/base.json changes;
# never infer types/ranges from the conf values or require an external runtime checkout in CI.
# Bounds are inclusive declared limits, or the C++ type's limits when no bound is declared.
# The two OMM memory values use the nonnegative 0..256*1024 MiB range of their runtime UI
# (rtx_opacity_micromap_manager.cpp:602-603), rather than allowing negative signed-int budgets.
# Sky probes use the six supported UI extents (src/dxvk/imgui/dxvk_imgui.cpp:3390-3399),
# rather than allowing a zero extent or arbitrary uint32_t sizes into image creation.
# Entry: (C++ type, range or enum values, source declaration).
OPTIONS = {
    'rtx.pathMaxBounces': ('uint8_t', (0, 15), 'rtx_options.h:868-874'),
    'rtx.neuralRadianceCache.qualityPreset': (
        'QualityPreset', frozenset((0, 1, 2)), 'rtx_neural_radiance_cache.h:45-49,142-150'),
    'rtx.lowMemoryGpu': ('bool', frozenset(('True', 'False')), 'rtx_options.h:401'),
    'rtx.opacityMicromap.cache.maxBudgetSizeMB': (
        'int', (0, 262144), 'rtx_opacity_micromap_manager.h:67'),
    'rtx.opacityMicromap.cache.minFreeVidmemMBToNotAllocate': (
        'int', (0, 262144), 'rtx_opacity_micromap_manager.h:56'),
    'rtx.skyProbeSide': (
        'uint32_t', frozenset((256, 512, 1024, 2048, 4096, 8192)), 'rtx_options.h:1307'),
    'rtx.volumetrics.froxelGridResolutionScale': (
        'uint32_t', (1, 4294967295), 'rtx_global_volumetrics.h:97-98'),
    'rtx.terrainBaker.cascadeMap.levelResolution': (
        'uint32_t', (1, 32768), 'rtx_terrain_baker.h:140-143'),
    'rtx.atmosphere.starMapTexture': ('std::string', None, 'rtx_atmosphere.h:534-536'),
    'rtx.atmosphere.starMapGalaxyTexture': ('std::string', None, 'rtx_atmosphere.h:537-539'),
    'rtx.atmosphere.starMapNebulaTexture': ('std::string', None, 'rtx_atmosphere.h:540-542'),
    'rtx.gmod.fluid.quality': ('uint32_t', (0, 3), 'rtx_fork_fluid.h:61-65'),
}

# These are baseline layers, not R6 tiers. Preserve the classic layer's accepted high-tier bytes rather than
# pinning the types of its 213 options here. Every *.conf is scanned; any other layer must pass OPTIONS, so a new
# file cannot bypass it.
# ADR 0220 (2026-11-14) reviewed the classic layer's change: one header line and rtx.eye.enable = True, pinned by
# tools/remix_defaults.py (EYES); no other option changed.
# ADR 0393 (2026-12-12, GitHub issues 39 and 40) added rtx.playerModel.horizontalDetectionDistance and
# verticalDetectionDistance = 1000000 at the end, pinned by tools/remix_defaults.py (PLAYER_DETECTION); nothing else.
# ADR 0447 (2026-12-21, R2) left out the 15 keys no runtime of this package declares (old exposure, local tonemap and
# bloom options, occluderTextures, finalizeWithACES; tools/remix_defaults.py INERT) and added one header line; the
# classic install's own runtime ignored them too, so no effective value changed. Since then every layer's keys are
# checked against the runtime's declarations at each runtime build (tools/remix_layer_options.py); after a layer change
# without one, run it by hand.
# ADR 0571 (2026-12-24): ten pictures that the game draws in the air only (smoke, dust, spray, rain) left rtx.decalTextures for
# rtx.particleTextures (tools/remix_defaults.py, the table of what is drawn in the air); the engine's hair marks stand first since
# ADR 0522's order was repaired. No key was added: 232 declared, 0 undeclared.
# ADR 0730 (2026-12-30) added one header line and rtx.neuralRadianceCache.learnIrradiance = False at the end, pinned by
# tools/remix_defaults.py (RADIANCE_CACHE); nothing else, as the test of the shader profile below shows. 234 declared, 0 undeclared.
BASELINE_HASHES = {
    # ADR 0599 enables exactly the SM3 level and the GMod shader profile. Check both below.
    'classic_remix_defaults.conf': '59a62cfd05af3d4669caa2fa2c51a14d12dfc3b2ba31b8c362fdf5f3cfdda301',
    'compiler_threads.conf': 'fdb168ee65505699c13d8f8396825dc22e38666cf9f2864c5026677ce9f1ebb0',
}


def assignments(text):
    seen = set()
    for number, line in enumerate(text.splitlines(), 1):
        line = line.strip()
        if not line or line.startswith('#'):
            continue
        key, sep, value = line.partition('=')
        key, value = key.strip(), value.strip()
        if not sep or not key or key in seen:
            raise ValueError('line %d: malformed or duplicate assignment: %s' % (number, key))
        seen.add(key)
        yield number, key, value


def validate_tier(text):
    keys = set()
    for number, key, value in assignments(text):
        if key not in OPTIONS:
            raise ValueError('line %d: unknown option %s; refresh OPTIONS from runtime source' % (number, key))
        kind, bounds, source = OPTIONS[key]
        if kind == 'std::string':
            valid = bool(value) and '\0' not in value
        elif kind == 'bool':
            valid = value in bounds
        elif re.fullmatch(r'-?[0-9]+', value):
            parsed = int(value)
            valid = parsed in bounds if isinstance(bounds, frozenset) else bounds[0] <= parsed <= bounds[1]
        else:
            valid = False
        if not valid:
            raise ValueError('line %d: %s = %r outside %s %s (%s)' %
                             (number, key, value, kind, bounds, source))
        keys.add(key)
    if not keys:
        raise ValueError('empty tier')
    return keys


class RuntimeTierTests(unittest.TestCase):
    def test_dual_renderer_changes_only_the_shader_profile_in_the_accepted_baseline(self):
        data = (REPO / 'packages/runtime/layers/classic_remix_defaults.conf').read_bytes()
        profile = b'd3d9.shaderModel = 3\nd3d9.gmodSourceShaders = True'
        self.assertEqual(data.count(profile), 1)
        old = data.replace(profile, b'd3d9.shaderModel = 0')
        # The two lines of ADR 0730 came later. Without them the bytes are the ones accepted before.
        for line in (b"# The radiance cache learns the light itself, not the light divided by a surface's colour (ADR 0730).\n",
                     b'rtx.neuralRadianceCache.learnIrradiance = False\n'):
            self.assertEqual(old.count(line), 1)
            old = old.replace(line, b'')
        self.assertEqual(hashlib.sha256(old).hexdigest(),
                         '251d76e493c530052391fc439fcb7e6f6f3101c29a120cafd036ea29a9c0bd24')

    def test_every_packaged_layer_is_validated_or_pinned_baseline(self):
        paths = sorted((REPO / 'packages/runtime/layers').glob('*.conf'))
        self.assertLessEqual({'low.conf', 'medium.conf', *BASELINE_HASHES}, {p.name for p in paths})
        used = set()
        for path in paths:
            with self.subTest(layer=path.name):
                data = path.read_bytes()
                pairs = list(assignments(data.decode('utf-8')))
                self.assertTrue(pairs)
                if path.name in BASELINE_HASHES:
                    self.assertEqual(hashlib.sha256(data).hexdigest(), BASELINE_HASHES[path.name],
                                     'baseline changed: review its options rather than silently exempting new keys, and '
                                     'run python -I tools/remix_layer_options.py --tree <patched runtime tree>, because '
                                     'no test here knows which options the runtime declares (ADR 0447)')
                else:
                    used.update(validate_tier(data.decode('utf-8')))
        self.assertEqual(used, set(OPTIONS))

    def test_typos_malformed_assignments_and_wrong_types_fail(self):
        cases = (
            'rtx.pathMaxBouces = 4', 'dxvk.hud = 0', 'rtx.pathMaxBounces 4',
            'rtx.pathMaxBounces = 4\nrtx.pathMaxBounces = 8', '# no values',
            'rtx.pathMaxBounces = 4.0', 'rtx.pathMaxBounces = True',
            'rtx.skyProbeSide = 768',
            'rtx.lowMemoryGpu = 1', 'rtx.lowMemoryGpu = maybe',
            'rtx.atmosphere.starMapTexture = ', 'rtx.atmosphere.starMapTexture = a\0b',
        )
        for text in cases:
            with self.subTest(text=text), self.assertRaises(ValueError):
                validate_tier(text)

    def test_numeric_bounds_and_enum_values(self):
        for key, (kind, bounds, _) in OPTIONS.items():
            if kind in ('std::string', 'bool'):
                continue
            low, high = (min(bounds), max(bounds)) if isinstance(bounds, frozenset) else bounds
            for value in (low - 1, high + 1):
                with self.subTest(key=key, invalid=value), self.assertRaises(ValueError):
                    validate_tier('%s = %d' % (key, value))
            for value in sorted(bounds):
                with self.subTest(key=key, valid=value):
                    self.assertEqual(validate_tier('%s = %d' % (key, value)), {key})


if __name__ == '__main__':
    unittest.main()
