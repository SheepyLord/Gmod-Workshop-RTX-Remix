"""One judgement out of several teachers': the mean of what they say, unsure where they differ."""
import argparse

import torch


def merge(all_):
    """The mean of files teach.py or pieces.py wrote. Where they differ about roughness, its uncertainty grows by that
    much.
    """
    def each(k):
        return torch.stack([s[k].float() for s in all_])

    out = dict(all_[0])
    out['P'] = each('P').mean(0)
    out['f'] = torch.logsumexp(torch.stack([torch.log_softmax(s['f'].float(), 1) for s in all_]), 0).half()
    out['m'] = each('m').mean(0).half()
    r = each('r')
    out['r'] = r.mean(0).half()
    out['v'] = (each('v').amax(0) + r.amax(0) - r.amin(0)).half()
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
    parser = argparse.ArgumentParser(description="Merge teachers' judgements of the same pictures.")
    parser.add_argument('judgements', nargs='+')
    parser.add_argument('--out', required=True, help='the merged judgement, written')
    args = parser.parse_args()
    judgements = [torch.load(p) for p in args.judgements]
    merged = merge(judgements)
    if 'te' in merged:  # the pieces of materials have no reviewed family
        for name, soft in zip(args.judgements + ['together'], judgements + [merged]):
            report(name, soft)
    torch.save(merged, args.out)
