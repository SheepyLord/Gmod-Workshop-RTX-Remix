"""One judgement out of two teachers': the mean of what they say, unsure where they differ."""
import argparse

import torch


def merge(a, b):
    """The mean of two files teach.py wrote. Where they differ about roughness, its uncertainty grows by that much."""
    out = dict(a)
    out['P'] = (a['P'].float() + b['P'].float()) / 2
    logs = [torch.log_softmax(s['f'].float(), 1) for s in (a, b)]
    out['f'] = torch.logsumexp(torch.stack(logs), 0).half()
    out['m'] = ((a['m'].float() + b['m'].float()) / 2).half()
    out['r'] = ((a['r'].float() + b['r'].float()) / 2).half()
    apart = (a['r'].float() - b['r'].float()).abs()
    out['v'] = (torch.maximum(a['v'].float(), b['v'].float()) + apart).half()
    return out


def report(name, soft):
    """How often it names a held-out game picture right, by how sure it is."""
    held = soft['te'] & (soft['y'] >= 0)
    p, k = soft['P'][held].float().max(1)
    ok = k == soft['y'][held]
    print(name, 'right %.3f' % ok.float().mean(), ' '.join(
        '>%.2f %.0f%% right %.3f' % (t, 100 * (p > t).float().mean(), ok[p > t].float().mean())
        for t in (.5, .7, .85, .95)))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description="Merge two teachers' judgements.")
    parser.add_argument('first')
    parser.add_argument('second')
    parser.add_argument('out')
    args = parser.parse_args()
    first, second = torch.load(args.first), torch.load(args.second)
    both = merge(first, second)
    for name, soft in (('first', first), ('second', second), ('both', both)):
        report(name, soft)
    torch.save(both, args.out)
