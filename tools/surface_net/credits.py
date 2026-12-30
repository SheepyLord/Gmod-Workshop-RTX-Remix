"""Writes CREDITS.tsv: title, author and address of everything under CC-BY that the network learned from."""
import argparse
import json
import re

HEAD = """# The network in rtx_surface_net.dat learned from the textures of these works (tools/surface_net). Each is under the Creative
# Commons Attribution licence (CC BY 4.0, https://creativecommons.org/licenses/by/4.0/). Their textures were scaled down, cut, turned
# and recoloured for the training; none of them is in this repository or in the RTX package.
# title<TAB>author<TAB>address
"""


def plain(text):
    return re.sub(r'\s+', ' ', text or '').strip()


def works(objects, materials):
    """One row for each work, sorted by title; a model has several atlases but is one work."""
    rows = {}
    for m in objects:
        if m['licence'] == 'by':
            rows[m['link']] = (plain(m['title']), plain(', '.join(m['authors'])), 'https://sketchfab.com/3d-models/' + m['link'])
    for m in materials:
        if m['licence'] == 'CC-BY':
            rows[m['name']] = (plain(m['name'].removeprefix('ms_')), plain(', '.join(m['authors'])), m['link'])
    return sorted(rows.values(), key=lambda r: (r[0].lower(), r))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Write the credits of the works under CC-BY.')
    parser.add_argument('objects', help='ob.json of objects.py')
    parser.add_argument('materials', help='ms.json of scans.py')
    parser.add_argument('out', help='CREDITS.tsv')
    args = parser.parse_args()
    with open(args.objects, encoding='utf-8') as f, open(args.materials, encoding='utf-8') as g:
        rows = works(json.load(f), json.load(g))
    with open(args.out, 'w', encoding='utf-8', newline='\n') as f:
        f.write(HEAD + ''.join('\t'.join(r) + '\n' for r in rows))
    print(len(rows), 'works by', len({r[1] for r in rows}), 'authors')
