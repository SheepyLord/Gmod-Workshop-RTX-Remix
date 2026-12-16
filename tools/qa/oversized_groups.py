"""What the RTX package does with each big group of a Source model (ADR 0053, ADR 0400), read offline.

usage: python tools\\qa\\oversized_groups.py <model.mdl> [...] [--all] [--json]

A group is one material's geometry in one compiled strip group of the model's .dx90.vtx (beside the .mdl, or .vtx).
The package draws models with mat_softwareskin 1; Source's software draw refuses a group of 32,768 vertices or more,
and the RTX fixes draw such a group on the hardware path when they may. Each group of LOD 0 at or over the limit
(every group with --all) is listed with its verdict:

  software path              under 32,768 vertices: drawn as any group
  hardware, one bone         a one-bone model's group: drawn without a certificate (ADR 0400)
  hardware, certified        a model of several bones whose strips assign every slot their vertices use: drawn once
                             the module has certified it at mesh creation (ADR 0053)
  not drawn: <reason>        flexed, without hardware skinning data, more bones than the palette, or a strip that
                             uses a slot it does not assign

Exit 0 when every model was read (whatever the verdicts), 1 when a file is missing or malformed.
"""
from __future__ import annotations

import argparse
import json
import struct
import sys
from pathlib import Path

LIMIT = 32768            # studiorender's software draw refuses this many vertices or more
MAX_PALETTE = 256        # the module's D3D9 bone palette
HW_SKINNED, FLEXED, DELTA_FLEXED = 0x02, 0x01, 0x04


class Malformed(Exception):
    pass


def unpack(fmt: str, data: bytes, offset: int):
    if offset < 0 or offset + struct.calcsize(fmt) > len(data):
        raise Malformed(f'read of {fmt} at {offset} past the end ({len(data)} bytes)')
    return struct.unpack_from(fmt, data, offset)


def text_at(data: bytes, offset: int) -> str:
    if not 0 <= offset < len(data):
        return '?'
    end = data.find(b'\0', offset)
    return data[offset:end if end >= 0 else len(data)].decode('latin-1')


def verdict(vertices: int, flags: int, flexes: int, bones: int, strips: list[dict]) -> str:
    if vertices < LIMIT:
        return 'software path'
    if flags & (FLEXED | DELTA_FLEXED) or flexes:
        return 'not drawn: flexed'
    if not flags & HW_SKINNED:
        return 'not drawn: no hardware skinning data'
    if vertices > 65536:
        return 'not drawn: over 65,536 vertices'
    if bones == 1:
        return 'hardware, one bone'
    if bones <= 0 or bones > MAX_PALETTE:
        return f'not drawn: {bones} bones'
    for i, strip in enumerate(strips):
        if strip['bad_vertex'] is not None:
            return f'not drawn: strip {i} has a vertex of {strip["bad_vertex"]} bones'
        missing = sorted(set(strip['used']) - set(strip['assigned']))
        if missing:
            return f'not drawn: strip {i} uses slots it does not assign {missing[:8]}'
        if any(not 0 <= hw < MAX_PALETTE or not 0 <= bone < bones for hw, bone in strip['changes']):
            return f'not drawn: strip {i} assigns a slot or bone out of range'
    return 'hardware, certified'


def read_model(mdl_path: Path) -> dict:
    mdl = mdl_path.read_bytes()
    vtx_path = mdl_path.with_name(mdl_path.stem + '.dx90.vtx')
    if not vtx_path.exists():
        vtx_path = mdl_path.with_suffix('.vtx')
    vtx = vtx_path.read_bytes()
    ident, version, checksum = unpack('<4sii', mdl, 0)
    if ident != b'IDST':
        raise Malformed('not a studio model')
    flags, bones = unpack('<ii', mdl, 152)
    textures, texture_index = unpack('<ii', mdl, 204)
    bodyparts, bodypart_index = unpack('<ii', mdl, 232)
    names = []
    for t in range(max(0, min(textures, 4096))):
        at = texture_index + t * 64
        names.append(text_at(mdl, at + unpack('<i', mdl, at)[0]))
    vtx_version, _, _, _, _, vtx_checksum, _, _, vtx_bodyparts, vtx_bodypart_index = unpack('<iiHHiiiiii', vtx, 0)
    if vtx_version != 7 or vtx_checksum != checksum:
        raise Malformed(f'{vtx_path.name}: version {vtx_version}, checksum {vtx_checksum} for {checksum}')
    group_size, strip_size = (33, 35) if version >= 49 else (25, 27)
    groups = []
    for b in range(min(bodyparts, vtx_bodyparts)):
        part = bodypart_index + b * 16
        models, model_index = unpack('<i', mdl, part + 4)[0], unpack('<i', mdl, part + 12)[0]
        vtx_part = vtx_bodypart_index + b * 8
        _, vtx_model_offset = unpack('<ii', vtx, vtx_part)
        for m in range(models):
            model = part + model_index + m * 148
            meshes, mesh_index = unpack('<ii', mdl, model + 72)
            vtx_model = vtx_part + vtx_model_offset + m * 8
            _, lod_offset = unpack('<ii', vtx, vtx_model)
            lod = vtx_model + lod_offset
            _, mesh_offset, _ = unpack('<iif', vtx, lod)
            for k in range(meshes):
                material, _, _, _, flexes = unpack('<5i', mdl, model + mesh_index + k * 116)
                vtx_mesh = lod + mesh_offset + k * 9
                group_count, group_offset, _ = unpack('<iiB', vtx, vtx_mesh)
                for g in range(group_count):
                    at = vtx_mesh + group_offset + g * group_size
                    vertices, vertex_offset, _, _, strip_count, strip_offset, group_flags = unpack('<iiiiiiB', vtx, at)
                    strips = []
                    for s in range(strip_count):
                        sat = at + strip_offset + s * strip_size
                        _, _, strip_vertices, first, _, _, changes, change_offset = unpack('<iiiihBii', vtx, sat)
                        assigned, pairs = set(), []
                        for c in range(changes):
                            hw, bone = unpack('<ii', vtx, sat + change_offset + c * 8)
                            if bone < 0:
                                break
                            assigned.add(hw)
                            pairs.append((hw, bone))
                        used, bad = set(), None
                        for v in range(first, first + strip_vertices):
                            vat = at + vertex_offset + v * 9
                            count = unpack('<B', vtx, vat + 3)[0]
                            # A vertex of no bone is usable in a one-bone model only (ADR 0400), never over three.
                            if bad is None and (count > 3 or (count == 0 and bones != 1)):
                                bad = count
                            if 0 < count <= 3:
                                used.update(unpack(f'<{count}b', vtx, vat + 6))
                        strips.append({'vertices': strip_vertices, 'changes': pairs, 'assigned': sorted(assigned),
                                       'used': sorted(used), 'bad_vertex': bad})
                    name = names[material] if 0 <= material < len(names) else str(material)
                    groups.append({'bodypart': b, 'model': m, 'mesh': k, 'group': g, 'material': name,
                                   'vertices': vertices, 'flags': group_flags, 'flexes': flexes,
                                   'strips': len(strips),
                                   'verdict': verdict(vertices, group_flags, flexes, bones, strips)})
    return {'model': str(mdl_path), 'bones': bones, 'flags': flags, 'groups': groups}


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    parser.add_argument('models', nargs='+', type=Path)
    parser.add_argument('--all', action='store_true', help='list every group, not only those at or over the limit')
    parser.add_argument('--json', action='store_true')
    args = parser.parse_args(argv)
    reports, failed = [], False
    for path in args.models:
        try:
            report = read_model(path)
        except (OSError, Malformed, struct.error) as error:
            print(f'{path}: {error}', file=sys.stderr)
            failed = True
            continue
        if not args.all:
            report['groups'] = [g for g in report['groups'] if g['vertices'] >= LIMIT]
        reports.append(report)
    if args.json:
        print(json.dumps(reports, indent=1))
    else:
        for report in reports:
            print(f'{report["model"]}: {report["bones"]} bones, flags 0x{report["flags"]:X}')
            for g in report['groups']:
                print(f'  {g["material"]}: {g["vertices"]} vertices, {g["strips"]} strips, flags 0x{g["flags"]:X}'
                      f' - {g["verdict"]}')
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
