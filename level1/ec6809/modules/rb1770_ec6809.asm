********************************************************************
* rb1770_ec6809 - EC-6809 WD1770 floppy RBF driver
*
* Hardware (from the ESS540 EPROM and the board wiring):
*   $EC04-$EC07  WD1770: command/status, track, sector, data
*   $EC08        74LS244 status port: D7 = DRQ, D6 = INTRQ, D5-D0 = 0
*   $EC0C        drive latch (write): drive select $01/$02/$04,
*                $10 = side 1, $40 = single density (DDEN high)
* The descriptor gives the base $EC04; the other ports are offsets.
* The WD1770 drives the motors itself (MO, pin 20): there is no motor
* bit in the latch and no READY signal. There is no HALT and no NMI:
* data moves are polled on $EC08 with IRQ and FIRQ masked, as in ESS540.
*
* Derived from rb1773 (RBF side: drive tables, LSN0 copy, LSN to
* track/side/sector, SS.WTrk, SS.Reset). Removed: the CoCo $FF40
* control register, HALT/NMI, motor control and its VIRQ, the Disto
* SCII, 512-byte PC sectors, double stepping.
*
* WD1770 points (WD177X-00 data sheet):
*   - status bit 7 is Motor On (Not Ready on the 1773): never an error.
*     Error masks: read $1C (RNF, CRC, lost data), write $5C (+ WP),
*     write track $44 (WP, lost data).
*   - h = 0: the 1770 sets MO and waits 6 revolutions if the motor is
*     off. A Seek with verify (Type I, Busy bit polled, interrupts
*     on) spins the motor up and checks the disk before a transfer when
*     the drive changed, the track changed or the motor is off.
*   - a DRQ must be served within 23.5 us (MFM): the transfer loops take
*     about 12 us a byte at E = 1.8432 MHz.
*   - INTRQ is reset up to 8 us after a command write: Dly before polling.
*   - no disk = no index pulse: the command never ends. Type I commands
*     time out after 4 s, transfers after about 5 s; then Force
*     Interrupt ($D0) and E$NotRdy.
* IRQs stay masked from a Read/Write Sector command to its INTRQ: up to
* one revolution (200 ms) plus the transfer, and one revolution for a
* Write Track.
*
* Drives 0-1 (D0, D1). Disk geometry comes from LSN0 once it has
* been read, otherwise from the descriptor (needed while formatting).
*
* Load it after boot:  load rb1770_ec6809 d0 d1
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/05  Philippe Roehr
* Created from rb1773 for the EC-6809 WD1770.
* Fixes found on the board (fdtst):
* - Type I commands: wait on the Busy bit with a timed loop. F$Sleep 1
*   only gives up the time slice, so the 4 s timeout ended at once.
* - Init sends no Force Interrupt (it sets MO, and with no drive
*   selected the 1770 never sees the 9 index pulses that drop it).
*   Term waits for the motor to stop before it deselects.
* - Transfer loops: LEAU does not set Z. The wait counter now tests U
*   with CMPU; before, a transfer gave up after a few turns (0.1 ms),
*   long before the first DRQ (30 ms after Write Track).

                    nam       rb1770_ec6809
                    ttl       EC-6809 WD1770 floppy RBF driver

                    ifp1
                    use       defsfile
                    endc

tylg                set       Drivr+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

N.Drives            equ       2                   drives 0-1

* Port offsets from V.PORT ($EC04)
FDCMD               equ       0                   command (write), status (read)
FDTRK               equ       1                   track register
FDSEC               equ       2                   sector register
FDDAT               equ       3                   data register
FDSTP               equ       4                   status port $EC08 (74LS244)
FDLAT               equ       8                   drive latch $EC0C

* Status port bits
STDRQ               equ       %10000000           D7 = DRQ
STINT               equ       %01000000           D6 = INTRQ

* Drive latch bits
LTSIDE              equ       %00010000           side 1
LTSD                equ       %01000000           single density (DDEN = 1)

* WD1770 commands (h = 0: motor on and spin-up by the 1770)
C.REST              equ       $00                 Restore, no verify (+ rate)
C.SEEKV             equ       $14                 Seek with verify (+ rate)
C.SEEK              equ       $10                 Seek, no verify (+ rate)
C.READ              equ       $80                 Read Sector, single
C.WRITE             equ       $A2                 Write Sector, no precomp
C.WTRK              equ       $F6                 Write Track, 30 ms settle, no precomp
C.FINT              equ       $D0                 Force Interrupt, no interrupt

TBSIZE              equ       $1A00               format track buffer (as rb1773)

                    mod       eom,name,tylg,atrv,start,size

                    rmb       DRVBEG+(DRVMEM*N.Drives)
lastdrv             rmb       2                   drive table in use
drvchg              rmb       1                   <> 0: drive changed, seek needed
latch               rmb       1                   last value written to the latch
curtrk              rmb       1                   target track
curside             rmb       1                   target side 0/1
cursec              rmb       1                   target sector (ID number)
spt                 rmb       1                   sectors per track (per side)
sides               rmb       1                   1 or 2
qtmp                rmb       1                   LSN / spt
mfm                 rmb       1                   <> 0: double density
skcmd               rmb       1                   Seek command: C.SEEKV or C.SEEK
tries               rmb       1                   retry counter
                    ifgt      Level-1
fbuf                rmb       2                   format track buffer (system)
                    endc
vbuf                rmb       256                 write verify buffer
size                equ       .

                    fcb       DIR.+SHARE.+PEXEC.+PWRIT.+PREAD.+EXEC.+UPDAT.

name                fcs       /rb1770_ec6809/
                    fcb       edition

* Latch drive select codes (ESS540 table MF17F)
DrvCod              fcb       $01,$02             (drive 2 would be $04)

start               lbra      Init
                    lbra      Read
                    lbra      Write
                    lbra      GetStat
                    lbra      SetStat
                    lbra      Term

* Init
*
* Entry:
*    Y  = address of device descriptor
*    U  = address of device memory area
*
* Exit:
*    CC = carry set on error
*    B  = error code
*
Init                ldb       #N.Drives
                    stb       V.NDRV,u
                    leax      DRVBEG,u
In10                lda       #$FF
                    sta       DD.TOT,x            no LSN0 read yet
                    sta       V.TRAK,x            head position unknown
                    clr       DD.SPT,x            geometry from the descriptor
                    clr       DD.SPT+1,x
                    leax      DRVMEM,x
                    decb
                    bne       In10
* No Force Interrupt and no latch write here: a Force Interrupt sets MO
* (motor on), and the 1770 drops MO only after 9 index pulses from a
* selected drive. With no drive selected the motor would run for ever.
                    ldx       V.PORT,u
* Is the controller there? The sector register keeps what is written.
                    lda       #$5A
                    sta       FDSEC,x
                    lbsr      Dly
                    cmpa      FDSEC,x
                    bne       InNoHW
                    clrb
                    rts
InNoHW              ldb       #E$Unit
                    orcc      #Carry
                    rts

* Term
*
* Entry:
*    U  = address of device memory area
*
* The drive stays selected until the 1770 has dropped MO (status bit 7),
* at most about 3 s: deselected earlier, the 1770 would see no more index
* pulses and the motor would never stop.
Term                ldx       V.PORT,u
                    ldd       #32000              about 3 s
Te10                tst       FDCMD,x             Motor On?
                    bpl       Te20
                    lbsr      Dly
                    subd      #1
                    bne       Te10
Te20                clra
                    sta       FDLAT,x             deselect
                    sta       latch,u
                    clrb
                    rts

* GetStat: nothing here, RBF handles the usual codes.
GetStat             comb
                    ldb       #E$UnkSvc
                    rts

* Read
*
* Entry:
*    B  = MSB of LSN
*    X  = LSB of LSN
*    Y  = address of path descriptor
*    U  = address of device memory area
*
* Exit:
*    CC = carry set on error
*    B  = error code
*
Read                pshs      x,b                 0,s = LSN bits 23-16, 1,s = bits 15-0
                    lda       #4
                    sta       tries,u
Rd10                ldb       ,s
                    ldx       1,s
                    lbsr      Locate
                    bcs       Rd50
                    pshs      y
                    ldy       PD.BUF,y
                    lbsr      RdSec
                    puls      y
                    bcc       Rd80
Rd50                lbsr      Retry
                    bcc       Rd10
                    leas      3,s                 C and B kept
                    rts
* LSN 0: copy the disk description into the drive table.
Rd80                ldd       1,s
                    bne       Rd90
                    tst       ,s
                    bne       Rd90
                    pshs      y
                    ldx       lastdrv,u
                    ldy       PD.BUF,y
                    ldb       #DD.SIZ
Rd85                lda       ,y+
                    sta       ,x+
                    decb
                    bne       Rd85
                    puls      y
                    ldx       lastdrv,u
                    lda       DD.FMT,x
                    bita      #FMT.SIDE           double-sided disk?
                    beq       Rd90
                    lda       PD.SID,y            and a single-sided descriptor?
                    cmpa      #2
                    bhs       Rd90
                    leas      3,s
                    ldb       #E$BTyp
                    orcc      #Carry
                    rts
Rd90                leas      3,s
                    clrb
                    rts

* Write
*
* Entry:
*    B  = MSB of LSN
*    X  = LSB of LSN
*    Y  = address of path descriptor
*    U  = address of device memory area
*
* Exit:
*    CC = carry set on error
*    B  = error code
*
Write               pshs      x,b
                    lda       #4
                    sta       tries,u
Wr10                ldb       ,s
                    ldx       1,s
                    lbsr      Locate
                    bcs       Wr50
                    pshs      y
                    ldy       PD.BUF,y
                    lbsr      WrSec
                    puls      y
                    bcs       Wr50
                    tst       PD.VFY,y            0 = verify
                    bne       Wr90
                    lbsr      Vfy
                    bcc       Wr90
Wr50                lbsr      Retry
                    bcc       Wr10
                    leas      3,s
                    rts
Wr90                leas      3,s
                    clrb
                    rts

* Retry - decide on a retry after error B.
* Read, write, CRC and seek errors are retried, 4 tries in all; the
* last two start with a Restore. Exit: C clear = try again, C set = give
* up with B.
Retry               cmpb      #E$Read
                    beq       Rt10
                    cmpb      #E$Write
                    beq       Rt10
                    cmpb      #E$CRC
                    beq       Rt10
                    cmpb      #E$Seek
                    beq       Rt10
Rt05                orcc      #Carry
                    rts
Rt10                dec       tries,u
                    beq       Rt05
                    lda       tries,u
                    cmpa      #2
                    bhi       Rt20
                    ldx       lastdrv,u
                    lda       #$FF
                    sta       V.TRAK,x            head position unknown: Restore
Rt20                andcc     #^Carry
                    rts

* Vfy - read the sector just written into vbuf and compare with PD.BUF.
Vfy                 pshs      y
                    leay      vbuf,u
                    lbsr      RdSec
                    puls      y
                    bcs       Vf99
                    ldx       PD.BUF,y
                    pshs      u
                    leau      vbuf,u
                    clrb
Vf10                lda       ,x+
                    cmpa      ,u+
                    bne       Vf20
                    decb
                    bne       Vf10
                    puls      u
                    clrb
Vf99                rts
Vf20                puls      u
                    ldb       #E$Write
                    orcc      #Carry
                    rts

* SetStat
*
* Entry:
*    A  = function code
*    Y  = address of path descriptor
*    U  = address of device memory area
*
* Exit:
*    CC = carry set on error
*    B  = error code
*
SetStat             ldx       PD.RGS,y
                    ldb       R$B,x
                    cmpb      #SS.WTrk
                    beq       SSWTrk
                    cmpb      #SS.Reset
                    lbeq      SSRest
                    comb
                    ldb       #E$UnkSvc
                    rts

* SS.WTrk - format one track.
* Caller: X = track image, U = track, Y = bit 0 side, bit 1 double density
SSWTrk              lbsr      DrvTbl
                    lbcs      SW99
                    ldx       PD.RGS,y
                    lda       R$Y+1,x
                    clrb
                    lsra                          bit 0 = side
                    rolb
                    stb       curside,u
                    anda      #1                  bit 1 = double density
                    sta       mfm,u
                    lda       R$U+1,x
                    sta       curtrk,u
                    lda       #C.SEEK             no verify: the disk may be blank
                    sta       skcmd,u
                    lbsr      SelDrv
                    lbsr      SeekTrk
                    lbcs      SW99
                    ifgt      Level-1
* Level 2: copy the caller's track image into a system buffer.
                    pshs      y,u
                    ldd       #TBSIZE
                    os9       F$SRqMem            U = buffer
                    bcc       SW03
                    puls      y,u,pc              no memory: nothing to free
SW03                tfr       u,d
                    ldu       2,s
                    std       fbuf,u
                    ldx       >D.Proc
                    lda       P$Task,x            from the caller's task
                    ldb       >D.SysTsk           to the system task
                    ldx       PD.RGS,y
                    ldx       R$X,x
                    ldy       #TBSIZE
                    ldu       fbuf,u
                    os9       F$Move
                    puls      y,u
                    bcs       SW07                copy failed: free and exit
                    pshs      y
                    ldy       fbuf,u
                    lbsr      WrTrk
                    puls      y
SW07                pshs      b,cc
                    pshs      u
                    ldd       #TBSIZE
                    ldu       fbuf,u
                    os9       F$SRtMem
                    puls      u
                    puls      b,cc
                    else
                    pshs      y
                    ldx       PD.RGS,y
                    ldy       R$X,x
                    lbsr      WrTrk
                    puls      y
                    endc
                    bcs       SW99
* The disk is changing: geometry from the descriptor until LSN0 is read.
                    ldx       lastdrv,u
                    lda       #$FF
                    sta       DD.TOT,x
                    clr       DD.SPT,x
                    clr       DD.SPT+1,x
                    clrb
SW99                rts

* SS.Reset - head to track 0.
SSRest              lbsr      DrvTbl
                    bcs       SR99
                    clr       curside,u
                    lda       PD.DNS,y
                    anda      #DNS.MFM
                    sta       mfm,u
                    lbsr      SelDrv
                    lbra      Restore
SR99                rts

* DrvTbl - make the table of drive PD.DRV the current one.
* Exit: X = drive table, C set and B = E$Unit if no such drive.
DrvTbl              lda       PD.DRV,y
                    cmpa      #N.Drives
                    bhs       DT90
                    ldb       #DRVMEM
                    mul
                    leax      DRVBEG,u
                    leax      d,x
                    cmpx      lastdrv,u
                    beq       DT10
                    stx       lastdrv,u
                    lda       #1
                    sta       drvchg,u
DT10                clrb
                    rts
DT90                ldb       #E$Unit
                    orcc      #Carry
                    rts

* Locate - select the drive and side, seek, and load the sector register.
* Entry: B:X = LSN, Y = path descriptor
* Exit: C clear, or C set and B = error
Locate              pshs      x,b
                    lbsr      DrvTbl              X = drive table
                    lbcs      Lc90
                    lda       PD.DNS,y
                    anda      #DNS.MFM
                    sta       mfm,u
                    lda       #C.SEEKV
                    sta       skcmd,u
* Geometry: from LSN0 when read (DD.SPT 1-255), else from the descriptor.
                    lda       DD.SPT+1,x
                    beq       Lc05
                    tst       DD.SPT,x
                    bne       Lc05
                    sta       spt,u
                    lda       DD.FMT,x
                    anda      #FMT.SIDE
                    inca
                    sta       sides,u
                    bra       Lc10
Lc05                lda       PD.SCT+1,y
                    sta       spt,u
                    lda       PD.SID,y
                    sta       sides,u
Lc10                tst       spt,u
                    beq       Lc80
                    tst       ,s                  LSN above 65535?
                    bne       Lc80
                    clr       qtmp,u
                    ldd       1,s
                    beq       Lc30                LSN 0: track 0, side 0, sector 0
                    tst       DD.TOT,x            LSN0 read: check the range
                    bne       Lc20
                    cmpd      DD.TOT+1,x
                    bhs       Lc80
Lc20                subb      spt,u               D = D - spt
                    sbca      #0
                    bcs       Lc25
                    inc       qtmp,u
                    bra       Lc20
Lc25                addb      spt,u               B = sector on the track, base 0
Lc30                lda       PD.TYP,y
                    bita      #TYP.SBO            sectors numbered from 0?
                    bne       Lc35
                    incb
Lc35                stb       cursec,u
                    clr       curside,u
                    lda       qtmp,u              track number on all sides
                    ldb       sides,u
                    cmpb      #2
                    blo       Lc40
                    lsra                          2 sides: odd = side 1
                    bcc       Lc40
                    inc       curside,u
Lc40                sta       curtrk,u
                    lbsr      SelDrv
                    lbsr      SeekTrk
                    bcs       Lc90
                    ldx       V.PORT,u
                    lda       cursec,u
                    sta       FDSEC,x
                    leas      3,s
                    clrb
                    rts
Lc80                ldb       #E$Sect
Lc90                leas      3,s
                    orcc      #Carry
                    rts

* SelDrv - write the latch: drive PD.DRV, side curside, density mfm.
SelDrv              lda       PD.DRV,y
                    leax      DrvCod,pcr
                    lda       a,x
                    tst       curside,u
                    beq       Sd10
                    ora       #LTSIDE
Sd10                tst       mfm,u
                    bne       Sd20
                    ora       #LTSD
Sd20                sta       latch,u
                    ldx       V.PORT,u
                    sta       FDLAT,x
                    rts

* SeekTrk - bring the head of the current drive to curtrk.
* A Restore first if the head position is unknown. A Seek (skcmd) if the
* drive changed, the motor is off (spin-up) or the track differs.
* Exit: C clear, or C set and B = error
SeekTrk             ldx       lastdrv,u
                    lda       V.TRAK,x
                    cmpa      #$FF
                    bne       St10
                    lbsr      Restore
                    bcs       St99
St10                ldx       V.PORT,u
                    tst       drvchg,u
                    bne       St30
                    lda       FDCMD,x             status bit 7 = Motor On
                    bpl       St30
                    ldx       lastdrv,u
                    lda       V.TRAK+1,x
                    cmpa      curtrk,u
                    beq       St90
St30                ldx       lastdrv,u
                    lda       V.TRAK+1,x          where the head of this drive is
                    ldx       V.PORT,u
                    sta       FDTRK,x
                    lda       curtrk,u
                    sta       FDDAT,x             destination
                    ldb       skcmd,u
                    lbsr      TypeI
                    bcs       St95
                    bita      #%00010000          seek error (verify failed)?
                    bne       St80
                    ldx       lastdrv,u
                    clr       V.TRAK,x
                    lda       curtrk,u
                    sta       V.TRAK+1,x
                    clr       drvchg,u
St90                clrb
                    rts
St80                ldb       #E$Seek
St95                ldx       lastdrv,u
                    lda       #$FF
                    sta       V.TRAK,x            head position unknown
                    orcc      #Carry
St99                rts

* Restore - head of the current drive to track 0.
Restore             ldb       #C.REST
                    lbsr      TypeI
                    bcs       Rs90
                    bita      #%00000100          Type I status bit 2: track 0
                    beq       Rs80
                    ldx       lastdrv,u
                    clr       V.TRAK,x
                    clr       V.TRAK+1,x
                    clrb
                    rts
Rs80                ldb       #E$Seek
Rs90                ldx       lastdrv,u
                    lda       #$FF
                    sta       V.TRAK,x
                    orcc      #Carry
                    rts

* TypeI - send Type I command B (the step rate is added here from
* PD.STP) and wait, interrupts on, until the Busy bit (status bit 0)
* drops, as ESS540 does. The wait is a timed loop (about 93 us a turn,
* more with interrupts), not F$Sleep, so it cannot end early.
* Exit: A = status register, C clear; or C set, B = E$NotRdy after
* about 4 s (no disk: no index pulse), Force Interrupt sent.
TOTYP1              equ       43000               4 s / 93 us
TypeI               lda       PD.STP,y            OS-9 code 0-3 = 30/20/12/6 ms
                    anda      #%00000011
                    eora      #%00000011          1770 r1 r0: 6/12/20/30 ms = 0-3
                    pshs      a
                    orb       ,s+
                    ldx       V.PORT,u
                    stb       FDCMD,x
                    lbsr      Dly                 status valid after 32 us
                    ldd       #TOTYP1
                    pshs      d
Ti10                lda       FDCMD,x             status (also clears INTRQ)
                    bita      #%00000001          Busy?
                    beq       Ti80
                    lbsr      Dly
                    ldd       ,s
                    subd      #1
                    std       ,s
                    bne       Ti10
                    leas      2,s
                    lbsr      FrcInt
                    ldb       #E$NotRdy
                    orcc      #Carry
                    rts
Ti80                leas      2,s
                    andcc     #^Carry
                    rts

* FrcInt - Force Interrupt, wait, read the status (clears INTRQ).
* Exit: X = port, A = status
FrcInt              ldx       V.PORT,u
                    lda       #C.FINT
                    sta       FDCMD,x
                    lbsr      Dly
                    lda       FDCMD,x
                    rts

* Dly - about 75 us: more than the 1770 needs after a command write
* (INTRQ reset 8 us, status valid 32 us MFM / 64 us FM) or a Force
* Interrupt (16 us MFM / 32 us FM).
Dly                 pshs      a
                    lda       #24
Dl10                deca
                    bne       Dl10
                    puls      a,pc

* Transfers. IRQ and FIRQ are masked from the command to INTRQ.
* The wait counter (U, then 0,s) runs only while neither DRQ nor INTRQ
* is set: about 5 s. Frame: 0,s = outer count, 1,s = long-sector flag,
* 2,s = CC, 3,s = U.

* RdSec - read one sector into Y (256 bytes kept).
* Exit: C clear, or C set and B = error
RdSec               ldx       V.PORT,u
                    pshs      cc,u
                    ldd       #$0600
                    pshs      d
                    ldu       #0
                    lda       #C.READ
                    orcc      #IntMasks
                    sta       FDCMD,x
                    lbsr      Dly
                    clrb                          256 bytes
Rs10                lda       FDSTP,x             D7 = DRQ, D6 = INTRQ
                    bmi       Rs30
                    bne       Rs60
                    leau      -1,u
                    cmpu      #0                  (LEAU does not set Z)
                    bne       Rs10
                    dec       ,s
                    bne       Rs10
                    lbra      XTmo
Rs30                lda       FDDAT,x
                    sta       ,y+
                    decb
                    bne       Rs10
* 256 bytes in: more is a longer sector, read and dropped.
Rs40                lda       FDSTP,x
                    bmi       Rs45
                    bne       Rs60
                    leau      -1,u
                    cmpu      #0                  (LEAU does not set Z)
                    bne       Rs40
                    dec       ,s
                    bne       Rs40
                    lbra      XTmo
Rs45                lda       FDDAT,x
                    lda       #1
                    sta       1,s
                    bra       Rs40
Rs60                lda       FDCMD,x             status (clears INTRQ)
                    ldb       #E$Read
                    anda      #%00011100          RNF, CRC, lost data
                    lbra      XEnd

* WrSec - write one sector from Y (256 bytes).
WrSec               ldx       V.PORT,u
                    pshs      cc,u
                    ldd       #$0600
                    pshs      d
                    ldu       #0
                    lda       #C.WRITE
                    orcc      #IntMasks
                    sta       FDCMD,x
                    lbsr      Dly
                    clrb
Ws10                lda       FDSTP,x
                    bmi       Ws30
                    bne       Ws60
                    leau      -1,u
                    cmpu      #0                  (LEAU does not set Z)
                    bne       Ws10
                    dec       ,s
                    bne       Ws10
                    lbra      XTmo
Ws30                lda       ,y+
                    sta       FDDAT,x
                    decb
                    bne       Ws10
* 256 bytes out: a longer sector gets zeros and an error.
Ws40                lda       FDSTP,x
                    bmi       Ws45
                    bne       Ws60
                    leau      -1,u
                    cmpu      #0                  (LEAU does not set Z)
                    bne       Ws40
                    dec       ,s
                    bne       Ws40
                    lbra      XTmo
Ws45                clra
                    sta       FDDAT,x
                    lda       #1
                    sta       1,s
                    bra       Ws40
Ws60                lda       FDCMD,x
                    ldb       #E$Write
                    anda      #%01011100          WP, RNF, CRC, lost data
                    bra       XEnd

* WrTrk - write a track from Y until the index pulse ends it.
WrTrk               ldx       V.PORT,u
                    pshs      cc,u
                    ldd       #$0600
                    pshs      d
                    ldu       #0
                    lda       #C.WTRK
                    orcc      #IntMasks
                    sta       FDCMD,x
                    lbsr      Dly
Wt10                lda       FDSTP,x
                    bmi       Wt30
                    bne       Wt60
                    leau      -1,u
                    cmpu      #0                  (LEAU does not set Z)
                    bne       Wt10
                    dec       ,s
                    bne       Wt10
                    lbra      XTmo
Wt30                lda       ,y+
                    sta       FDDAT,x
                    bra       Wt10
Wt60                lda       FDCMD,x
                    ldb       #E$Write
                    anda      #%01000100          WP, lost data

* XEnd - end of a transfer: A = status bits to check, B = lost-data error.
XEnd                tst       1,s                 longer sector than 256?
                    leas      2,s                 (LEAS keeps the flags)
                    beq       Xe05
                    puls      cc,u                interrupts as before
                    bra       Xe90
Xe05                puls      cc,u                interrupts as before
                    tsta
                    beq       Xe80
                    bita      #%01000000
                    beq       Xe10
                    ldb       #E$WP
                    bra       Xe85
Xe10                bita      #%00010000
                    beq       Xe20
                    ldb       #E$Seek             record not found
                    bra       Xe85
Xe20                bita      #%00001000
                    beq       Xe85                (else lost data: B)
                    ldb       #E$CRC
                    bra       Xe85
Xe80                clrb
                    rts
Xe90                ldb       #E$BTyp             not a 256-byte sector
Xe85                orcc      #Carry
                    rts

* XTmo - no INTRQ: no disk or no index pulse.
XTmo                lda       #C.FINT
                    sta       FDCMD,x
                    lbsr      Dly
                    lda       FDCMD,x
                    leas      2,s
                    puls      cc,u
                    ldb       #E$NotRdy
                    orcc      #Carry
                    rts

                    emod
eom                 equ       *
                    end
