#!/bin/bash
# Make Pictures Disk in the text Image Manager (cim.py), through the
# line-mode "e" command, on a scratch library in /tmp.
#
# Each disk is read back by tools/pictures_disk_check.py, which shares no
# code with the builder: directory chains, parent pointers, file entries
# (type $C1, aux $0000, 32,768 bytes), the bitmap, and the pictures'
# bytes against the folder they came from. cadius lists them too when it
# is installed.
#
# Usage: tools/pictures_disk_test.sh
#        PY=/path/to/python2.7 tools/pictures_disk_test.sh
#        KEEP=1 tools/pictures_disk_test.sh     (leaves the scratch folder)
#
# No network, no converters: the library's pictures are .shr files.

set -u
cd "$(dirname "$0")/.."
HERE="$(pwd)"
PY="${PY:-python3}"
PORT="${PORT:-8294}"
CHECK="$HERE/tools/pictures_disk_check.py"
CADIUS="${CADIUS:-$HOME/.cache/cogs-cadius/cadius}"
WORK=$(mktemp -d /tmp/cim-pd-test.XXXX)
LIB="$WORK/lib"
PASS=0; FAIL=0
export CIM_PICTURES_DISK_NOW=1797000000

ok()  { PASS=$((PASS + 1)); echo "PASS  $1"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL  $1"; }
has() { # has <file> <text> <desc>
    if grep -qF -- "$2" "$1"; then ok "$3"; else bad "$3 (no \"$2\")"; sed 's/^/      /' "$1"; fi
}
cim() { # cim <line-mode commands>: one run, output in $WORK/out.txt
    printf '%s\nq\n' "$1" | "$PY" "$HERE/cim.py" "$LIB" --plain --no-bonjour --no-auto-sync \
        --port "$PORT" > "$WORK/out.txt" 2>&1
}
check() { # check <desc> <image and folder args...>
    local desc="$1"; shift
    if python3 "$CHECK" "$@" > "$WORK/check.txt" 2>&1; then
        ok "$desc: $(tail -1 "$WORK/check.txt" | sed 's/^OK  //')"
    else
        bad "$desc"; sed 's/^/      /' "$WORK/check.txt" | tail -5
    fi
}

echo "interpreter: $("$PY" -V 2>&1)"

# --- the library: pictures as .shr files, each with its own bytes ---
python3 - "$LIB" <<'EOF'
import os, sys
lib = sys.argv[1]
n = [0]
def pic(rel, size=32712, mtime=None):
    n[0] += 1
    p = os.path.join(lib, rel)
    if not os.path.isdir(os.path.dirname(p)):
        os.makedirs(os.path.dirname(p))
    seed = n[0]
    body = bytes(((i * 7) ^ (seed * 131) ^ (i >> 8)) & 255 for i in range(size))
    open(p, "wb").write(body)
    if mtime:
        os.utime(p, (mtime, mtime))
pic("Pictures/Sunset at the beach.shr", mtime=1700000000)
pic("Pictures/sunset at the beach house.shr", mtime=1710000000)
pic("Pictures/Rob's car.shr", mtime=1720000000)
pic("Pictures/Standard.shr", size=32768)
pic("Pictures/Packed.shr", size=1000)                 # not a plain screen: left out
pic("Pictures/Vacation 2024/2024-07-04 fireworks.shr")
pic(u"Pictures/Vacation 2024/Caf\u00e9 cr\u00e8me.shr")
pic("Pictures/Vacation 2024/IMG_0001.shr")
pic("Pictures/Vacation 2024/IMG 0001.shr")
pic("Pictures/Vacation 2024/img.0001.shr")
pic(u"Pictures/Vacation 2024/\u65e5\u672c.shr")
pic("Pictures/Vacation 2024/Day 1/a.shr")
pic("Pictures/Vacation 2024/Day 1/B.shr")
pic(u"Pictures/\u00c9t\u00e9/Plage.shr")
for i in range(60):
    pic("Big/Shot %03d.shr" % i)
for i in range(1100):                                  # past one 32 MB volume
    pic("Many/Roll %02d/Frame %04d.shr" % (i // 20, i))
pic("Games/Box Art/Thexder.shr")                       # two folders named Box Art
pic("Scans/Box Art/Qix.shr")
pic("Trips/Old Pictures/Pier.shr")                     # a name that already says Pictures
os.makedirs(os.path.join(lib, "Empty"))
open(os.path.join(lib, "Empty", "notes.txt"), "w").write("no pictures here\n")
EOF

# --- a small folder, odd names ---
cim "e Pictures/Vacation 2024
l"
V="$LIB/Vacation 2024 Pictures.po"
has "$WORK/out.txt" "wrote Vacation 2024 Pictures.po: 8 pictures, 800 KB" "e <folder> writes the disk at the top of the library"
has "$WORK/out.txt" "I   Vacation 2024 Pictures             1600 blk" "the disk lists with the library's disk images, not bootable"
check "small folder" "$V" "$LIB/Pictures/Vacation 2024"
has "$WORK/check.txt" "/VACATION.2024" "its volume is named for the folder"
for name in "CAFE.CREME " "IMG.0001 " "IMG.0001.2 " "IMG.0001.3 " "P2024.07.04.FIR " "PICTURE " "DAY.1/"; do
    has "$WORK/check.txt" "$name" "name on the disk: $name"
done
[ "$(stat -f %z "$V" 2>/dev/null || stat -c %s "$V")" = 819200 ] && ok "24 pictures or fewer is an 800K disk" || bad "800K size"

# --- a folder with subfolders, a standard file, one left out, dates ---
cim "e Pictures"
P="$LIB/Pictures.po"
has "$WORK/out.txt" "wrote Pictures.po: 13 pictures" "a folder named Pictures makes Pictures.po"
has "$WORK/out.txt" "left out: 1 that is not a plain 320 x 200 screen file" "a .shr that is not a screen is left out and counted"
check "folder and subfolders" "$P" "$LIB/Pictures"
has "$WORK/check.txt" "SUNSET.AT.THE.B  PIC \$0000  32768  2023-11-1" "a picture carries its source's date"
has "$WORK/check.txt" "ROBS.CAR " "an apostrophe is dropped"
has "$WORK/check.txt" "ETE/" "accents come off a folder name"

# --- one already there: asked, kept, next number, replaced ---
cp "$P" "$WORK/first.po"
cim "e Pictures"
has "$WORK/out.txt" "Pictures.po is already there" "e does not write over a disk that is there"
cmp -s "$P" "$WORK/first.po" && ok "the disk that was there is untouched" || bad "the disk that was there changed"
cim "e+ Pictures"
has "$WORK/out.txt" "wrote Pictures 2.po: 13 pictures" "e+ keeps it and writes the next number"
check "the kept-both disk" "$LIB/Pictures 2.po" "$LIB/Pictures"
has "$WORK/check.txt" "/PICTURES.2" "its volume has the number too, PICTURES.2"
cmp -s "$P" "$WORK/first.po" && ok "the first disk is still as it was" || bad "keep both changed the first disk"
python3 - "$LIB" <<'EOF'
import os, sys
open(os.path.join(sys.argv[1], "Pictures", "New one.shr"), "wb").write(bytes((i * 5) & 255 for i in range(32712)))
EOF
cim "e! Pictures"
has "$WORK/out.txt" "wrote Pictures.po: 14 pictures" "e! replaces it"
check "replaced disk" "$P" "$LIB/Pictures"
[ -f "$LIB/Pictures 2.po" ] && ok "e! leaves the numbered one alone" || bad "e! removed Pictures 2.po"
ls -a "$LIB" | grep -q "cim-pictures-disk" && bad "a part file is left in the library" || ok "no part file is left in the library"

# --- more than 51 at the top: one level down ---
cim "e Big"
has "$WORK/out.txt" "wrote Big Pictures.po: 60 pictures" "60 pictures in one folder"
check "over 51 at the top" "$LIB/Big Pictures.po" "$LIB/Big"
has "$WORK/check.txt" "  BIG/" "they go in a directory named like the volume"

# --- two folders with the same name: the folder above goes in the name ---
cim "e Games/Box Art"
has "$WORK/out.txt" "wrote Games Box Art Pictures.po: 1 picture" "Games/Box Art, with Scans/Box Art there too, is Games Box Art Pictures"
check "Games/Box Art" "$LIB/Games Box Art Pictures.po" "$LIB/Games/Box Art"
has "$WORK/check.txt" "/GAMES.BOX.ART" "and its volume is GAMES.BOX.ART"
cim "e Scans/Box Art"
has "$WORK/out.txt" "wrote Scans Box Art Pictures.po: 1 picture" "the other one is Scans Box Art Pictures"
cim "e Many/Roll 03"
has "$WORK/out.txt" "wrote Roll 03 Pictures.po: 20 pictures" "a folder name that is not repeated stays short"
cim "e Trips/Old Pictures"
has "$WORK/out.txt" "wrote Old Pictures.po: 1 picture" "a folder whose name ends in Pictures is not given the word twice"

# --- nothing to write ---
cim "e Empty"
has "$WORK/out.txt" "no converted pictures in Empty" "a folder with no pictures writes nothing"
[ -f "$LIB/Empty Pictures.po" ] && bad "an empty disk was written" || ok "no empty disk"

# --- past 32 MB: a set ---
cim "e Many"
has "$WORK/out.txt" "wrote Many Pictures Disk 1.po" "over about 1,000 pictures makes Disk 1"
has "$WORK/out.txt" "wrote Many Pictures Disk 2.po" "and Disk 2"
check "the set, both disks against the folder" "$LIB/Many Pictures Disk 1.po" "$LIB/Many Pictures Disk 2.po" "$LIB/Many"
check "Disk 1 alone" "$LIB/Many Pictures Disk 1.po"
has "$WORK/check.txt" "/MANY.1" "Disk 1 is volume MANY.1"
check "Disk 2 alone" "$LIB/Many Pictures Disk 2.po"
has "$WORK/check.txt" "/MANY.2" "Disk 2 is volume MANY.2"
S1=$(stat -f %z "$LIB/Many Pictures Disk 1.po" 2>/dev/null || stat -c %s "$LIB/Many Pictures Disk 1.po")
[ "$S1" -le 33553920 ] && ok "Disk 1 is no more than 65,535 blocks ($S1 bytes)" || bad "Disk 1 is $S1 bytes"

# --- the whole library ---
rm -f "$LIB"/*.po
cim "e"
has "$WORK/out.txt" "wrote All Pictures Disk 1.po" "e alone is the whole library"
check "whole library" "$LIB/All Pictures Disk 1.po" "$LIB/All Pictures Disk 2.po" "$LIB/Pictures" "$LIB/Big" "$LIB/Many" "$LIB/Games" "$LIB/Scans" "$LIB/Trips"

# --- cadius reads them too ---
if [ -x "$CADIUS" ]; then
    rm -f "$LIB"/*.po
    cim "e Pictures"
    "$CADIUS" CATALOG "$P" > "$WORK/cadius.txt" 2>&1
    has "$WORK/cadius.txt" "File : 14     Directory : 3" "cadius: 14 files, 3 directories"
    has "$WORK/cadius.txt" "Free : 680" "cadius: free blocks"
    N=$(grep -c "PIC   \$0000    32768" "$WORK/cadius.txt")
    [ "$N" = 14 ] && ok "cadius: 14 PIC \$0000 files of 32,768 bytes" || bad "cadius: $N PIC files"
else
    echo "SKIP  cadius is not at $CADIUS"
fi

echo
echo "$PASS passed, $FAIL failed"
if [ "${KEEP:-0}" = 1 ]; then echo "scratch folder: $WORK"; else rm -r "$WORK"; fi
[ "$FAIL" = 0 ]
