#!/bin/sh
# mktools.sh - EC-6809 tools disk: C3 C compiler, MicroEMACS, ed.
#
# A 16 MB OS-9 disk (65536 sectors, as the system disk) for the second SD
# card (CS1, /h1):
#   CMDS/     C3: c3 c3prep c3comp1 c3comp2 c3optx lorder lsplit make,
#             the Microware rma rlink mold rdump (from CoCoC),
#             umacs (MicroEMACS, VT52 terminal module) and ed
#   C3/defs/  C headers (canonical nitros9-c-libs)
#   C3/src/   compiler and library sources, RMA library units, mklibs
#   C3/lib/   empty: the C library is built on the board by C3/src/mklibs
#   Modules/  FPO9, the MC6839 floating point module (from nfp09)
#   DOC/      README, umacs.doc, umacs.hlp, ed.readme
#   SRC/      hello.c
#
# The C3 part is laid out by C3's own build/os9/mkdsk.sh. Two changes for
# this disk on /h1 (the nitros9-languages tree is not changed):
#   - the c3 driver is rebuilt from a copy of exec/c3.c with /h1 added to
#     the drives it searches for C3/defs (it knew /dd /h0 /d0 /j0)
#   - mklibs writes /h1/c3/... instead of /dd/c3/...
#
# The C3 compiler passes need Level 2 (c3comp2 alone is 40 KB of code plus
# 6.6 KB of data). umacs and ed are small, but umacs gave error #207 on
# Level 1 (not investigated).
#
# Needs, next to this nitros9 checkout:
#   ../nitros9-apps            uemacs and ed sources (copied, not changed)
#   ../nitros9-languages/c3    C3 built:  make NITROS9DIR=... runtime os9
#   ../CoCoC                   https://github.com/DrPitre/CoCoC (rma rlink ...)
#   ../nfp09                   https://github.com/markrvmurray/nfp09 (FPO9)
# and toolshed's os9 command, python3, git.
#
# Output: NOS9_EC6809_TOOLS.dsk and NOS9_EC6809_TOOLS.sd in this directory.
set -e

here=$(cd "$(dirname "$0")" && pwd)
top=$(cd "$here/../../.." && pwd)
NITROS9=$top/nitros9
APPS=$top/nitros9-apps
C3=$top/nitros9-languages/c3
COCOC=${COCOC:-$top/CoCoC}
NFP09=${NFP09:-$top/nfp09}

DSK=$here/NOS9_EC6809_TOOLS.dsk
SD=$here/NOS9_EC6809_TOOLS.sd
SECT=65536
BLD=$here/build

# ---- preflight --------------------------------------------------------------
[ -x "$C3/build/unix/exec/c3" ] && [ -f "$C3/defs/stdio.h" ] || {
	echo "mktools: C3 is not built. Run:" >&2
	echo "  cd $C3 && make NITROS9DIR=$NITROS9 runtime os9" >&2
	exit 1
}
[ -f "$C3/build/os9/comp2/c3comp2" ] || {
	echo "mktools: the C3 OS-9 modules are not built. Run:" >&2
	echo "  cd $C3 && make NITROS9DIR=$NITROS9 os9" >&2
	exit 1
}
[ -f "$COCOC/Cmds/rma" ] || {
	echo "mktools: CoCoC not found at $COCOC. Run:" >&2
	echo "  git clone https://github.com/DrPitre/CoCoC.git $top/CoCoC" >&2
	exit 1
}
[ -f "$NFP09/ROM/Float09.bin" ] || {
	echo "mktools: nfp09 not found at $NFP09. Run:" >&2
	echo "  git clone https://github.com/markrvmurray/nfp09.git $top/nfp09" >&2
	exit 1
}
for d in "$APPS/uemacs" "$APPS/ed"; do
	[ -d "$d" ] || { echo "mktools: missing $d" >&2; exit 1; }
done
. "$here/c3env.sh"

rm -rf "$BLD"
mkdir -p "$BLD"

# ---- c3 driver that also searches /h1 ---------------------------------------
echo "mktools: c3 driver with /h1"
D=$BLD/c3drv
mkdir -p "$D/build/os9/exec"
cp -r "$C3/exec" "$D/exec"
cp -r "$C3/include" "$D/include"
cp -r "$C3/scripts" "$D/scripts"
cp "$C3/build/os9/rules.mak" "$D/build/os9/rules.mak"
cp "$C3/build/os9/exec/makefile" "$D/build/os9/exec/makefile"
grep -q '"/h1",' "$D/exec/c3.c" || {
	sed -i 's|^\(\t"/h0",\)$|\1\n\t"/h1",|' "$D/exec/c3.c"
	grep -q '"/h1",' "$D/exec/c3.c" || { echo "mktools: c3.c patch failed" >&2; exit 1; }
}
make -s -C "$D/build/os9/exec" C3BASE="$C3" C3LIBDIR="$C3/lwbackend" \
	PREP="$C3/build/unix/prep/c3prep" COMP="$C3/build/unix/comp/c3comp" \
	OPTX="$C3/build/unix/optx/c3optx" >/dev/null 2>&1
[ -f "$D/build/os9/exec/c3" ] || { echo "mktools: c3 driver build failed" >&2; exit 1; }

# ---- umacs (VT52) and ed, from copies ---------------------------------------
cp -r "$APPS/uemacs" "$BLD/uemacs"
cp -r "$APPS/ed" "$BLD/ed"

echo "mktools: umacs (VT52)"
cd "$BLD/uemacs"
rm -f ./*.r
UE=""
for c in ue*.c; do
	case $c in
	ueansi.c|uecoco.c|uetcap.c) continue ;;	# other terminal back ends
	esac
	c3 -y -q -dOS9 -dVT52 "$c" -r
	UE="$UE ${c%.c}.r"
done
c3 -i $UE -f=umacs

echo "mktools: ed"
cd "$BLD/ed"
rm -f ./*.r
ED=""
for c in *.c; do
	c3 -y -q "$c" -r
	ED="$ED ${c%.c}.r"
done
c3 $ED -f=ed

# ---- C3 disk layout (formats the image) -------------------------------------
echo "mktools: C3 layout"
cd "$C3/build/os9"
DSK="$DSK" DSKNAME="EC-6809 Tools" LSECTORS=$SECT COCOC="$COCOC" \
	NFP09="$NFP09" sh ./mkdsk.sh

# the /h1 driver replaces the stock one
os9 copy -o=0 -r "$D/build/os9/exec/c3" "$DSK,CMDS/c3"
os9 attr -q -pe -npw -pr -e -w -r "$DSK,CMDS/c3"

# mklibs: /dd/c3 -> /h1/c3 (files keep their OS-9 CR line ends)
for f in C3/src/mklibs C3/src/rma/mklibs; do
	os9 copy -o=0 -r "$DSK,$f" "$BLD/mklibs.tmp"
	sed -i 's|/dd/c3|/h1/c3|g' "$BLD/mklibs.tmp"
	os9 copy -o=0 -r "$BLD/mklibs.tmp" "$DSK,$f"
done

# ---- editors, docs, sample --------------------------------------------------
for m in "$BLD/uemacs/umacs" "$BLD/ed/ed"; do
	b=$(basename "$m")
	os9 copy -o=0 -r "$m" "$DSK,CMDS/$b"
	os9 attr -q -pe -npw -pr -e -w -r "$DSK,CMDS/$b"
done
os9 makdir "$DSK,DOC"
os9 makdir "$DSK,SRC"
os9 copy -o=0 -l "$here/README.txt" "$DSK,DOC/README"
os9 copy -o=0 -l "$APPS/uemacs/uemacs.doc" "$DSK,DOC/umacs.doc"
os9 copy -o=0 -l "$APPS/uemacs/uemacs.hlp" "$DSK,DOC/umacs.hlp"
os9 copy -o=0 -l "$APPS/ed/README.md" "$DSK,DOC/ed.readme"
os9 copy -o=0 -l "$here/hello.c" "$DSK,SRC/hello.c"
for f in DOC/README DOC/umacs.doc DOC/umacs.hlp DOC/ed.readme SRC/hello.c; do
	os9 attr -q -npe -npw -pr -ne -w -r "$DSK,$f"
done

python3 "$NITROS9/recipes/ec6809/sdimage.py" "$DSK" "$SD"
os9 dir -e "$DSK,CMDS"
echo "mktools: done: $SD"
