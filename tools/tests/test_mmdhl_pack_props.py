"""Unit tests of the content-pack skill's offline packer on a synthetic Model Hotloader cache written here (nothing
from a game): static props (mmdhl_pack.py --prop) and check_pack.py's rules for them and for a model's readmes."""
import hashlib
import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "skills" / "workshop-content-pack" / "scripts"))
import check_pack  # noqa: E402
import mmdhl_pack  # noqa: E402


def write(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as fh:
        fh.write(data)


def sha(data):
    return hashlib.sha256(data).hexdigest()


TERMS = {"file": "x.pmx", "embedded": {"name": "x"}, "readmes": [{"name": "ReadMe.txt", "text": "no redistribution",
         "folder": "model", "matched": True, "truncated": False, "encoding": "utf-8"}]}


def make_cache(root):
    """A cache with one character (manifest, model.bin, one texture) and one static prop bundle."""
    texture = b"\x89PNG fake texture"
    tex = sha(texture)
    write(os.path.join(root, "textures", tex + ".png"), texture)
    character = "c" * 64
    write(os.path.join(root, "assets", character, "manifest.json"),
          json.dumps({"textures": [{"base": tex, "sphere": "", "toon": ""}]}).encode())
    write(os.path.join(root, "assets", character, "model.bin"), b"PMX model")
    write(os.path.join(root, "library", character + ".json"), json.dumps({"spawn": {"scaleMultiplier": 1}}).encode())
    write(os.path.join(root, "terms", character + ".json"), json.dumps(TERMS).encode())
    bundle = b"GMLHOT1\0" + os.urandom(2048)
    prop = sha(bundle)
    write(os.path.join(root, "static", "assets", prop + ".gmdl"), bundle)
    write(os.path.join(root, "static", "library", prop + ".json"), json.dumps({"spawn": {"scale": 1.5}, "version": 1}).encode())
    write(os.path.join(root, "terms", prop + ".json"), json.dumps(TERMS).encode())
    return character, prop


def run_pack(root, character, out, *extra):
    description = os.path.join(root, "description.txt")
    with open(description, "w", encoding="utf-8") as fh:
        fh.write("A test pack.")
    stdout, stderr = io.StringIO(), io.StringIO()
    with redirect_stdout(stdout), redirect_stderr(stderr):
        code = mmdhl_pack.main([os.path.join(root, "cache"), character[:8], out, "Test (Model Hotloader + RTX PBR)",
                                "Character A", "SheepyLord", description] + list(extra))
    return code, stdout.getvalue(), stderr.getvalue()


@unittest.skipUnless(os.name == "nt", "mmdhl_pack.py packs with Windows' cabinet.dll")
class PackProps(unittest.TestCase):
    def setUp(self):
        scratch = REPO / "out" / "tmp"
        scratch.mkdir(parents=True, exist_ok=True)
        self.tmp = tempfile.TemporaryDirectory(dir=scratch, prefix="mmdhl-props-")
        self.root = self.tmp.name
        self.character, self.prop = make_cache(os.path.join(self.root, "cache"))
        self.out = os.path.join(self.root, "mmdhl_character_a")

    def tearDown(self):
        self.tmp.cleanup()

    def manifest(self):
        folder = os.path.join(self.out, "data_static", "mmdhl", "packages")
        (name,) = os.listdir(folder)
        with open(os.path.join(folder, name), encoding="utf-8") as fh:
            return json.load(fh)

    def test_prop_item_after_the_character(self):
        code, _, err = run_pack(self.root, self.character, self.out, "--prop", self.prop[:8] + "=Character A's Sword")
        self.assertEqual(code, 0, err)
        package = self.manifest()
        kinds = [i["kind"] for i in package["items"]]
        self.assertEqual(kinds, ["character", "static"])
        item = package["items"][1]
        bundle = "static/assets/%s.gmdl" % self.prop
        self.assertEqual(item["asset"], self.prop)
        self.assertEqual(item["name"], "Character A's Sword")
        self.assertEqual(item["files"], [bundle])
        self.assertEqual(item["settings"], {"spawn": {"scale": 1.5}})
        self.assertEqual(item["terms"]["readmes"][0]["text"], "no redistribution")
        self.assertEqual(package["files"][bundle]["sha256"], self.prop)
        self.assertTrue(os.path.isfile(os.path.join(self.out, "data_static", "mmdhl", "files", self.prop + ".dat")))
        # What check_pack.py reads is what workshop.lua accepts: no errors for either item.
        report = check_pack.Report()
        with redirect_stdout(io.StringIO()):
            for listed in package["items"]:
                check_pack.check_item(report, listed, package["files"])
        self.assertEqual(report.errors, 0)

    def test_damaged_bundle_refused(self):
        path = os.path.join(self.root, "cache", "static", "assets", self.prop + ".gmdl")
        with open(path, "ab") as fh:
            fh.write(b"tail")
        code, _, err = run_pack(self.root, self.character, self.out, "--prop", self.prop + "=Character A's Sword")
        self.assertEqual(code, 1)
        self.assertIn("does not match its id", err)
        self.assertFalse(os.path.exists(self.out))

    def test_tagged_prop_name_refused_before_reading(self):
        code, _, err = run_pack(self.root, self.character, self.out, "--prop", self.prop[:8] + "=Character A's Sword RTX")
        self.assertEqual(code, 1)
        self.assertIn("--prop", err)
        self.assertFalse(os.path.exists(self.out))

    def test_unknown_prop_refused(self):
        code, _, err = run_pack(self.root, self.character, self.out, "--prop", "deadbeef=Sword")
        self.assertEqual(code, 1)
        self.assertIn("matches 0 bundles", err)

    def test_a_character_alone_packs_as_before(self):
        code, _, err = run_pack(self.root, self.character, self.out, "--model-key", self.character[:8] + "=172")
        self.assertEqual(code, 0, err)
        (item,) = self.manifest()["items"]
        self.assertEqual((item["kind"], item["key"]), ("character", "172"))
        self.assertNotIn("static/", "".join(self.manifest()["files"]))


class CheckStaticItem(unittest.TestCase):
    def check(self, item, files):
        report = check_pack.Report()
        with redirect_stdout(io.StringIO()):
            check_pack.check_item(report, item, files)
        return report.errors

    def test_bundle_rule(self):
        asset = "a" * 64
        bundle = "static/assets/%s.gmdl" % asset
        good = {"kind": "static", "asset": asset, "name": "Character B's Gun", "files": [bundle], "terms": TERMS}
        files = {bundle: {"size": 10, "sha256": asset, "packed": 90}}
        self.assertEqual(self.check(good, files), 0)
        wrong_hash = {bundle: {"size": 10, "sha256": "b" * 64, "packed": 90}}
        self.assertEqual(self.check(good, wrong_hash), 1)
        extra = dict(good, files=[bundle, "textures/%s.png" % ("c" * 64)])
        self.assertGreaterEqual(self.check(extra, dict(files, **{"textures/%s.png" % ("c" * 64): {"size": 1, "sha256": "c" * 64, "packed": 81}})), 1)

    def test_a_readme_with_a_local_path_is_refused(self):
        # A model folder inside the pack's folder took the pack's own README.md as the model's readme
        # (2026-11-20): its local paths would travel to every player.
        asset = "a" * 64
        bundle = "static/assets/%s.gmdl" % asset
        files = {bundle: {"size": 10, "sha256": asset, "packed": 90}}
        notes = dict(TERMS, readmes=[{"name": "README.md", "text": "Built from X:\\packs\\work\\cache, see the folder.",
                                      "folder": "parent", "matched": True, "truncated": False, "encoding": "utf-8"}])
        item = {"kind": "static", "asset": asset, "name": "Character B's Gun", "files": [bundle], "terms": notes}
        self.assertEqual(self.check(item, files), 1)
        # A comment naming a path is a warning; a web address is neither.
        comment = dict(TERMS, embedded={"name": "x", "comment": "exported from X:\\models\\x.blend, see https://example.com"})
        self.assertEqual(self.check(dict(item, terms=comment), files), 0)


if __name__ == "__main__":
    unittest.main()
