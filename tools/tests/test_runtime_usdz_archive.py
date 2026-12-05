"""Textures kept in .usdz archives in a Remix mod's folder (runtime patch 0138, ADR 0340)."""
import os
from pathlib import Path
import random
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit

sys.path.insert(0, str(patches.REPO / 'skills' / 'workshop-content-pack' / 'scripts'))
import texture_archives as ta  # noqa: E402

HEADER = 'src/dxvk/rtx_render/rtx_usdz_archive.h'
PARSER = 'src/dxvk/rtx_render/rtx_dds_file_parser.h'
MANAGER = 'src/dxvk/rtx_render/rtx_asset_data_manager.cpp'
MANAGER_H = 'src/dxvk/rtx_render/rtx_asset_data_manager.h'

# Opens an archive with the runtime's reader and looks names up as findAsset would.
PROBE = r'''
#include "rtx_render/rtx_usdz_archive.h"
#include <iostream>
int main(int argc, char** argv) {
  dxvk::UsdzArchive archive;
  if (argc < 2 || !archive.open(argv[1])) {
    std::cout << "refused " << archive.error() << "\n";
    return 0;
  }
  std::cout << "stored " << archive.size() << " skipped " << archive.skipped() << "\n";
  for (int i = 2; i < argc; ++i) {
    const dxvk::UsdzArchive::Member* member = archive.find(argv[i]);
    uint64_t offset = 0;
    if (member != nullptr && archive.dataOffset(*member, offset)) {
      std::cout << "found " << argv[i] << " " << offset << " " << member->size << "\n";
    } else {
      std::cout << "missing " << argv[i] << "\n";
    }
  }
  return 0;
}
'''

SCRIPT = r'''param([string]$Repo, [string]$Archive, [string]$Names)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Repo 'tools/lib/VsDevEnv.psm1')
if ($env:VSCMD_ARG_TGT_ARCH -ne 'x64' -and -not (Find-VsInstallation)) { exit 77 }
Enter-VsDevEnv | Out-Null
$env:TEMP = $env:TMP = (Get-Location).Path
& cl.exe /nologo /EHsc /std:c++17 /O2 /W4 /WX /UNDEBUG /utf-8 /I (Join-Path (Get-Location) 'src/dxvk') probe.cpp /Feprobe.exe /Foprobe.obj
if ($LASTEXITCODE) { exit $LASTEXITCODE }
& .\probe.exe $Archive @($Names -split ';')
exit $LASTEXITCODE
'''


def probe(archive: Path, names) -> list:
    """The runtime's reader on an archive: its output lines."""
    if os.name != 'nt':
        raise unittest.SkipTest('MSVC x64 Build Tools unavailable')
    scratch = patches.REPO / 'out' / 'tmp'
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='usdz-probe-', dir=scratch) as directory:
        root = Path(directory)
        header = root / HEADER
        header.parent.mkdir(parents=True)
        header.write_text(patches.rebuilt(HEADER), encoding='utf-8')
        (root / 'probe.cpp').write_text(PROBE, encoding='utf-8')
        (root / 'run.ps1').write_text(SCRIPT, encoding='utf-8')
        result = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(root / 'run.ps1'),
                                 '-Repo', str(patches.REPO), '-Archive', str(archive), '-Names', ';'.join(names)],
                                cwd=root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace',
                                timeout=300)
        if result.returncode == 77:
            raise unittest.SkipTest('MSVC x64 Build Tools unavailable')
        if result.returncode:
            raise AssertionError('the probe exited with %d\n%s' % (result.returncode, result.stdout))
        return [line for line in result.stdout.splitlines() if line.split(' ', 1)[0] in ('refused', 'stored', 'found', 'missing')]


class ArchiveReaderTests(unittest.TestCase):
    def test_the_forks_test_of_the_directory(self):
        """Crafted archives: stored members found, others left out, ZIP64 and damaged files refused."""
        output = run_unit('tests/rtx/unit/test_usdz_archive.cpp', HEADER)
        self.assertIn('all checks passed', output)

    def test_the_runtime_reads_what_the_packer_writes(self):
        """An archive texture_archives.py packs, opened by the runtime's own reader: every texture where the packer
        put it, by the paths a mod references it by."""
        scratch = patches.REPO / 'out' / 'tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='usdz-pack-', dir=scratch) as directory:
            root = Path(directory)
            rng = random.Random(340)
            textures = {'a.dds': 5000, 'textures/b.dds': 70001, 'textures/Sub/C.DDS': 123}
            for rel, size in textures.items():
                path = root / 'mod' / rel
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(b'DDS ' + bytes(rng.getrandbits(8) for _ in range(size - 4)))
            (root / 'mod' / 'mod.usda').write_text('#usda 1.0\n', encoding='utf-8')
            ta.pack(str(root / 'mod'), str(root / 'out'))
            archive = root / 'out' / 'textures-1.usdz'
            members, _ = ta.read(str(archive))
            asked = ['a.dds', './a.dds', 'TEXTURES\\B.DDS', 'textures/./b.dds', 'textures/sub/c.dds', 'missing.dds']
            lines = probe(archive, asked)
        self.assertEqual(lines[0], 'stored 4 skipped 0')  # the three textures and the layer first
        expected = []
        for name in asked:
            member = members.get(ta.key(name))
            expected.append('found %s %d %d' % (name, member.data, member.size) if member else 'missing ' + name)
        self.assertEqual(lines[1:], expected)
        self.assertTrue(all(members[ta.key(name)].data % 64 == 0 for name in textures))


class PatchTests(unittest.TestCase):
    def setUp(self):
        self.patch = patches.read(patches.one_patch(138))

    def test_a_dds_is_read_where_it_lies_in_its_file(self):
        parser = patches.rebuilt(PARSER)
        self.assertIn('bool parse(const std::string& filename, uint64_t base = 0, uint64_t length = UINT64_MAX)', parser)
        self.assertIn('if (_fseeki64(m_file, int64_t(base), SEEK_SET) != 0)', parser)
        self.assertIn('m_baseOffset = base;', parser)
        added = patches.added_lines(self.patch, MANAGER)
        # Only a member's bytes are mapped, from the granule they start in; offsets for RTX IO are in the archive.
        self.assertIn('viewStart = m_baseOffset - m_baseOffset % system.dwAllocationGranularity;', added)
        self.assertIn('m_lpBaseAddress = m_lpView + (m_baseOffset - viewStart);', added)
        self.assertIn('UnmapViewOfFile(m_lpView);', added)
        self.assertIn('offset64 += m_baseOffset;', added)
        # Each archived texture is its own asset, named by the path a mod references it by.
        self.assertIn('m_hash = XXH64_std_hash<std::string> {}(identity != nullptr ? *identity : m_filename);', added)

    def test_archives_are_searched_after_the_packages_for_dds_only(self):
        added = patches.added_lines(self.patch, MANAGER)
        self.assertIn('_wcsicmp(entry.path().extension().c_str(), L".usdz") == 0', added)
        self.assertIn('entry.archives.emplace_back(std::move(archive));', added)
        self.assertIn('if (isDDS) {', added)
        self.assertIn('itBase->archives.rbegin()', added)
        self.assertIn('archive->dataOffset(member, offset) && dds->load(archive->filename(), offset, member.size, &filename)',
                      added)
        # In the diff the packages' loop is context just before the archives' (the same hunk, in file order).
        block = patches.file_block(self.patch, MANAGER)
        self.assertLess(block.index('return new PackagedAssetData(*it, assetIdx);'), block.index('itBase->archives.rbegin()'))
        self.assertIn('std::vector<std::shared_ptr<const UsdzArchive>> archives;', patches.added_lines(self.patch, MANAGER_H))

    def test_the_fork_records_the_change(self):
        self.assertIn('## Textures kept in .usdz archives', patches.added_lines(self.patch, 'docs/fork-touchpoints.md'))
        self.assertIn("test('test_usdz_archive', exe", patches.added_lines(self.patch, 'tests/rtx/unit/meson.build'))


if __name__ == '__main__':
    unittest.main()
