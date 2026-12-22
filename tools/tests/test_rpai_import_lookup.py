"""Offline tests of how rpai finds a PMX's Model Hotloader import (hotloader.find_asset_id): by the source path the
Hotloader recorded, in the place it keeps that list now or kept it before 2026-11-16, else by the PMX's own bytes."""
import hashlib
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'skills' / 'mmd-remix-pbr' / 'tool'))
from rpai import hotloader  # noqa: E402

HOTLOADER = REPO / 'packages' / 'model-hotloader' / 'source' / 'mmdhl' / 'native' / 'assets.cpp'


class ImportLookupTests(unittest.TestCase):
    def setUp(self):
        scratch = REPO / 'out' / 'tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        temp = tempfile.TemporaryDirectory(dir=scratch, prefix='rpai-lookup-')
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.cache = self.root / 'game' / 'garrysmod' / 'data' / 'mmd_hotloader'
        self.pmx = self.root / 'models' / 'model.pmx'
        self.pmx.parent.mkdir(parents=True)
        self.pmx.write_bytes(b'PMX fixture')
        self.lists = self.root / 'sources'  # stands in for %LOCALAPPDATA%\ModelHotloader\sources
        override = patch.dict(os.environ, {'MMDHL_SOURCES_DIR': str(self.lists)})
        override.start()
        self.addCleanup(override.stop)

    def asset(self, asset_id, content=b'another model', age=0):
        folder = self.cache / 'assets' / asset_id
        folder.mkdir(parents=True)
        manifest = folder / 'manifest.json'
        manifest.write_text(json.dumps({'sourceHash': hashlib.sha256(content).hexdigest()}), encoding='utf-8')
        os.utime(manifest, (1_700_000_000 - age, 1_700_000_000 - age))

    def record(self, entries, path=None):
        """The list where Model Hotloader keeps it: a folder per install, named after its cache's path."""
        name = hashlib.sha256(str(self.cache).lower().encode('utf-8')).hexdigest()[:16]
        path = path or self.lists / name / 'characters.json'
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps({key: {'source': str(source), 'options': {}} for key, source in entries.items()}),
                        encoding='utf-8')

    def find(self):
        return hotloader.find_asset_id(self.root / 'game', self.pmx)

    def test_by_the_recorded_path(self):
        self.asset('a1'), self.asset('b2')
        self.record({'a1': self.root / 'models' / 'other.pmx', 'b2': str(self.pmx).upper().replace('\\', '/')})
        self.assertEqual(self.find(), 'b2')  # the case and the slashes of a path do not matter

    def test_by_the_list_of_a_model_hotloader_before_2026_11_16(self):
        self.asset('a1')
        self.record({'a1': self.pmx}, self.cache / 'sources.local.json')
        self.assertEqual(self.find(), 'a1')

    def test_by_content_when_no_list_names_the_file(self):
        self.asset('old', b'PMX fixture', age=60)
        self.asset('new', b'PMX fixture')
        self.asset('other')
        self.assertEqual(self.find(), 'new')  # no list at all: this stopped with FileNotFoundError before
        self.record({'other': self.root / 'models' / 'other.pmx', 'gone': self.pmx})  # 'gone' has no asset left
        self.assertEqual(self.find(), 'new')

    def test_an_import_that_does_not_exist_is_said(self):
        self.asset('other')
        with self.assertRaisesRegex(FileNotFoundError, 'no cached import of .*model.pmx'):
            self.find()

    def test_the_place_is_the_one_model_hotloader_uses(self):
        # sourceRegistryFolder and registryName in the package's own source: when they move, rpai must follow.
        source = HOTLOADER.read_text(encoding='utf-8')
        self.assertIn('return sourcesRoot()/wide(digest.substr(0,16));', source)
        self.assertIn('CharLowerBuffW(path.data()', source)
        self.assertIn('SourceRegistry::Characters?L"characters.json"', source)
        self.assertIn('return fileAccessStore().parent_path()/L"sources";', source)


if __name__ == '__main__':
    unittest.main()
