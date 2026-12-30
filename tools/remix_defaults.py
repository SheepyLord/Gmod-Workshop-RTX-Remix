"""Merges Remix config files into the one defaults layer a runtime package ships (ADR 0021). Later
files win key by key, so passing the classic install's dxvk.conf, rtx.conf and user.conf in that order
reproduced its precedence (user.conf over rtx.conf over dxvk.conf) in a single file; the shipped layer
(packages/runtime/layers/classic_remix_defaults.conf) is now regenerated from itself. A few options are
pinned whatever the files say (PINNED). Reads only its inputs; writes the one output file."""
import argparse
import re
import sys
from pathlib import Path


def read_conf(path: Path) -> dict:
    """`key = value` lines in file order; '#' comments and blank lines skipped; a repeated key keeps
    its first position and its last value, as the runtime's parser does."""
    values = {}
    for line in path.read_text(encoding='utf-8', errors='replace').splitlines():
        text = line.strip()
        if not text or text.startswith('#') or '=' not in text:
            continue
        key, value = text.split('=', 1)
        values[key.strip()] = value.strip()
    return values


HASH = re.compile(r'^-?0x[0-9A-Fa-f]+$')


def hash_tokens(value: str):
    """The tokens of a texture-hash set (`0x..` adds, `-0x..` removes), or None for any other value."""
    tokens = [t.strip() for t in value.split(',') if t.strip()]
    return tokens if tokens and all(HASH.match(t) for t in tokens) else None


def merge(paths: list[Path]) -> tuple[dict, dict]:
    """Later files win, except texture-hash sets (rtx.*Textures and the like): Remix combines those
    across layers, each stronger layer adding its hashes and removing its `-0x..` ones. They are
    combined the same way here, keeping the net removals as `-` tokens."""
    merged, origin, sets = {}, {}, {}
    for path in paths:
        for key, value in read_conf(path).items():
            tokens = hash_tokens(value)
            if tokens is not None and (key in sets or key not in merged):
                adds, removes = sets.setdefault(key, ({}, {}))
                for token in tokens:
                    digest = token.lstrip('-').lower()
                    if token.startswith('-'):
                        adds.pop(digest, None)
                        removes[digest] = token.lstrip('-')
                    else:
                        removes.pop(digest, None)
                        adds[digest] = token
                merged[key] = ', '.join(list(adds.values()) + ['-' + h for h in removes.values()])
            else:
                sets.pop(key, None)
                merged[key] = value
            origin[key] = path.name
    return merged, origin


# Options that depend on the player's GPU, which the classic install (an RTX 5090's) cannot decide for
# everyone (ADR 0037): frame generation stays off, and a player who turns DLSS-G on gets one generated
# frame (2x), which RTX 40 supports. DLSS-G at 3x crashed RTX 30, RTX 40 and AMD GPUs at start, and Remix's
# menu hides the multiplier where multi-frame generation is unsupported, so it could not be changed.
GPU_DEPENDENT = {'rtx.frameGenerationType': '0', 'rtx.dlfg.enable': 'False', 'rtx.dlfg.maxInterpolatedFrames': '1'}

# Shared player texture captures also affect arms, NPCs and ragdolls. First-person proxies own
# private texture categories instead (ADR 0043).
PLAYER_CATEGORIES = {'rtx.playerModelTextures': '', 'rtx.playerModelBodyTextures': '',
                     'rtx.playerModel.enableInPrimarySpace': 'False'}

# Those private copies are the local player's at any distance from the body copy (GitHub issues 39 and 40,
# ADR 0393, a guard). Remix keeps a player-model piece out of the camera's view only within 34 units across and 64 up
# or down of the body piece it finds, measured between the pieces' transforms (the first bone for a model skinned on
# the GPU, the map's origin for one skinned on the CPU); the test tells Portal's held gun from the guns on pedestals,
# and in GMod nothing but the copies carries these categories.
PLAYER_DETECTION = {'rtx.playerModel.horizontalDetectionDistance': '1000000',
                    'rtx.playerModel.verticalDetectionDistance': '1000000'}

# Path bounces default to 1 to 12, as in the runtime's metadata and graphics presets (ADR 0051),
# whatever the merged files say.
PATH_BOUNCES = {'rtx.pathMinBounces': '1', 'rtx.pathMaxBounces': '12'}

# Source eyes get Remix's eye shading (the iris, eyeball normals): the RTX fixes hand each eye's iris projection to
# the runtime, whose own default leaves the shading off, as the classic install did, so no iris ever showed
# (GitHub issue 1, ADR 0220).
EYES = {'rtx.eye.enable': 'True'}

# NVIDIA's radiance cache learns the light itself, as NVIDIA's own library has it. The renderer lets it learn the light divided by what
# a surface reflects, which it takes times the opacity: a see-through texel, as at the tips of a character's hair, reflects next to
# nothing and shows all that lies behind it. Up to 250 times the light there upset the whole cache, and the shade around lost the
# warm light that bounces into it, more with every look round the map (ADR 0730).
RADIANCE_CACHE = {'rtx.neuralRadianceCache.learnIrradiance': 'False'}

# Pictures that the game draws only in the air: smoke, dust, spray, spit, rain. The classic install had marked them as decals, because the
# renderer drew every see-through sprite black; since it lights them they are sprites. Remix paints a decal on whatever lies behind it, however far
# away (resolveDecalAtSurface in geometry_resolver.slangh asks no distance), so the smoke of an explosion over a lake stood on the water as a
# hill of brown and black, and before a wall as a stain on it. In both lists a picture is a decal: they leave that one, whatever the merged files
# say. Remix's hash of each (XXH64 of the largest picture as the game uploads it) with its place among the game's materials; named from
# the base game's archives, where no decal or overlay uses them.
SPRITES = {
    '0x2CB02C7BB3702A1F': 'particle/particle_noisesphere',  # the smoke of explosions, muzzles and bullet hits
    '0xF12275CBAFC9CA75': 'particle/particle_smokegrenade',
    '0xFFC88527F4693A87': 'particle/particle_glow_04',
    '0x4D1A0BDA56370C3B': 'particle/rain',
    '0xA4F23219B697D8D1': 'effects/splash1',  # and effects/blood_puff, blood_gore, blood_drop
    '0xE1F68FFEDA8F8E33': 'effects/splash3',
    '0x4A155C868C9A821D': 'effects/fleck_antlion2',
    '0x8D00F16BB7C124FB': 'sprites/bigspit',  # its three frames
    '0xCBA237260BC67581': 'sprites/bigspit',
    '0x3CAB89A1ACBF92FA': 'sprites/bigspit',
}


def file_sprites(values: dict) -> None:
    """Takes the SPRITES out of every decal list and puts them into the particle list, as the generator's last word."""
    sprites = {h.lower(): h for h in SPRITES}
    for key in [k for k in values if k.startswith('rtx.') and 'decaltextures' in k.lower()]:
        tokens = hash_tokens(values[key])
        if tokens:
            values[key] = ', '.join(t for t in tokens if t.lstrip('-').lower() not in sprites)
    tokens = [t for t in hash_tokens(values.get('rtx.particleTextures', '')) or [] if t.lower() not in {'-' + h for h in sprites}]
    adds = [t for t in tokens if not t.startswith('-')]
    there = {t.lower() for t in adds}
    # (removals last, as merge() writes them: the layer is regenerated from itself)
    values['rtx.particleTextures'] = ', '.join(adds + [h for low, h in sprites.items() if low not in there] + [t for t in tokens if t.startswith('-')])


PINNED = GPU_DEPENDENT | PLAYER_CATEGORIES | PLAYER_DETECTION | PATH_BOUNCES | EYES | RADIANCE_CACHE

# Options no runtime this package has shipped declares, left out of the layer (R2, ADR 0447). The classic install's
# own runtime ignored them as well when R2 measured it (2026-10-29), so they did not shape that picture: fourteen came
# from the RTX fixes' stock dxvk.conf, written for NVIDIA's Remix before the gmod fork replaced its auto exposure, local
# tonemapper and ACES finish (2026-06-21) and, for the bloom pair, before NVIDIA replaced that bloom (2024-06-10);
# rtx.occluderTextures is the sky-occluder category of another branch's nightly runtime, which the classic install ran
# until 2026-10-25. Kept, a runtime that declared one of these names again (NVIDIA's still has twelve of them) would
# start using values the classic install no longer used.
INERT = frozenset({
    'rtx.autoExposure.evMinValue', 'rtx.autoExposure.evMaxValue', 'rtx.autoExposure.useExposureCompensation',
    'rtx.autoExposure.exposureWeightCurve0', 'rtx.autoExposure.exposureWeightCurve1',
    'rtx.autoExposure.exposureWeightCurve3', 'rtx.autoExposure.exposureWeightCurve4',
    'rtx.localtonemap.boostLocalContrast', 'rtx.localtonemap.exposure', 'rtx.localtonemap.exposurePreferenceSigma',
    'rtx.localtonemap.highlights', 'rtx.tonemap.finalizeWithACES', 'rtx.bloom.sigma', 'rtx.bloom.intensity',
    'rtx.occluderTextures',
})


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('inputs', nargs='+', type=Path, help='config files, weakest first')
    parser.add_argument('--out', type=Path, required=True, help='the merged layer to write')
    args = parser.parse_args(argv)
    missing = [str(p) for p in args.inputs if not p.is_file()]
    if missing:
        print('error: missing ' + ', '.join(missing), file=sys.stderr)
        return 1
    merged, origin = merge(args.inputs)
    for key in INERT:
        merged.pop(key, None)
        origin.pop(key, None)
    for key, value in PINNED.items():
        merged[key] = value
        origin[key] = 'remix_defaults.py'
    file_sprites(merged)
    origin.setdefault('rtx.particleTextures', 'remix_defaults.py')
    header = ['# Remix defaults for the native loader package, merged by tools/remix_defaults.py (ADR 0021).',
              '# Sources, weakest first: ' + ', '.join(p.name for p in args.inputs) + '.',
              '# Frame generation is left off and at one generated frame: it depends on the GPU (ADR 0037).',
              '# Player texture categories are assigned to private local-body proxies (ADR 0043).',
              "# Source eyes use Remix's eye shading, so their irises show (ADR 0220).",
              "# Options no runtime of this package declares are left out; the classic install's ignored them too (ADR 0447).",
              '# Smoke, dust, spray and rain are sprites, not decals (ADR 0571).',
              '# The radiance cache learns the light itself, not the light divided by a surface\'s colour (ADR 0730).',
              '# The player\'s own rtx.conf and user.conf in the game folder override every value here.']
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text('\n'.join(header + [f'{k} = {v}'.rstrip() for k, v in merged.items()]) + '\n', encoding='utf-8', newline='\n')
    counts = {}
    for name in origin.values():
        counts[name] = counts.get(name, 0) + 1
    print(f'{args.out}: {len(merged)} settings (' + ', '.join(f'{n} from {c}' for c, n in counts.items()) + ')')
    return 0


if __name__ == '__main__':
    sys.exit(main())
