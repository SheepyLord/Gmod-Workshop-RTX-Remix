"""Tests for tools/av_check.py: how it reads Defender's scanner and its detections, without Defender."""
import contextlib
import datetime as dt
import io
import os
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import av_check  # noqa: E402

CLEAN = 'Scan starting...\nScan finished.\nScanning C:\\x\\wsock32.dll found no threats.\n'
DETECTED = '''Scan starting...
Scan finished.
Scanning C:\\x\\wsock32.dll found 1 threats.

<===========================LIST OF DETECTED THREATS==========================>
----------------------------- Threat information ------------------------------
Threat                  : Trojan:Win32/Tecabans.ST!cl
Resources               : 1 total
    file                : C:\\x\\wsock32.dll
-------------------------------------------------------------------------------
'''


class ParseScanTests(unittest.TestCase):
    def test_a_clean_scan(self):
        result = av_check.parse_scan(CLEAN, 0)
        self.assertTrue(result['clean'])
        self.assertEqual(result['threats'], [])

    def test_a_detection_names_the_threat(self):
        result = av_check.parse_scan(DETECTED, 2)
        self.assertFalse(result['clean'])
        self.assertEqual(result['threats'], ['Trojan:Win32/Tecabans.ST!cl'])

    def test_anything_else_is_not_clean(self):
        self.assertFalse(av_check.parse_scan('CmdTool: Failed with hr = 0x80508023.', 2)['clean'])
        self.assertFalse(av_check.parse_scan('Scan starting...\n', 0)['clean'])  # never finished
        self.assertFalse(av_check.parse_scan(CLEAN, 2)['clean'])  # the exit code disagrees


class DetectionTests(unittest.TestCase):
    since = dt.datetime(2026, 12, 3, 12, 0, tzinfo=dt.timezone.utc)

    @staticmethod
    def ms(when):
        return '/Date(%d)/' % int(when.timestamp() * 1000)

    def test_a_detection_of_a_checked_file_since_the_start(self):
        later = self.since + dt.timedelta(minutes=3)
        records = [{'ThreatID': 2147945033, 'InitialDetectionTime': self.ms(later),
                    'Resources': ['file:_K:\\av\\00\\gmod-native-loader-1.0.5-wsock32.dll']}]
        found = av_check.matching_detections(records, self.since, ['gmod-native-loader-1.0.5-wsock32.dll'])
        self.assertEqual(len(found), 1)
        self.assertEqual(found[0]['threat_id'], 2147945033)

    def test_older_detections_and_other_files_are_left_out(self):
        earlier = self.since - dt.timedelta(hours=8)
        later = self.since + dt.timedelta(minutes=1)
        records = [
            {'ThreatID': 1, 'InitialDetectionTime': self.ms(earlier), 'Resources': ['file:_C:\\x\\wsock32.dll']},
            {'ThreatID': 2, 'InitialDetectionTime': self.ms(later), 'Resources': ['file:_C:\\x\\other.zip']},
        ]
        self.assertEqual(av_check.matching_detections(records, self.since, ['wsock32.dll']), [])

    def test_one_record_alone_and_iso_times_are_read(self):
        record = {'ThreatID': 3, 'InitialDetectionTime': (self.since + dt.timedelta(seconds=5)).isoformat(),
                  'Resources': 'containerfile:_C:\\d\\gmod-native-loader-1.0.5+abc.zip'}
        self.assertEqual(len(av_check.matching_detections(record, self.since, ['GMOD-NATIVE-LOADER-1.0.5+ABC.ZIP'])), 1)



class ArchiveTests(unittest.TestCase):
    """A .zip or .gma is scanned unpacked too (the user, 2026-12-14): the unpacking, and the folder scan's reading."""

    def setUp(self):
        scratch = Path(__file__).resolve().parents[2] / 'out' / 'tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        holder = tempfile.TemporaryDirectory(dir=scratch)
        self.addCleanup(holder.cleanup)
        self.path = Path(holder.name)

    def test_a_folder_scan_names_the_files_it_found(self):
        output = DETECTED.replace('Scanning C:\\x\\wsock32.dll', 'Scanning C:\\x\\tree')
        result = av_check.parse_tree_scan(output, 2)
        self.assertFalse(result['clean'])
        self.assertEqual(result['files'], ['C:\\x\\wsock32.dll'])
        clean = av_check.parse_tree_scan('Scan starting...\nScan finished.\nScanning C:\\x\\tree found no threats.\n', 0)
        self.assertTrue(clean['clean'])
        self.assertEqual(clean['files'], [])

    def test_a_zip_unpacks_as_a_player_unzips_it(self):
        bundle = self.path / 'bundle.zip'
        with zipfile.ZipFile(bundle, 'w') as z:
            z.writestr('bin/win64/winmm.dll', b'MZ winmm')
            z.writestr('native-loader/config.json', b'{}')
            z.writestr('empty/', b'')
        written = av_check.unpack(bundle, self.path / 'out')
        self.assertEqual(sorted(p.relative_to(self.path / 'out').as_posix() for p in written),
                         ['bin/win64/winmm.dll', 'native-loader/config.json'])
        self.assertEqual((self.path / 'out/bin/win64/winmm.dll').read_bytes(), b'MZ winmm')

    def test_a_zip_with_an_unsafe_name_is_refused(self):
        for name in ('../evil.dll', '/abs.dll', 'C:/x.dll', 'a//b.dll', 'a/./b.dll'):
            with self.subTest(name=name):
                bundle = self.path / 'unsafe.zip'
                with zipfile.ZipFile(bundle, 'w') as z:
                    z.writestr(name, b'MZ')
                target = self.path / ('out-' + str(abs(hash(name))))
                with self.assertRaises(ValueError):
                    av_check.unpack(bundle, target)
                self.assertFalse((self.path / 'evil.dll').exists())

    def test_a_gma_unpacks_as_the_deployment_reads_it(self):
        folder = self.path / 'addon'
        (folder / 'lua' / 'autorun').mkdir(parents=True)
        (folder / 'lua' / 'autorun' / 'x.lua').write_text('print(1)', encoding='utf-8')
        (folder / 'native').mkdir()
        (folder / 'native' / 'manifest.json').write_text('{}', encoding='utf-8')
        gma = self.path / 'package.gma'
        tool = Path(av_check.REPO) / 'tools' / 'gmapack' / 'gmapack.py'
        made = subprocess.run([sys.executable, '-I', str(tool), 'create', '--folder', str(folder), '--out', str(gma),
                               '--title', 'test', '--quiet'], capture_output=True, text=True)
        self.assertEqual(made.returncode, 0, made.stdout + made.stderr)
        written = av_check.unpack(gma, self.path / 'unpacked')
        self.assertEqual(sorted(p.relative_to(self.path / 'unpacked').as_posix() for p in written),
                         ['addon.json', 'lua/autorun/x.lua', 'native/manifest.json'])  # gmapack writes the header back
        broken = self.path / 'broken.gma'
        broken.write_bytes(b'not a gma at all')
        with self.assertRaises(ValueError):
            av_check.unpack(broken, self.path / 'broken')


class PathTests(unittest.TestCase):
    def test_a_relative_path_is_scanned_by_its_full_path(self):
        """Defender's service resolves a path in its own folder: a relative one was never found (hr 0x80508023)."""
        scratch = av_check.REPO / 'out' / 'tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=scratch) as directory:
            root = Path(directory).resolve()
            (root / 'sub').mkdir()
            (root / 'sub' / 'module.dll').write_bytes(b'not a module')
            scanned = []

            def fake_scan(mpcmdrun, file):
                scanned.append(file)
                return {'clean': True, 'threats': [], 'exit': 0, 'detail': []}

            before = os.getcwd()
            os.chdir(root)
            try:
                with mock.patch.object(av_check, 'scanner', return_value=Path('MpCmdRun.exe')), \
                        mock.patch.object(av_check, 'scan', side_effect=fake_scan), \
                        mock.patch.object(av_check, 'detections', return_value=[]), \
                        contextlib.redirect_stdout(io.StringIO()):
                    code = av_check.main([str(Path('sub') / 'module.dll')])
            finally:
                os.chdir(before)
            self.assertEqual(code, 0)
            self.assertEqual(scanned, [root / 'sub' / 'module.dll'])


if __name__ == '__main__':
    unittest.main()
