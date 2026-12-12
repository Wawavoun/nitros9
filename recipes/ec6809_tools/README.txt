EC-6809 TOOLS DISK - C3 C compiler, MicroEMACS, ed

Second CF card (IDE slave), seen as /h1. Needs NitrOS-9 Level 2 for the
compiler. Write it on the PC (it erases the card, check the device name):
  sudo dd if=NOS9_EC6809_TOOLS.cf of=/dev/sdX bs=512 conv=fsync

CMDS/        c3 c3prep c3comp1 c3comp2 c3optx lorder lsplit make
             rma rlink mold rdump (Microware assembler, linker, tools)
             umacs  MicroEMACS, full-screen editor, VT52 terminal codes
                    (the EC-6809 screen speaks H19, which includes them)
             ed     the Unix line editor (no terminal codes needed)
C3/defs/     C headers
C3/src/      compiler and library sources, mklibs
C3/lib/      empty until mklibs has run (see C PROGRAMS ON THE BOARD)
MODULES/FPO9 MC6839 floating point package, for C programs using float
DOC/         this file, umacs.doc, umacs.hlp, ed.readme
SRC/         C samples and mkall (compiles them all)
BIN/         the same samples, built on the PC, ready to run

USE
  chx /h1/cmds           commands of this disk (chx /dd/cmds to go back)
  umacs file             edit a file in MicroEMACS
  ed file                edit a file in ed
  or with a full path:   /h1/cmds/umacs file
After chx /h1/cmds the commands of /dd/cmds (dir, del, merge...) are no
longer found; load /dd/cmds/utilpak1 first to keep them in memory.

MICROEMACS MAIN KEYS (C- = Ctrl, ESC x = Escape then x)
Do not use the arrow keys: they send ESC A-D, which are word commands
(ESC c capitalizes a word, ESC d deletes one).
  C-x C-s  save            C-x C-w  save as       C-z  save and quit
  C-x C-c  quit            C-x C-r  read another file in this buffer
  C-f / C-b  right / left  C-n / C-p  down / up
  C-a / C-e  line start / end      ESC f / ESC b  word right / left
  C-v / ESC v  page down / up      ESC < / ESC >  file start / end
  C-d  delete character    C-k  delete to end of line   C-y  paste back
  ESC .  set mark          C-w  cut from the mark to the cursor
  C-s / C-r  search forward / backward (type the text, then Enter)
  C-g  cancel a command
  No shell from umacs: C-c and C-x ! do nothing in this build.
  No undo and no search-and-replace in this build.

C SAMPLES (SRC/, ready-built in BIN/)
  hello.c   prints a line
  sieve.c   integer: sieve of Eratosthenes, 1899 primes  (sieve 50 = 50 passes)
  wc.c      files and arguments: lines, words, characters  (wc hello.c wc.c)
  fptest.c  float: + - * /, sqrt exp log pow atan sin cos, printf %f %e %g;
            each line says ok or WRONG
  mandel.c  float: the Mandelbrot set in characters (a few minutes)
  fpucmp.c  compares the Am9512 FPU with FPO9, bit by bit

FIRST TEST, WITHOUT COMPILING
  load /h1/modules/fpo9      for the float programs (see FLOATING POINT)
  chx /h1/bin
  hello
  sieve
  fptest
  mandel
  chx /dd/cmds

FLOATING POINT
A program using float links the FPO9 module (the MC6839 package). It
looks for it in memory, then in /DD/Modules. /DD is the system disk, so
load it from this disk first (8 KB, it stays in memory until unlinked):
  load /h1/modules/fpo9
Without it, a float program stops at its first float operation.

C PROGRAMS ON THE BOARD
The C3 compiler needs NitrOS-9 Level 2: its passes are bigger than the
64 KB of Level 1 (c3comp2 is 40 KB of code plus 6.6 KB of data).

First check that the board reads the disk well:
  ident -s /h1/cmds/c3comp1     the line must end with "." (good CRC)

Once, to build the C library into /h1/c3/lib. Not needed if dir
/h1/c3/lib already shows clib.l. It is long on a 6809
(about 316 assemblies, about 40 minutes; only shell prompts on the
screen). Do not stop it or reset the board before the end:
  tmode pau=0              or the screen stops at each full page
  load /dd/cmds/utilpak1   del, merge... are needed by mklibs
  chx /h1/cmds
  chd /h1/c3/src
  shell <mklibs
It ends with "canonical c3 libraries built"; dir /h1/c3/lib then shows
clib.l clibf.l cstart.r fp.l sys.l and others. tmode pau=1 turns paging
back on.

Then, with chx /h1/cmds (the programs are written there):
  chd /h1/src
  c3 hello.c -f=hello
  hello
or all the samples (float ones: load fpo9 first, see below):
  tmode pau=0              or the screen stops at each full page
  load /h1/modules/fpo9
  shell <mkall
c3 finds its headers and libraries on /h1 (this disk's driver also looks
there).

Float programs: link with the float library, give its full path. FPO9 is
needed to run the program, not to compile it:
  c3 fptest.c -l=/h1/c3/lib/clibf.l -f=fptest
  load /h1/modules/fpo9
  fptest

AM9512 FPU (chip at $EED0, J2 5-6 on the FPU board, no interrupt)
clibfpu.l is clibf.l with + - * / done by the chip. No change in the C
source, only the library name. Once, after mklibs:
  chx /h1/cmds
  load /dd/cmds/utilpak1
  chd /h1/c3/src
  shell <mkfpu             makes fpu.l and clibfpu.l in /h1/c3/lib
Then:
  c3 fptest.c -l=/h1/c3/lib/clibfpu.l -f=fptest
  load /h1/modules/fpo9    still needed, for the rest of the maths
  fptest
A float program runs 2 to 2.5 times faster. Without the chip the same
program runs with FPO9. With two float programs, the one that finds the
chip in use calculates with FPO9.
The chip stretches E when it is read, and the 6850 console clock comes from
E: a float program in the background can damage a character on that console.
The 68681 ports are not affected.

ON THE PC (Level 1, or to go faster)
  . recipes/ec6809_tools/c3env.sh
  c3 hello.c -f=hello              (float: c3 prog.c -l=clibf.l -f=prog,
                                    or -l=clibfpu.l for the Am9512)
then send the program with Kermit in binary mode (kermit -ril /t1a on the
board), and on the board:
  attr hello r w e pr pe
  hello
