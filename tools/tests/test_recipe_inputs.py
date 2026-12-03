"""Reserved input ingestion and combination must publish only the exact authenticated snapshots."""
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest import mock
import inputs
import package_workshop as workshop
import recipe_inputs as recipes

REPO = Path(__file__).resolve().parents[2]
DOC, SIG = recipes.DOCUMENT, recipes.SIDECAR


class ReservedRecipes(unittest.TestCase):
    def setUp(self):
        self.cli = recipes.reader()
        if not self.cli:
            self.skipTest('target reader required')
        self.test_cli = self.cli.with_name('nlctl_test.exe')
        self.temp = tempfile.TemporaryDirectory(dir=REPO / 'out/tmp')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.packs = self.root / 'packages'
        self.doc = self.root / 'render-recipes.json'
        self.sig = Path(str(self.doc) + '.sig')
        self.good = (REPO / 'packages/fixes' / DOC).read_bytes()
        self.doc.write_bytes(self.good)
        self.fixture = REPO / 'loader/tests/keys/test-only.json'

    def ingest(self, *entries, cli=None):
        return inputs.import_files('fixes', [], list(entries), None, False, packages=self.packs, log=lambda _: None,
                                   nlctl=cli or self.test_cli)

    def sign(self, purpose='render-recipes'):
        subprocess.run([str(self.cli), 'sign', '--purpose', purpose, '--key', str(self.fixture), str(self.doc)],
                       capture_output=True, check=True)

    def test_private_key_stale_unknown_and_wrong_purpose_leave_index_and_members_intact(self):
        self.ingest((self.doc, DOC))
        index = self.packs / 'fixes/files.json'
        before = index.read_bytes()
        self.sig.write_bytes(self.fixture.read_bytes())
        with self.assertRaises(inputs.InputsError): self.ingest((self.sig, SIG))
        self.sig.unlink()
        self.sign('loader-update')
        with self.assertRaises(inputs.InputsError): self.ingest((self.sig, SIG))
        self.sign()
        with self.assertRaises(inputs.InputsError): self.ingest((self.sig, SIG), cli=self.cli)
        self.doc.write_bytes(self.good + b' ')
        with self.assertRaises(inputs.InputsError): self.ingest((self.doc, DOC), (self.sig, SIG))
        self.assertEqual(index.read_bytes(), before)
        self.assertFalse((self.packs / 'fixes' / SIG).exists())
        self.doc.write_bytes(self.good)
        self.ingest((self.sig, SIG))
        # Replacing just the document must also validate its retained indexed signature.
        self.doc.write_bytes(self.good + b'\n')
        with self.assertRaises(inputs.InputsError): self.ingest((self.doc, DOC))
        self.assertEqual((self.packs / 'fixes' / DOC).read_bytes(), self.good)

    def test_fully_checked_unsigned_document_and_captured_input_survive_source_replacement(self):
        for extra in ({'sequence': 0}, {'sets': [{'module':'a.dll','label':'x','patches':[]}]}, {'other': None}):
            self.doc.write_text(json.dumps(dict(json.loads(self.good), **extra)), encoding='utf-8')
            with self.assertRaises(inputs.InputsError): self.ingest((self.doc, DOC))
            self.assertFalse((self.packs / 'fixes' / DOC).exists())
        self.doc.write_bytes(self.good)
        self.sign()
        signature = self.sig.read_bytes()
        validate = recipes.validate
        def swap_after_validation(pair, cli):
            validate(pair, cli)
            self.sig.write_bytes(self.fixture.read_bytes())
        with mock.patch.object(recipes, 'validate', side_effect=swap_after_validation):
            self.ingest((self.doc, DOC), (self.sig, SIG))
        self.assertEqual((self.packs / 'fixes' / SIG).read_bytes(), signature)

    def test_combiner_enforces_reserved_names_even_for_prebuilt_parts_and_no_validate(self):
        def part(name, files):
            path = self.root / name
            content = {}
            for rel, data in files.items():
                target = path / rel
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
                content[rel] = {'size':len(data), 'sha256':hashlib.sha256(data).hexdigest()}
            (path / 'native/manifest.json').write_text(json.dumps({'schema':1,'id':name,'version':'1.0.0',
                 'kinds':['root-files'],'files':content}), encoding='utf-8')
            return path
        a = part('data', {recipes.PREFIX + DOC:self.good})
        b = part('detached', {recipes.PREFIX + SIG:self.fixture.read_bytes()})
        out = self.root / 'combined'
        with self.assertRaises(workshop.CombineError):
            workshop.combine([a,b], 'gmod-rtx-remix', '1.0.0', None, {}, out, None, validate=False)
        self.assertFalse(out.exists())
