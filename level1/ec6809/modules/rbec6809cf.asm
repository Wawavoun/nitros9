********************************************************************
* rbec6809cf - EC-6809 compact flash RBF driver
*
* Drives the two CF cards on the 82C55 IDE port of the I/O board
* EC6809-I2C_V6D through the NitrOS-9 part of the I/O board EPROM
* (level1/ec6809/ioeprom/io_eprom_cf.asm), page $10:
*   drive 0 = IDE master, drive 1 = IDE slave (descriptor IT.DRV).
* OS-9 sector N is LBA N, 24-bit LSN.
* The EPROM checks the card number and the card flag, and returns
* E$Unit, E$NotRdy, E$Read or E$Write itself.
*
* The booter has already set up the I/O board and probed both cards.
* Init probes again any card whose flag is not $00 or $01; that sends no
* command to a card already known. Cards are not hot-plugged: a card
* inserted after boot needs a reboot.
*
* Each EPROM call runs to the end with interrupts left as they are. The
* calls are made only here and in Clock2, both in system state, so two
* calls never overlap.
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/10
* Created. Read returns the error code of the EPROM in B.

                    nam       rbec6809cf
                    ttl       EC-6809 compact flash RBF driver

                    ifp1
                    use       defsfile
                    endc

NumDrvs             set       2

tylg                set       Drivr+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

                    mod       eom,name,tylg,atrv,start,size

                    rmb       DRVBEG+(DRVMEM*NumDrvs)
size                equ       .

                    fcb       DIR.+SHARE.+PEXEC.+PREAD.+PWRIT.+EXEC.+UPDAT.

name                fcs       /rbec6809cf/
                    fcb       edition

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
Init                ldb       #NumDrvs
                    stb       V.NDRV,u
                    leax      DRVBEG,u
                    lda       #$FF
Init2               sta       DD.TOT,x            invalidate drive tables
                    sta       DD.TOT+1,x
                    sta       DD.TOT+2,x
                    leax      DRVMEM,x
                    decb
                    bne       Init2
                    bsr       PageN
                    jsr       P_CFINIA            probe only cards not yet tested
* No usable card is not an Init error: Read and Write return E$NotRdy.
Term                clrb
                    rts

* PageN - map the EPROM public entries. A destroyed.
PageN               lda       #NOSPAGE
                    sta       >IOPAGE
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
Read                bsr       PageN
                    lda       PD.DRV,y            card
                    pshs      u,b                 B = LSN bits 23-16, at 0,s
                    ldu       PD.BUF,y
                    jsr       P_RDSEC             A, X, Y and U are kept
                    bcs       ReadErr
                    puls      b,u
                    tstb                          LSN 0?
                    bne       ReadOk
                    leax      ,x
                    bne       ReadOk
* LSN 0: copy the disk description into this drive's table.
                    ldb       #DRVMEM             A = PD.DRV, kept by P_RDSEC
                    mul
                    leax      d,u
                    leax      DRVBEG,x
                    ldy       PD.BUF,y
                    ldb       #DD.SIZ
CpyLSN0             lda       ,y+
                    sta       ,x+
                    decb
                    bne       CpyLSN0
ReadOk              clrb
                    rts
ReadErr             leas      1,s                 drop the LSN byte, not into B:
                    puls      u,pc                B = error from the EPROM, C is kept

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
Write               bsr       PageN
                    lda       PD.DRV,y            card
                    pshs      u
                    ldu       PD.BUF,y
                    jsr       P_WRSEC             B = 0 or the error, C is kept
                    puls      u,pc

* GetStat
*
* Entry:
*    R$B = function code
*    Y   = address of path descriptor
*    U   = address of device memory area
*
* Exit:
*    CC = carry set on error
*    B  = error code
*
GetStat             comb
                    ldb       #E$UnkSvc
                    rts

* SetStat
*
* SS.Reset and SS.WTrk have nothing to do on a card, so format only
* writes the sectors. Every other code is accepted the same way.
*
SetStat             clrb
                    rts

                    emod
eom                 equ       *
                    end
