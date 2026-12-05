"""Texture archives for a Remix mod (ADR 0340): a mod folder's DDS files in a few stored .usdz archives.

A Workshop content package lists every file it deploys in its manifest, and the released native loaders read at
most 1 MiB of it: about 8,000 files with the shortest names, 6,600 with Site 19's. The RTX package's runtime
(patch 0138) also finds a DDS a mod references in the .usdz archives at the mod's top folder, read where it lies,
so a large mod ships its textures as a few archives, a file type every loader already deploys.

    python texture_archives.py pack MOD --out OUT [--max-bytes N] [--prefix textures] [--link] [--json]
    python texture_archives.py verify FOLDER [--against MOD] [--json]
    python texture_archives.py list ARCHIVE [--json]

An archive is what the USDZ specification asks: stored members (no compression, no encryption), each member's
data on 64 bytes (the local extra field pads it, id 0x1986 as USD's writer uses), a USD layer first, no ZIP64.
`read` takes an archive by the rules the runtime reads it by (rtx_usdz_archive.h). Standard library only;
imported by check_pack.py and the repository's tests.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import struct
import sys
import zlib

DDS = ".dds"
ALIGN = 64
MAX_BYTES = 1 << 30
ZIP32 = 0xFFFFFFFF
CHUNK = 8 << 20
MAX_DIRECTORY = 64 << 20
LOCAL = struct.Struct("<IHHHHHIIIHH")
CENTRAL = struct.Struct("<IHHHHHHIIIHHHHHII")
END = struct.Struct("<IHHHHIIH")
LOCAL_SIG, CENTRAL_SIG, END_SIG = 0x04034B50, 0x02014B50, 0x06054B50
ZIP64_LOCATOR = b"PK\x06\x07"
DOS_DATE = (0 << 9) | (1 << 5) | 1  # 1980-01-01, the earliest date a zip records
PAD_ID = 0x1986
LAYER = ('#usda 1.0\n(\n    doc = "The textures of this Remix mod, which the RTX runtime reads from this archive '
         '(ADR 0340 of the GMod native loader project)."\n)\n')
ARCHIVE_NAME = re.compile(r"^(?P<prefix>[A-Za-z0-9_.-]+)-(?P<n>\d+)\.usd[az]$", re.I)


class ArchiveError(Exception):
    """An archive the runtime refuses whole."""


class PackError(Exception):
    """Something pack refuses to do."""


class Member:
    __slots__ = ("name", "header", "data", "size", "crc", "archive")

    def __init__(self, name, header, size, crc, archive):
        self.name, self.header, self.size, self.crc, self.archive = name, header, size, crc, archive
        self.data = None


def key(path: str) -> str:
    """The name a member is found by, as the runtime makes it: lower case (ASCII), '/' between folders, no
    leading "./" or '/', no "./" segment inside."""
    out = "".join("/" if c == "\\" else chr(ord(c) + 32) if "A" <= c <= "Z" else c for c in path)
    while "/./" in out:
        out = out.replace("/./", "/")
    start = 0
    while start < len(out):
        if out.startswith("./", start):
            start += 2
        elif out[start] == "/":
            start += 1
        else:
            break
    return out[start:]


def natural(name: str):
    """Natural order, as the runtime sorts the archives of a folder (StrCmpLogicalW): numbers by value."""
    return [(0, int(part), "") if part.isdigit() else (1, 0, part.lower()) for part in re.split(r"(\d+)", name) if part]


def read(path: str, data_offsets: bool = True):
    """The stored members the runtime serves from an archive, by key, and those it leaves out as (name, why).

    data_offsets: also read each member's local header for where its data starts (Member.data); a local header
    that is not a stored member's is then an ArchiveError, where the runtime would only fail that texture."""
    with open(path, "rb") as fh:
        fh.seek(0, os.SEEK_END)
        size = fh.tell()
        if size < END.size:
            raise ArchiveError("it is too short for a zip archive")
        tail_size = min(size, END.size + 0xFFFF)
        fh.seek(size - tail_size)
        tail = fh.read(tail_size)
        record = None
        for at in range(len(tail) - END.size, -1, -1):
            if tail[at:at + 4] == b"PK\x05\x06" and at + END.size + struct.unpack_from("<H", tail, at + 20)[0] == len(tail):
                record = at
                break
        if record is None:
            raise ArchiveError("it has no zip directory")
        _, disk, directory_disk, here, entries, directory_size, directory_offset, _ = END.unpack_from(tail, record)
        record_offset = size - tail_size + record
        if disk or directory_disk or here != entries:
            raise ArchiveError("it spans several disks")
        if entries == 0xFFFF or directory_size == ZIP32 or directory_offset == ZIP32 or (
                record >= 20 and tail[record - 20:record - 16] == ZIP64_LOCATOR):
            raise ArchiveError("it is a ZIP64 archive")
        if directory_offset + directory_size > record_offset:
            raise ArchiveError("its directory runs past its end")
        if directory_size > MAX_DIRECTORY:
            raise ArchiveError("its directory is larger than 64 MiB")
        fh.seek(directory_offset)
        directory = fh.read(directory_size)
        if len(directory) != directory_size:
            raise ArchiveError("its directory cannot be read")
        members, skipped = {}, []
        at = 0
        for _ in range(entries):
            if len(directory) - at < CENTRAL.size or directory[at:at + 4] != b"PK\x01\x02":
                raise ArchiveError("its directory is damaged")
            fields = CENTRAL.unpack_from(directory, at)
            flags, method, crc, packed, unpacked = fields[3], fields[4], fields[7], fields[8], fields[9]
            name_length, extra_length, comment_length, header = fields[10], fields[11], fields[12], fields[16]
            end = at + CENTRAL.size + name_length + extra_length + comment_length
            if end > len(directory):
                raise ArchiveError("its directory is damaged")
            name = directory[at + CENTRAL.size:at + CENTRAL.size + name_length].decode("utf-8", "replace")
            at = end
            if not name or name.endswith("/"):
                continue
            k = key(name)
            why = None
            if flags & 1:
                why = "encrypted"
            elif method != 0:
                why = "compressed"
            elif packed != unpacked:
                why = "its sizes differ"
            elif header == ZIP32 or unpacked == ZIP32 or header + LOCAL.size + name_length + unpacked > directory_offset:
                why = "its bytes run past the directory"
            elif not k:
                why = "it has no name"
            elif k in members:
                why = "a second copy of a name"
            if why:
                skipped.append((name, why))
                continue
            members[k] = Member(name, header, unpacked, crc, path)
        if data_offsets:
            for member in members.values():
                fh.seek(member.header)
                local = fh.read(LOCAL.size)
                if len(local) != LOCAL.size or local[:4] != b"PK\x03\x04" or struct.unpack_from("<H", local, 8)[0] != 0:
                    raise ArchiveError("%s: its local header is not a stored member's" % member.name)
                name_length, extra_length = struct.unpack_from("<HH", local, 26)
                member.data = member.header + LOCAL.size + name_length + extra_length
                if member.data + member.size > directory_offset:
                    raise ArchiveError("%s: its bytes run past the directory" % member.name)
    return members, skipped


def file_source(path: str, size: int):
    """A member's bytes from a file, in chunks."""
    def chunks():
        with open(path, "rb") as fh:
            remaining = size
            while remaining:
                chunk = fh.read(min(CHUNK, remaining))
                if not chunk:
                    return
                remaining -= len(chunk)
                yield chunk
    return chunks


def write_archive(path: str, members, layer_name: str):
    """Writes a usdz: the layer layer_name first, then each (name, size, source) in order, stored, each member's
    data on 64 bytes, with its CRC-32. Returns [(name, data offset, size, crc)] for the textures. Written as
    path + ".partial" and renamed when complete."""
    partial = path + ".partial"
    written = []
    try:
        with open(partial, "xb") as out:
            def add(name, size, source):
                raw = name.encode("ascii")
                if len(raw) > 0xFFFF:
                    raise PackError("%s: a name longer than a zip holds" % name)
                if size >= ZIP32:
                    raise PackError("%s: %d bytes, more than an archive without ZIP64 holds" % (name, size))
                header = out.tell()
                pad = -(header + LOCAL.size + len(raw)) % ALIGN
                if 0 < pad < 4:
                    pad += ALIGN  # an extra field holds at least its own four bytes
                extra = struct.pack("<HH", PAD_ID, pad - 4) + bytes(pad - 4) if pad else b""
                out.write(LOCAL.pack(LOCAL_SIG, 20, 0, 0, 0, DOS_DATE, 0, size, size, len(raw), len(extra)))
                out.write(raw)
                out.write(extra)
                data = out.tell()
                crc, read_bytes = 0, 0
                for chunk in source():
                    out.write(chunk)
                    crc = zlib.crc32(chunk, crc)
                    read_bytes += len(chunk)
                if read_bytes != size:
                    raise PackError("%s: %d bytes read, %d expected" % (name, read_bytes, size))
                end = out.tell()
                if end >= ZIP32:
                    raise PackError("%s: the archive would pass 4 GiB, which needs ZIP64" % name)
                out.seek(header + 14)
                out.write(struct.pack("<I", crc))
                out.seek(end)
                written.append((raw, header, data, size, crc))

            layer = LAYER.encode("ascii")
            add(layer_name, len(layer), lambda: iter([layer]))
            for name, size, source in members:
                add(name, size, source)
            directory = out.tell()
            for raw, header, _, size, crc in written:
                out.write(CENTRAL.pack(CENTRAL_SIG, 20, 20, 0, 0, 0, DOS_DATE, crc, size, size, len(raw), 0, 0, 0, 0, 0,
                                       header))
                out.write(raw)
            if len(written) >= 0xFFFF or out.tell() >= ZIP32:
                raise PackError("%s: more files or bytes than an archive without ZIP64 holds" % path)
            out.write(END.pack(END_SIG, 0, 0, len(written), len(written), out.tell() - directory, directory, 0))
        os.replace(partial, path)
    except BaseException:
        if os.path.exists(partial):
            os.remove(partial)
        raise
    return [(raw.decode("ascii"), data, size, crc) for raw, _, data, size, crc in written[1:]]


def plan(entries, max_bytes: int = MAX_BYTES):
    """[(name, size)] in archives of at most max_bytes each (a larger file alone), in key order."""
    groups, current, used = [], [], 0
    for name, size in sorted(entries, key=lambda entry: key(entry[0])):
        cost = size + LOCAL.size + CENTRAL.size + 2 * len(name) + ALIGN + 4
        if current and used + cost > max_bytes:
            groups.append(current)
            current, used = [], 0
        current.append((name, size))
        used += cost
    if current:
        groups.append(current)
    return groups


def write_archives(out: str, members, prefix: str = "textures", max_bytes: int = MAX_BYTES):
    """Writes members [(name, size, source)] as <prefix>-1.usdz, <prefix>-2.usdz, ... in folder out.
    Returns [{"file", "textures", "bytes"}]."""
    sources = {name: source for name, _, source in members}
    summary = []
    for index, group in enumerate(plan([(name, size) for name, size, _ in members], max_bytes), 1):
        file = "%s-%d.usdz" % (prefix, index)
        path = os.path.join(out, file)
        write_archive(path, [(name, size, sources[name]) for name, size in group], "%s-%d.usda" % (prefix, index))
        summary.append({"file": file, "textures": len(group), "bytes": os.path.getsize(path)})
    return summary


def files_of(folder: str):
    """Every file below folder as (relative path with '/', full path), sorted."""
    found = []
    for directory, folders, names in os.walk(folder):
        folders.sort()
        for name in sorted(names):
            path = os.path.join(directory, name)
            found.append((os.path.relpath(path, folder).replace(os.sep, "/"), path))
    return found


def pack(mod: str, out: str, max_bytes: int = MAX_BYTES, prefix: str = "textures", link: bool = False):
    """Writes a copy of the Remix mod folder mod as out: its DDS files in archives at out's top, every other file
    as it is (hard-linked with link, where the volume allows). out must not exist or be empty."""
    mod, out = os.path.abspath(mod), os.path.abspath(out)
    if not os.path.isdir(mod):
        raise PackError("%s is not a folder" % mod)
    for inner, outer in ((out, mod), (mod, out)):
        try:
            overlap = os.path.normcase(os.path.commonpath([inner, outer])) == os.path.normcase(outer)
        except ValueError:  # on two drives
            overlap = False
        if overlap:
            raise PackError("%s and %s overlap" % (mod, out))
    if os.path.exists(out) and (not os.path.isdir(out) or os.listdir(out)):
        raise PackError("%s exists and is not an empty folder" % out)
    if not re.fullmatch(r"[A-Za-z0-9_.-]+", prefix):
        raise PackError("prefix %r: letters, digits, '_', '.', '-' only" % prefix)
    files = files_of(mod)
    if not files:
        raise PackError("%s has no files" % mod)
    textures, others, keys = [], [], {}
    for rel, path in files:
        if not rel.isascii():
            raise PackError("%s: not an ASCII path, which the loader does not deploy" % rel)
        if "/" not in rel and ARCHIVE_NAME.match(rel) and ARCHIVE_NAME.match(rel).group("prefix").lower() == prefix.lower():
            raise PackError("%s: the mod already has a file named like its archives (--prefix)" % rel)
        if rel.lower().endswith(DDS):
            k = key(rel)
            if k in keys:
                raise PackError("%s and %s are one name to the runtime" % (keys[k], rel))
            keys[k] = rel
            textures.append((rel, os.path.getsize(path), file_source(path, os.path.getsize(path))))
        else:
            others.append((rel, path))
    os.makedirs(out, exist_ok=True)
    try:
        for rel, path in others:
            target = os.path.join(out, *rel.split("/"))
            os.makedirs(os.path.dirname(target), exist_ok=True)
            if link:
                try:
                    os.link(path, target)
                    continue
                except OSError:
                    pass
            shutil.copy2(path, target)
        archives = write_archives(out, textures, prefix, max_bytes)
    except BaseException:
        shutil.rmtree(out, ignore_errors=True)
        raise
    return {"mod": os.path.basename(mod), "out": out, "archives": archives, "textures": len(textures),
            "other_files": len(others)}


def archives_in(folder: str):
    """The .usdz files at folder's top, in the order the runtime searches them (the last one first)."""
    names = [name for name in os.listdir(folder) if name.lower().endswith(".usdz")
             and os.path.isfile(os.path.join(folder, name))]
    return sorted(names, key=natural)


def archived(folder: str):
    """The DDS the runtime would serve from folder's archives: {key: Member}, and problems as text. A name in two
    archives is served from the one searched first (the last in natural order) and is a problem."""
    found, problems = {}, []
    for name in reversed(archives_in(folder)):
        try:
            members, _ = read(os.path.join(folder, name), data_offsets=False)
        except ArchiveError as error:
            problems.append("%s: the runtime refuses it: %s" % (name, error))
            continue
        for k, member in members.items():
            if not k.endswith(DDS):
                continue
            if k in found:
                problems.append("%s is in %s and %s" % (member.name, os.path.basename(found[k].archive), name))
                continue
            found[k] = member
    return found, problems


def sha256_range(path: str, offset: int, size: int) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        fh.seek(offset)
        remaining = size
        while remaining:
            chunk = fh.read(min(CHUNK, remaining))
            if not chunk:
                break
            digest.update(chunk)
            remaining -= len(chunk)
    return digest.hexdigest()


def verify(folder: str, against: str | None = None):
    """Problems with folder's archives: refused archives, left-out members, unaligned data, CRCs that do not match
    the bytes, a DDS both loose and archived; with against, any file of that mod not here with the same bytes, and
    any texture here the mod does not have. Returns (problems, summary)."""
    problems, textures, checked = [], {}, 0
    for name in archives_in(folder):
        path = os.path.join(folder, name)
        try:
            members, skipped = read(path)
        except ArchiveError as error:
            problems.append("%s: the runtime refuses it: %s" % (name, error))
            continue
        problems.extend("%s: %s is left out: %s" % (name, member, why) for member, why in skipped)
        for k, member in members.items():
            if member.data % ALIGN:
                problems.append("%s: %s does not start on %d bytes" % (name, member.name, ALIGN))
            crc = 0
            with open(path, "rb") as fh:
                fh.seek(member.data)
                remaining = member.size
                while remaining:
                    chunk = fh.read(min(CHUNK, remaining))
                    if not chunk:
                        break
                    crc = zlib.crc32(chunk, crc)
                    remaining -= len(chunk)
            checked += 1
            if crc != member.crc:
                problems.append("%s: %s does not match its CRC" % (name, member.name))
            if k.endswith(DDS):
                if k in textures:
                    problems.append("%s is in two archives" % member.name)
                textures[k] = member
    loose = {key(rel): (rel, path) for rel, path in files_of(folder) if "/" in rel or not rel.lower().endswith(".usdz")}
    for k in textures:
        if k in loose:
            problems.append("%s is both loose and in %s; the loose file wins" % (loose[k][0],
                                                                                  os.path.basename(textures[k].archive)))
    if against is not None:
        source = files_of(against)
        expected = set()
        for rel, path in source:
            k = key(rel)
            expected.add(k)
            want = sha256_range(path, 0, os.path.getsize(path))
            if k in loose:
                got = sha256_range(loose[k][1], 0, os.path.getsize(loose[k][1]))
            elif k in textures:
                got = sha256_range(textures[k].archive, textures[k].data, textures[k].size)
            else:
                problems.append("%s is missing" % rel)
                continue
            if got != want:
                problems.append("%s differs from %s" % (rel, path))
        for k, member in textures.items():
            if k not in expected:
                problems.append("%s in %s is not in %s" % (member.name, os.path.basename(member.archive), against))
    summary = {"archives": len(archives_in(folder)), "textures": len(textures), "members_checked": checked}
    return problems, summary


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)
    p = commands.add_parser("pack", help="copy a mod folder with its DDS files in archives")
    p.add_argument("mod")
    p.add_argument("--out", required=True)
    p.add_argument("--max-bytes", type=int, default=MAX_BYTES)
    p.add_argument("--prefix", default="textures")
    p.add_argument("--link", action="store_true", help="hard-link the other files instead of copying them")
    p.add_argument("--json", action="store_true")
    v = commands.add_parser("verify", help="check a folder's archives, and against the mod they came from")
    v.add_argument("folder")
    v.add_argument("--against")
    v.add_argument("--json", action="store_true")
    s = commands.add_parser("list", help="the members of an archive")
    s.add_argument("archive")
    s.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)
    try:
        if args.command == "pack":
            if args.max_bytes < 1 << 20:
                raise PackError("--max-bytes below 1 MiB")
            summary = pack(args.mod, args.out, args.max_bytes, args.prefix, args.link)
            if args.json:
                print(json.dumps(summary, indent=1))
            else:
                for archive in summary["archives"]:
                    print("%s: %d textures, %d bytes" % (archive["file"], archive["textures"], archive["bytes"]))
                print("%d textures in %d archives, %d other files as they are, in %s"
                      % (summary["textures"], len(summary["archives"]), summary["other_files"], summary["out"]))
            return 0
        if args.command == "verify":
            problems, summary = verify(args.folder, args.against)
            if args.json:
                print(json.dumps({"problems": problems, **summary}, indent=1))
            else:
                for problem in problems:
                    print("problem: " + problem)
                print("%d archives, %d textures, %d members checked, %d problems"
                      % (summary["archives"], summary["textures"], summary["members_checked"], len(problems)))
            return 1 if problems else 0
        members, skipped = read(args.archive)
        rows = sorted(members.values(), key=lambda m: m.header)
        if args.json:
            print(json.dumps({"members": [{"name": m.name, "data": m.data, "size": m.size, "crc": m.crc} for m in rows],
                              "skipped": [{"name": n, "why": w} for n, w in skipped]}, indent=1))
        else:
            for m in rows:
                print("%12d %12d %08x %s" % (m.data, m.size, m.crc, m.name))
            for name, why in skipped:
                print("left out: %s (%s)" % (name, why))
        return 0
    except (PackError, ArchiveError, OSError) as error:
        print("error: %s" % error, file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
