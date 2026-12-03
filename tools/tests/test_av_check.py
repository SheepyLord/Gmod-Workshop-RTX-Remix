"""Tests for tools/av_check.py: how it reads Defender's scanner and its detections, without Defender."""
import datetime as dt
import sys
import unittest
from pathlib import Path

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


if __name__ == '__main__':
    unittest.main()
