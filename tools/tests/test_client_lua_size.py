"""ADR 0417: every Lua file the RTX package's add-ons may send to a client stays under Garry's Mod's 64 KB limit.

A server sends a client Lua file LZMA-compressed, and refuses one over 64 KB compressed ("Refusing to send file ...,
its too large! (<n> KB, 64KB max)"). A player who already has the same file runs their own copy; one whose copy
differs from the server's (another version of the package) gets an entry without data, and its include fails.
"""
import json
import lzma
import os
import re
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import companion_i18n  # noqa: E402

# Garry's Mod compresses with a 64 KiB dictionary: Python's LZMA1 with one gave its sizes within 3.4 % (never more than
# Garry's Mod's) for the package's ten largest client files and the server's own report of two refused files. The
# limit leaves that margin below 64 KB.
LIMIT = 61440
FILTERS = [{"id": lzma.FILTER_LZMA1, "dict_size": 1 << 16}]
# The Lua add-on folders this repository ships besides packages/ (the companion, the glass, the load accelerator,
# VR), as the package build takes them.
ADDON_LUA = ("companion/nativeloader/lua", "glass/addon/lua", "fs_accel/addon/lua", "vr/addon/lua")


def compressed(data: bytes) -> int:
    return len(lzma.compress(data, format=lzma.FORMAT_ALONE, filters=FILTERS))


def server_only(virtual: str) -> bool:
    """A file only the server runs: a sv_ file or one under an autorun/server folder."""
    name = virtual.rsplit("/", 1)[-1]
    return name.startswith("sv_") or "/autorun/server/" in "/" + virtual


def client_files():
    """(label, bytes) of every Lua file a server with the package may send: packages/ by their indexes, then the
    repository's own add-on folders."""
    for index in sorted((REPO / "packages").glob("*/files.json")):
        for rel in sorted(json.loads(index.read_text(encoding="utf-8"))["files"]):
            if "/lua/" in rel and rel.endswith(".lua") and not server_only(rel.split("/lua/", 1)[1]):
                yield index.parent.name + "/" + rel, index.parent / rel
    for root in ADDON_LUA:
        folder = REPO / root
        if folder.is_dir():
            for path in sorted(folder.rglob("*.lua")):
                if not server_only(path.relative_to(folder).as_posix()):
                    yield path.relative_to(REPO).as_posix(), path


class ClientLuaSizeTests(unittest.TestCase):
    def test_every_client_lua_file_fits(self):
        too_large, checked = [], 0
        for label, path in client_files():
            data = path.read_bytes()
            checked += 1
            # LZMA can only add a little to data it cannot shrink: a file this small fits whatever it holds.
            if len(data) <= LIMIT - 1024:
                continue
            size = compressed(data)
            if size > LIMIT:
                too_large.append("%s: %d bytes compressed" % (label, size))
        self.assertGreater(checked, 400)
        self.assertEqual(too_large, [], "split these, as ADR 0417 says (limit %d bytes)" % LIMIT)

    def test_the_companion_translations_parts_fit(self):
        tables = companion_i18n.check(complete=False)
        addons = companion_i18n.check_addons(complete=False)
        parts = companion_i18n.build_parts(tables, addons)
        self.assertEqual({name.rsplit("_", 1)[0] for name in parts},
                         set(companion_i18n.LANGUAGES) | {"addons_" + language for language in companion_i18n.LANGUAGES})
        for name, text in parts.items():
            self.assertLessEqual(compressed(text.encode("utf-8")), LIMIT, name)

    def test_the_parts_hold_the_whole_table(self):
        # Long entries split across parts by size; every entry is in exactly one part of its language.
        tables = {language: {"phrase %04d" % n: "x" * (n % 400) for n in range(1500)} for language in ("fr", "ru")}
        addons = {"ja": {"Clear": "クリア"}}
        parts = companion_i18n.build_parts(tables, addons)
        self.assertIn("ru_3.lua", parts)
        self.assertEqual(parts["zh-CN_1.lua"].count("\n    ["), 0)
        for language, entries in tables.items():
            found = {}
            for name, text in parts.items():
                if re.fullmatch(re.escape(language) + r"_\d+\.lua", name):
                    self.assertLessEqual(len(text.encode("utf-8")), companion_i18n.PART_TEXT + 1024, name)
                    for key, value in re.findall(r'^    \["([^"]+)"\] = "([^"]*)",$', text, re.M):
                        self.assertNotIn(key, found)
                        found[key] = value
            self.assertEqual(found, entries)
        self.assertIn('["Clear"] = "クリア"', parts["addons_ja_1.lua"])
        self.assertIn("GPL-2.0", parts["addons_ja_1.lua"])

    def test_the_build_writes_the_parts_beside_the_whole_table(self):
        with tempfile.TemporaryDirectory(dir=REPO / "out" if (REPO / "out").is_dir() else None) as folder:
            out = Path(folder) / "i18n_data.lua"
            stale = Path(folder) / companion_i18n.PARTS / "fr_9.lua"
            stale.parent.mkdir()
            stale.write_text("return {}", encoding="utf-8")
            companion_i18n.build(str(out), complete=False)
            names = sorted(os.listdir(Path(folder) / companion_i18n.PARTS))
            self.assertTrue(out.is_file())
            self.assertNotIn("fr_9.lua", names)
            self.assertIn("fr_1.lua", names)
            self.assertIn("addons_fr_1.lua", names)


if __name__ == "__main__":
    unittest.main()
