********************************************************************
* fdtst - EC-6809 WD1770 floppy test, run from RAM
*
* Drives the WD1770 directly, without the floppy driver or the EPROM.
* Do not run it while rb1770_ec6809 is busy.
*
* Use: fdtst [0-2] [W]   drive number, default 0
*      W: also Write Track on track 79 (erases that track), then Read
*      Address there (nothing should be found).
*      F: only the driver's format sequence on track 0, motor stopped
*      first: Restore, Seek 0 (no verify), Write Track $F6 (erases
*      track 0). Each Type I step returns as soon as Busy drops.
*      G: as F, plus the driver's two extra writes before the seek:
*      the latch again, and the track register.
*      D: SS.Reset then SS.WTrk track 0 through rb1770_ec6809 (/Dn@),
*      as format does, with no pause between them (erases track 0).
*      E: SS.Reset through the driver, then seek and Write Track done
*      here directly on the chip (erases track 0).
*
* Ports: WD1770 $EC04-$EC07, status port $EC08 (D7 DRQ, D6 INTRQ),
* drive latch $EC0C ($01/$02/$04 = drive, $10 = side 1, $40 = FM).
*
* Steps, each one printed:
*  1. Force Interrupt $D0, status.
*  2. Latch = drive code (double density, side 0).
*  3. Restore ($00, 6 ms) watched 3 s: index pulses seen (status bit 1),
*     time when Busy drops, status bits seen, $EC08 bits seen, track
*     register, track 0 bit.
*  4. Seek with verify to track 2 ($14), the same report.
*  5. Read Address ($C0) on track 2, 4 times in double density: the ID
*     bytes found (track, side, sector, size code, CRC) and the status.
*  6. The same 2 times in single density.
*  7. Read sector track 2 sector 1 ($80): bytes read (256 for a 256-byte
*     sector), status, first 8 bytes.
*  8. Force Interrupt, wait for Motor On to drop, latch = 0.
* Type II/III commands run with IRQs masked and give up after 3.4 s.
* A watch turn is about 100 us (184 E cycles), more with interrupts.
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/05  Philippe Roehr
* Created to find why rb1770_ec6809 sees no end of Restore.
*   2      2026/12/05  Philippe Roehr
* Read Address in DD and SD, sector read with a 3.4 s limit.
*   3      2026/12/05  Philippe Roehr
* Option W: Write Track test on track 79.
*   4      2026/12/05  Philippe Roehr
* Option F: format sequence from a stopped motor. Write timeouts print
* the status read before the Force Interrupt.
*   5      2026/12/05  Philippe Roehr
* Write Track: the wait before the first DRQ is printed.
*   6      2026/12/05  Philippe Roehr
* Option F: Write Track sent right after the seek, as the driver does.
*   7      2026/12/05  Philippe Roehr
* Option D: SS.Reset and SS.WTrk through the driver.
*   8      2026/12/05  Philippe Roehr
* Option G: F plus a latch write and a track register write.
*   9      2026/12/05  Philippe Roehr
* Option E; option D prints the 1770 registers after SS.Reset.

                    nam       fdtst
                    ttl       EC-6809 WD1770 floppy test

                    ifp1
                    use       defsfile
                    endc

tylg                set       Prgrm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       9

FDCMD               equ       $EC04
FDTRK               equ       $EC05
FDSEC               equ       $EC06
FDDAT               equ       $EC07
FDSTP               equ       $EC08
FDLAT               equ       $EC0C

WMAX                equ       30000               watch turns, about 3 s
LINESZ              equ       80

                    org       0
lptr                rmb       2
drv                 rmb       1
code                rmb       1                   latch drive code
prev                rmb       1                   last status read
stor                rmb       1                   status bits seen (OR)
pstor               rmb       1                   $EC08 bits seen (OR)
nidx                rmb       2                   index pulses
tend                rmb       2                   turn where Busy dropped
turns               rmb       2
ndrq                rmb       2
outer               rmb       1
tmo                 rmb       1
xcnt                rmb       2                   bytes moved by XCmd
xst                 rmb       1                   status after XCmd
fdrq                rmb       2                   XWr: idle turns before the first DRQ
fdro                rmb       1                   XWr: outer count at the first DRQ
loop                rmb       1
wopt                rmb       1                   <> 0: Write Track test
fopt                rmb       1                   <> 0: format path test
norep               rmb       1                   <> 0: Watch returns at Busy drop, no report
dopt                rmb       1                   <> 0: through the driver (/Dn@)
gopt                rmb       1                   <> 0: F plus the driver's extra writes
eopt                rmb       1                   <> 0: driver SS.Reset, then direct seek + Write Track
path                rmb       1
devnam              rmb       6                   /Dn@ + CR
line                rmb       LINESZ
buf                 rmb       1100
tbuf                rmb       $1A00               option D track image
                    rmb       256                 stack
size                equ       .

                    mod       eom,name,tylg,atrv,start,size

name                fcs       /fdtst/
                    fcb       edition

DrvCod              fcb       $01,$02,$04

start               leay      line,u
                    sty       lptr,u
                    clr       drv,u
                    clr       wopt,u
                    clr       fopt,u
                    clr       norep,u
                    clr       dopt,u
                    clr       gopt,u
                    clr       eopt,u
                    clr       path,u
Arg1                ldb       ,x+                 digit 0-2, W, F, any order
                    cmpb      #C$CR
                    beq       Arg2
                    cmpb      #'F
                    beq       Arg1F
                    cmpb      #'D
                    beq       Arg1D
                    cmpb      #'G
                    beq       Arg1G
                    cmpb      #'E
                    beq       Arg1E
                    cmpb      #'e
                    beq       Arg1E
                    cmpb      #'g
                    beq       Arg1G
                    cmpb      #'d
                    beq       Arg1D
                    cmpb      #'f
                    beq       Arg1F
                    cmpb      #'W
                    beq       Arg1W
                    cmpb      #'w
                    beq       Arg1W
                    subb      #'0
                    cmpb      #2
                    bhi       Arg1
                    stb       drv,u
                    bra       Arg1
Arg1W               inc       wopt,u
                    bra       Arg1
Arg1F               inc       fopt,u
                    bra       Arg1
Arg1D               inc       dopt,u
                    bra       Arg1
Arg1E               inc       eopt,u              E = D, but Write Track done here
                    inc       dopt,u
                    bra       Arg1
Arg1G               inc       gopt,u              G = F + latch and track register writes
                    inc       fopt,u
                    bra       Arg1
Arg2                ldb       drv,u
                    leax      DrvCod,pcr
                    lda       b,x
                    sta       code,u
                    leax      MBan,pcr
                    lbsr      PStr
                    lda       drv,u
                    adda      #'0
                    lbsr      PChr
                    leax      MLat,pcr
                    lbsr      PStr
                    lda       code,u
                    lbsr      PHex
                    lbsr      PEol
                    tst       dopt,u
                    lbne      DPath
                    tst       fopt,u
                    lbne      FPath
* 1. Force Interrupt
                    lda       #$D0
                    sta       >FDCMD
                    lbsr      Dly
                    leax      MFi,pcr
                    lbsr      PStr
                    lda       >FDCMD
                    lbsr      PHex
                    leax      MP08,pcr
                    lbsr      PStr
                    lda       >FDSTP
                    lbsr      PHex
                    lbsr      PEol
* 2. Select the drive
                    lda       code,u
                    sta       >FDLAT
                    leax      MSel,pcr
                    lbsr      PEolS
* 3. Restore
                    leax      MRst,pcr
                    lbsr      PEolS
                    lda       #$00
                    lbsr      Watch
* 4. Seek with verify to track 2
                    leax      MSk,pcr
                    lbsr      PEolS
                    lda       #2
                    sta       >FDDAT
                    lda       #$14
                    lbsr      Watch
* 5. Read Address on track 2, double density, 4 times
                    leax      MRa,pcr
                    lbsr      PEolS
                    lda       #4
                    sta       loop,u
Ra10                lbsr      RdAdr
                    dec       loop,u
                    bne       Ra10
* 6. Read Address single density, 2 times
                    lda       code,u
                    ora       #$40
                    sta       >FDLAT
                    leax      MRaS,pcr
                    lbsr      PEolS
                    lda       #2
                    sta       loop,u
Ra20                lbsr      RdAdr
                    dec       loop,u
                    bne       Ra20
                    lda       code,u
                    sta       >FDLAT
* 7. Read sector track 2 sector 1, double density, 3 s limit
                    leax      MRd,pcr
                    lbsr      PEolS
                    lda       #1
                    sta       >FDSEC
                    lda       #$80
                    lbsr      XCmd
                    lbsr      XRep
                    leax      MFst,pcr
                    lbsr      PStr
                    leax      buf,u
                    ldb       #8
Rd10                lda       ,x+
                    lbsr      PHex
                    lda       #$20
                    lbsr      PChr
                    decb
                    bne       Rd10
                    lbsr      PEol
* 7b. Option W: Write Track on track 79 with gap bytes $4E only.
                    tst       wopt,u
                    beq       Wt90
                    leax      MWs,pcr
                    lbsr      PEolS
                    lda       #79
                    sta       >FDDAT
                    lda       #$10                Seek, no verify
                    lbsr      Watch
                    leax      MWt,pcr
                    lbsr      PEolS
                    lda       #$F6                Write Track, 30 ms, no precomp
                    lbsr      XWr
                    lbsr      XRep
                    lbsr      PFDrq
                    leax      MRa79,pcr
                    lbsr      PEolS
                    lbsr      RdAdr               nothing should be found now
Wt90                equ       *
* 8. Wait for the motor to stop, then deselect. The 1770 drops MO after
* 9 idle index pulses, and gets index pulses only from a selected drive:
* deselected too early, the motor stays on.
EndMot              lda       #$D0
                    sta       >FDCMD
                    lbsr      Dly
                    leax      MMot,pcr
                    lbsr      PEolS
                    ldx       #50000              about 5 s
Mo10                lda       >FDCMD
                    bpl       Mo20                Motor On bit 7 = 0
                    lbsr      Dly
                    leax      -1,x
                    bne       Mo10
Mo20                clra                          (no CLR: the 74LS377 latch must not be read)
                    sta       >FDLAT
                    leax      MEnd,pcr
                    lbsr      PEolS
                    clrb
                    os9       F$Exit

* DPath - option D: the same as format, through rb1770_ec6809: open
* /Dn@, SS.Reset, then SS.WTrk track 0 side 0 double density with a
* track of $4E. The driver and Dn must be loaded (iniz Dn).
DPath               leay      devnam,u
                    ldd       #'/*256+'D
                    std       ,y
                    lda       drv,u
                    adda      #'0
                    ldb       #'@
                    std       2,y
                    lda       #C$CR
                    sta       4,y
                    leax      devnam,u
                    lda       #UPDAT.
                    os9       I$Open
                    bcc       Dp10
                    leax      MOpn,pcr
                    lbra      DpErr
Dp10                sta       path,u
                    leax      MDRs,pcr
                    lbsr      PEolS
                    lda       path,u
                    ldb       #SS.Reset
                    os9       I$SetStt
                    bcc       Dp20
                    leax      MRes,pcr
                    lbra      DpErr
Dp20                leax      MAft,pcr            1770 registers after the driver's SS.Reset
                    lbsr      PStr
                    lda       >FDCMD
                    lbsr      PHex
                    leax      MTrk,pcr
                    lbsr      PStr
                    lda       >FDTRK
                    lbsr      PHex
                    leax      MSec,pcr
                    lbsr      PStr
                    lda       >FDSEC
                    lbsr      PHex
                    lbsr      PEol
                    tst       eopt,u
                    beq       Dp22
* option E: seek and Write Track here, directly on the chip
                    leax      MSk0,pcr
                    lbsr      PEolS
                    leax      MWt0,pcr
                    lbsr      PEolS
                    inc       norep,u
                    clra
                    sta       >FDDAT
                    lda       #$10
                    lbsr      Watch
                    lda       #$F6
                    lbsr      XWr
                    clr       norep,u
                    lbsr      XRep
                    lbsr      PFDrq
                    bra       Dp90
Dp22                leax      tbuf,u              fill the track image
                    ldy       #$1A00
                    lda       #$4E
Dp25                sta       ,x+
                    leay      -1,y
                    bne       Dp25
                    leax      MDWt,pcr
                    lbsr      PEolS
                    lda       path,u
                    ldb       #SS.WTrk
                    leax      tbuf,u
                    ldy       #%00000010          side 0, double density
                    pshs      u
                    ldu       #0                  track 0
                    os9       I$SetStt
                    puls      u
                    bcc       Dp30
                    leax      MWtE,pcr
                    bra       DpErr
Dp30                leax      MOk,pcr
                    lbsr      PEolS
                    bra       Dp90
DpErr               pshs      b
                    lbsr      PStr
                    puls      a
                    lbsr      PHex
                    lbsr      PEol
Dp90                lda       path,u
                    beq       Dp95
                    os9       I$Close
Dp95                clrb
                    os9       F$Exit

* FPath - option F: the driver's format sequence on track 0, with the
* motor stopped first. Watch returns as soon as Busy drops.
FPath               lda       code,u
                    sta       >FDLAT              select, so MO can drop
                    leax      MMo0,pcr
                    lbsr      PEolS
                    ldx       #60000              about 6 s
Fp10                lda       >FDCMD
                    bpl       Fp20
                    lbsr      Dly
                    leax      -1,x
                    bne       Fp10
Fp20                leax      MSt,pcr
                    lbsr      PStr
                    lda       >FDCMD
                    lbsr      PHex
                    lbsr      PEol
                    leax      MRst,pcr
                    lbsr      PEolS
                    lda       #$00                Restore (spin-up from stop)
                    lbsr      Watch
* Seek, then Write Track at once (as the driver: about 0.1 ms between
* the end of the seek and $F6), the reports printed afterwards.
                    leax      MSk0,pcr
                    lbsr      PEolS
                    leax      MWt0,pcr
                    lbsr      PEolS
                    inc       norep,u
                    tst       gopt,u              option G: as the driver's SS.WTrk
                    beq       Fp30
                    lda       code,u
                    sta       >FDLAT              latch written again
                    clra
                    sta       >FDTRK              track register = head position
Fp30                clra
                    sta       >FDDAT
                    lda       #$10                Seek track 0, no verify
                    lbsr      Watch
                    lda       #$F6                Write Track, as the driver
                    lbsr      XWr
                    clr       norep,u
                    lbsr      XRep
                    lbsr      PFDrq
                    lbra      EndMot

* Watch - send Type I command A, watch the status for 3 s or until Busy
* drops, then print the report. Interrupts stay on.
Watch               pshs      a
                    clr       nidx,u
                    clr       nidx+1,u
                    ldd       #$FFFF
                    std       tend,u
                    clr       stor,u
                    clr       pstor,u
                    clr       prev,u
                    ldd       #WMAX
                    std       turns,u
                    puls      a
                    sta       >FDCMD
                    lbsr      Dly                 status valid after 32 us
Wa10                lda       >FDSTP
                    ora       pstor,u
                    sta       pstor,u
                    lda       >FDCMD
                    tfr       a,b
                    orb       stor,u
                    stb       stor,u
                    bita      #%00000010          index now?
                    beq       Wa20
                    ldb       prev,u
                    bitb      #%00000010          and not before?
                    bne       Wa20
                    ldx       nidx,u
                    leax      1,x
                    stx       nidx,u
Wa20                sta       prev,u
                    bita      #%00000001          Busy?
                    bne       Wa30
                    ldx       tend,u
                    cmpx      #$FFFF
                    bne       Wa30
                    ldd       #WMAX
                    subd      turns,u
                    std       tend,u              first turn with Busy = 0
                    tst       norep,u             back at once, no report
                    bne       WaRet
                    tst       fopt,u              option F: report at once
                    bne       WaRep
Wa30                lbsr      Dly
                    ldx       turns,u
                    leax      -1,x
                    stx       turns,u
                    bne       Wa10
                    bra       WaRep
WaRet               rts
* report
WaRep               leax      MIdx,pcr
                    lbsr      PStr
                    ldd       nidx,u
                    lbsr      PHex16
                    leax      MBsy,pcr
                    lbsr      PStr
                    ldd       tend,u
                    cmpd      #$FFFF
                    bne       Wa40
                    leax      MNev,pcr
                    lbsr      PStr
                    bra       Wa50
Wa40                lbsr      PHex16
                    leax      MTrn,pcr
                    lbsr      PStr
Wa50                lbsr      PEol
                    leax      MStS,pcr
                    lbsr      PStr
                    lda       stor,u
                    lbsr      PHex
                    leax      MStN,pcr
                    lbsr      PStr
                    lda       >FDCMD
                    lbsr      PHex
                    leax      MP08,pcr
                    lbsr      PStr
                    lda       pstor,u
                    lbsr      PHex
                    leax      MTrk,pcr
                    lbsr      PStr
                    lda       >FDTRK
                    lbsr      PHex
                    lbra      PEol

* RdAdr - Read Address ($C0): print the 6 ID bytes (track, side,
* sector, length code, CRC) and the status.
RdAdr               lda       #$C0
                    bsr       XCmd
                    leax      MId,pcr
                    lbsr      PStr
                    ldd       xcnt,u
                    beq       Ad20
                    cmpd      #6
                    bls       Ad05
                    ldd       #6
Ad05                leax      buf,u
Ad10                lda       ,x+
                    lbsr      PHex
                    lda       #$20
                    lbsr      PChr
                    decb
                    bne       Ad10
Ad20                lbra      XRep

* XCmd - send Type II/III command A with IRQs masked, store each DRQ
* byte in buf, until INTRQ, or Force Interrupt after about 3.4 s with
* neither DRQ nor INTRQ. Exit: xcnt = bytes, xst = status, tmo <> 0 if
* timed out.
XCmd                clr       tmo,u
                    ldb       #5
                    stb       outer,u
                    pshs      cc
                    orcc      #IntMasks
                    sta       >FDCMD
                    lbsr      Dly
                    leax      buf,u
                    ldy       #0
Xc10                lda       >FDSTP
                    bmi       Xc20
                    bne       Xc30                INTRQ
                    leay      1,y
                    bne       Xc10
                    dec       outer,u
                    bne       Xc10
                    lda       #$D0
                    sta       >FDCMD
                    lbsr      Dly
                    inc       tmo,u
                    bra       Xc30
Xc20                lda       >FDDAT
                    sta       ,x+
                    bra       Xc10
Xc30                puls      cc
                    tfr       x,d
                    leax      buf,u
                    pshs      x
                    subd      ,s++
                    std       xcnt,u
                    lda       >FDCMD
                    sta       xst,u
                    rts

* XWr - like XCmd, but each DRQ gets the byte $4E (a write).
XWr                 clr       tmo,u
                    ldb       #5
                    stb       outer,u
                    pshs      cc
                    orcc      #IntMasks
                    sta       >FDCMD
                    lbsr      Dly
                    ldx       #0
                    ldy       #0
                    ldd       #$FFFF
                    std       fdrq,u
                    clr       fdro,u              (5 rounds shown if no DRQ)
                    ldb       #$4E
Xw10                lda       >FDSTP
                    bmi       Xw20
                    bne       Xw30                INTRQ
                    leay      1,y
                    bne       Xw10
                    dec       outer,u
                    bne       Xw10
                    lda       >FDCMD              status before the stop
                    sta       xst,u
                    lda       #$D0
                    sta       >FDCMD
                    lbsr      Dly
                    inc       tmo,u
                    bra       Xw40
Xw20                stb       >FDDAT
                    leax      1,x
                    cmpx      #1                  first DRQ?
                    bne       Xw10
                    sty       fdrq,u              idle turns so far (about 10 us each)
                    lda       outer,u
                    sta       fdro,u
                    bra       Xw10
Xw30                lda       >FDCMD
                    sta       xst,u
Xw40                puls      cc
                    stx       xcnt,u
                    rts

* PFDrq - print the wait before the first DRQ of XWr: rounds of 65536
* idle turns (0.675 s each) and turns (19 E cycles, 10.3 us each).
PFDrq               leax      MFd,pcr
                    lbsr      PStr
                    lda       #5
                    suba      fdro,u              rounds done before the first DRQ
                    lbsr      PHex
                    lda       #':
                    lbsr      PChr
                    ldd       fdrq,u
                    lbsr      PHex16
                    lbra      PEol

* XRep - print "bytes $nnnn status $ss" and the timeout.
XRep                leax      MByt,pcr
                    lbsr      PStr
                    ldd       xcnt,u
                    lbsr      PHex16
                    leax      MStN,pcr
                    lbsr      PStr
                    lda       xst,u
                    lbsr      PHex
                    tst       tmo,u
                    beq       Xr10
                    leax      MTo,pcr
                    lbsr      PStr
Xr10                lbra      PEol

* Dly - about 100 us with the call (184 E cycles).
Dly                 pshs      a
                    lda       #31
Dl10                deca
                    bne       Dl10
                    puls      a,pc

* Output, as in at45tst.
PStr                pshs      a,y
                    ldy       lptr,u
PStr1               lda       ,x+
                    beq       PStr2
                    sta       ,y+
                    bra       PStr1
PStr2               sty       lptr,u
                    puls      a,y,pc

PEolS               bsr       PStr

PEol                pshs      d,x,y
                    lda       #C$CR
                    bsr       PChr
                    leax      line,u
                    ldd       lptr,u
                    pshs      x
                    subd      ,s++
                    tfr       d,y
                    lda       #1
                    os9       I$WritLn
                    leax      line,u
                    stx       lptr,u
                    puls      d,x,y,pc

PChr                pshs      y
                    ldy       lptr,u
                    sta       ,y+
                    sty       lptr,u
                    puls      y,pc

PHex16              pshs      b
                    bsr       PHex
                    puls      a
PHex                pshs      a
                    lsra
                    lsra
                    lsra
                    lsra
                    bsr       PNib
                    lda       ,s
                    bsr       PNib
                    puls      a,pc
PNib                anda      #$0F
                    adda      #'0
                    cmpa      #'9
                    bls       PNib1
                    adda      #7
PNib1               bra       PChr

MBan                fcc       /fdtst: WD1770 test, drive /
                    fcb       0
MLat                fcc       /, latch $/
                    fcb       0
MFi                 fcc       /Force interrupt: status $/
                    fcb       0
MP08                fcc       /  $EC08 $/
                    fcb       0
MSel                fcc       /Drive selected (LED should be on)/
                    fcb       0
MRst                fcc       /Restore $00 (6 ms), watched 3 s:/
                    fcb       0
MSk                 fcc       /Seek with verify to track 2 ($14), watched 3 s:/
                    fcb       0
MRd                 fcc       /Read sector track 2 sector 1 ($80), double density:/
                    fcb       0
MRa                 fcc       /Read Address ($C0) on track 2, double density:/
                    fcb       0
MRaS                fcc       /Read Address ($C0) on track 2, single density:/
                    fcb       0
MId                 fcc       /  ID /
                    fcb       0
MByt                fcc       /  bytes $/
                    fcb       0
MTo                 fcc       /  TIMEOUT 3.4 s/
                    fcb       0
MFst                fcc       /  first bytes /
                    fcb       0
MIdx                fcc       /  index pulses $/
                    fcb       0
MBsy                fcc       /  Busy dropped at turn $/
                    fcb       0
MNev                fcc       /never/
                    fcb       0
MTrn                fcc       / (x 0.1 ms)/
                    fcb       0
MStS                fcc       /  status bits seen $/
                    fcb       0
MStN                fcc       /  status now $/
                    fcb       0
MTrk                fcc       /  track reg $/
                    fcb       0
MMot                fcc       /Waiting for the motor to stop (up to 5 s)/
                    fcb       0
MRa79               fcc       /Read Address ($C0) on track 79 (expect none, status $90):/
                    fcb       0
MWs                 fcc       /Option W: seek to track 79 ($10), watched 3 s:/
                    fcb       0
MWt                 fcc       /Write Track ($F6) on track 79, all $4E (about $186A bytes expected):/
                    fcb       0
MMo0                fcc       /Option F: waiting for the motor to stop (drive selected, up to 6 s)/
                    fcb       0
MSt                 fcc       /  status $/
                    fcb       0
MSk0                fcc       /Seek track 0, no verify ($10), then at once:/
                    fcb       0
MWt0                fcc       /Write Track ($F6) on track 0, all $4E (status before any stop):/
                    fcb       0
MFd                 fcc       /  wait before first DRQ, rounds of 0.675 s : turns of 10.3 us  $/
                    fcb       0
MOpn                fcc       /Option D: open error $/
                    fcb       0
MDRs                fcc       /Option D: SS.Reset through the driver/
                    fcb       0
MRes                fcc       /  SS.Reset error $/
                    fcb       0
MDWt                fcc       /SS.WTrk track 0 side 0 DD, all $4E, through the driver/
                    fcb       0
MWtE                fcc       /  SS.WTrk error $/
                    fcb       0
MOk                 fcc       /  OK/
                    fcb       0
MAft                fcc       /  status $/
                    fcb       0
MSec                fcc       /  sector reg $/
                    fcb       0
MEnd                fcc       /Deselected. End./
                    fcb       0

                    emod
eom                 equ       *
                    end
