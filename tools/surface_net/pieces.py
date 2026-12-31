"""Lets the teachers judge pieces of the training materials, as the student will see them.

A material's measured maps say what it is, not what its colours give away, and a small network that learns from them
alone keeps little of what the teachers can tell. "cut" makes the pictures: turned and scaled pieces of the materials
that are not held out, made to look like game textures. "judge" writes what one teacher says of them, and on request
of the game pictures too. merge.py makes one judgement out of several teachers', and student.py learns from it.
"""
import argparse
import random
import time

import torch

import common
import lessons
import teach
from common import crop, degrade, tone

KIND = (0, 1, 2, 2)  # the kind of game picture a piece of each group stands for: world, prop, weapon, add-on's own


def cut(paths, out, each, seed):
    """Writes each[k] pieces of every training material of group k, in a random order."""
    dev = common.dev
    X, fam, hasM, hold, grp = lessons.materials(paths)
    Q = teach.Call(X)
    torch.manual_seed(seed)
    g = random.Random(seed)
    Y = []
    kind = []
    t0 = time.time()
    for k, n in enumerate(each):
        ids = torch.nonzero(~hold & (grp == k) & ((fam >= 0) | (k > 0)))[:, 0].repeat(n)
        ids = ids[torch.randperm(len(ids), device=dev)]
        for part in ids.split(96):
            rgb, s, _, _ = crop(Q, part, g)
            # the add-ons' textures are game pictures already
            x = tone(rgb, .85, 1.2, .94, 1.06) if k == 3 else degrade(rgb, s, g)
            Y.append((x.clamp(0, 1) * 255).round().byte().permute(0, 2, 3, 1).cpu())
        kind += [KIND[k]] * len(ids)
        print('group', k, len(ids), 'pieces', '%.0f s' % (time.time() - t0), flush=True)
    order = torch.randperm(len(kind))
    torch.save(dict(Y=torch.cat(Y)[order], kind=torch.tensor(kind)[order]), out)
    print('CUT', len(kind), flush=True)


def judge(paths, teacher, pieces, out, games):
    """Writes the teacher's judgement of the pieces to out and, if games names a file, that of the game pictures."""
    net = teach.load(teacher)
    t0 = time.time()
    if games:
        Y, yf, wt, te, kind, nrev = lessons.games(paths)
        soft = teach.judgement(net, Y, mirrored=True)
        torch.save(dict(soft, y=yf.cpu(), w=wt.cpu(), te=te.cpu(), kind=kind.cpu(), nrev=nrev), games)
        print('game pictures', len(Y), '%.0f s' % (time.time() - t0), flush=True)
    Y = torch.load(pieces, mmap=True)['Y']
    torch.save(teach.judgement(net, Y, mirrored=False), out)
    print('JUDGED', len(Y), '%.0f s' % (time.time() - t0), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Let the teachers judge pieces of the training materials.')
    sub = parser.add_subparsers(dest='step', required=True)
    p = sub.add_parser('cut', help='make the pieces')
    p.add_argument('out', help='the pieces, .pt')
    p.add_argument('--each', type=int, nargs=4, default=[2, 2, 4, 6],
                   help="pieces of every scan, prop, weapon and add-on's texture")
    p.add_argument('--seed', type=int, default=9)
    lessons.add_paths(p)
    p = sub.add_parser('judge', help='write what a teacher says of them')
    p.add_argument('teacher', help='a teacher, .pt')
    p.add_argument('pieces', help='what "cut" wrote')
    p.add_argument('out', help='the judgement, .pt')
    p.add_argument('--games', help='judge the game pictures too and write that here')
    lessons.add_paths(p)
    args = parser.parse_args()
    if args.step == 'cut':
        cut(args, args.out, args.each, args.seed)
    else:
        judge(args, args.teacher, args.pieces, args.out, args.games)
