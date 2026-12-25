"""Generate named Windows x64 import definitions from the classic public game DLLs."""
import argparse
from dataclasses import dataclass
import hashlib
from pathlib import Path
import re
import struct


PROVIDERS = ("tier0", "vstdlib")


@dataclass(frozen=True)
class Export:
    name: str | None
    kind: str


def exports(data):
    """Read named exports and classify the target section of each AMD64 export address."""
    def unpack(format_, at):
        return struct.unpack_from("<" + format_, data, at)

    pe, = unpack("I", 0x3c)
    if data[:2] != b"MZ" or data[pe:pe + 4] != b"PE\0\0":
        raise ValueError("expected PE")
    machine, nsections = unpack("HH", pe + 4)
    optional = pe + 24
    optional_size, = unpack("H", pe + 20)
    magic, = unpack("H", optional)
    if machine != 0x8664 or magic != 0x20b:
        raise ValueError("expected AMD64 PE32+")
    headers, = unpack("I", optional + 60)
    sections = []
    for index in range(nsections):
        entry = optional + optional_size + index * 40
        vsize, va, size, raw = unpack("IIII", entry + 8)
        characteristics, = unpack("I", entry + 36)
        sections.append((va, max(vsize, size), size, raw, characteristics))

    def section(rva):
        for item in sections:
            if item[0] <= rva < item[0] + item[1]:
                return item
        raise ValueError(f"RVA outside the image {rva:#x}")

    def offset(rva):
        if rva < headers:
            return rva
        start, _, raw_size, raw, _ = section(rva)
        delta = rva - start
        if delta >= raw_size:
            raise ValueError(f"RVA in uninitialised memory {rva:#x}")
        return raw + delta

    def string(rva):
        begin = offset(rva)
        end = data.find(b"\0", begin)  # bytes or a read-only mapping of the runtime
        if end < 0:
            raise ValueError("unterminated export name")
        return data[begin:end].decode("ascii")

    table, table_size = unpack("II", optional + 112)
    if not table or not table_size:
        raise ValueError("no export directory")
    count, n_names, functions, names, ordinals = unpack("IIIII", offset(table) + 20)
    named = {}
    for i in range(n_names):
        slot, = unpack("H", offset(ordinals) + 2 * i)
        name_rva, = unpack("I", offset(names) + 4 * i)
        if slot >= count:
            raise ValueError("invalid export index")
        named.setdefault(slot, []).append(string(name_rva))
    result = []
    for i in range(count):
        rva, = unpack("I", offset(functions) + 4 * i)
        if not rva:
            continue
        sec = section(rva)
        if table <= rva < table + table_size:
            kind = "forwarder"
        else:
            kind = "code" if sec[4] & 0x20000000 else "data"
        for name in named.get(i, [None]):
            result.append(Export(name, kind))
    return result


def definitions(name, items):
    lines = [f"LIBRARY {name}.dll", "EXPORTS"]
    if any(item.name is None for item in items):
        raise ValueError("ordinal-only export requires review")
    by_name = sorted(items, key=lambda i: i.name)
    if len(by_name) != len({i.name for i in by_name}):
        raise ValueError("duplicate export name")
    for item in by_name:
        if not re.fullmatch(r"[A-Za-z0-9_@$?]+", item.name):
            raise ValueError(f"unexpected export name {item.name!r}")
        if item.kind == "forwarder":
            raise ValueError(f"forwarded export {item.name} requires target classification")
        suffix = " DATA" if item.kind == "data" else ""
        lines.append(f"    {item.name}{suffix}")
    return ("\n".join(lines) + "\n").encode("ascii")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--game", type=Path, required=True, help="public classic game root")
    parser.add_argument("--out", type=Path, required=True, help="output directory for the two text definitions")
    args = parser.parse_args(argv)
    try:
        outputs = {}
        for name in PROVIDERS:
            data = (args.game / "bin" / "win64" / (name + ".dll")).read_bytes()
            outputs[name] = definitions(name, exports(data))
            print(f"{name}.dll SHA-256 {hashlib.sha256(data).hexdigest()}")
        args.out.mkdir(parents=True, exist_ok=True)
        for name, definition in outputs.items():
            (args.out / (name + ".def")).write_bytes(definition)
    except (OSError, ValueError, struct.error) as exc:
        parser.exit(1, f"classic_exports: {exc}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
