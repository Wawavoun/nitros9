# EC-6809 V6, NitrOS-9 Level 2 for the HD63C09 in 6309 native mode.
#
# The same system as recipes/ec6809_l2, built with the 6309 code of the
# kernel, the drivers, the commands and BASIC09. The options are the same:
# CONSOLE=video, DSKSECT=31232, BOOTCF=1.
#
# The boot ROM is the one of the 6809 build: krn itself selects the native
# mode (LDMD #3). This disk does not run on a 6809.

CPU = 6309
RECIPE = ec6809_l2_6309
AFLAGS_EXTRA += -DH6309=1
include ../ec6809_l2/ec6809_l2.mak
