"""Minimal PMX 2.0/2.1 reader.

Only what texture work needs is decoded: UVs, vertex positions (to tell where
a UV island sits on the body), triangles, the texture table and the materials
(with their face ranges, sphere maps and flags). Bones and physics are skipped
over, never parsed; morphs are read only on request (read_uv_morphs), for models
that switch outfits by sliding UVs across an atlas.
"""

from __future__ import annotations

import struct
from dataclasses import dataclass, replace
from pathlib import Path

import numpy as np

# Signed struct codes for texture/material indices, unsigned for vertex
# indices of width 1 and 2 (PMX spec: vertex index 4 is signed int32).
_SIGNED = {1: "b", 2: "h", 4: "i"}
_VERTEX = {1: np.uint8, 2: np.uint16, 4: np.int32}


@dataclass
class PmxMaterial:
    index: int
    name: str
    name_en: str
    diffuse: tuple[float, float, float, float]
    specular: tuple[float, float, float]
    specular_power: float
    ambient: tuple[float, float, float]
    flags: int
    texture: int
    sphere: int
    sphere_mode: int
    toon_shared: bool
    toon: int
    memo: str
    face_start: int  # first triangle
    face_count: int  # number of triangles

    @property
    def two_sided(self) -> bool:
        return bool(self.flags & 0x01)


@dataclass
class PmxModel:
    path: Path
    name: str
    name_en: str
    uv: np.ndarray  # (V, 2) float32, DirectX convention (v = 0 at the top)
    faces: np.ndarray  # (F, 3) int64
    textures: list[str]  # paths relative to the PMX folder, as authored
    materials: list[PmxMaterial]
    positions: np.ndarray | None = None  # (V, 3) float32, model units, Y up, front towards -Z

    def texture_path(self, index: int) -> Path | None:
        if index < 0 or index >= len(self.textures):
            return None
        return (self.path.parent / self.textures[index].replace("\\", "/")).resolve()

    def material_triangles(self, material: PmxMaterial) -> np.ndarray:
        return self.faces[material.face_start : material.face_start + material.face_count]


class _Reader:
    def __init__(self, data: bytes):
        self.data = data
        self.pos = 0
        self.encoding = "utf-16-le"

    def unpack(self, fmt: str):
        values = struct.unpack_from("<" + fmt, self.data, self.pos)
        self.pos += struct.calcsize("<" + fmt)
        return values

    def skip(self, count: int):
        self.pos += count

    def text(self) -> str:
        (length,) = self.unpack("i")
        raw = self.data[self.pos : self.pos + length]
        self.pos += length
        return raw.decode(self.encoding, errors="replace")


def read_pmx(path: str | Path) -> PmxModel:
    path = Path(path)
    r = _Reader(path.read_bytes())
    if r.data[:4] != b"PMX ":
        raise ValueError(f"{path} is not a PMX file")
    r.skip(4)
    (version,) = r.unpack("f")
    if version < 2.0:
        raise ValueError(f"unsupported PMX version {version}")
    (global_count,) = r.unpack("B")
    globals_ = r.unpack(f"{global_count}B")
    r.encoding = "utf-8" if globals_[0] == 1 else "utf-16-le"
    extra_uv, vsize, tsize, msize, bsize = globals_[1], globals_[2], globals_[3], globals_[4], globals_[5]

    name = r.text()
    name_en = r.text()
    r.text()  # comment
    r.text()  # comment (en)

    (vertex_count,) = r.unpack("i")
    uv = np.empty((vertex_count, 2), dtype=np.float32)
    positions = np.empty((vertex_count, 3), dtype=np.float32)
    # Fixed part per vertex: position, normal, uv, extra uvs. The deform block
    # length depends on its type byte, so vertices are walked one by one.
    fixed = 32 + 16 * extra_uv
    deform_size = {0: bsize, 1: 2 * bsize + 4, 2: 4 * bsize + 16, 3: 2 * bsize + 40, 4: 4 * bsize + 16}
    data = r.data
    pos = r.pos
    unpack_uv = struct.Struct("<2f").unpack_from
    unpack_position = struct.Struct("<3f").unpack_from
    for i in range(vertex_count):
        positions[i] = unpack_position(data, pos)
        uv[i] = unpack_uv(data, pos + 24)
        pos += fixed
        kind = data[pos]
        pos += 1 + deform_size[kind] + 4  # deform + edge scale
    r.pos = pos

    (index_count,) = r.unpack("i")
    dtype = _VERTEX[vsize]
    indices = np.frombuffer(r.data, dtype=dtype, count=index_count, offset=r.pos).astype(np.int64)
    r.skip(index_count * vsize)
    faces = indices.reshape(-1, 3)

    (texture_count,) = r.unpack("i")
    textures = [r.text() for _ in range(texture_count)]

    tcode = _SIGNED[tsize]
    (material_count,) = r.unpack("i")
    materials: list[PmxMaterial] = []
    face_cursor = 0
    for index in range(material_count):
        mname = r.text()
        mname_en = r.text()
        diffuse = r.unpack("4f")
        specular = r.unpack("3f")
        (power,) = r.unpack("f")
        ambient = r.unpack("3f")
        (flags,) = r.unpack("B")
        r.skip(16 + 4)  # edge colour, edge size
        (texture,) = r.unpack(tcode)
        (sphere,) = r.unpack(tcode)
        (sphere_mode,) = r.unpack("B")
        (toon_shared,) = r.unpack("B")
        if toon_shared:
            (toon,) = r.unpack("B")
        else:
            (toon,) = r.unpack(tcode)
        memo = r.text()
        (count,) = r.unpack("i")
        triangles = count // 3
        materials.append(
            PmxMaterial(
                index=index,
                name=mname,
                name_en=mname_en,
                diffuse=diffuse,
                specular=specular,
                specular_power=power,
                ambient=ambient,
                flags=flags,
                texture=texture,
                sphere=sphere,
                sphere_mode=sphere_mode,
                toon_shared=bool(toon_shared),
                toon=toon,
                memo=memo,
                face_start=face_cursor,
                face_count=triangles,
            )
        )
        face_cursor += triangles
    del msize  # material index width is only needed past the material table

    return PmxModel(path=path, name=name, name_en=name_en, uv=uv, faces=faces, textures=textures, materials=materials,
                    positions=positions)


def read_uv_morphs(path: str | Path, names: list[str]) -> dict[str, tuple[np.ndarray, np.ndarray]]:
    """The base-UV offsets of the named morphs: {name: (vertex indices, (n, 2) uv offsets)}.

    A group morph is expanded to the UV morphs it holds, weights multiplied (Denia's [Morph2] holds
    Morph2切換, which slides 42,792 vertices half a sheet right onto her second outfit). Only type 3
    (the base UV) counts: additional UV channels carry no texture coordinates. A missing name raises.
    """
    data = Path(path).read_bytes()
    r = _Reader(data)
    r.skip(4)
    r.unpack("f")
    (global_count,) = r.unpack("B")
    g = r.unpack(f"{global_count}B")
    r.encoding = "utf-8" if g[0] == 1 else "utf-16-le"
    extra_uv, vsize, tsize, msize, bsize, morph_size, rigid_size = g[1], g[2], g[3], g[4], g[5], g[6], g[7]
    for _ in range(4):
        r.text()
    (vertex_count,) = r.unpack("i")
    fixed = 32 + 16 * extra_uv
    deform_size = {0: bsize, 1: 2 * bsize + 4, 2: 4 * bsize + 16, 3: 2 * bsize + 40, 4: 4 * bsize + 16}
    pos = r.pos
    for _ in range(vertex_count):
        pos += fixed
        pos += 1 + deform_size[data[pos]] + 4
    r.pos = pos
    (index_count,) = r.unpack("i")
    r.skip(index_count * vsize)
    (texture_count,) = r.unpack("i")
    for _ in range(texture_count):
        r.text()
    tcode = _SIGNED[tsize]
    (material_count,) = r.unpack("i")
    for _ in range(material_count):
        r.text(), r.text()
        r.skip(16 + 12 + 4 + 12 + 1 + 16 + 4)
        r.unpack(tcode), r.unpack(tcode)
        r.skip(1)
        (shared,) = r.unpack("B")
        r.skip(1 if shared else tsize)
        r.text()
        r.skip(4)
    (bone_count,) = r.unpack("i")
    for _ in range(bone_count):
        r.text(), r.text()
        r.skip(12 + bsize + 4)
        (flags,) = r.unpack("H")
        r.skip(bsize if flags & 0x0001 else 12)
        if flags & 0x0300:
            r.skip(bsize + 4)
        if flags & 0x0400:
            r.skip(12)
        if flags & 0x0800:
            r.skip(24)
        if flags & 0x2000:
            r.skip(4)
        if flags & 0x0020:
            r.skip(bsize + 8)
            (links,) = r.unpack("i")
            for _ in range(links):
                r.skip(bsize)
                (limited,) = r.unpack("B")
                if limited:
                    r.skip(24)
    vcode = {1: "B", 2: "H", 4: "i"}[vsize]
    mcode = _SIGNED[morph_size]
    (morph_count,) = r.unpack("i")
    morphs = []
    for _ in range(morph_count):
        name = r.text()
        r.text()
        r.skip(1)
        (kind,) = r.unpack("B")
        (count,) = r.unpack("i")
        entry = {"name": name, "type": kind}
        if kind in (0, 9):
            entry["children"] = [r.unpack(mcode + "f") for _ in range(count)]
        elif kind == 3:
            rec = struct.Struct("<" + vcode + "4f")
            rows = [rec.unpack_from(data, r.pos + k * rec.size) for k in range(count)]
            r.skip(count * rec.size)
            entry["indices"] = np.array([row[0] for row in rows], np.int64)
            entry["offsets"] = np.array([row[1:3] for row in rows], np.float32).reshape(-1, 2)
        else:
            size = {1: vsize + 12, 2: bsize + 28, 4: vsize + 16, 5: vsize + 16, 6: vsize + 16, 7: vsize + 16,
                    8: msize + 1 + 112, 10: rigid_size + 1 + 24}[kind]
            r.skip(count * size)
        morphs.append(entry)
    by_name = {m["name"]: i for i, m in enumerate(morphs)}

    def expand(index: int, weight: float, seen: tuple = ()):
        m = morphs[index]
        if m["type"] == 0:
            for child, w in m["children"]:
                if child not in seen and 0 <= child < len(morphs):
                    yield from expand(child, weight * w, seen + (index,))
        elif m["type"] == 3 and weight:
            yield m, weight

    out = {}
    for name in names:
        if name not in by_name:
            raise KeyError(f"{Path(path).name} has no morph named {name!r}")
        for m, weight in expand(by_name[name], 1.0):
            out[m["name"]] = (m["indices"], m["offsets"] * weight)
    return out


def with_uv_morphs(model: PmxModel, morphs: dict[str, tuple[np.ndarray, np.ndarray]]) -> PmxModel:
    """A copy of the model that also holds each UV-morphed triangle at its morphed UVs.

    Texture work rasterises materials by their UVs; a model that switches outfits by sliding UVs
    (Denia's second form uses the right halves of her atlases) would otherwise leave the switched
    regions uncovered, so they got gutter fill instead of classes and maps. Each morph adds copies of
    its vertices at the shifted UVs and, per material, copies of the triangles whose three vertices
    all move, after that material's own triangles. Material order, indices and names are unchanged.
    """
    if not morphs:
        return model
    count = len(model.uv)
    uv, positions, remaps = [model.uv], [model.positions], []
    for indices, offsets in morphs.values():
        remap = np.full(len(model.uv), -1, np.int64)
        remap[indices] = count + np.arange(len(indices))
        remaps.append(remap)
        uv.append((model.uv[indices] + offsets).astype(np.float32))
        if model.positions is not None:
            positions.append(model.positions[indices])
        count += len(indices)
    faces, materials, cursor = [], [], 0
    for material in model.materials:
        own = model.material_triangles(material)
        parts = [own]
        for remap in remaps:
            moved = remap[own]
            whole = (moved >= 0).all(axis=1)
            if whole.any():
                parts.append(moved[whole])
        joined = np.concatenate(parts) if len(parts) > 1 else own
        faces.append(joined)
        materials.append(replace(material, face_start=cursor, face_count=len(joined)))
        cursor += len(joined)
    return replace(model, uv=np.concatenate(uv), faces=np.concatenate(faces) if faces else model.faces,
                   materials=materials,
                   positions=np.concatenate(positions) if model.positions is not None else None)
