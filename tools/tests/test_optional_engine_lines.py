"""ADR 0319. Corresponding source, linked guards, provenance and PE imports for Water and RTXDebug."""
import ctypes
import hashlib
import json
import importlib.util
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

from test_engine_lines import blob_id
from test_fixes_native_inputs import LICENSES, REPO, VS, run_regression

sys.path.insert(0, str(REPO / "tools/ci"))
sys.path.insert(0, str(REPO / "tools/qa"))
import classic_exports
from hook_signature_audit import Image, audit, findings, game_bins

WATER = LICENSES / "rtxwater/engine-lines"
DEBUG = REPO / "packages/fixes/licenses/rtxdebug/engine-lines"
PINS = json.loads((REPO / "tools/ci/pins.json").read_bytes())
MODULES = [(name, name + suffix, line, version, slots)
           for name in ("rtxwater", "rtxdebug")
           for suffix, line, version, slots in (("", "x86-64", "VEngineCvar007", 151),
                                                 ("Main", "classic", "VEngineCvar004", 147))]
BUILT = os.environ.get("NL_FIXES_BUILT")
GAMES = os.environ.get("NL_ENGINE_GAME_PATHS")


def imports(path):
    """Named AMD64 imports, including delay descriptors. Reject unreviewed ordinal imports."""
    image = Image(path)
    data = image.data
    directories = struct.unpack_from("<I", data, 0x3c)[0] + 24 + 112

    def cstring(rva):
        off = image.offset(rva)
        return data[off:data.index(b"\0", off)].decode("ascii")

    result = {}
    for index, fields in ((1, 5), (13, 8)):
        rva, size = struct.unpack_from("<II", data, directories + index * 8)
        if not rva:
            continue
        for at in range(0, size, fields * 4):
            values = struct.unpack("<" + "I" * fields, image.section_bytes(rva + at, fields * 4))
            if not any(values):
                break
            if index == 1:
                lookup, _, _, provider, iat = values
                lookup = lookup or iat
            else:
                if values[0] != 1:
                    raise ValueError("unsupported delay-import descriptor")
                provider, lookup = values[1], values[4]
            names = result.setdefault(cstring(provider).lower(), set())
            while True:
                thunk, = struct.unpack("<Q", image.section_bytes(lookup, 8))
                if not thunk:
                    break
                if thunk >> 63:
                    raise ValueError("unexpected ordinal import")
                names.add(cstring(thunk + 2))
                lookup += 8
    return result


class OptionalEngineLines(unittest.TestCase):
    def test_patches_match_complete_files_and_before_images(self):
        # The engine-lines patches by their folder: others apply after them, RTX Water's fine-detail patch (GitHub issue
        # 32) and the debug module's lua-safety (ADR 0454; test_lua_safety.py checks it) the first.
        water_pin, debug_pin = (next(p for p in patches if "/engine-lines/" in p)
                                for patches in (PINS["fixes"]["rtxwater_patches"], PINS["rtxdebug"]["patches"]))
        for module, folder, pin in (("rtxwater", WATER, water_pin), ("rtxdebug", DEBUG, debug_pin)):
            patch = REPO / pin
            self.assertEqual(patch.parent, folder)
            data = patch.read_bytes()
            self.assertNotIn(b"\r", data)
            entries = re.findall(rb"^diff --git a/(\S+) b/\1\n(?:new file mode \d+\n)?"
                                 rb"index ([0-9a-f]{40})\.\.([0-9a-f]{40})", data, re.M)
            self.assertEqual(len(entries), data.count(b"diff --git "))
            complete = {p.relative_to(folder).as_posix() for p in folder.rglob("*")
                        if p.suffix in (".cpp", ".h", ".lua", ".bat") or (p.name == "README.md" and "source" in p.relative_to(folder).parts)}
            self.assertEqual(complete, {name.decode() for name, _, _ in entries})
            scratch = REPO / "out/tmp"
            scratch.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(prefix=module, dir=scratch) as tmp:
                subprocess.run(["git", "init", "--quiet", tmp], check=True)
                for name, _, after in entries:
                    rel = name.decode()
                    image = (folder / rel).read_bytes()
                    self.assertEqual(blob_id(image), after.decode(), rel)
                    copy = Path(tmp) / rel
                    copy.parent.mkdir(parents=True, exist_ok=True)
                    copy.write_bytes(image)
                subprocess.run(["git", "-C", tmp, "-c", "core.autocrlf=false", "apply", "--reverse",
                                "--whitespace=nowarn", patch], check=True)
                for name, before, _ in entries:
                    path = Path(tmp) / name.decode()
                    self.assertEqual(blob_id(path.read_bytes()) if path.exists() else "0" * 40, before.decode())
                    if module == "rtxdebug" and path.exists():
                        self.assertEqual(path.read_bytes(), (DEBUG.parent / "checkout" / name.decode()).read_bytes())

    def test_indexed_artifacts_have_matching_provenance(self):
        # The original two binaries also have corresponding source. Once either
        # Main artifact is indexed, the four must all match the reviewed delivery.
        # The packager requires both variants for each enabled family.
        index = json.loads((REPO / "packages/fixes/files.json").read_bytes())["files"]
        dual = any(f"modules/gmcl_{name}Main_win64.dll" in index for name in ("rtxwater", "rtxdebug"))
        for family, name, line, _, _ in MODULES:
            rel = f"modules/gmcl_{name}_win64.dll"
            if not dual and line == "classic":
                self.assertNotIn(rel, index)
                continue
            builds = json.loads(((WATER if family == "rtxwater" else DEBUG) / "builds.json").read_bytes())
            expected = builds["delivery"][line] if dual else builds["previous_packaged"]
            with self.subTest(module=name):
                self.assertIn(rel, index)
                self.assertEqual((index[rel]["size"], index[rel]["sha256"]), (expected["size"], expected["sha256"]))

    @unittest.skipUnless(BUILT, "set NL_FIXES_BUILT to a module builder output")
    def test_binaries_match_the_recorded_build_inputs(self):
        root = Path(BUILT)
        records = json.loads((root / "provenance-modules.json").read_bytes())["binaries"]
        for family, name, line, version, _ in MODULES:
            with self.subTest(module=name):
                rel = f"modules/gmcl_{name}_win64.dll"
                data = (root / "fixes" / rel).read_bytes()
                record = records[hashlib.sha256(data).hexdigest()]
                self.assertEqual((record["path"], record["part"], record["engine_line"]), (rel, "fixes", line))
                target = PINS["optional_module_lines"][line]
                self.assertEqual(record["sdk_pin"], target["sdk_pin"])
                self.assertEqual("gmcl_" + name, target[family])
                helper = PINS[target["sdk_pin"]]
                self.assertEqual(record["garrysmod_common"], helper)
                self.assertEqual(record["open_check_tree"], PINS["fixes"]["rtxwater_tree"])
                self.assertEqual(record["fixes_tree"], PINS["fixes"]["patched_tree"])
                self.assertEqual(record["fixes_base"], PINS["fixes"]["base"])
                self.assertEqual(record["open_check_patches"], PINS["fixes"]["rtxwater_patches"])
                pin = PINS["fixes"] if family == "rtxwater" else PINS["rtxdebug"]
                commit, patches, tree = (("rtxwater_commit", "rtxwater_patches", "rtxwater_tree")
                                         if family == "rtxwater" else ("commit", "patches", "patched_tree"))
                self.assertEqual(record["commit"], pin[commit])
                self.assertEqual(record["patches"].split(", "), pin[patches])
                self.assertEqual(dict(pair.split(" ", 1) for pair in record["patched_native_tree"].split(", ")),
                                 pin[tree])
                definitions = helper.get("import_libraries", {})
                self.assertEqual(set(record["import_libraries"]), set(definitions))
                for dll, spec in definitions.items():
                    libs = record["import_libraries"][dll]
                    self.assertEqual(libs["definition_sha256"], spec["sha256"])
                    self.assertRegex(libs["library_sha256"], r"^[a-f0-9]{64}$")
                self.assertTrue(all(record["toolchain"][key] for key in ("vc_tools", "windows_sdk", "premake_sha256")))
                self.assertEqual(record["configuration"], "Release")
                self.assertIn(version.encode() + b"\0", data)

    @unittest.skipUnless(BUILT and os.name == "nt" and VS.is_dir(), "fresh modules and MSVC x64 required")
    def test_real_module_open_on_synthetic_engines(self):
        scratch = REPO / "out/tmp"
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix="optional-open-", dir=scratch) as tmp:
            fixture = Path(tmp)
            subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                            str(Path(__file__).with_name("build_fixes_open_fixture.ps1")),
                            str(LICENSES / "engine-lines/tests/open_fixture"), tmp, "-OptionalModules"],
                           check=True, capture_output=True, timeout=180)
            for family, name, _, version, count in MODULES:
                dll = f"gmcl_{name}_win64.dll"
                shutil.copyfile(Path(BUILT) / "fixes/modules" / dll, fixture / dll)
                other, other_count = ("VEngineCvar007", 151) if count == 147 else ("VEngineCvar004", 147)
                for cvar, length, mode, accept in (
                        (version, count, "stock", True), (version, count, "external", True),
                        (other, other_count, "stock", False), (other, count, "stock", False),
                        ("unregistered", count, "stock", False), (version, count + 1, "stock", False),
                        (version, count - 1, "stock", False), (version, count, "copied", False),
                        (version, count, "data", False)):
                    with self.subTest(module=name, cvar=cvar, length=length, mode=mode):
                        run = subprocess.run([str(fixture / "host.exe"), dll, cvar, str(length), mode,
                                              family.removeprefix("rtx")], cwd=tmp, capture_output=True,
                                             text=True, timeout=15)
                        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                        if accept:
                            self.assertEqual(run.stdout.strip(), "ACCEPT")
                        else:
                            self.assertTrue(run.stdout.startswith(family + ": engine line mismatch"), run.stdout)

    @unittest.skipUnless(os.name == "nt" and VS.is_dir(), "MSVC x64 required")
    def test_water_queue_surface_limits_and_matrix(self):
        run = run_regression(WATER / "source/rtx_water/test/review_test.cpp")
        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
        self.assertIn("PASS Water surface, queue and matrix", run.stdout)

    def test_test_host_licence_and_build_guidance(self):
        self.assertFalse((REPO / "tools/tests/optional_open_host.cpp").exists())
        fixture = LICENSES / "engine-lines/tests/open_fixture"
        for p in fixture.iterdir():
            if p.suffix in (".cpp", ".h", ".asm"):
                self.assertIn("SPDX-License-Identifier: GPL-2.0-only", p.read_text().splitlines()[0])
        script = (REPO / "tools/tests/build_fixes_open_fixture.ps1").read_text()
        self.assertIn("Join-Path $sourceDir 'host.cpp'", script)
        self.assertNotIn("optional_open_host.cpp", script)
        water = (WATER / "source/rtx_water/rtxwater.cpp").read_text()
        self.assertNotIn("wave::Sim g_sim;", water)
        opened = water.split("GMOD_MODULE_OPEN()", 1)[1]
        self.assertLess(opened.index("VerifiedMaterials"), opened.index("make_unique<wave::Sim>"))
        note = (WATER / "source/rtx_water/premake_project.lua").read_text()
        self.assertNotIn("builds the same DLL without", note)
        self.assertIn("build_modules.ps1", note)
        self.assertIn("pending", (DEBUG / "README.md").read_text(encoding="utf-8"))
        self.assertNotRegex((REPO / "tools/package_fixes.py.md").read_text(encoding="utf-8"), r"(?i)\b[A-Z]:[\\/]")
        if os.name == "nt":
            run = subprocess.run([str(WATER / "source/rtx_water/build.bat")], capture_output=True, text=True)
            self.assertEqual(run.returncode, 2)
            self.assertIn("build_modules.ps1 -Only rtxwater,rtxwater-classic", run.stdout)

    @unittest.skipUnless(BUILT and os.name == "nt" and VS.is_dir(), "fresh modules and MSVC x64 required")
    def test_linked_callbacks_session_lifecycle_and_retirement(self):
        with tempfile.TemporaryDirectory(prefix="optional-life-", dir=REPO / "out/tmp") as tmp:
            root = Path(tmp)
            build = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                                    str(Path(__file__).with_name("build_fixes_open_fixture.ps1")),
                                    str(LICENSES / "engine-lines/tests/open_fixture"), tmp, "-OptionalModules"],
                                   capture_output=True, text=True, timeout=180)
            self.assertEqual(build.returncode, 0, build.stdout + build.stderr)
            for suffix, version, count in (("", "VEngineCvar007", 151), ("Main", "VEngineCvar004", 147)):
                fixture = root / version
                bins, gamebins, luas = (fixture / path for path in ("bin/win64", "garrysmod/bin/win64", "garrysmod/lua/bin"))
                for folder in (bins, gamebins, luas):
                    folder.mkdir(parents=True)
                shutil.copyfile(root / "host.exe", fixture / "host.exe")
                for provider in ("tier0", "vstdlib", "materialsystem", "engine", "d3d9", "lua_shared"):
                    folder = gamebins if provider == "lua_shared" and suffix else bins
                    shutil.copyfile(root / "materialsystem.dll", folder / (provider + ".dll"))
                shutil.copyfile(root / "materialsystem.dll", luas / f"gmcl_RTXFixesBinary{suffix}_win64.dll")
                for family, cases in (("debug", ("flag", "neighbor", "restore", "privacy", "owner", "lifetime")),
                                      ("water", ("repeat", "surface", "cleanup"))):
                    name = f"gmcl_rtx{family}{suffix}_win64.dll"
                    shutil.copyfile(Path(BUILT) / "fixes/modules" / name, luas / name)
                    for case in cases:
                        with self.subTest(module=name, case=case):
                            run = subprocess.run([str(fixture / "host.exe"), name, version, str(count), case, family],
                                                 cwd=fixture, capture_output=True, text=True, timeout=20)
                            if case == "neighbor":
                                self.assertEqual(run.returncode, 47)
                                self.assertIn("native FindParm result", run.stderr)
                            else:
                                self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                                self.assertIn("PASS linked behavior", run.stdout)

    @unittest.skipUnless(GAMES, "set NL_ENGINE_GAME_PATHS to the read-only game roots")
    def test_matrix_producer_and_translation(self):
        paths = json.loads(Path(GAMES).read_text(encoding="utf-8-sig"))
        for label in ("X", "P", "D", *(["X_current"] if "X_current" in paths else [])):
            with self.subTest(game=label):
                image = Image(next(p/"client.dll" for p in game_bins(Path(paths[label])) if (p/"client.dll").is_file()))
                def method(name):
                    functions = []
                    for string in image.search(re.compile(b"\\0"+name.encode()+b"\\0"), False):
                        pointer = struct.pack("<Q", image.base + string + 1)
                        for record in image.search(re.compile(re.escape(pointer)), False):
                            address, = struct.unpack("<Q", image.section_bytes(record + 16, 8))
                            rva = address - image.base
                            if image.section_bytes(rva, 1, executable=True):
                                functions.append(rva)
                    self.assertEqual(len(functions), 1, name)
                    return functions[0]
                entry = method("GetTransposed")
                code = image.section_bytes(entry, 192, executable=True)
                marker = bytes.fromhex("41 b8 1d 00 00 00 e8")  # pass Matrix tag 29 to the userdata producer
                disp = code.index(marker) + len(marker)
                producer = entry + disp + 4 + struct.unpack_from("<i", code, disp)[0]
                code = image.section_bytes(producer, 112, executable=True)
                self.assertIn(bytes.fromhex("ba 50 00 00 00"), code)  # 80-byte userdata
                self.assertIn(bytes.fromhex("ff 90 88 00 00 00"), code)  # NewUserdata
                self.assertIn(bytes.fromhex("4c 8d 48 10"), code)  # payload at wrapper + 16
                for off in (16, 32, 48):
                    self.assertIn(bytes.fromhex("41 0f 11") + bytes([0x41 if off == 32 else 0x49, off]), code)
                self.assertIn(bytes.fromhex("4c 89 08 40 88 78 08"), code)  # pointer at 0, tag at 8
                # These are the actual entity methods used by cl_bodies.lua. Both call
                # a small matrix-push wrapper which in turn reaches this same producer.
                bone_at, world_at, wrapper_at = {
                    "X": (407, 208, 40), "X_current": (426, 241, 40),
                    "P": (386, 193, 29), "D": (407, 213, 29),
                }[label]
                def relative_target(site):
                    insn = image.section_bytes(site, 5, executable=True)
                    self.assertIn(insn[0], (0xe8, 0xe9))
                    return site + 5 + struct.unpack_from("<i", insn, 1)[0]
                wrappers = [relative_target(method(name) + offset) for name, offset in
                            (("GetBoneMatrix", bone_at), ("GetWorldTransformMatrix", world_at))]
                self.assertEqual(wrappers[0], wrappers[1])
                self.assertEqual(relative_target(wrappers[0] + wrapper_at), producer)
                translation = image.section_bytes(method("GetTranslation"), 160, executable=True)
                accessors = []
                getter = method("GetTranslation")
                for i in range(76):
                    if translation[i] != 0xe8:
                        continue
                    target = getter + i + 5 + struct.unpack_from("<i", translation, i + 1)[0]
                    accessor = image.section_bytes(target, 160, executable=True)
                    if bytes.fromhex("ff 90 d8 00 00 00") in accessor:
                        accessors.append(accessor)
                self.assertEqual(len(accessors), 1)
                self.assertIn(bytes.fromhex("48 8b 08 48 85 c9"), accessors[0])
                self.assertIn(bytes.fromhex("0f b6 40 08"), accessors[0])
                for tail in ("50 2c", "48 1c", "40 0c"):
                    self.assertIn(bytes.fromhex("f3 0f 10 " + tail), translation)
                self.assertIn(bytes.fromhex("48 8d 0c 88 f3 0f 11 4c 8b ec"),
                              image.section_bytes(method("SetField"), 256, executable=True))

    @unittest.skipUnless(os.name == "nt", "Windows window enumeration ABI required")
    def test_client_layouts_through_window_enumeration(self):
        scratch = REPO / "out/tmp"
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=scratch) as tmp:
            # Import the shipped bytes from scratch so an ordinary Python run puts
            # any bytecode cache outside the corresponding-source checkout.
            tool = Path(tmp) / "rtxdebug_client.py"
            shutil.copyfile(DEBUG.parent / "checkout/tools/rtxdebug_client.py", tool)
            spec = importlib.util.spec_from_file_location("optional_debug_client", tool)
            client = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(client)
            x, classic = Path(tmp)/"x", Path(tmp)/"classic"
            for root in (x, classic):
                (root/"garrysmod").mkdir(parents=True)
            images = {21: x/"bin/win64/gmod.exe", 22: classic/"gmod_win64.exe",
                      23: classic/"nested/gmod_win64.exe", 24: x/"gmod.exe"}
            user32 = mock.Mock()
            user32.GetClassNameW.side_effect = lambda hwnd, buffer, size: setattr(buffer, "value", "Valve001")
            user32.GetWindowThreadProcessId.side_effect = lambda hwnd, buf: setattr(buf._obj, "value", hwnd)
            user32.EnumWindows.side_effect = lambda visit, arg: [visit(pid, arg) for pid in images]
            with mock.patch.object(client, "_windows_apis", return_value=(user32, None)), \
                    mock.patch.object(client, "_process_image", side_effect=images.get):
                for pid, root in ((21,x),(22,classic)):
                    self.assertEqual(client.find_game(pid=pid, root=root),(pid, root))
                for pid in (21,23,24):
                    with self.assertRaises(RuntimeError):
                        client.find_game(pid=pid, root=classic)
                with self.assertRaisesRegex(RuntimeError, "Multiple"):
                    client.find_game()
                with mock.patch.object(client, "_window_pid", return_value=21):
                    with self.assertRaisesRegex(RuntimeError, "changed process"):
                        client.call("Status", root=classic)
                user32.SendMessageTimeoutW.assert_not_called()

    @unittest.skipUnless(GAMES and BUILT and os.name == "nt", "set NL_ENGINE_GAME_PATHS and NL_FIXES_BUILT")
    def test_all_imports_resolve_on_every_game(self):
        paths = json.loads(Path(GAMES).read_text(encoding="utf-8-sig"))
        kernel = ctypes.WinDLL("kernel32", winmode=0x800)  # system32, including its resolved forwarders
        for label in ("X", "P", "D", *(["X_current"] if "X_current" in paths else [])):
            root = Path(paths[label])
            tier = {e.name for e in classic_exports.exports((root / "bin/win64/tier0.dll").read_bytes())}
            for family, name, _, _, _ in MODULES:
                with self.subTest(game=label, module=name):
                    tables = imports(Path(BUILT) / f"fixes/modules/gmcl_{name}_win64.dll")
                    expected = {"kernel32.dll", "tier0.dll"} if family == "rtxdebug" else {"kernel32.dll"}
                    self.assertEqual(set(tables), expected)
                    for function in tables["kernel32.dll"]:
                        self.assertIsNotNone(getattr(kernel, function))
                    if family == "rtxdebug":
                        self.assertEqual(tables["tier0.dll"], {"Msg", "Warning", "g_pMemAlloc"})
                        self.assertFalse(tables["tier0.dll"] - tier)
                        self.assertIn("CommandLine" if label.startswith("X") else "CommandLine_Tier0", tier)

    @unittest.skipUnless(GAMES, "set NL_ENGINE_GAME_PATHS to a JSON file naming X, P and D")
    def test_debug_sdk_slots_and_native_session_evidence(self):
        paths = json.loads(Path(GAMES).read_text(encoding="utf-8-sig"))
        for label in ("X", "P", "D", *(["X_current"] if "X_current" in paths else [])):
            x = label.startswith("X")
            folders = game_bins(Path(paths[label]))
            # Indices from MSVC's layouts of the exact two patched SDKs. Some
            # interfaces return secondary base objects (third tuple element).
            tables = [
                ("engine", "CEngineClient", 0, (5, 7, 12, 21, 26, 27, 35, 51, 52, 72, 76, 106)),
                ("engine", "CNetChan", 0, (6,)),
                ("tier0", "CCommandLine", 0, (11 if x else 10,)),
                ("vstdlib", "CCvar", 0, (10, 11, 14, 15, 16, 17, 42) if x else (6, 7, 10, 11, 12, 13, 34)),
                ("vstdlib", "CCVarIteratorInternal@CCvar", 0, range(5)),
                ("vstdlib", "ConVar", 0, (1, 2, 5, 6, 7, 13) if x else (1, 2, 4, 5)),
                ("vstdlib", "ConVar", 48, (2,)),
                ("filesystem_stdio", "CFileSystem_Stdio", 8, (10,)),
                ("materialsystem", "CMaterialSystem", 0, range(75, 82) if x else range(71, 78)),
                ("materialsystem", "CMaterial", 0, (0, 1, 4, 5, 30, 40, 41, 42, 49, 56)),
                ("materialsystem", "CMaterial_QueueFriendly", 0, (0, 1, 4, 5, 30, 40, 41, 42, 49, 56)),
                ("materialsystem", "CMaterialVar", 0, (0, 1, 6, 15, 17)),
                ("materialsystem", "CTexture", 0, (0, 15)),
                ("lua_shared", "CLuaShared", 0, (6,)),
                ("lua_shared", "CLuaInterface", 0, (*range(55), 111)),
            ]
            images, targets = {}, {}
            for dll, owner, offset, slots in tables:
                if dll not in images:
                    path = next(folder / (dll + ".dll") for folder in folders if (folder / (dll + ".dll")).is_file())
                    images[dll] = Image(path)
                for slot in slots:
                    with self.subTest(game=label, dll=dll, owner=owner, offset=offset, slot=slot):
                        hits = images[dll].slot_targets(".?AV" + owner + "@@", slot, offset)
                        self.assertEqual(len(hits), 1, hits)
                        targets[owner, slot] = hits[0]
            # The native developer gate needs the local engine's connection facts.
            # Check the operations and the final loopback predicate, beyond table length.
            engine = images["engine"]
            def code(owner, slot, count):
                return engine.section_bytes(targets[owner, slot], count, executable=True)
            with self.subTest(game=label):
                self.assertRegex(code("CEngineClient", 21, 7), rb"(?s)^\x8b\x05....\xc3$")
                self.assertRegex(code("CEngineClient", 27, 11), rb"(?s)^\x83\x3d....\x02\x0f\x9d\xc0\xc3$")
                self.assertRegex(code("CEngineClient", 72, 8), rb"(?s)^\x48\x8b\x05....\xc3$")
                self.assertRegex(code("CEngineClient", 76, 14), rb"(?s)^\x48\x8b\x0d....\x48\x8b\x01\x48\xff\x60\x30$")
                loopback = code("CNetChan", 6, 12)
                self.assertEqual(loopback[:8], bytes.fromhex("48 81 c1 c4 00 00 00 e9"))
                predicate = targets["CNetChan", 6] + 12 + struct.unpack_from("<i", loopback, 8)[0]
                self.assertEqual(engine.section_bytes(predicate, 7), bytes.fromhex("83 39 01 0f 94 c0 c3"))
                self.assertEqual(images["lua_shared"].section_bytes(targets["CLuaInterface", 50], 5),
                                 bytes.fromhex("48 89 51 08 c3"))

    @unittest.skipUnless(GAMES, "set NL_ENGINE_GAME_PATHS to a JSON file naming X, P and D")
    def test_real_water_layouts(self):
        paths = json.loads(Path(GAMES).read_text(encoding="utf-8-sig"))
        for label in ("X", "P", "D", *(["X_current"] if "X_current" in paths else [])):
            line = "X" if label.startswith("X") else "classic"
            with self.subTest(game=label):
                rows = audit(WATER / "source/rtx_water", game_bins(Path(paths[label])), line)
                self.assertEqual(len(rows), 5)
                self.assertFalse(findings(rows)[0])


if __name__ == "__main__":
    unittest.main()

