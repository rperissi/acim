#!/usr/bin/env python3
# Reads a pictures disk the way ProDOS would and checks every structure
# on it. It shares no code with the builder in cim.py.
#
#   pictures_disk_check.py <image.po> [<image.po> ...] [<source folder> ...]
#
# Checks: the volume header, each directory's block chain and file
# count, each subdirectory's way back to its entry in the parent, each
# file's entry (type $C1, aux $0000, 32,768 bytes, 65 blocks, an index
# block and 64 data blocks), that no block is used twice, and that the
# bitmap marks exactly the used blocks.
#
# With source folders, the pictures on the disks together have to be
# the .shr files under those folders (any that are 32,712 or 32,768
# bytes), no more and no fewer, with the 32,712-byte ones carrying 56
# zero bytes after the scan line bytes.
#
# Prints the catalog and "OK ..." and exits 0, or the first fault and 1.

import hashlib
import os
import sys

BLOCK = 512


def fail(msg):
    print("FAULT  " + msg)
    sys.exit(1)


def w(b, at):
    return b[at] | (b[at + 1] << 8)


def main(argv):
    images = [a for a in argv[1:] if a.lower().endswith(".po")]
    folders = [a for a in argv[1:] if not a.lower().endswith(".po")]
    if not images:
        print("usage: pictures_disk_check.py <image.po> [<image.po> ...] [<source folder> ...]")
        return 2
    got = []
    for image in images:
        got.extend(check_image(image))
    if folders:
        want = []
        for folder in folders:
            for dirpath, dirnames, filenames in os.walk(folder):
                dirnames[:] = [d for d in dirnames if not d.startswith(".")]
                for fn in filenames:
                    if fn.startswith(".") or not fn.lower().endswith(".shr"):
                        continue
                    d = open(os.path.join(dirpath, fn), "rb").read()
                    if len(d) == 32712:
                        d = d[:32200] + bytes(56) + d[32200:]
                    if len(d) == 32768:
                        want.append(hashlib.sha256(d).hexdigest())
        if sorted(want) != sorted(got):
            fail("pictures on the disk are not the folder's: %d on the disk, %d in the folder, %d the same" % (
                len(got), len(want), len(set(got) & set(want))))
        print("OK  %d pictures on %d disk%s, contents match the folder" % (
            len(got), len(images), len(images) != 1 and "s" or ""))
    return 0


def check_image(image):
    """Check one image, print its catalog, return its pictures' hashes."""
    data = open(image, "rb").read()
    if len(data) % BLOCK:
        fail("size %d is not whole blocks" % len(data))
    nblocks = len(data) // BLOCK
    if nblocks > 65535:
        fail("%d blocks is more than a ProDOS volume holds" % nblocks)

    used = {}

    def take(n, what):
        if n < 0 or n >= nblocks:
            fail("%s: block %d is off the volume" % (what, n))
        if n in used:
            fail("%s: block %d is already %s" % (what, n, used[n]))
        used[n] = what

    def blk(n):
        return data[n * BLOCK:(n + 1) * BLOCK]

    take(0, "boot")
    take(1, "boot")

    def read_dir(key, what):
        """[(block, slot, entry bytes)] for every slot of a directory."""
        out = []
        prev = 0
        n = key
        while n:
            take(n, what)
            b = blk(n)
            if w(b, 0) != prev:
                fail("%s: block %d points back to %d, not %d" % (what, n, w(b, 0), prev))
            for slot in range(13):
                out.append((n, slot, b[4 + slot * 39:4 + slot * 39 + 39]))
            prev = n
            n = w(b, 2)
        return out

    def name_of(e):
        n = e[0] & 15
        s = e[1:1 + n].decode("ascii")
        if not (1 <= n <= 15) or not s[0].isalpha() or s != s.upper():
            fail("bad name %r" % s)
        for c in s:
            if not (c.isalnum() or c == "."):
                fail("bad name %r" % s)
        return s

    slots = read_dir(2, "volume directory")
    if len(slots) != 4 * 13:
        fail("volume directory is %d blocks, not 4" % (len(slots) // 13))
    head = slots[0][2]
    if head[0] >> 4 != 0xF:
        fail("volume header storage type is $%X" % (head[0] >> 4))
    volume = name_of(head)
    if head[31] != 39 or head[32] != 13:
        fail("volume header entry length %d, per block %d" % (head[31], head[32]))
    bitmap_at = w(head, 35)
    total = w(head, 37)
    if total != nblocks:
        fail("header says %d blocks, the file has %d" % (total, nblocks))
    nbitmap = (total + 4095) // 4096
    for i in range(nbitmap):
        take(bitmap_at + i, "bitmap")

    files = []
    lines = ["/" + volume]

    def walk(slots, key, depth, path):
        head = slots[0][2]
        active = 0
        names = set()
        for (bn, slot, e) in slots[1:]:
            st = e[0] >> 4
            if st == 0:
                if e[0]:
                    fail("%s: a deleted entry with a name length" % path)
                continue
            active += 1
            name = name_of(e)
            if name in names:
                fail("%s: two entries named %s" % (path, name))
            names.add(name)
            if w(e, 37) != key:
                fail("%s/%s: header pointer %d, directory is at %d" % (path, name, w(e, 37), key))
            kp, blocks, eof = w(e, 17), w(e, 19), e[21] | (e[22] << 8) | (e[23] << 16)
            if st == 0xD:
                if e[16] != 0x0F:
                    fail("%s/%s: directory with type $%02X" % (path, name, e[16]))
                sub = read_dir(kp, "directory " + path + "/" + name)
                sh = sub[0][2]
                if sh[0] >> 4 != 0xE:
                    fail("%s/%s: subdirectory header storage $%X" % (path, name, sh[0] >> 4))
                if name_of(sh) != name:
                    fail("%s/%s: its header is named %s" % (path, name, name_of(sh)))
                if w(sh, 35) != bn or sh[37] != slot + 1 or sh[38] != 39:
                    fail("%s/%s: header points back to block %d entry %d length %d, the entry is block %d entry %d" % (
                        path, name, w(sh, 35), sh[37], sh[38], bn, slot + 1))
                if sh[31] != 39 or sh[32] != 13:
                    fail("%s/%s: entry length %d, per block %d" % (path, name, sh[31], sh[32]))
                if blocks != len(sub) // 13 or eof != blocks * BLOCK:
                    fail("%s/%s: %d blocks, EOF %d, chain is %d blocks" % (path, name, blocks, eof, len(sub) // 13))
                lines.append("%s%s/" % ("  " * (depth + 1), name))
                walk(sub, kp, depth + 1, path + "/" + name)
            elif st == 2:
                if e[16] != 0xC1 or w(e, 31) != 0:
                    fail("%s/%s: type $%02X aux $%04X" % (path, name, e[16], w(e, 31)))
                if eof != 32768 or blocks != 65:
                    fail("%s/%s: EOF %d, %d blocks" % (path, name, eof, blocks))
                if e[30] != 0xC3:
                    fail("%s/%s: access $%02X" % (path, name, e[30]))
                take(kp, "index of " + name)
                idx = blk(kp)
                body = []
                for i in range(256):
                    n = idx[i] | (idx[256 + i] << 8)
                    if i < 64:
                        take(n, "data of " + name)
                        body.append(blk(n))
                    elif n:
                        fail("%s/%s: index entry %d is %d" % (path, name, i, n))
                date, tm = w(e, 33), w(e, 35)
                lines.append("%s%-15s  PIC $0000  %5d  20%02d-%02d-%02d %02d:%02d" % (
                    "  " * (depth + 1), name, eof, date >> 9, (date >> 5) & 15, date & 31, tm >> 8, tm & 255))
                files.append((path + "/" + name, b"".join(body)))
            else:
                fail("%s/%s: storage type $%X" % (path, name, st))
        if w(head, 33) != active:
            fail("%s: header counts %d entries, %d are there" % (path, w(head, 33), active))

    walk(slots, 2, 0, "/" + volume)

    for n in range(total):
        bit = (data[bitmap_at * BLOCK + (n >> 3)] >> (7 - (n & 7))) & 1
        if bit == (1 if n in used else 0):
            fail("bitmap: block %d is %s and marked %s" % (
                n, used.get(n, "free"), bit and "free" or "used"))
    tail = data[bitmap_at * BLOCK + ((total + 7) >> 3):(bitmap_at + nbitmap) * BLOCK]
    if any(tail):
        fail("bitmap: bits set past the end of the volume")
    for n in range(total):
        if n not in used and any(blk(n)):
            fail("free block %d is not zero" % n)
    if any(blk(0)) or any(blk(1)):
        fail("boot blocks are not zero")

    print("\n".join(lines))
    print("OK  /%s  %d blocks, %d used, %d pictures" % (volume, total, len(used), len(files)))
    return [hashlib.sha256(d).hexdigest() for (p, d) in files]


if __name__ == "__main__":
    sys.exit(main(sys.argv))
