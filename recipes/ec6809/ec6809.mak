# EC-6809 build recipe (NitrOS-9 Level 1, 6809): CPU board V6 and I/O
# board EC6809-I2C_V6D, compact flash cards on the 82C55 IDE port.
#
# Products:
#   bootrom   4 KB ROM image for $F000-$FFFF: krn krnp2 init boot_ec6809cf,
#             padded to 3840 bytes, then the REL module ($FF00-$FFFF) built
#             from rel.asm with -DV6=1. Program the whole file into
#             one 4 KB bank.
#   io_eprom_cf.bin  24 KB, the NitrOS-9 part of the I/O board EPROM, pages
#             $10-$3F of an AT28C256 (chip bytes $2000-$7FFF). The FLEX part
#             is the first 8 KB.
#   bootfile  OS9Boot: ioman sysgo clocks SCF RBF shell_21
#   $(DSKIMAGE)  disk image with OS9Boot, CMDS, SYS, DEFS and startup,
#             65536 sectors (16 MB)
#   $(CFIMAGE)   the same disk laid out for the CF card: one sector per LBA,
#             in the low bytes of the words. Write it to the card with dd.
#
# BOOTCF picks the boot card and /DD: 0 = IDE master, 1 = IDE slave.
# CONSOLE picks /Term: serial = 6850 of the I/O board (the screen and
# keyboard are then /Con), video = 6845 and PS/2 keyboard (the 6850 is /T0).
#
# Sources come from level1/ec6809 first (vpath), then the generic
# level1/modules and level1/cmds trees.  A file in level1/ec6809/modules
# replaces the generic module of the same name for this build only:
# krn, clock, init, sysgo, sc6850 and term_sc6850 are EC-6809 copies.

PORT ?= ec6809
RECIPE ?= ec6809
CPU ?= 6809
LEVEL = 1
MACHINE ?= EC-6809 V6, CF
MODDIR = .mods
include ../rules.mak

# Assembler listings: one file per module in .lst/ (with the symbol table)
LISTDIR = .lst
ASOUT   = --list=$(LISTDIR)/$(@F).lst --symbols -o
$(shell mkdir -p $(LISTDIR))

# Assembler search: the recipe dir, the port dir (port defsfile, which sets
# Level), the port defs dir (so level1/cmds/defsfile's "use ../defsfile"
# resolves to the port defsfile), then the generic module and kernel dirs.
AFLAGS += -I. -I$(L1PD) -I$(L1PD)/defs -I$(L1PMD) -I$(L1MD) -I$(L1MD)/kernel
AFLAGS += $(AFLAGS_EXTRA)

LIB_NAMES = libnet.a libatari.a libalib.a
LFLAGS += -L$(LIBDIR) -lnet -latari -lalib
LFLAGS += $(LFLAGS_EXTRA)

TELNET_PORT = 6801
HTTPD_PORT = 8801

WHICHSHELL = shell_21

DISTRONAME = NOS9_$(CPU)_L$(LEVEL)
DISTROVER  = $(DISTRONAME)_$(NITROS9VER)_$(RECIPE)
DSKIMAGE  ?= $(DISTROVER).dsk
CFIMAGE   ?= $(DISTROVER).cf
DSKSECT   ?= 65536
BOOTCF    ?= 0
AFLAGS    += -DBOOTCF=$(BOOTCF)
CONSOLE   ?= serial

# Modules
BOOTERS  = rel_v6 boot_ec6809cf
KERNEL   = krn krnp2
SYSMODS  = ioman init sysgo sysgo_rom
CLOCKS   = clock clock2_ec6809cf
RBF      = rbf.mn rbec6809cf.dr ddh0.dd h0.dd h1.dd
# Console Term (CONSOLE=video): 6845 screen + PS/2 keyboard (ec6809_con). The 6850 serial
# line is T0 (startup runs a rescue shell on it).
ifeq ($(CONSOLE),video)
CONMODS  = ec6809_con.dr term_con.dt sc6850.dr t0_sc6850.dt
else
CONMODS  = sc6850.dr term_sc6850.dt ec6809_con.dr con.dt
endif
SCF      = scf.mn $(CONMODS) nil.dr nil.dd
PIPE     = pipeman.mn piper.dr pipe.dd
MODULES  = $(BOOTERS) $(KERNEL) $(SYSMODS) $(CLOCKS) $(RBF) $(SCF) $(PIPE)

BOOTROM  = krn krnp2 init boot_ec6809cf
BOOTFILE = ioman sysgo clock clock2_ec6809cf scf.mn $(CONMODS) \
           nil.dr nil.dd rbf.mn rbec6809cf.dr ddh0.dd h0.dd h1.dd $(WHICHSHELL)

# Commands
CMDS = asm attr backup bawk binex build calldbg cmp copy cputype \
	date dcheck debug ded deiniz del deldir devs dir dirsort disasm \
	display dmode dsave dump echo edit error exbin format \
	free help ident iniz irqs link list load login makdir \
	megaread mdir merge mfree more os9gen padrom park printerr procs prompt pwd pxd \
	rename save setime shellplus shell_21 sleep \
	tee tmode touch tsmon tuneport unlink verify xmode

# Ready-made command modules (third-party, no source) in level1/ec6809/cmds:
# every file there without a source or text extension is copied as it is
# to /DD/CMDS, for example kermit.
BINCMDS := $(notdir $(filter-out %.asm %.a %.txt %.md %.lst,$(wildcard $(L1PCD)/*)))
CMDS += $(BINCMDS)

# 68681 ports A and B on the CPU board, hardware RTS/CTS: T1A and T1B. Not
# in OS9Boot: load them by hand after boot with  load sc68681all  (sc68681m
# sc68681 t1a t1b merged in one file, so on Level 2 they share one 8 KB
# block; then  iniz t1a  or  iniz t1b).
CMDS += sc68681m sc68681 t1a t1b sc68681all

# DriveWire on 68681 port A (same port as t1a: deiniz t1a first). Not in
# OS9Boot: load it by hand after boot with  load dwio rbdw x0 x1 x2 x3
# 38400 baud. Interrupts are masked during each DriveWire exchange (the
# standard behaviour): dwio's periodic server poll runs from an interrupt
# and, with NOINTMASK, cut into other exchanges (opening /N failed).
CMDS += dwio rbdw x0 x1 x2 x3 dw

# WD1770 floppy, 3.5" 720 KB drives 0-1. Not in OS9Boot: load it by hand
# after boot with  load rb1770all  (rb1770_ec6809 d0 d1 merged in one file).
CMDS += rb1770_ec6809 d0 d1 rb1770all

# BASIC09 comes from the sibling nitros9-languages checkout, when present.
ifneq ($(wildcard $(LANGUAGES)/basic09),)
vpath %.asm $(LANGUAGES)/basic09
AFLAGS += -I$(LANGUAGES)/basic09
BASIC09_CPU = $(if $(filter 6309,$(CPU)),6309,6809)
CMDS += basic09 runb gfx inkey syscall
endif

# SYS directory
vpath %.hp $(L1D)/sys
HELPFILES = asm.hp attr.hp backup.hp binex.hp build.hp chd.hp \
	chx.hp cmp.hp cobbler.hp config.hp copy.hp cputype.hp date.hp \
	dcheck.hp debug.hp ded.hp deiniz.hp del.hp deldir.hp devs.hp \
	dir.hp dirsort.hp disasm.hp display.hp dmode.hp dsave.hp dump.hp echo.hp \
	edit.hp error.hp ex.hp exbin.hp format.hp free.hp gfx.hp \
	help.hp ident.hp iniz.hp inkey.hp irqs.hp kill.hp link.hp \
	list.hp load.hp login.hp makdir.hp \
	mdir.hp megaread.hp merge.hp minted.hp mpi.hp mfree.hp os9gen.hp \
	padrom.hp park.hp procs.hp prompt.hp pwd.hp pxd.hp \
	rename.hp save.hp setime.hp \
	setpr.hp shell.hp sleep.hp tee.hp tmode.hp touch.hp tsmon.hp \
	tuneport.hp unlink.hp verify.hp xmode.hp
SYSTEXT = $(L1D)/sys/errmsg $(L1D)/sys/motd $(L1D)/sys/password \
	inetd.conf helpmsg

# DEFS directory.  Generated in .defs so the preprocessed defsfile cannot
# shadow the port defsfile through -I.
DEFDIR  = .defs
DEFOPTS = --preprocess -DLevel=1
DEFS    = defsfile os9.d rbf.d scf.d ec6809.d

STARTUP = $(L1PD)/startup

IOROM     = io_eprom_cf.bin
IOROMAS   = lwasm --6809 --format=raw

all: banner libs bootrom $(IOROM) $(DSKIMAGE) $(CFIMAGE)

banner:
	@$(ECHO) "************************************************************"
	@$(ECHO) "*"
	@$(ECHO) "*      NitrOS-9/$(CPU) Level $(LEVEL) $(MACHINE) ($(PORT))"
	@$(ECHO) "*"
	@$(ECHO) "************************************************************"

include ../libs.mak

modules: $(addprefix $(MODDIR)/,$(MODULES))

cmds: $(addprefix $(MODDIR)/,$(CMDS))

# V6 CPU board: rel with the 8 KB DAT init
bootrom: $(addprefix $(MODDIR)/,$(BOOTROM) rel_v6)
	$(MERGE) $(addprefix $(MODDIR)/,$(BOOTROM)) > bootrom_p1
	$(PADROM) 3840 bootrom_p1
	$(MERGE) bootrom_p1 $(MODDIR)/rel_v6 > $@
	$(RM) bootrom_p1
	@ls -l $@

$(MODDIR)/rel_v6: rel.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DV6=1

$(IOROM): $(L1PD)/ioeprom/io_eprom_cf.asm
	$(IOROMAS) -o$@ -l$(LISTDIR)/$(basename $@).lst $<
	@ls -l $@

bootfile: $(addprefix $(MODDIR)/,$(BOOTFILE))
	$(MERGE) $(addprefix $(MODDIR)/,$(BOOTFILE)) > $@

helpmsg: $(HELPFILES)
	$(MERGE) $^ > $@

inetd.conf: $(L1D)/sys/inetd.conf
	sed -e 's/%TELNET_PORT%/$(TELNET_PORT)/' \
	    -e 's/%HTTPD_PORT%/$(HTTPD_PORT)/' $< > $@

$(DEFDIR):
	@mkdir -p $@

$(DEFDIR)/defsfile: $(L1PD)/defs/defsfile.asm | $(DEFDIR)
	$(AS) $(DEFOPTS) $< > $@
	$(DROP_EXTRA_SPACES) $@

$(DEFDIR)/os9.d: $(DEFSDIR)/os9.d | $(DEFDIR)
	$(AS) $(DEFOPTS) -DOS9.D=0 $< > $@
	$(DROP_EXTRA_SPACES) $@

$(DEFDIR)/rbf.d: $(DEFSDIR)/rbf.d | $(DEFDIR)
	$(AS) $(DEFOPTS) -DRBF.D=0 $< > $@
	$(DROP_EXTRA_SPACES) $@

$(DEFDIR)/scf.d: $(DEFSDIR)/scf.d | $(DEFDIR)
	$(AS) $(DEFOPTS) -DSCF.D=0 $< > $@
	$(DROP_EXTRA_SPACES) $@

$(DEFDIR)/ec6809.d: $(L1PD)/defs/ec6809.d | $(DEFDIR)
	$(AS) $(DEFOPTS) -DEC6809.D=0 $< > $@
	$(DROP_EXTRA_SPACES) $@

$(DSKIMAGE): bootfile helpmsg inetd.conf $(addprefix $(DEFDIR)/,$(DEFS)) \
		$(addprefix $(MODDIR)/,$(CMDS)) $(SYSTEXT) $(STARTUP)
	$(RM) $@
	$(OS9FORMAT) -q -l$(DSKSECT) $@ -n"NitrOS-9/$(CPU) Level $(LEVEL)"
	$(OS9GEN) $@ -b=bootfile
	$(MAKDIR) $@,CMDS
	$(MAKDIR) $@,SYS
	$(MAKDIR) $@,DEFS
	$(OS9COPY) $(addprefix $(MODDIR)/,$(CMDS)) $@,CMDS
	$(OS9ATTR_EXEC) $(foreach file,$(CMDS),$@,CMDS/$(file))
	$(OS9RENAME) $@,CMDS/$(WHICHSHELL) shell
	$(CPL) $(SYSTEXT) $@,SYS
	$(OS9ATTR_TEXT) $(foreach file,$(notdir $(SYSTEXT)),$@,SYS/$(file))
	$(CPL) $(addprefix $(DEFDIR)/,$(DEFS)) $@,DEFS
	$(OS9ATTR_TEXT) $(foreach file,$(DEFS),$@,DEFS/$(file))
	$(CPL) $(STARTUP) $@,startup
	$(OS9ATTR_TEXT) $@,startup

$(CFIMAGE): $(DSKIMAGE) cfimage.py
	python3 cfimage.py $< $@

# Module rules
$(MODDIR)/sysgo_rom: sysgo.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DROM=1

$(MODDIR)/ddh0.dd: rbcfdesc.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DDD=1 -DDNum=$(BOOTCF)

$(MODDIR)/h0.dd: rbcfdesc.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DDNum=0

$(MODDIR)/h1.dd: rbcfdesc.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DDNum=1

$(MODDIR)/t0_sc6850.dt: term_sc6850.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DHwBASE=0xEEA0 -DTNum=0

$(MODDIR)/term_sc6850.dt: term_sc6850.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DHwBASE=0xEEA0

$(MODDIR)/con.dt: term_ec6809_con.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS)

$(MODDIR)/t1a: term_sc68681.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DPort=0
$(MODDIR)/t1b: term_sc68681.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DPort=1

# Driver + descriptors merged in one file: one load, and on Level 2 one
# 8 KB block (the system map has little room for separate blocks).
$(MODDIR)/sc68681all: $(addprefix $(MODDIR)/,sc68681m sc68681 t1a t1b)
	$(MERGE) $^ > $@
$(MODDIR)/rb1770all: $(addprefix $(MODDIR)/,rb1770_ec6809 d0 d1)
	$(MERGE) $^ > $@

$(MODDIR)/d0: rb1770desc.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DDNum=0
$(MODDIR)/d1: rb1770desc.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DDNum=1

$(MODDIR)/dwio: dwio.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS)
$(MODDIR)/x0: dwdesc.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DDNum=0
$(MODDIR)/x1: dwdesc.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DDNum=1
$(MODDIR)/x2: dwdesc.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DDNum=2
$(MODDIR)/x3: dwdesc.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DDNum=3

$(MODDIR)/term_con.dt: term_ec6809_con.asm | $(MODDIR)
	$(AS) $< $(ASOUT)$@ $(AFLAGS) -DTERMNAME=1

# Lean /Nil pseudo-device (NIL selects /Nil over the /Zero default)
$(MODDIR)/nil.dr: nzdrv.asm | $(MODDIR)
	$(AS) $(AFLAGS) -DNIL=1 $(ASOUT)$@ $<
$(MODDIR)/nil.dd: nzdesc.asm | $(MODDIR)
	$(AS) $(AFLAGS) -DNIL=1 $(ASOUT)$@ $<

# Command rules
$(MODDIR)/pwd: pd.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DPWD=1

$(MODDIR)/pxd: pd.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DPXD=1

$(MODDIR)/xmode: xmode.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DXMODE=1

$(MODDIR)/tmode: xmode.asm | $(MODDIR)
	$(AS) $(AFLAGS) $< $(ASOUT)$@ -DTMODE=1

$(addprefix $(MODDIR)/,$(BINCMDS)): $(MODDIR)/%: $(L1PCD)/% | $(MODDIR)
	$(CP) $< $@

$(MODDIR)/basic09: $(LANGUAGES)/basic09/basic09_$(BASIC09_CPU) | $(MODDIR)
	$(CP) $< $@

$(MODDIR)/runb: $(LANGUAGES)/basic09/runb_$(BASIC09_CPU) | $(MODDIR)
	$(CP) $< $@

# The languages makefiles include $(NITROS9DIR)/rules.mak: pass it down.
$(LANGUAGES)/basic09/basic09_$(BASIC09_CPU) $(LANGUAGES)/basic09/runb_$(BASIC09_CPU):
	$(MAKE) -C $(dir $@) $(notdir $@) NITROS9DIR=$(NITROS9DIR)

info:
	@$(ECHO) "*** NitrOS-9/$(CPU) Level $(LEVEL) for the $(MACHINE) ($(PORT)) ***"
	@$(ECHO) "Bootrom:   bootrom"
	@$(ECHO) "Bootfile:  bootfile"
	@$(ECHO) "Disk:      $(DSKIMAGE)"
	@$(ECHO) "CF card:   $(CFIMAGE) (boot card $(BOOTCF), 0 = master)"

clean:
	$(RM) bootrom bootrom_p1 io_eprom_cf.bin bootfile buildinfo helpmsg inetd.conf *.dsk *.cf *.list *.map
	-rm -rf $(LISTDIR)
	-rm -rf $(OBJDIR) $(LIBDIR) $(MODDIR) $(DEFDIR)

.PHONY: all banner modules cmds info clean libs
