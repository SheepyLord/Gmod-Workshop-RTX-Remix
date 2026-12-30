"""The pictures of the game's own fire, smoke and steam, by the renderer's hash of them. See fluid_sprites.py.md.

  python tools/fluid_sprites.py --game "<PoC install>"              writes fluid/addon/lua/nlfluid/sprites.lua
  python tools/fluid_sprites.py --game "<PoC install>" --check      says whether that file is still what the install gives
  python tools/fluid_sprites.py --game "<PoC install>" --systems    prints the particle systems and what each of them draws"""
import argparse
from pathlib import Path
import re
import struct
import sys

REPO = Path(__file__).resolve().parents[1]
OUTPUT = REPO / 'fluid/addon/lua/nlfluid/sprites.lua'
MOST = 256  # RTXFLUID_MAX_SPRITES
SIZES = 3  # of each picture: full, half and quarter
sys.path.insert(0, str(REPO / 'skills/workshop-content-pack/scripts'))

# What the game's client draws itself, by the names in client.dll (docs/RESEARCH.md, "What the client knows of fire, smoke and explosions"): the fireball, smoke and dust of
# CTEExplosion, the flames of older entities, the puffs of trails, chimneys, steam jets and smoke grenades, the embers of all of them. Not in the list: what
# means something else as well (sparks, glows, muzzle flashes, splashes, blood) and would vanish beside a fire.
MATERIALS = """
    effects/fire_cloud1 effects/fire_cloud2 effects/fire_embers1 effects/fire_embers2 effects/fire_embers3 effects/ember_swirling001
    effects/fleck_ash1 effects/fleck_ash2 effects/fleck_ash3
    particle/fire particle/particle_smokegrenade particle/particle_smokegrenade1 particle/particle_noisesphere particle/smokestack particle/smokesprites_0001
    sprites/flamelet1 sprites/flamelet2 sprites/flamelet3 sprites/flamelet4 sprites/flamelet5 sprites/smoke sprites/steam1
""".split()
# Particle systems of the base game that are fire, smoke or steam, by file. A system draws what its children draw, too.
SYSTEMS = {
    'particles/fire_01.pcf': r'fire|smoke|ember|steam|burning|explosion',
    'particles/burning_fx.pcf': r'.',
    'particles/train_steam.pcf': r'.',
    'particles/rocket_fx.pcf': r'.',
}
# Drawn by those systems, and to be seen beside a simulated fire all the same: sparks, stones and splashes. And heat that bends the light, which RTX does not draw.
OTHER = re.compile(r'spark|pebble|water|fastside|warp|refract|heat')


def archives(game):
    """The game's own archives in the order in which it looks into them: its own, then Half-Life 2's."""
    names = ['garrysmod/garrysmod_dir.vpk', *(f'sourceengine/{n}_dir.vpk' for n in ('hl2_misc', 'hl2_textures', 'content_hl2')), 'garrysmod/fallbacks_dir.vpk']
    return [game / n for n in names if (game / n).is_file()]


class Files:
    """Files of an install by name: loose ones first, as the game does it."""

    def __init__(self, game):
        self.game, self.index = Path(game), {}
        for archive in archives(self.game):
            for name, place in self.listed(archive):
                self.index.setdefault(name, (archive, place))

    @staticmethod
    def listed(archive):
        with open(archive, 'rb') as f:
            magic, version, size = struct.unpack('<III', f.read(12))
            if magic != 0x55AA1234 or version not in (1, 2):
                raise ValueError(f'{archive.name} is no archive of the game')
            head = 28 if version == 2 else 12
            f.seek(head)
            tree = f.read(size)
        at = 0

        def text():
            nonlocal at
            end = tree.index(b'\0', at)
            found = tree[at:end].decode('latin-1')
            at = end + 1
            return found
        while kind := text():
            while folder := text():
                while name := text():
                    _, preload, part, offset, length, _ = struct.unpack_from('<IHHIIH', tree, at)
                    at += 18
                    first = tree[at:at + preload]
                    at += preload
                    path = ('' if folder == ' ' else folder + '/') + name + ('' if kind == ' ' else '.' + kind)
                    yield path.lower(), (first, part, offset + (head + size if part == 0x7FFF else 0), length)

    def read(self, name):
        """The file's bytes, or None."""
        loose = self.game / 'garrysmod' / name
        if loose.is_file():
            return loose.read_bytes()
        if name not in self.index:
            return None
        archive, (first, part, offset, length) = self.index[name]
        if not length:
            return first
        path = archive if part == 0x7FFF else archive.with_name(archive.name.replace('_dir.vpk', f'_{part:03d}.vpk'))
        with open(path, 'rb') as f:
            f.seek(offset)
            return first + f.read(length)


def particle_systems(data):
    """{name: {'material': its picture's material, 'children': [names]}} of a particle file (DMX, binary encoding 2)."""
    end = data.index(b'\n\0')
    if b'encoding binary 2 ' not in data[:end]:
        raise ValueError('a particle file in another encoding')
    at = end + 2

    def number(form):
        nonlocal at
        value, = struct.unpack_from('<' + form, data, at)
        at += struct.calcsize('<' + form)
        return value

    def text():
        nonlocal at
        stop = data.index(b'\0', at)
        found = data[at:stop].decode('latin-1')
        at = stop + 1
        return found
    names = [text() for _ in range(number('H'))]
    elements = []
    for _ in range(number('i')):
        kind, name = names[number('H')], text()
        at += 16  # (its id)
        elements.append((kind, name, {}))
    size = {2: 4, 3: 4, 4: 1, 7: 4, 8: 4, 9: 8, 10: 12, 11: 16, 12: 12, 13: 16, 14: 64}  # bytes of a value by its kind

    def value(kind):
        nonlocal at
        if kind == 1:
            return number('i')  # (an element)
        if kind == 5:
            return text()
        if kind == 6:
            length = number('i')
            at += length
            return None
        if kind not in size:
            raise ValueError(f'a particle file with a value of kind {kind}')
        at += size[kind]
        return None
    for _, _, found in elements:
        for _ in range(number('i')):
            name, kind = names[number('H')], number('B')
            found[name] = [value(kind - 14) for _ in range(number('i'))] if kind > 14 else value(kind)
    systems = {}
    for kind, name, found in elements:
        if kind != 'DmeParticleSystemDefinition':
            continue
        children = [elements[i][2].get('child') for i in found.get('children') or [] if i >= 0]
        systems[name.lower()] = {'material': (found.get('material') or '').lower().replace('\\', '/').removesuffix('.vmt'),
                                 'children': [elements[i][1].lower() for i in children if i is not None and i >= 0]}
    return systems


def drawn_by(systems, name, seen=()):
    """The materials of a system and of all below it."""
    if name in seen or name not in systems:
        return set()
    found = {systems[name]['material']} - {''}
    for child in systems[name]['children']:
        found |= drawn_by(systems, child, (*seen, name))
    return found


def picture_of(vmt):
    """The base texture that a material names, or None."""
    found = re.search(r'''^\s*"?\$basetexture"?\s+"?([^"\s{}]+)''', vmt.decode('latin-1'), re.I | re.M)
    return found and found.group(1).lower().replace('\\', '/').removesuffix('.vtf')


def levels(image):
    """[level][frame]: the bytes of a picture's first sizes, the largest first."""
    import vtf_hash
    size = [vtf_hash.image_bytes(image.fmt, max(1, image.w >> m), max(1, image.h >> m)) for m in range(image.mips)]
    start, found = image.data, []
    for m in range(image.mips - 1, -1, -1):  # the smallest lies first
        step = size[m] * image.faces * max(1, image.depth >> m)
        if m < SIZES and (m == 0 or min(image.w, image.h) >> m >= 32):
            found.insert(0, [image.blob[start + f * step:start + f * step + size[m]] for f in range(image.frames)])
        start += step * image.frames
    return found


def upload_hashes(vtf):
    """The renderer's hash of each frame's largest mip, as the game uploads it: XXH64, seed 0. For the first three sizes of the picture: which one is the largest
    that the game takes depends on the file's own limit and on the player's texture detail."""
    import vtf_hash
    import xxhash
    image = vtf_hash.Vtf(vtf)
    # (the first layout is the one that the picture's alpha flag asks for; compressed pictures have only one)
    return [f'0x{xxhash.xxh64_intdigest(vtf_hash.upload_candidates(image, top)[0]):016x}' for level in levels(image) for top in level]


def collect(files, log=lambda *_: None):
    """{'systems': [(texture, [hashes])], 'effects': ...}, sorted, and the materials without a picture. What a particle system of fire or smoke draws is in the first;
    in the second is what only the client's own effects draw."""
    drawn_by_systems = set()
    for name, wanted in SYSTEMS.items():
        data = files.read(name)
        if data is None:
            raise FileNotFoundError(f'{name}: not in this install')
        systems = particle_systems(data)
        for system in sorted(systems):
            if re.search(wanted, system):
                drawn = drawn_by(systems, system)
                drawn_by_systems |= {m for m in drawn if not OTHER.search(m)}
                log(f'{name}\t{system}\t{" ".join(sorted(drawn)) or "-"}')
    seen, pictures, without = set(), {}, []
    for group, materials in (('systems', drawn_by_systems), ('effects', set(MATERIALS))):
        textures = set()
        for material in sorted(materials):
            vmt = files.read(f'materials/{material}.vmt')
            texture = vmt and picture_of(vmt)
            if texture and files.read(f'materials/{texture}.vtf'):
                textures.add(texture)
            else:
                without.append(material)
        pictures[group] = [(texture, sorted(set(upload_hashes(files.read(f'materials/{texture}.vtf'))))) for texture in sorted(textures - seen)]
        seen |= textures
    return pictures, without


def lua(pictures):
    lines = ["-- MIT. Made by tools/fluid_sprites.py from the base game's files; do not edit. The renderer's hash of each picture of the game's own fire, smoke and steam",
             '-- (no picture itself): beside something that is simulated these are not drawn in RTX. Documented in sprites.lua.md beside this file.', 'return {']
    for group, textures in pictures.items():
        lines.append(f'    {group} = {{')
        for texture, hashes in textures:
            lines.append(f'        -- {texture}')
            for i in range(0, len(hashes), 6):
                lines.append('        ' + ' '.join(f'"{h}",' for h in hashes[i:i + 6]))
        lines.append('    },')
    return '\n'.join([*lines, '}', ''])


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--game', type=Path, required=True)
    parser.add_argument('--out', type=Path, default=OUTPUT)
    parser.add_argument('--check', action='store_true')
    parser.add_argument('--systems', action='store_true')
    args = parser.parse_args(argv)
    try:
        pictures, without = collect(Files(args.game), print if args.systems else lambda *_: None)
    except (OSError, ValueError, struct.error) as error:
        print(error, file=sys.stderr)
        return 1
    if args.systems:
        return 0
    count = len({h for textures in pictures.values() for _, hashes in textures for h in hashes})
    if count > MOST:
        print(f'{count} pictures: the renderer takes {MOST}', file=sys.stderr)
        return 1
    text = lua(pictures)
    if args.check:
        same = args.out.is_file() and args.out.read_text(encoding='utf-8') == text
        print(f'{args.out.name}: ' + ('current' if same else 'the install gives another list'))
        return 0 if same else 1
    args.out.write_text(text, encoding='utf-8', newline='\n')
    print(f'{args.out.name}: {sum(map(len, pictures.values()))} textures, {count} pictures' + (f'; without a picture: {" ".join(without)}' if without else ''))
    return 0


if __name__ == '__main__':
    sys.exit(main())
