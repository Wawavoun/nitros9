********************************************************************
* at45tst - EC-6809 AT45DB041E test on the I/O board, SPI CS3
*
* Everything runs from this module. The I/O board EPROM is not called.
*
* Use: at45tst [0-3]   SPI speed 0 = 921.6 kHz, 1 = 460.8, 2 = 230.4,
*                      3 = 115.2. Default: the speed the SD driver left.
*
* 1. PCA9554 at I2C address $40/$41 (A2-A0 low), through the PCF8584 at
*    $EE80: P2 (/MEM_WP) and P3 (/MEM_RST) become outputs driven high.
*    The other pins keep their direction (P0-P1 SD detect, P4-P5 switch
*    SW1, P6-P7 on J7). The register values are printed.
* 2. AT45DB041E on SPI CS3, through the SPI master at $EE90:
*    resume from deep power-down (ABh), JEDEC ID (9Fh, 1F 24 00 01 00),
*    status (D7h, page size 256 or 264).
* 3. Two passes on the last page of the chip (page 2047): program the
*    page through buffer 1 with built-in erase (82h), wait for ready,
*    read it back (03h) and compare. Pass 2 writes the complement of
*    pass 1, so every bit is written both ways. Only that page changes.
*
* Sharing with NitrOS-9: each SPI and each I2C transfer runs with IRQs
* masked, so neither the SD driver nor the Clock2 minute read can come
* in between. The SPI control register cannot be read back: the EPROM
* keeps its last value in SPI_IMG ($EA18, I/O RAM). Each transfer here
* uses its own speed (or that one), writes SPI_IMG with each control
* write, and puts the SD driver's byte back at the end of the transfer, so
* the SD driver finds a consistent image. CS3 is high on exit.
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/01  Philippe Roehr
* Created. Same tests as the FLEX AT45_Test, plus a flash page.
*   2      2026/12/02  Philippe Roehr
* Line buffer 128 bytes with a guard (the NOK line overran it). A failed
* pass lists the first 8 bad bytes and reads the page a second time.
*   3      2026/12/02  Philippe Roehr
* Optional speed argument 0-3 (at45tst 3 = 115.2 kHz), the SD driver's
* speed is put back after each transfer. The ID is read 100 times.
*   4      2026/12/02  Philippe Roehr
* Each received byte is read twice from DATA; the differences are
* counted (a fault in the parallel bus read, not on MISO).

                    nam       at45tst
                    ttl       EC-6809 AT45DB041E test

                    ifp1
                    use       defsfile
                    endc

tylg                set       Prgrm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       4

* SPI master, as in io_eprom_nos9.asm
SPIDAT              equ       $EE90               W starts 8 clocks, R = MISO
SPISTA              equ       $EE91               R  D7 = busy
SPICTL              equ       $EE91               W  control
SPIIMG              equ       $EA18               EPROM copy of the control byte
CTL.CS              equ       %00000011           chip number
CTL.ON              equ       %00000100           1 = that CS low
CTL.SPD             equ       %00011000           speed
CTL.IE              equ       %00100000           INTN enable
SPI.TMO             equ       $0800               control-write give-up
SPI.SPN             equ       64                  byte-clock give-up

* PCF8584, as in io_eprom_nos9.asm
PCFS0               equ       $EE80
PCFS1               equ       $EE81
S1.S0P              equ       $80                 select S0'
S1.S2               equ       $A0                 select S2
S1.IDLE             equ       $C1                 ESO, ACK, bus idle
S1.STRT             equ       $C5                 start + address
S1.REP              equ       $45                 repeated start
S1.STOP             equ       $C3
S1.NACK             equ       $40                 ESO, ACK = 0
S2.CLK              equ       $18                 8 MHz, SCL about 90 kHz
S0P.OWN             equ       $55
ST.BER              equ       %00010000
ST.LRB              equ       %00001000
ST.BB               equ       %00000001           1 = bus free
I2C.TMO             equ       $8000

* PCA9554 (not PCA9554A: that one is $70/$71)
PCA.W               equ       $40
PCA.R               equ       $41
PCA.IN              equ       0
PCA.OUT             equ       1
PCA.CFG             equ       3                   1 = input
PCA.MSK             equ       %00001100           P3 /MEM_RST, P2 /MEM_WP

* AT45DB041E
AT.CS               equ       3
PAGENO              equ       2047                last page
P256H               equ       PAGENO/256          256-byte pages: page << 8
P256L               equ       PAGENO&$FF
P264H               equ       PAGENO/128          264-byte pages: page << 9
P264L               equ       (PAGENO*2)&$FF
NPASS               equ       2
NIDRD               equ       100                 ID reads (MIdN2 says $64)
RDYTMO              equ       200                 status polls, one tick apart

                    org       0
lptr                rmb       2                   next free byte in line
pagesz              rmb       2                   256 or 264
cnt                 rmb       2
errcnt              rmb       2
errofs              rmb       2                   first bad offset, $FFFF none
adr2                rmb       1                   address bytes of the page
adr1                rmb       1
pass                rmb       1
pmask               rmb       1                   $00 pass 1, $FF pass 2
fails               rmb       1
tries               rmb       1
pcaout              rmb       1
pcacfg              rmb       1
pcain               rmb       1
idbuf               rmb       5
stabuf              rmb       2
rdmis               rmb       2                   DATA read twice, different
idsav               rmb       5                   first wrong ID
idbad               rmb       1                   wrong ID reads
nid                 rmb       1
spd                 rmb       1                   our speed bits, $FF = SD's
img0                rmb       1                   SD driver's control, CS off
bufa                rmb       2                   Comp: start of the first buffer
ofs                 rmb       2                   PrBad: offset
nshow               rmb       1                   PrBad: lines left
wv                  rmb       1                   PrBad: wrote
rv                  rmb       1                   PrBad: read
LINESZ              equ       128
line                rmb       LINESZ
wbuf                rmb       264
rbuf                rmb       264
rbuf2               rmb       264                 second read after a failure
                    rmb       256                 stack
size                equ       .

                    mod       eom,name,tylg,atrv,start,size

name                fcs       /at45tst/
                    fcb       edition

start               leay      line,u
                    sty       lptr,u
                    clr       fails,u
                    clr       rdmis,u
                    clr       rdmis+1,u
                    lda       >SPIIMG             SD driver's control, CS off
                    anda      #CTL.SPD+CTL.IE
                    sta       img0,u
* optional speed: one digit 0-3 (0 = 921.6 kHz ... 3 = 115.2 kHz)
                    lda       #$FF                none: keep the SD driver's speed
                    sta       spd,u
Arg1                ldb       ,x+
                    cmpb      #$20
                    beq       Arg1
                    subb      #'0
                    cmpb      #3
                    bhi       Arg2
                    lslb
                    lslb
                    lslb
                    stb       spd,u
Arg2                leax      MBan,pcr
                    lbsr      PEolS
                    leax      MSpd,pcr
                    lbsr      PStr
                    lda       spd,u
                    bpl       Arg3
                    lda       img0,u
                    anda      #CTL.SPD
Arg3                lsra
                    lsra
                    lsra
                    pshs      a
                    adda      #'0
                    lbsr      PChr
                    puls      a
                    ldb       #8                  table entries are 8 bytes
                    mul
                    leax      MKhz,pcr
                    leax      b,x
                    lbsr      PStr
                    tst       spd,u
                    bpl       Arg4
                    leax      MSpdSd,pcr
                    lbsr      PStr
Arg4                lbsr      PEol

* PCA9554: /WP and /RST high
                    lbsr      PcaSet
                    bcc       Pca1
                    leax      MI2c,pcr
                    lbsr      PEolS
                    lbra      Verd1
Pca1                leax      MPca,pcr
                    lbsr      PStr
                    lda       pcaout,u
                    lbsr      PHex
                    leax      MCfg,pcr
                    lbsr      PStr
                    lda       pcacfg,u
                    lbsr      PHex
                    leax      MIn,pcr
                    lbsr      PStr
                    lda       pcain,u
                    lbsr      PHex
                    anda      #PCA.MSK
                    cmpa      #PCA.MSK
                    beq       Pca2
                    inc       fails,u
                    leax      MPinNo,pcr          /WP or /RST reads low
                    lbsr      PStr
Pca2                lbsr      PEol
                    ldx       #2                  /RST high: tRST recovery
                    os9       F$Sleep

* wake up from deep power-down, then the ID
                    lda       #$AB
                    lbsr      SpiOp
                    lbcs      SpiBad
                    ldx       #1
                    os9       F$Sleep
* the ID NIDRD times: a read-stability test. The ID printed is the
* first one that was wrong, else the last one.
                    clr       idbad,u
                    lda       #NIDRD
                    sta       nid,u
IdLp                lbsr      RdId
                    lbcs      SpiBad
                    leax      idbuf,u
                    leay      IdRef,pcr
                    ldb       #5
IdCmp               lda       ,x+
                    cmpa      ,y+
                    bne       IdWrg
                    decb
                    bne       IdCmp
                    bra       IdNxt
IdWrg               inc       idbad,u
                    lda       idbad,u
                    cmpa      #1
                    bne       IdNxt
                    ldd       idbuf,u             keep the first wrong ID
                    std       idsav,u
                    ldd       idbuf+2,u
                    std       idsav+2,u
                    lda       idbuf+4,u
                    sta       idsav+4,u
IdNxt               dec       nid,u
                    bne       IdLp
                    leax      MId,pcr
                    lbsr      PStr
                    leax      idbuf,u
                    tst       idbad,u
                    beq       IdPr
                    leax      idsav,u
IdPr                ldb       #5
                    lbsr      PBlk
                    leax      MIdN1,pcr
                    lbsr      PStr
                    lda       idbad,u
                    lbsr      PHex
                    leax      MIdN2,pcr
                    lbsr      PStr
                    tst       idbad,u
                    beq       IdOk
                    inc       fails,u
                    leax      MNok,pcr
                    lbsr      PEolS
                    lda       idbad,u
                    cmpa      #NIDRD
                    lbeq      Verd                never right: no flash test
                    bra       IdEnd
IdOk                leax      MOk,pcr
                    lbsr      PEolS
IdEnd

* status: page size and protection
                    lbsr      RdSta
                    lbcs      SpiBad
                    leax      MSta,pcr
                    lbsr      PStr
                    leax      stabuf,u
                    ldb       #2
                    lbsr      PBlk
                    lda       stabuf,u
                    bita      #$01                1 = 256-byte pages
                    bne       Sz256
                    ldd       #264
                    std       pagesz,u
                    ldd       #P264H*256+P264L
                    std       adr2,u
                    leax      M264,pcr
                    bra       Sz1
Sz256               ldd       #256
                    std       pagesz,u
                    ldd       #P256H*256+P256L
                    std       adr2,u
                    leax      M256,pcr
Sz1                 lbsr      PStr
                    lda       stabuf,u
                    bita      #$02                software sector protection
                    beq       Sz2
                    leax      MProt,pcr
                    lbsr      PStr
Sz2                 lbsr      PEol

* the page passes
                    clr       pass,u
                    clr       pmask,u
PassLp              lbsr      Fill
                    leax      MPass,pcr
                    lbsr      PStr
                    lda       pass,u
                    adda      #'1
                    lbsr      PChr
                    leax      MPage,pcr
                    lbsr      PStr
                    ldd       #PAGENO
                    lbsr      PHex16
                    leax      MData,pcr
                    lbsr      PStr
                    leax      wbuf,u
                    ldb       #4
                    lbsr      PBlk
                    leax      MDots,pcr
                    lbsr      PStr

                    lbsr      Prog                82h, the chip starts at CS high
                    lbcs      SpiBad
                    lbsr      WtRdy
                    lbcs      SpiBad
                    tsta
                    bmi       Pg1
                    inc       fails,u
                    leax      MTmo,pcr            still busy
                    lbsr      PEolS
                    lbra      Verd
Pg1                 lda       stabuf+1,u
                    bita      #$20                EPE: erase or program error
                    beq       Pg2
                    inc       fails,u
                    leax      MEpe,pcr
                    lbsr      PStr
Pg2                 leax      rbuf,u
                    lbsr      RdPage
                    lbcs      SpiBad
                    leax      wbuf,u
                    leay      rbuf,u
                    lbsr      Comp
                    ldd       errcnt,u
                    bne       PgBad
                    leax      MOk,pcr
                    lbsr      PEolS
                    lbra      PgNext
PgBad               inc       fails,u
                    leax      MBad1,pcr
                    lbsr      PStr
                    ldd       errcnt,u
                    lbsr      PHex16
                    leax      MBad2,pcr
                    lbsr      PEolS
                    lbsr      PrBad
* read the page again: does the second read give the same bytes?
                    leax      rbuf2,u
                    lbsr      RdPage
                    lbcs      SpiBad
                    leax      rbuf,u
                    leay      rbuf2,u
                    lbsr      Comp
                    leax      MRer,pcr
                    lbsr      PStr
                    ldd       errcnt,u
                    lbsr      PHex16
                    leax      MRer2,pcr
                    lbsr      PEolS
PgNext              com       pmask,u
                    inc       pass,u
                    lda       pass,u
                    cmpa      #NPASS
                    lbne      PassLp

Verd                lbsr      SpiOff
                    leax      MRdm1,pcr
                    lbsr      PStr
                    ldd       rdmis,u
                    lbsr      PHex16
                    leax      MRdm2,pcr
                    lbsr      PEolS
                    ldd       rdmis,u
                    beq       Verd1
                    inc       fails,u
Verd1               leax      MAllOk,pcr
                    tst       fails,u
                    beq       Verd2
                    leax      MAllNo,pcr
Verd2               lbsr      PEolS
                    clrb
                    os9       F$Exit

SpiBad              lbsr      SpiOff
                    leax      MSpi,pcr
                    lbsr      PEolS
                    inc       fails,u
                    bra       Verd1

* SpiOff. CS high, IRQs masked around the control write.
SpiOff              pshs      cc
                    orcc      #IntMasks
                    lbsr      SpiDes
                    puls      cc,pc

* Fill. wbuf = offset low byte EOR $5A EOR pmask.
Fill                leax      wbuf,u
                    ldy       pagesz,u
                    clrb
Fill1               tfr       b,a
                    eora      #$5A
                    eora      pmask,u
                    sta       ,x+
                    incb
                    leay      -1,y
                    bne       Fill1
                    rts

* PrBad. List the first 8 bytes where wbuf and rbuf differ.
PrBad               lda       #8
                    sta       nshow,u
                    clr       ofs,u
                    clr       ofs+1,u
PrB1                ldd       ofs,u
                    leax      wbuf,u
                    lda       d,x
                    sta       wv,u
                    ldd       ofs,u
                    leax      rbuf,u
                    lda       d,x
                    sta       rv,u
                    cmpa      wv,u
                    beq       PrB2
                    leax      MAt,pcr
                    lbsr      PStr
                    ldd       ofs,u
                    lbsr      PHex16
                    leax      MWrote,pcr
                    lbsr      PStr
                    lda       wv,u
                    lbsr      PHex
                    leax      MRead,pcr
                    lbsr      PStr
                    lda       rv,u
                    lbsr      PHex
                    leax      MXor,pcr
                    lbsr      PStr
                    lda       rv,u
                    eora      wv,u
                    lbsr      PHex
                    lbsr      PEol
                    dec       nshow,u
                    beq       PrB3
PrB2                ldd       ofs,u
                    addd      #1
                    std       ofs,u
                    cmpd      pagesz,u
                    blo       PrB1
PrB3                rts

* Comp. Compare pagesz bytes at X and Y. errcnt = bytes that differ,
* errofs = offset of the first one ($FFFF none).
Comp                stx       bufa,u
                    ldd       pagesz,u
                    std       cnt,u
                    clr       errcnt,u
                    clr       errcnt+1,u
                    ldd       #$FFFF
                    std       errofs,u
Comp1               lda       ,x+
                    cmpa      ,y+
                    beq       Comp2
                    ldd       errcnt,u
                    addd      #1
                    std       errcnt,u
                    ldd       errofs,u
                    cmpd      #$FFFF
                    bne       Comp2
                    tfr       x,d                 offset = X - 1 - bufa
                    subd      #1
                    subd      bufa,u
                    std       errofs,u
Comp2               ldd       cnt,u
                    subd      #1
                    std       cnt,u
                    bne       Comp1
                    rts

* WtRdy. Read the status until ready, one tick between reads.
* C = 1 SPI failure. Else A = status byte 1 (bit 7 clear: timeout).
WtRdy               lda       #RDYTMO
                    sta       tries,u
WtRdy1              lbsr      RdSta
                    bcs       WtRdyX
                    lda       stabuf,u
                    bmi       WtRdyX              ready, C = 0
                    ldx       #1
                    os9       F$Sleep
                    dec       tries,u
                    bne       WtRdy1
                    lda       stabuf,u            still busy
                    andcc     #$FE
WtRdyX              rts

*-------------------------------------------------------------------
* AT45 transfers. Each one: IRQs masked, CS3 low ... CS3 high, IRQs
* as before. C = 1 on an SPI timeout. They end at TxEnd or TxBad with
* the caller's CC on the stack.

* SpiOp. One opcode alone (A).
SpiOp               pshs      cc
                    orcc      #IntMasks
                    pshs      a
                    lbsr      SpiSel
                    puls      a
                    lbcs      TxBad
                    lbsr      SpiByt
                    lbcs      TxBad
                    lbra      TxEnd

* RdId. 9Fh, five bytes into idbuf.
RdId                pshs      cc
                    orcc      #IntMasks
                    lbsr      SpiSel
                    lbcs      TxBad
                    lda       #$9F
                    lbsr      SpiByt
                    lbcs      TxBad
                    leax      idbuf,u
                    ldy       #5
                    lbsr      RcvBlk
                    lbcs      TxBad
                    bra       TxEnd

* RdSta. D7h, two bytes into stabuf.
RdSta               pshs      cc
                    orcc      #IntMasks
                    lbsr      SpiSel
                    lbcs      TxBad
                    lda       #$D7
                    lbsr      SpiByt
                    bcs       TxBad
                    leax      stabuf,u
                    ldy       #2
                    lbsr      RcvBlk
                    bcs       TxBad
                    bra       TxEnd

* Prog. 82h + page address, then pagesz bytes from wbuf.
Prog                pshs      cc
                    orcc      #IntMasks
                    lbsr      SpiSel
                    bcs       TxBad
                    lda       #$82
                    lbsr      SndAdr
                    bcs       TxBad
                    leax      wbuf,u
                    ldy       pagesz,u
                    lbsr      SndBlk
                    bcs       TxBad
                    bra       TxEnd

* RdPage. 03h + page address, then pagesz bytes into X.
* SpiSel and SndAdr keep X.
RdPage              pshs      cc
                    orcc      #IntMasks
                    lbsr      SpiSel
                    bcs       TxBad
                    lda       #$03
                    lbsr      SndAdr
                    bcs       TxBad
                    ldy       pagesz,u
                    lbsr      RcvBlk
                    bcs       TxBad
*                   bra       TxEnd

TxEnd               lbsr      SpiDes
                    bcs       TxBad1
                    puls      cc
                    andcc     #$FE
                    rts
TxBad               lbsr      SpiDes
TxBad1              puls      cc
                    orcc      #Carry
                    rts

* SndAdr. Opcode A, then adr2, adr1, 0.
SndAdr              lbsr      SpiByt
                    bcs       SndAdX
                    lda       adr2,u
                    lbsr      SpiByt
                    bcs       SndAdX
                    lda       adr1,u
                    lbsr      SpiByt
                    bcs       SndAdX
                    clra
                    lbsr      SpiByt
SndAdX              rts

* SndBlk. Y bytes from X.
SndBlk              lda       ,x+
                    lbsr      SpiByt
                    bcs       SndBlX
                    leay      -1,y
                    bne       SndBlk
SndBlX              rts

* RcvBlk. Y bytes into X, clocking $FF.
RcvBlk              lda       #$FF
                    lbsr      SpiByt
                    bcs       RcvBlX
                    sta       ,x+
                    leay      -1,y
                    bne       RcvBlk
RcvBlX              rts

*-------------------------------------------------------------------
* SPI master. Call with IRQs masked.

* SpiSel. CS3 low. IE as in SPIIMG, speed from spd (or SPIIMG's when
* spd = $FF). The SD driver's control byte (CS off) is saved in img0.
SpiSel              pshs      b
                    lda       >SPIIMG
                    anda      #CTL.SPD+CTL.IE
                    sta       img0,u
                    ldb       spd,u
                    bmi       SpiSl1
                    anda      #CTL.IE
                    pshs      b
                    ora       ,s+
SpiSl1              ora       #CTL.ON+AT.CS
                    lbsr      SpiWct
                    puls      b,pc

* SpiDes. All CS high, the SD driver's speed and IE put back.
SpiDes              lda       img0,u

* SpiWct. Wait until the shifter is idle, then write A to SPIIMG and
* to the control register. C = 1 if it stays busy (nothing written).
SpiWct              pshs      a,x
                    ldx       #SPI.TMO
SpiWc1              lda       >SPISTA
                    bpl       SpiWc2
                    leax      -1,x
                    bne       SpiWc1
                    puls      a,x
                    orcc      #Carry
                    rts
SpiWc2              puls      a,x
                    sta       >SPIIMG
                    sta       >SPICTL
                    andcc     #$FE
                    rts

* SpiByt. Exchange A. A = MISO. C = 1 timeout, A = $FF. B, X, Y kept.
SpiByt              pshs      a,b
                    ldb       #SPI.SPN
SpiBy0              lda       >SPISTA
                    bpl       SpiBy1
                    decb
                    bne       SpiBy0
                    bra       SpiTmo
SpiBy1              lda       ,s
                    sta       >SPIDAT             starts the eight clocks
                    ldb       #SPI.SPN
SpiBy2              lda       >SPISTA
                    bpl       SpiBy3
                    decb
                    bne       SpiBy2
SpiTmo              puls      a,b
                    lda       #$FF
                    orcc      #Carry
                    rts
SpiBy3              lda       >SPIDAT
                    sta       ,s
* the byte stays in the 299 until the next transfer: a second read of
* DATA must give the same byte, else the parallel bus read is at fault
                    cmpa      >SPIDAT
                    beq       SpiBy4
                    ldd       rdmis,u
                    addd      #1
                    std       rdmis,u
SpiBy4              andcc     #$FE
                    puls      a,b,pc

*-------------------------------------------------------------------
* PCA9554 through the PCF8584.

* PcaSet. Output latch high on P2-P3 first, then P2-P3 become outputs.
* Reads back OUT, CFG and IN into pcaout, pcacfg, pcain.
* IRQs masked for the whole sequence. C = 1 on an I2C failure.
PcaSet              pshs      cc
                    orcc      #IntMasks
                    lbsr      I2cIni
                    ldb       #PCA.OUT
                    lbsr      PcaRd
                    bcs       PcaBad
                    ora       #PCA.MSK
                    sta       pcaout,u
                    ldb       #PCA.OUT
                    lbsr      PcaWr
                    bcs       PcaBad
                    ldb       #PCA.CFG
                    lbsr      PcaRd
                    bcs       PcaBad
                    anda      #$FF-PCA.MSK
                    sta       pcacfg,u
                    ldb       #PCA.CFG
                    lbsr      PcaWr
                    bcs       PcaBad
                    ldb       #PCA.IN
                    lbsr      PcaRd
                    bcs       PcaBad
                    sta       pcain,u
                    puls      cc
                    andcc     #$FE
                    rts
PcaBad              puls      cc
                    orcc      #Carry
                    rts

* I2cIni. PCF8584 init, the same values as the EPROM's I2C_INIT.
I2cIni              lda       #S1.S0P
                    sta       >PCFS1
                    lda       #S0P.OWN
                    sta       >PCFS0
                    lda       #S1.S2
                    sta       >PCFS1
                    lda       #S2.CLK
                    sta       >PCFS0
                    lda       #S1.IDLE
                    sta       >PCFS1
                    rts

* PcaRd. Register B. A = its value. C = 1 on failure (STOP sent).
PcaRd               pshs      b
                    lbsr      I2cFre
                    bcs       PcaRdX
                    lda       #PCA.W
                    sta       >PCFS0
                    lda       #S1.STRT
                    sta       >PCFS1
                    lbsr      I2cAck
                    bcs       PcaRdX
                    lda       ,s
                    sta       >PCFS0              register number
                    lbsr      I2cAck
                    bcs       PcaRdX
                    lda       #S1.REP
                    sta       >PCFS1
                    lda       #PCA.R
                    sta       >PCFS0
                    lbsr      I2cAck
                    bcs       PcaRdX
                    lda       #S1.NACK            one byte: no ACK from us
                    sta       >PCFS1
                    lda       >PCFS0              dummy read starts the byte
                    lbsr      I2cPin
                    bcs       PcaRdX
                    lda       #S1.STOP
                    sta       >PCFS1
                    lda       >PCFS0              the byte
                    andcc     #$FE
                    puls      b,pc
PcaRdX              lda       #S1.STOP
                    sta       >PCFS1
                    orcc      #Carry
                    puls      b,pc

* PcaWr. Register B, data A. C = 1 on failure. STOP sent in both cases.
PcaWr               pshs      d
                    lbsr      I2cFre
                    bcs       PcaWrX
                    lda       #PCA.W
                    sta       >PCFS0
                    lda       #S1.STRT
                    sta       >PCFS1
                    lbsr      I2cAck
                    bcs       PcaWrX
                    ldb       1,s
                    stb       >PCFS0              register number
                    lbsr      I2cAck
                    bcs       PcaWrX
                    lda       ,s
                    sta       >PCFS0              data
                    lbsr      I2cAck
PcaWrX              pshs      cc
                    lda       #S1.STOP
                    sta       >PCFS1
                    puls      cc
                    puls      d,pc

* I2cFre. Wait for a free bus (BB = 1). C = 1 timeout. X destroyed.
I2cFre              ldx       #I2C.TMO
I2cFr1              lda       >PCFS1
                    bita      #ST.BB
                    bne       I2cOk
                    leax      -1,x
                    bne       I2cFr1
                    bra       I2cNo

* I2cPin. Wait for PIN = 0, then no bus error. C = 1 on failure.
I2cPin              ldx       #I2C.TMO
I2cPi1              lda       >PCFS1
                    bpl       I2cPi2
                    leax      -1,x
                    bne       I2cPi1
                    bra       I2cNo
I2cPi2              bita      #ST.BER
                    bne       I2cNo
I2cOk               andcc     #$FE
                    rts
I2cNo               orcc      #Carry
                    rts

* I2cAck. I2cPin, then ACK from the slave (LRB = 0).
I2cAck              bsr       I2cPin
                    bcs       I2cAcX
                    lda       >PCFS1
                    bita      #ST.LRB
                    bne       I2cNo
                    andcc     #$FE
I2cAcX              rts

*-------------------------------------------------------------------
* Output: a line is built in line, then written with I$WritLn.

* PStr. Append the string at X (ends with 0).
PStr                pshs      a,y
                    ldy       lptr,u
PStr1               lda       ,x+
                    beq       PStr2
                    sta       ,y+
                    bra       PStr1
PStr2               sty       lptr,u
                    puls      a,y,pc

* PEolS. PStr, then PEol.
PEolS               bsr       PStr

* PEol. Add CR, write the line to stdout, start a new one.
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

* PChr. Append A. A full line drops the character, but keeps room for
* the CR of PEol.
PChr                pshs      y
                    ldy       lptr,u
                    cmpa      #C$CR
                    beq       PChr1
                    pshs      x
                    leax      line+LINESZ-1,u     last byte, kept for the CR
                    pshs      x
                    cmpy      ,s++                Y = lptr
                    puls      x                   flags kept
                    bhs       PChr2               lptr >= last byte: full
PChr1               sta       ,y+
                    sty       lptr,u
PChr2               puls      y,pc

* PHex16. D as four hex digits.
PHex16              pshs      b
                    bsr       PHex
                    puls      a

* PHex. A as two hex digits. A kept.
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

* PBlk. B bytes at X, each followed by a space.
PBlk                lda       ,x+
                    bsr       PHex
                    lda       #$20
                    bsr       PChr
                    decb
                    bne       PBlk
                    rts

MBan                fcc       /AT45DB041E test, SPI CS3, page 2047/
                    fcb       0
MSpd                fcc       /SPI speed /
                    fcb       0
MKhz                fcc       / 921.6k/           8 bytes each
                    fcb       0
                    fcc       / 460.8k/
                    fcb       0
                    fcc       / 230.4k/
                    fcb       0
                    fcc       / 115.2k/
                    fcb       0
MSpdSd              fcc       / (SD driver's; use at45tst 0-3 to change)/
                    fcb       0
MIdN1               fcc       / wrong in $/
                    fcb       0
MIdN2               fcc       / of $64 reads /
                    fcb       0
MRdm1               fcc       /DATA register read twice: $/
                    fcb       0
MRdm2               fcc       / bytes differ (bus read)/
                    fcb       0
IdRef               fcb       $1F,$24,$00,$01,$00
MPca                fcc       /PCA9554  OUT /
                    fcb       0
MCfg                fcc       / CFG /
                    fcb       0
MIn                 fcc       / IN /
                    fcb       0
MPinNo              fcc       /  /
                    fcc       /WP or RST pin reads LOW/
                    fcb       0
MI2c                fcc       /PCA9554 does not answer (I2C NOK)/
                    fcb       0
MId                 fcc       /ID       /
                    fcb       0
MSta                fcc       /STATUS   /
                    fcb       0
M264                fcc       / page 264/
                    fcb       0
M256                fcc       / page 256/
                    fcb       0
MProt               fcc       /, SECTOR PROTECTION ON/
                    fcb       0
MPass               fcc       /PASS /
                    fcb       0
MPage               fcc       /  page $/
                    fcb       0
MData               fcc       /  data /
                    fcb       0
MDots               fcc       /... /
                    fcb       0
MTmo                fcc       /still busy (timeout) NOK/
                    fcb       0
MEpe                fcc       /program error (EPE) /
                    fcb       0
MBad1               fcc       /NOK, $/
                    fcb       0
MBad2               fcc       / bad bytes/
                    fcb       0
MAt                 fcc       /  at $/
                    fcb       0
MWrote              fcc       /  wrote /
                    fcb       0
MRead               fcc       /  read /
                    fcb       0
MXor                fcc       /  xor /
                    fcb       0
MRer                fcc       /  second read: $/
                    fcb       0
MRer2               fcc       / bytes differ from the first read/
                    fcb       0
MOk                 fcc       /OK/
                    fcb       0
MNok                fcc       /NOK/
                    fcb       0
MSpi                fcc       /SPI timeout NOK/
                    fcb       0
MAllOk              fcc       /AT45 TEST OK/
                    fcb       0
MAllNo              fcc       /AT45 TEST NOK/
                    fcb       0

                    emod
eom                 equ       *
                    end
