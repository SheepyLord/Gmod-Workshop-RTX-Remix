"""Writes the glass part's Remix mod: one material for each tag texture (tags.py), with the pictures textures.py drew.

    python tools/glass/materials.py --out <mod folder>      writes mod.usda and materials.usda there
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import tags  # noqa: E402

RAIN = (8, 8, 256, 12)  # the pictures of rain.n: columns, rows, texels, pictures a second (textures.py)
# Light left after 48 units of glass, linear (thick glass takes the number as it is): window glass is green because of its
# iron. A pane is a quarter of a unit thick and all but clear; a shard seen along its length is sea-green.
GREEN = (.10, .45, .25)


def glass(colour=GREEN, distance=48.0, **more):
    return dict({'mdl': 'AperturePBR_Translucent', 'solid_glass': True, 'thin_walled': False, 'ior_constant': 1.517,
                 'transmittance_color': colour, 'transmittance_measurement_distance': distance,
                 'normalmap_texture': 'wave.n', 'encoding': 0}, **more)


def sheet(colour):
    """One thin sheet, whatever lies above and below it: what shards in a pile are drawn as. colour: what one of them lets through."""
    return glass(colour, 1.0, solid_glass=False, thin_walled=True, thin_wall_thickness=.3)


def solid(**more):
    return dict({'mdl': 'AperturePBR_Opacity'}, **more)


def cut(**more):
    """Opaque where the picture's alpha is over a half, nothing elsewhere."""
    return solid(use_legacy_alpha_state=False, blend_enabled=False, alpha_test_type=4, alpha_test_reference_value=.5, **more)


def aglow(**more):
    """Thin and rough: half of the light that falls on its back comes out in front, most of it straight on, so that splinters
    and crumbs shine against the light instead of standing black before it."""
    return dict({'subsurface_transmittance_color': (.36, .43, .40), 'subsurface_measurement_distance': 1.0,
                 'subsurface_single_scattering_albedo': (1.0, 1.0, 1.0), 'subsurface_volumetric_anisotropy': .35}, **more)


def laid(**more):
    """Laid on what lies behind (the tag is in rtx.decalTextures): on glass its mirror part replaces the glass's own."""
    return solid(use_legacy_alpha_state=False, blend_enabled=True, blend_type=0, inverted_blend=False, alpha_test_type=7, **more)


MATERIALS = {
    'clear': glass(),
    'green': glass((.04, .42, .16), 12.0),
    'bronze': glass((.34, .20, .11), 8.0),
    'grey': glass((.18, .19, .20), 8.0),
    'blue': glass((.08, .24, .42), 12.0),
    'frost': glass(use_diffuse_layer=True, transmittance_texture='frost.a'),
    'rain': glass(normalmap_texture='rain.n', sprite_sheet_cols=RAIN[0], sprite_sheet_rows=RAIN[1], sprite_sheet_fps=RAIN[3]),
    'edge': cut(diffuse_texture='edge.a', normalmap_texture='edge.n', reflectionroughness_texture='edge.r', encoding=0, metallic_constant=0.0, **aglow()),
    'crack': laid(diffuse_texture='crack.a', normalmap_texture='crack.n', encoding=0, metallic_constant=.9, reflection_roughness_constant=.08),
    'crush': cut(diffuse_texture='crush.a', normalmap_texture='crush.n', encoding=0, metallic_constant=0.0, reflection_roughness_constant=.32, **aglow()),
    'craze': glass(use_diffuse_layer=True, transmittance_texture='craze.a', normalmap_texture='craze.n'),
    'pile': cut(diffuse_texture='pile.a', normalmap_texture='pile.n', metallic_texture='pile.m', encoding=0, reflection_roughness_constant=.17, **aglow()),
    # a die against the light is as bright as what is behind it
    'crumb': solid(diffuse_texture='crumb.a', metallic_texture='crumb.m', reflectionroughness_texture='crumb.r', **aglow(subsurface_transmittance_color=(.74, .84, .80))),
    'wire': cut(diffuse_texture='wire.a', metallic_constant=1.0, reflection_roughness_constant=.38),
    'lying': sheet((.965, .99, .978)),
    'lying_green': sheet((.84, .965, .91)),
    'lying_bronze': sheet((.92, .89, .85)),
    'lying_grey': sheet((.88, .885, .89)),
    'lying_blue': sheet((.88, .93, .96)),
}
TYPES = {'thin_wall_thickness': 'float', 'subsurface_transmittance_color': 'color3f', 'subsurface_single_scattering_albedo': 'color3f', 'ior_constant': 'float', 'transmittance_color': 'color3f', 'diffuse_color_constant': 'color3f', 'emissive_color_constant': 'color3f',
         'encoding': 'int', 'blend_type': 'int', 'alpha_test_type': 'int',
         'sprite_sheet_cols': 'int', 'sprite_sheet_rows': 'int', 'sprite_sheet_fps': 'int'}


# Pictures that may come when they are first drawn. The others wait in memory (9 MB): a break is over before one has streamed in.
LATER = {'rain', 'frost', 'wire'}


def line(name, value):
    if name.endswith('_texture'):
        return f'asset inputs:{name} = @./textures/{value}.rtex.dds@'
    if isinstance(value, bool):
        return f'bool inputs:{name} = {int(value)}'
    kind = TYPES.get(name, 'float')
    if isinstance(value, tuple):
        return f'{kind} inputs:{name} = (' + ', '.join('%g' % v for v in value) + ')'
    return f'{kind} inputs:{name} = {value:g}'


def layer(materials=None) -> str:
    out = ['#usda 1.0', '(', '    doc = "The glass add-on\'s materials, one for each tag texture (tools/glass/materials.py). MIT."', '    upAxis = "Z"', ')', '',
           'over "RootNode"', '{', '    over "Looks"', '    {']
    for name, inputs in (materials or MATERIALS).items():
        inputs = dict(inputs)
        mdl = inputs.pop('mdl')
        out += [f'        # nlglass/{name}: {tags.TAGS.get(name, "for a test")}', f'        over "mat_{tags.texture_hash(name)}"', '        {', '            over "Shader"', '            {',
                f'                uniform asset info:mdl:sourceAsset = @{mdl}.mdl@', f'                uniform token info:mdl:sourceAsset:subIdentifier = "{mdl}"',
                f'                bool inputs:preload_textures = {int(name not in LATER)}']
        out += ['                ' + line(k, v) for k, v in inputs.items()]
        out += ['            }', '        }', '']
    return '\n'.join(out[:-1] + ['    }', '}', ''])


MOD = '''#usda 1.0
(
    customLayerData = {
        string lightspeed_game_name = "Garry's Mod (x64)"
        string lightspeed_layer_type = "replacement"
        string lightspeed_mod_name = "Glass for Garry's Mod RTX"
        string lightspeed_mod_version = "1.0.0"
    }
    doc = "Written by tools/glass/materials.py; edits are overwritten."
    metersPerUnit = 0.01
    subLayers = [
        @./materials.usda@
    ]
    timeCodesPerSecond = 24
    upAxis = "Z"
)
'''


def write(folder: Path, materials=None) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    (folder / 'mod.usda').write_text(MOD, encoding='utf-8', newline='\n')
    (folder / 'materials.usda').write_text(layer(materials), encoding='utf-8', newline='\n')


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args(argv)
    write(args.out)
    print(f'{args.out}: {len(MATERIALS)} materials')
    return 0


if __name__ == '__main__':
    sys.exit(main())
