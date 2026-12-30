"""How names and the picture are weighed against each other: fits the struct Weighing in surface_net.cpp.

Every sample is a reviewed texture: what it is, what its names said and where they said it, and the network's shares of
the families. A right claim counts 1, a claim of a family that looks alike .6, silence 0, a wrong claim -2, and a wrong
claim of metal, tile or marble -6: nothing is better than something wrong. How often each kind of word is right is
counted, not fitted.
"""
import argparse
import random
from collections import Counter

import numpy as np

import weighing
from common import FAM

ID = {f: i for i, f in enumerate(FAM)}
ALIKE = [('concrete', 'plaster'), ('concrete', 'asphalt'), ('concrete', 'stone'), ('brick', 'stone'), ('stone', 'ground'),
         ('asphalt', 'ground'), ('fabric', 'paper'), ('painted', 'plastic'), ('metal', 'painted'), ('tile', 'marble'),
         ('plaster', 'paper'), ('asphalt', 'stone')]
SHINY = {ID[f] for f in ('metal', 'tile', 'marble')}
NOTHING = {ID['skin'], ID['other']}
WEAK = {'Object', 'SurfaceProp', 'ModelProp'}
# the first network's numbers (weighing.py), and the ranges they are sought in
OWN = ('place', 'substance', 'folder', 'object', 'surfaceProp', 'modelProp', 'weight', 'chance', 'enough', 'contradicted',
       'dull', 'shiny', 'silences', 'aloneDull', 'aloneShiny')
START = {k[0].upper() + k[1:]: weighing.FIRST[k] for k in OWN}
SOURCES = ('Place', 'Substance', 'Folder', 'Object', 'SurfaceProp', 'ModelProp')
RANGE = {'Weight': (.2, 1.2), 'Chance': (.1, .45), 'Enough': (.4, .75), 'Contradicted': (.01, .15), 'Dull': (.6, .97),
         'Shiny': (.85, .99), 'Silences': (.5, 1.01), 'AloneDull': (.5, .97), 'AloneShiny': (.85, .99)}


def near_table():
    table = np.eye(len(FAM))
    for a, b in ALIKE:
        table[ID[a], ID[b]] = table[ID[b], ID[a]] = .6
    return table


NEAR = near_table()


def decide(q, told, source, best, share, agree):
    """The family claimed, or -1. told: -1 without a word."""
    if told < 0:
        return -1 if best in NOTHING or share < (q['AloneShiny'] if best in SHINY else q['AloneDull']) else best
    if told == ID['other']:
        return -1
    if agree < q['Contradicted'] and best not in NOTHING:
        if source in WEAK and share >= (q['Shiny'] if best in SHINY else q['Dull']):
            return best
        if source not in WEAK and share >= q['Silences']:
            return -1
    odds = q[source] / (1 - q[source]) * (max(agree, .01) / q['Chance'])**q['Weight']
    return -1 if odds / (1 + odds) < q['Enough'] else told


def judge(q, samples):
    """The mean worth of a decision, and the shares of what came out."""
    count = Counter()
    for true, told, source, best, share, agree in samples:
        got = decide(q, told, source, best, share, agree)
        if got < 0:
            count['silent'] += 1
        elif got == true:
            count['right'] += 1
        elif NEAR[got, true] > 0:
            count['near'] += 1
        else:
            count['wrong shine' if got in SHINY and true not in SHINY else 'wrong'] += 1
    n = max(len(samples), 1)
    worth = (count['right'] + .6 * count['near'] - 2 * count['wrong'] - 6 * count['wrong shine']) / n
    return worth, ', '.join('%s %.1f %%' % (k, 100 * count[k] / n) for k in ('right', 'near', 'silent', 'wrong', 'wrong shine'))


def trust(samples):
    """How often a word of each kind names the family or one that looks alike; ten words of each kind are taken as given."""
    out = {}
    for source in SOURCES:
        words = [NEAR[told, true] > 0 for true, told, s, *_ in samples if s == source and told >= 0 and told != ID['other']]
        out[source] = min((sum(words) + 10 * START[source]) / (len(words) + 10), .97)
    return out


def fit(held, learned, tries, seed=1):
    """Tries changes of a few constants at a time; the maps the network learned from count a third."""
    def worth(q):
        return judge(q, held)[0] + .35 * judge(q, learned)[0]

    g = random.Random(seed)
    q = dict(START, **trust(held + learned))
    best = worth(q)
    for _ in range(tries):
        new = dict(q)
        for k in g.sample(list(RANGE), g.choice((1, 2, 3, 5))):
            low, high = RANGE[k]
            new[k] = min(high, max(low, new[k] + g.gauss(0, .18) * (high - low))) if g.random() < .7 else g.uniform(low, high)
        w = worth(new)
        if w > best:
            best, q = w, new
    return q


def load(path):
    """The samples of the held-out maps and of the others: arrays held, true, told, source, P (picture x family)."""
    z = np.load(path)
    out = {True: [], False: []}
    for held, true, told, source, p in zip(z['held'], z['true'], z['told'], z['source'], z['P']):
        best = int(p.argmax())
        out[bool(held)].append((int(true), int(told), str(source), best, float(p[best]), float(p @ NEAR[told]) if told >= 0 else 0.))
    return out[True], out[False]


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Fit how names and picture are weighed.')
    parser.add_argument('samples', help='.npz with held, true, told, source and P')
    parser.add_argument('--tries', type=int, default=1500)
    parser.add_argument('--net', nargs=2, metavar=('IN', 'OUT'), help='write the fitted numbers into a network file')
    args = parser.parse_args()
    held, learned = load(args.samples)
    names = dict(START, Weight=0, Contradicted=0, AloneDull=2, AloneShiny=2)
    fitted = fit(held, learned, args.tries)
    for name, q in (('names only', names), ('as it is', START), ('fitted', fitted)):
        for part, samples in (('held out', held), ('learned from', learned)):
            print('%-10s %-12s %.3f  %s' % ((name, part) + judge(q, samples)))
    print({k: round(float(v), 3) for k, v in fitted.items()})
    if args.net:
        with open(args.net[0], 'rb') as f:
            weights, own = weighing.read(f.read())
        own = dict(own or {}, **{k: float(fitted[k[0].upper() + k[1:]]) for k in OWN})
        with open(args.net[1], 'wb') as f:
            f.write(weighing.write(weights, own))
        print('written', args.net[1])
