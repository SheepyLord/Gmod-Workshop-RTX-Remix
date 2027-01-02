"""Surface PBR v2 native C++ regression tests: applies surface-pbr.patch + surface-pbr-v2.patch to the converter
sources, compiles tests/surface_pbr_v2_test.cpp with MSVC /W4 /WX, and runs it (with shipped CPU weights when pulled).
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

from test_endfield_maps import REPO, SKINNING, text
from test_queued_draws import added

PATCH_V1 = SKINNING / 'surface-pbr/surface-pbr.patch'
PATCH_V2 = SKINNING / 'surface-pbr-v2/surface-pbr-v2.patch'
FOLDER = 'source/material_pipeline/to_pbr'
V1_FILES = [f'{FOLDER}/surface_{name}' for name in ('class.h', 'converter.cpp', 'converter.h', 'dds.h', 'image.h', 'maps.h', 'net.cpp', 'net.h', 'vmt.h')]
V2_ONLY_FILES = [f'{FOLDER}/surface_{name}' for name in ('uv.h', 'regions.h', 'gpu.h')] + ['tests/surface_pbr_v2_test.cpp']
WEIGHTS = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/data_static/rtx_surface_net.dat'
VS = Path(os.environ.get('ProgramFiles(x86)', 'C:/Program Files (x86)')) / 'Microsoft Visual Studio/2022/BuildTools'
SCRIPT = '''param([string]$Repo, [string]$Scratch, [string]$Weights)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Repo 'tools/lib/VsDevEnv.psm1') -Force
Enter-VsDevEnv | Out-Null
$env:TEMP = $Scratch
$env:TMP = $Scratch
Set-Location -LiteralPath $Scratch
$folder = 'source/material_pipeline/to_pbr'
& cl.exe /nologo /MP2 /O1 /EHsc /std:c++17 /W4 /WX /UNDEBUG /DWIN32_LEAN_AND_MEAN /DNOMINMAX /utf-8 tests/surface_pbr_v2_test.cpp "$folder/surface_converter.cpp" "$folder/surface_net.cpp" /Fe:surface_pbr_v2_test.exe
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& (Join-Path $Scratch 'surface_pbr_v2_test.exe') (Join-Path $Scratch 'files') $Weights
exit $LASTEXITCODE
'''


class SurfacePbrV2Tests(unittest.TestCase):
    def test_the_module_is_built_with_v2_patch(self):
        patches = json.loads((REPO / 'tools/ci/pins.json').read_text(encoding='utf-8'))['fixes']['patches']
        self.assertIn(PATCH_V2.relative_to(REPO).as_posix(), patches)
        self.assertEqual(patches[-1], PATCH_V2.relative_to(REPO).as_posix())

    @unittest.skipUnless(VS.is_dir(), 'the C++ build tools are not installed')
    def test_v2_converter_and_subregions(self):
        """Source PBR (Alf/ARC9), true BFT/MWB, POM height, emissive, styles, UV islands, and sub-region JSON rules."""
        patch_v1 = PATCH_V1.read_text(encoding='utf-8')
        scratch = REPO / 'out/tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=scratch) as folder:
            root = Path(folder)
            # Reconstruct v1 surface files, then apply v2 patch cleanly via git apply
            for path in V1_FILES:
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                (root / path).write_text('\n'.join(added(patch_v1, path)) + '\n', encoding='utf-8', newline='\n')
            codec = SKINNING / 'autopbr' / FOLDER / 'dds_codec.h'
            (root / FOLDER / 'dds_codec.h').write_text(text(codec), encoding='utf-8', newline='\n')
            include_args = []
            for p in [*V1_FILES, *V2_ONLY_FILES]:
                include_args += ['--include', p]
            subprocess.check_call(['git', 'init', '-q'], cwd=root)
            apply_res = subprocess.run(['git', 'apply', *include_args, str(PATCH_V2)], cwd=root, capture_output=True, text=True)
            self.assertEqual(apply_res.returncode, 0, apply_res.stdout + apply_res.stderr)

            weights = root / 'weights.dat'
            packed = WEIGHTS.with_name(WEIGHTS.name + '.xz')
            if packed.is_file() and packed.stat().st_size > 1024:
                import lzma
                weights.write_bytes(lzma.decompress(packed.read_bytes()))
            script = root / 'run.ps1'
            script.write_text(SCRIPT, encoding='utf-8')
            result = subprocess.run(
                ['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(script),
                 '-Repo', str(REPO), '-Scratch', folder, '-Weights', str(weights)],
                capture_output=True, text=True, timeout=240,
            )
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn('surface PBR v2: all checks passed', result.stdout)


if __name__ == '__main__':
    unittest.main()
