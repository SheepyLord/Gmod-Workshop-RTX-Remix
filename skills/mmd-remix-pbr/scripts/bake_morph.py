"""Bake one morph of a PMX into a copy of the model: an outfit or form switch GMod cannot play.

MMD models often switch outfits with a group morph that slides UVs across an atlas (a UV morph) and
shows or hides parts (material morphs). Garry's Mod plays neither: the Model Hotloader has no UV morphs,
so such a switch cannot be turned on in game (one model's [Morph2], its second form, 2026-12-01). This
writes a copy of the PMX with the morph applied at weight 1, group morphs expanded:

- vertex morphs move positions; UV morphs (base UV) move texture coordinates;
- material morphs change diffuse (with its alpha, which hides or shows a part), specular, ambient and
  edge values, multiplying or adding as MMD does;
- bone morphs, additional-UV morphs, flip and impulse morphs are reported and skipped.

The group's own entries are set to weight 0 in the copy, so the morph does nothing there, and both model
names become the new name. Everything else is byte for byte the source. Import the copy as its own
character; its sheets are the same files, so a texture layer made for the source covers it too (rpai's
"uv_morphs" setting gives both forms' UV regions their maps).

    python bake_morph.py <source.pmx> "<morph name>" <out.pmx> "<new model name>"
"""
from __future__ import annotations

import struct
import sys
from pathlib import Path

_SIGNED = {1: "b", 2: "h", 4: "i"}
_UNSIGNED = {1: "B", 2: "H", 4: "i"}


class _Reader:
    def __init__(self, data: bytes):
        self.d, self.p = data, 0

    def take(self, fmt: str):
        values = struct.unpack_from("<" + fmt, self.d, self.p)
        self.p += struct.calcsize("<" + fmt)
        return values

    def text(self, encoding: str) -> str:
        (n,) = self.take("i")
        s = self.d[self.p:self.p + n].decode(encoding, errors="replace")
        self.p += n
        return s


def read(path: Path) -> dict:
    """Header sizes, model name position, each vertex's offset, each material's numeric block, every morph."""
    data = path.read_bytes()
    if data[:4] != b"PMX ":
        raise ValueError(f"{path} is not a PMX file")
    r = _Reader(data)
    r.p = 8
    (n,) = r.take("B")
    g = r.take(f"{n}B")
    enc = "utf-16-le" if g[0] == 0 else "utf-8"
    add_uv, vs, ts, ms, bs, mos, rs = g[1], g[2], g[3], g[4], g[5], g[6], g[7]
    name_at = r.p
    r.text(enc), r.text(enc), r.text(enc), r.text(enc)
    (nv,) = r.take("i")
    vertex_at = []
    deform = {0: bs, 1: 2 * bs + 4, 2: 4 * bs + 16, 3: 2 * bs + 40, 4: 4 * bs + 16}
    for _ in range(nv):
        vertex_at.append(r.p)
        r.p += 32 + 16 * add_uv
        r.p += 1 + deform[data[r.p]] + 4
    (nf,) = r.take("i")
    r.p += nf * vs
    (nt,) = r.take("i")
    for _ in range(nt):
        r.text(enc)
    (nm,) = r.take("i")
    materials = []
    for _ in range(nm):
        mname = r.text(enc)
        r.text(enc)
        materials.append((mname, r.p))
        r.p += 16 + 12 + 4 + 12 + 1 + 16 + 4
        r.p += 2 * ts + 1
        (shared,) = r.take("B")
        r.p += 1 if shared else ts
        r.text(enc)
        r.p += 4
    (nb,) = r.take("i")
    for _ in range(nb):
        r.text(enc), r.text(enc)
        r.p += 12 + bs + 4
        (flags,) = r.take("H")
        r.p += bs if flags & 0x0001 else 12
        if flags & 0x0300:
            r.p += bs + 4
        if flags & 0x0400:
            r.p += 12
        if flags & 0x0800:
            r.p += 24
        if flags & 0x2000:
            r.p += 4
        if flags & 0x0020:
            r.p += bs + 8
            (links,) = r.take("i")
            for _ in range(links):
                r.p += bs
                (limited,) = r.take("B")
                if limited:
                    r.p += 24
    (nmo,) = r.take("i")
    morphs = []
    for _ in range(nmo):
        mo = {"name": r.text(enc)}
        r.text(enc)
        r.p += 1
        (mo["type"],) = r.take("B")
        (count,) = r.take("i")
        mo["at"], offsets = r.p, []
        t = mo["type"]
        for _ in range(count):
            if t in (0, 9):
                offsets.append(r.take(_SIGNED[mos] + "f"))
            elif t == 1:
                offsets.append(r.take(_UNSIGNED[vs] + "3f"))
            elif t == 2:
                r.p += bs + 28
            elif 3 <= t <= 7:
                offsets.append(r.take(_UNSIGNED[vs] + "4f"))
            elif t == 8:
                index, op = r.take(_SIGNED[ms] + "B")
                offsets.append((index, op, r.take("28f")))
            elif t == 10:
                r.p += rs + 1 + 24
            else:
                raise ValueError(f"unknown morph type {t}")
        mo["offsets"] = offsets
        morphs.append(mo)
    return {"data": data, "encoding": enc, "name_at": name_at, "vertex_at": vertex_at, "materials": materials,
            "morphs": morphs, "morph_size": mos}


def main() -> int:
    if len(sys.argv) != 5:
        print(__doc__.strip().splitlines()[-1].strip())
        return 2
    src, morph_name, out, new_name = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3]), sys.argv[4]
    if out.resolve() == src.resolve():
        print("the output would overwrite the source")
        return 2
    model = read(src)
    morphs = model["morphs"]
    by_name = {m["name"]: i for i, m in enumerate(morphs)}
    if morph_name not in by_name:
        print(f"no morph named {morph_name!r}")
        return 1
    data = bytearray(model["data"])

    def expand(index, weight, seen=()):
        m = morphs[index]
        if m["type"] == 0:
            for child, w in m["offsets"]:
                if child not in seen and 0 <= child < len(morphs):
                    yield from expand(child, weight * w, seen + (index,))
        else:
            yield m, weight

    applied, skipped = [], []
    for m, w in expand(by_name[morph_name], 1.0):
        if not w:
            continue
        if m["type"] == 1:
            for vi, dx, dy, dz in m["offsets"]:
                at = model["vertex_at"][vi]
                x, y, z = struct.unpack_from("<3f", data, at)
                struct.pack_into("<3f", data, at, x + w * dx, y + w * dy, z + w * dz)
        elif m["type"] == 3:
            for vi, du, dv, _, _ in m["offsets"]:
                at = model["vertex_at"][vi] + 24
                u, v = struct.unpack_from("<2f", data, at)
                struct.pack_into("<2f", data, at, u + w * du, v + w * dv)
        elif m["type"] == 8:
            for index, op, vals in m["offsets"]:
                targets = range(len(model["materials"])) if index < 0 else [index]
                for t in targets:
                    at = model["materials"][t][1]
                    base = (list(struct.unpack_from("<4f", data, at)) + list(struct.unpack_from("<4f", data, at + 16))
                            + list(struct.unpack_from("<3f", data, at + 32)) + list(struct.unpack_from("<5f", data, at + 45)))
                    target = list(vals[0:16])  # diffuse 4, specular 3 + power, ambient 3, edge colour 4 + size
                    if op == 0:
                        new = [b * (1 + w * (v - 1)) for b, v in zip(base, target)]
                    else:
                        new = [b + w * v for b, v in zip(base, target)]
                    new[3] = min(max(new[3], 0.0), 1.0)
                    new[14] = min(max(new[14], 0.0), 1.0)
                    struct.pack_into("<4f", data, at, *new[0:4])
                    struct.pack_into("<4f", data, at + 16, *new[4:8])
                    struct.pack_into("<3f", data, at + 32, *new[8:11])
                    struct.pack_into("<5f", data, at + 45, *new[11:16])
        else:
            skipped.append((m["name"], m["type"]))
            continue
        applied.append((m["name"], m["type"], len(m["offsets"]), w))
    group = morphs[by_name[morph_name]]
    if group["type"] == 0:
        step = model["morph_size"] + 4
        for k in range(len(group["offsets"])):
            struct.pack_into("<f", data, group["at"] + k * step + model["morph_size"], 0.0)
    r = _Reader(bytes(data))
    r.p = model["name_at"]
    r.text(model["encoding"]), r.text(model["encoding"])
    name = new_name.encode(model["encoding"])
    block = struct.pack("<i", len(name)) + name
    out.write_bytes(bytes(data[:model["name_at"]]) + block + block + bytes(data[r.p:]))
    for name_, kind, n, w in applied:
        print(f"applied {name_} (type {kind}, {n} offsets, weight {w:g})")
    for name_, kind in skipped:
        print(f"skipped {name_} (type {kind})")
    check = read(out)
    print(f"wrote {out} ({out.stat().st_size} bytes): {len(check['vertex_at'])} vertices, "
          f"{len(check['materials'])} materials, {len(check['morphs'])} morphs")
    return 0


if __name__ == "__main__":
    sys.exit(main())
