"""Check the classic SDK export definitions offline and, when configured, against the game DLLs."""
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import unittest

CI = Path(__file__).resolve().parents[1] / "ci"
sys.path.insert(0, str(CI))
import classic_exports

PINS = json.loads((CI / "pins.json").read_bytes())["garrysmod_common_classic"]["import_libraries"]


def read_definition(name):
    path = CI.parents[1] / PINS[name]["definition"]
    data = path.read_bytes()
    lines = data.decode("ascii").splitlines()
    if lines[:2] != [f"LIBRARY {name}.dll", "EXPORTS"] or b"\r" in data or not data.endswith(b"\n"):
        raise ValueError(f"invalid header or line endings in {path.name}")
    symbols = {}
    for line in lines[2:]:
        match = re.fullmatch(r"    ([A-Za-z0-9_@$?]+)( DATA)?", line)
        if not match or match[1] in symbols:
            raise ValueError(f"invalid or repeated export in {path.name}: {line!r}")
        symbols[match[1]] = "data" if match[2] else "code"
    return data, symbols


class ClassicExportsTests(unittest.TestCase):
    def test_definition_generator_preserves_data_and_refuses_ambiguous_names(self):
        export = classic_exports.Export
        result = classic_exports.definitions("fixture", [export("variable", "data"), export("fn", "code")])
        self.assertEqual(result, b"LIBRARY fixture.dll\nEXPORTS\n    fn\n    variable DATA\n")
        for rows in ([export("fn", "code"), export("fn", "data")], [export("f", "forwarder")],
                     [export(None, "code")], [export("two names", "data")]):
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                classic_exports.definitions("fixture", rows)

    def test_pinned_names_and_kinds(self):
        self.assertEqual(set(PINS), {"tier0", "vstdlib"})
        for name, count, data_count, data_symbol in (("tier0", 403, 16, "g_pMemAlloc"), ("vstdlib", 49, 4, "cvar")):
            data, symbols = read_definition(name)
            self.assertEqual(hashlib.sha256(data).hexdigest(), PINS[name]["sha256"])
            self.assertEqual(list(symbols), sorted(symbols))
            self.assertEqual(len(symbols), count)
            self.assertEqual(sum(kind == "data" for kind in symbols.values()), data_count)
            self.assertEqual(symbols[data_symbol], "data")
        for function in ("Error", "Msg", "Warning"):
            self.assertEqual(read_definition("tier0")[1][function], "code")

    def compare_game(self, variable, public):
        root = os.environ.get(variable)
        if not root:
            self.skipTest(f"{variable} was not set")
        for name in PINS:
            with self.subTest(provider=name):
                dll = Path(root) / "bin" / "win64" / (name + ".dll")
                exports = classic_exports.exports(dll.read_bytes())
                data, symbols = read_definition(name)
                if public:
                    self.assertEqual(classic_exports.definitions(name, exports), data)
                else:
                    actual = {row.name: row.kind for row in exports}
                    for symbol, kind in symbols.items():
                        # The sampled dev vstdlib omits the unused test routine.
                        if (name, symbol) == ("vstdlib", "Coroutine_Test") and symbol not in actual:
                            continue
                        self.assertEqual(actual.get(symbol), kind, symbol)

    def test_public_providers(self):
        self.compare_game("NL_GMOD_PUBLIC", True)

    def test_dev_providers(self):
        self.compare_game("NL_GMOD_DEV", False)


if __name__ == "__main__":
    unittest.main()
