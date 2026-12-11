# EC-6809 V6, NitrOS-9 Level 2 for the HD63C09 in 6309 native mode.
#
# The same system as recipes/ec6809_l2, built with the 6309 code of the
# kernel, the drivers, the commands and BASIC09. The options are the same:
# DSKSECT=31232, BOOTCF=1.
#
# One default is different: the console /Term is the screen and the PS/2
# keyboard. The 6850 is /T0, without a shell: shell <>>>/t0& opens one.
# make CONSOLE=serial puts /Term on the 6850, as in ec6809_l2. Run make clean
# when you change an option.
#
# The boot ROM is the one of the 6809 build: krn itself selects the native
# mode (LDMD #3). This disk does not run on a 6809.

CPU = 6309
RECIPE = ec6809_l2_6309
CONSOLE ?= video
AFLAGS_EXTRA += -DH6309=1
include ../ec6809_l2/ec6809_l2.mak
