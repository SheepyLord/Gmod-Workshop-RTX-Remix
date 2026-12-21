"""Old API clients' material extensions read at their own size again (runtime patch 0147, ADR 0445)."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches

API = 'src/dxvk/rtx_render/rtx_remix_api.cpp'
HEADER = 'src/dxvk/rtx_render/rtx_fork_api_material_versions.h'
TEST = 'tests/rtx/unit/test_fork_api_material_versions.cpp'
MESON = 'tests/rtx/unit/meson.build'
CHANGELOG = 'docs/RemixApiChangelog.md'
TOUCHPOINTS = 'docs/fork-touchpoints.md'

# What the upstream merge of 2026-12-17 (patch 0140) left: the flags computed and every field read.
OLD_FLAGS = (
    'const bool hasTextureTransform = s_apiVersion >= REMIXAPI_VERSION_MAKE(0, 1000, 2);',
    'const bool hasDlssControlMask = s_apiVersion >= REMIXAPI_VERSION_MAKE(0, 1000, 1);',
)
OLD_FINDS = (
    'if (auto extOpaque = pnext::find<remixapi_MaterialInfoOpaqueEXT>(&info)) {',
    'if (auto extTranslucent = pnext::find<remixapi_MaterialInfoTranslucentEXT>(&info)) {',
)
# The reads through copies, which no later patch may drop again.
COPIES = (
    '#include "rtx_fork_api_material_versions.h"',
    'if (auto clientOpaque = pnext::find<remixapi_MaterialInfoOpaqueEXT>(&info)) {',
    'const remixapi_MaterialInfoOpaqueEXT opaque = remixapi_version::clientOpaqueMaterial(clientOpaque, s_apiVersion);',
    'const remixapi_MaterialInfoOpaqueEXT* extOpaque = &opaque;',
    'if (auto clientTranslucent = pnext::find<remixapi_MaterialInfoTranslucentEXT>(&info)) {',
    'remixapi_version::clientTranslucentMaterial(clientTranslucent, s_apiVersion);',
    'const remixapi_MaterialInfoTranslucentEXT* extTranslucent = &translucent;',
)


def function(text: str, name: str) -> str:
    """The body of an inline or constexpr function in the header, up to the next function."""
    start = text.index(name + '(')
    end = text.find('\n  constexpr ', start + 1)
    following = text.find('\n  inline ', start + 1)
    ends = [i for i in (end, following, text.find('\n  static_assert', start + 1)) if i != -1]
    return text[start:min(ends)] if ends else text[start:]


class OldClientMaterialTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.patch = patches.read(patches.one_patch(147))

    def test_reads_through_copies(self):
        """Patch 0147's hunks of rtx_remix_api.cpp: the unused flags and the direct reads go, the copies come."""
        removed = patches.removed_lines(self.patch, API)
        added = patches.added_lines(self.patch, API)
        for line in OLD_FLAGS + OLD_FINDS:
            self.assertIn(line, removed)
        for line in COPIES:
            self.assertIn(line, added)
        self.assertNotIn('hasTextureTransform', added)
        self.assertNotIn('hasDlssControlMask', added)

    def test_no_later_patch_drops_the_copies(self):
        """The series as a whole: every copy line is still there, and the flags patch 0140 left are gone.

        The bug came from a merge that kept the flags and dropped their use; a later merge that drops the copies fails
        here instead of reading old clients' materials past their end again."""
        live = patches.live_added_lines()[API]
        for line in COPIES:
            self.assertTrue(any(line in text and count > 0 for text, count in live.items()), line)
        for line in OLD_FLAGS:
            self.assertFalse(any(line in text and count > 0 for text, count in live.items()), line)

    def test_version_rules_and_defaults(self):
        """The fork-owned header as the series leaves it: the fork's line and upstream's, and what a missing field gets."""
        text = patches.rebuilt(HEADER)
        dlss = function(text, 'constexpr bool clientHasDlssControlMask')
        transform = function(text, 'constexpr bool clientHasTextureTransform')
        self.assertIn('REMIXAPI_VERSION_GET_MINOR(clientVersion) == kForkMinor', dlss)
        self.assertIn('REMIXAPI_VERSION_MAKE(0, kForkMinor, 1)', dlss)
        self.assertIn('REMIXAPI_VERSION_MAKE(0, 6, 5)', dlss)
        self.assertIn('REMIXAPI_VERSION_MAKE(0, kForkMinor, 2)', transform)
        self.assertIn('REMIXAPI_VERSION_MAKE(0, 6, 6)', transform)

        opaque = function(text, 'inline remixapi_MaterialInfoOpaqueEXT clientOpaqueMaterial')
        before_mask = opaque.index('if (!clientHasDlssControlMask(clientVersion)) {')
        before_transform = opaque.index('} else if (!clientHasTextureTransform(clientVersion)) {')
        whole = opaque.index('} else {')
        self.assertLess(before_mask, before_transform)
        self.assertLess(before_transform, whole)
        self.assertIn('offsetof(remixapi_MaterialInfoOpaqueEXT, enableDlssControlMask)', opaque[before_mask:before_transform])
        for field, value in (('enableDlssControlMask', '1'), ('dlssControlMaskIntensity', '1.f'),
                             ('dlssControlMaskToneStrength', '1.f'), ('dlssControlMaskStructuralStrength', '1.f')):
            self.assertIn(f'material.{field} = {value};', opaque[before_mask:before_transform])
        self.assertIn('offsetof(remixapi_MaterialInfoOpaqueEXT, textureScrollRate)', opaque[before_transform:whole])
        self.assertIn('memcpy(&material, pClient, sizeof(material));', opaque[whole:])
        self.assertIn('remixapi_MaterialInfoOpaqueEXT material = {};', opaque)

        translucent = function(text, 'inline remixapi_MaterialInfoTranslucentEXT clientTranslucentMaterial')
        self.assertIn('remixapi_MaterialInfoTranslucentEXT material = {};', translucent)
        self.assertIn('clientHasTextureTransform(clientVersion)', translucent)
        self.assertIn('offsetof(remixapi_MaterialInfoTranslucentEXT, textureScrollRate)', translucent)

        # A field appended after the texture transform must get its own rule: the asserts fail the build until then.
        self.assertEqual(len(re.findall(r'static_assert\(', text)), 3)
        self.assertIn('offsetof(remixapi_MaterialInfoOpaqueEXT, textureRotation) + sizeof(float) ==', text)
        self.assertIn('offsetof(remixapi_MaterialInfoTranslucentEXT, textureRotation) + sizeof(float) ==', text)
        self.assertIn('#include "../../util/util_remix_api_version.h"', text)

    def test_the_forks_unit_test(self):
        """The fork's own test, registered with Meson: the rules, the copies and clients that end at an unreadable page."""
        self.assertIn('new file mode', patches.file_block(self.patch, TEST).split('@@', 1)[0])
        test = patches.postimage(self.patch, TEST)
        for check in ('testVersionRules();', 'testOpaqueCopies();', 'testTranslucentCopies();', 'testGuardedClients();'):
            self.assertIn(check, test)
        self.assertIn('VirtualProtect(pBase + page, page, PAGE_NOACCESS, &oldProtection)', test)
        self.assertIn('readFaults(pClient, sizeof(remixapi_MaterialInfoOpaqueEXT))', test)
        self.assertIn('opaqueCopyFaults(pClient, kV1, &copy)', test)
        self.assertIn('opaqueCopyFaults(pClient, kV0, &copy)', test)
        self.assertIn('translucentCopyFaults(pClient, kV1, &copy)', test)
        meson = patches.added_lines(self.patch, MESON)
        self.assertIn("exe = executable('test_fork_api_material_versions', files('test_fork_api_material_versions.cpp'),", meson)
        self.assertIn("test('test_fork_api_material_versions', exe)", meson)

    def test_the_forks_records(self):
        """The fork's rules: the API changelog's fix and the touchpoints of an upstream file."""
        changelog = patches.added_lines(self.patch, CHANGELOG)
        self.assertIn('### Fixed', changelog)
        self.assertIn("Material extensions are read at the client's own size again", changelog)
        touchpoints = patches.added_lines(self.patch, TOUCHPOINTS)
        self.assertIn("## Old API clients' material extensions (GMod)", touchpoints)
        self.assertIn('**`src/dxvk/rtx_render/rtx_remix_api.cpp`**', touchpoints)
        self.assertIn('`src/dxvk/rtx_render/rtx_fork_api_material_versions.h`', touchpoints)


if __name__ == '__main__':
    unittest.main()
