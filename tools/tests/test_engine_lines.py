"""Verify the twenty-first fixes patch, its complete GPL files and its offline regressions."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

from test_fixes_native_inputs import LICENSES, REPO, VS, run_regression

FOLDER = LICENSES / "engine-lines"
PATCH = FOLDER / "engine-lines.patch"
PREVIOUS = "69a0c30e59c7a63c74e427d931b6d8ccff17e6bc"


def blob_id(data):
    return hashlib.sha1(b"blob " + str(len(data)).encode("ascii") + b"\0" + data).hexdigest()


class EngineLinesTests(unittest.TestCase):
    def test_patch_order_and_recorded_identities(self):
        pins = json.loads((REPO / "tools/ci/pins.json").read_bytes())["fixes"]
        self.assertEqual(Path(pins["patches"][19]).stem, "bind-pins")
        self.assertEqual(pins["patches"][20], PATCH.relative_to(REPO).as_posix())
        readme = (FOLDER / "README.md").read_text(encoding="utf-8")
        self.assertIn(PREVIOUS, readme)
        if pins["patches"][-1] == pins["patches"][20]:
            for oid in pins["patched_tree"].values():
                self.assertIn(oid, readme)

    def test_complete_files_are_the_two_sides_of_one_patch(self):
        patch = PATCH.read_bytes()
        self.assertNotIn(b"\r", patch)
        blocks = re.findall(rb"^diff --git a/(\S+) b/\1\n(?:new file mode \d+\n)?"
                            rb"index ([a-f0-9]{40})\.\.([a-f0-9]{40})", patch, re.M)
        self.assertEqual(len(blocks), patch.count(b"diff --git "))
        copies = {p.relative_to(FOLDER).as_posix() for p in FOLDER.rglob("*")
                  if p.is_file() and p != PATCH and p.suffix != ".md"}
        self.assertEqual(copies, {name.decode() for name, _, _ in blocks})
        self.assertIn("premake5.lua", copies)
        scratch = REPO / "out/tmp"
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="engine-lines-", dir=scratch) as tmp:
            root = Path(tmp)
            subprocess.run(["git", "init", "--quiet", root], check=True)
            subprocess.run(["git", "-C", root, "config", "core.autocrlf", "false"], check=True)
            for name, _, after in blocks:
                rel = name.decode()
                data = (FOLDER / rel).read_bytes()
                self.assertEqual(blob_id(data), after.decode(), rel)
                (root / rel).parent.mkdir(parents=True, exist_ok=True)
                (root / rel).write_bytes(data)
            subprocess.run(["git", "-C", root, "apply", "--reverse", "--whitespace=nowarn", PATCH], check=True)
            for name, before, _ in blocks:
                path = root / name.decode()
                self.assertEqual(blob_id(path.read_bytes()) if path.exists() else "0" * 40, before.decode(), name)

    def test_name_option_only_selects_the_client_name(self):
        premake = (FOLDER / "premake5.lua").read_text(encoding="utf-8")
        self.assertIn('_OPTIONS["classic-fixes"] and "RTXFixesBinaryMain" or "RTXFixesBinary"', premake)
        self.assertIn("CreateWorkspace({name = fixesName", premake)
        self.assertIn("IncludeSDKTier2()", premake)
        self.assertNotIn("IncludeSDKTier3()", premake)
        self.assertNotRegex(premake, r"defines\s*\(?.*classic")

    @unittest.skipUnless(os.environ.get("NL_FIXES_BUILT"), "fresh module build directory was not supplied")
    def test_linked_names_engine_guards_and_provenance(self):
        root = Path(os.environ["NL_FIXES_BUILT"])
        records = json.loads((root / "provenance-modules.json").read_bytes())["binaries"]
        pins = json.loads((REPO / "tools/ci/pins.json").read_bytes())
        for module, line, cvar, helper in (
                ("RTXFixesBinary", "x86-64", "VEngineCvar007", "garrysmod_common"),
                ("RTXFixesBinaryMain", "classic", "VEngineCvar004", "garrysmod_common_classic")):
            with self.subTest(line=line):
                path = f"modules/gmcl_{module}_win64.dll"
                image = (root / "fixes" / path).read_bytes()
                record = records[hashlib.sha256(image).hexdigest()]
                self.assertEqual((record["engine_line"], record["part"], record["path"]), (line, "fixes", path))
                self.assertEqual(record["garrysmod_common"], pins[helper])
                self.assertEqual(record["commit"], pins["fixes"]["base"])
                self.assertEqual(record["patches"].split(", "), pins["fixes"]["patches"])
                checked = dict(item.split(" ", 1) for item in record["patched_native_tree"].split(", "))
                self.assertEqual(checked, pins["fixes"]["patched_tree"])
                self.assertIn(f"RTXFixesBinary: engine line mismatch ({cvar}, VMaterialSystem080)".encode() + b"\0",
                              image)
                self.assertIn(b"gmod13_open\0", image)
                self.assertIn(b"gmod13_close\0", image)
                definitions = pins[helper].get("import_libraries", {})
                self.assertEqual(set(record["import_libraries"]), set(definitions))
                for name, spec in definitions.items():
                    self.assertEqual(record["import_libraries"][name]["definition_sha256"], spec["sha256"])
                    self.assertRegex(record["import_libraries"][name]["library_sha256"], r"^[0-9a-f]{64}$")
                for tool in ("premake_sha256", "vc_tools", "windows_sdk"):
                    self.assertTrue(record["toolchain"][tool])

    @unittest.skipUnless(os.name == "nt" and VS.is_dir() and os.environ.get("NL_FIXES_BUILT"),
                         "MSVC x64 and fresh module build outputs are required")
    def test_linked_module_open_with_replaced_material_slot(self):
        modules = Path(os.environ["NL_FIXES_BUILT"]) / "fixes/modules"
        scratch = REPO / "out/tmp"
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="fixes-open-", dir=scratch) as directory:
            host = Path(directory)
            build = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                                    str(Path(__file__).with_name("build_fixes_open_fixture.ps1")),
                                    str(FOLDER / "tests/open_fixture"), str(host)],
                                   capture_output=True, text=True, timeout=180)
            self.assertEqual(build.returncode, 0, build.stdout + build.stderr)
            for module, cvar, other, size in (
                    ("RTXFixesBinary", "VEngineCvar007", "VEngineCvar004", 151),
                    ("RTXFixesBinaryMain", "VEngineCvar004", "VEngineCvar007", 147)):
                name = f"gmcl_{module}_win64.dll"
                shutil.copyfile(modules / name, host / name)
                for mode, registered, length, accept in (
                        ("stock", cvar, size, True), ("foreign", cvar, size, True), ("private", cvar, size, True),
                        ("data", cvar, size, False), ("copied", cvar, size, False),
                        ("foreign", other, size, False), ("foreign", cvar, size + 1, False),
                        ("foreign", cvar, size - 1, False)):
                    with self.subTest(module=module, mode=mode, registered=registered, length=length):
                        run = subprocess.run([str(host / "host.exe"), name, registered, str(length), mode],
                                             cwd=host, capture_output=True, text=True, timeout=15)
                        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                        expected = "ACCEPT" if accept else f"ERROR RTXFixesBinary: engine line mismatch ({cvar}, VMaterialSystem080)"
                        self.assertEqual(run.stdout.strip(), expected)

    @unittest.skipUnless(os.name == "nt" and VS.is_dir(), "MSVC x64 Build Tools unavailable")
    def test_standalone_regressions(self):
        sources = sorted((FOLDER / "tests").glob("*.cpp"))
        self.assertTrue(sources, "the engine-line port must carry its SDK-free regression")
        for source in sources:
            with self.subTest(source=source.name):
                result = run_regression(source)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
