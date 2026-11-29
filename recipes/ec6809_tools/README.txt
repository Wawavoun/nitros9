EC-6809 TOOLS DISK - C3 C compiler, MicroEMACS, ed

Second SD card (CS1), seen as /h1.

CMDS/        c3 c3prep c3comp1 c3comp2 c3optx lorder lsplit make
             rma rlink mold rdump (Microware assembler, linker, tools)
             umacs  MicroEMACS, full-screen editor, VT52 terminal codes
                    (the EC-6809 screen speaks H19, which includes them)
             ed     the Unix line editor (no terminal codes needed)
C3/defs/     C headers
C3/src/      compiler and library sources, mklibs
C3/lib/      empty until mklibs has run (see C PROGRAMS below)
MODULES/FPO9 MC6839 floating point package, for C programs using float
DOC/         this file, umacs.doc, umacs.hlp, ed.readme
SRC/hello.c  a C sample

USE
  chx /h1/cmds           commands of this disk (chx /dd/cmds to go back)
  umacs file             edit a file in MicroEMACS
  ed file                edit a file in ed
  or with a full path:   /h1/cmds/umacs file

MICROEMACS MAIN KEYS (C- = Ctrl)
  C-x C-s  save            C-x C-c  quit          C-x C-v  open a file
  C-x C-w  save as         C-c  shell (exit the shell to come back)
  C-f / C-b  right / left  C-n / C-p  down / up
  C-a / C-e  line start / end                      C-v / ESC v  page down / up
  C-d  delete character    C-k  delete to end of line   C-y  paste back
  C-s / C-r  search forward / backward              C-g  cancel a command

C PROGRAMS
The C3 compiler needs NitrOS-9 Level 2: its passes are bigger than the
64 KB of Level 1 (c3comp2 is 40 KB of code plus 6.6 KB of data).

Once, to build the C library into /h1/c3/lib (long on a 6809):
  chx /h1/cmds
  chd /h1/c3/src
  shell <mklibs
Then, with chx /h1/cmds:
  chd /h1/src
  c3 hello.c -f=hello
  hello
c3 finds its headers and libraries on /h1 (this disk's driver also looks
there).

Floating point: link with -l=fp.l, for example
  c3 calc.c -l=fp.l -f=calc
A program using float looks for the FPO9 module in memory, then in
/DD/Modules. /DD is the system disk, so load it from this disk first
(8 KB, it stays in memory until unlinked):
  load /h1/modules/fpo9

On Level 1, compile on the PC instead:
  . recipes/ec6809_tools/c3env.sh
  c3 hello.c -f=hello
then send "hello" with Kermit in binary mode (kermit -ril /t1 on the
board), and on the board:
  attr hello r w e pr pe
  hello
