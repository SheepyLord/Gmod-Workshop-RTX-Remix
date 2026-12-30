"""The numbers that belong to one network: how names and its picture are weighed, and how much of what it sees counts.

They are the struct Weighing of the converter's surface_net.cpp, in its order. The first network's stand there; a later
network carries its own behind its weights in rtx_surface_net.dat, so that a better one needs no new module.
"""
import argparse
import math
import struct
import zlib

MARK = 0x4E534C4E
FAMILIES, PLANES = 18, 21  # what the last two layers give
FIRST = {
    # how often each kind of word is right
    'place': .71, 'substance': .94, 'folder': .94, 'object': .88, 'surfaceProp': .81, 'modelProp': .82,
    # the picture's say, and the agreement that changes nothing
    'weight': 1.2, 'chance': .205,
    # less sure than this: nothing is claimed; less agreement than this contradicts a word
    'enough': .59, 'contradicted': .123,
    # from here on the picture's own claim takes a weak word's place; a strong word it only silences
    'dull': .90, 'shiny': .88, 'silences': .83,
    # where there is no word at all
    'aloneDull': .59, 'aloneShiny': .85,
    # from here on the picture alone finds metal on weapons and gear, above 1: never; and nothing darker than about this
    'metalFrom': 2., 'metalBright': .37,
    # the spread of its roughness up to which it is sure, and from which on it knows nothing
    'spreadSure': .08, 'spreadUnsure': .22,
    # how far the roughness goes to what it saw where it is sure: towards shine, and away from it
    'down': .3, 'up': .5,
}


def weights_end(data):
    """Where the weights of a network's file end: what its header says it holds."""
    mark, layout, a, b, c, d, e, *many = struct.unpack_from('<II9H', data)
    if mark != MARK or layout not in (1, 2):
        raise ValueError('not a network file')

    def conv(i, o):  # a scale and a bias for every output, 8 bits a weight; layout 2 adds the extras of the middle one
        return o * 8 + o * i * 9 if layout == 1 else o * 16 + o * i * 10

    def line(i, o):
        return o * 8 + o * i

    size = conv(5, a) + (conv(a, b) if layout == 1 else 0) + conv(b, c) + conv(c, d) + conv(d, e)
    size += sum(n * conv(w, w) for n, w in zip(many, (b, c, d, e)))
    size += line(2 * e, e) + conv(e, d) + conv(d, d) + conv(d, c) + conv(c, c) + conv(c, b) + conv(b, b)
    return struct.calcsize('<II9H%df' % FAMILIES) + size + line(b, PLANES) + line(e, FAMILIES)


def read(data):
    """The file's weights, and its own numbers or None."""
    if zlib.crc32(data[:-4]) != struct.unpack('<I', data[-4:])[0]:
        raise ValueError('the file is damaged')
    end, rest = weights_end(data), data[weights_end(data):-4]
    if not rest:
        return data[:end], None
    if len(rest) != 4 * len(FIRST):
        raise ValueError('the file has something else behind its weights')
    return data[:end], dict(zip(FIRST, struct.unpack('<%df' % len(FIRST), rest)))


def write(weights, numbers):
    """The file with these numbers; what is not named stays the first network's."""
    unknown = set(numbers) - set(FIRST)
    if unknown:
        raise ValueError('no such number: ' + ', '.join(sorted(unknown)))
    q = dict(FIRST, **numbers)
    if not all(math.isfinite(x) and 0 < x <= 2 for x in q.values()):
        raise ValueError('a number is out of its range')
    if max(q[k] for k in ('place', 'substance', 'folder', 'object', 'surfaceProp', 'modelProp', 'aloneDull',
                          'aloneShiny')) >= 1 or max(q['down'], q['up']) > 1 or q['spreadUnsure'] <= q['spreadSure']:
        raise ValueError('these numbers do not go together')
    body = weights + struct.pack('<%df' % len(FIRST), *q.values())
    return body + struct.pack('<I', zlib.crc32(body))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Show or write the numbers that a network brings.')
    parser.add_argument('net', help='rtx_surface_net.dat')
    parser.add_argument('out', nargs='?', help='where to write it with other numbers')
    parser.add_argument('numbers', nargs='*', metavar='name=value')
    args = parser.parse_args()
    with open(args.net, 'rb') as f:
        held, own = read(f.read())
    if args.out:
        own = dict(own or {}, **{k: float(v) for k, v in (n.split('=') for n in args.numbers)})
        with open(args.out, 'wb') as f:
            f.write(write(held, own))
    print(len(held), 'bytes of weights;', 'its own numbers' if own else "the first network's numbers")
    for name, value in dict(FIRST, **(own or {})).items():
        print('  %-13s %.4g' % (name, value))
