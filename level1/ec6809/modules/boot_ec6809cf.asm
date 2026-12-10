********************************************************************
* Boot - EC-6809 compact flash boot module
*
* Loads OS9Boot from a CF card on the 82C55 IDE port of the I/O board
* EC6809-I2C_V6D. The card is read through the NitrOS-9 part of the I/O
* board EPROM (level1/ec6809/ioeprom/io_eprom_cf.asm), page $10:
*   P_NINIT   set up the EPROM variables, reset IDE, probe both cards
*   P_RDSEC   read one 256-byte sector, A = card, B:X = LSN, U = buffer
* Sector N is LBA N.
*
* BOOTCF selects the card: 0 = master (default), 1 = slave.
*
* When the boot fails, the reason is printed on the 6850 and any key
* received there starts again from reset:
*   CF xx        error xx from the EPROM: F6 = no card, F4 = read error
*   No OS9Boot   LSN 0 is not an OS-9 disk with a boot file
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/10
* Created.

                    nam       Boot
                    ttl       EC-6809 compact flash boot module

                    ifp1
                    use       defsfile
                    endc

* Only the lower 16 bits of an LSN are used: see boot_common.asm.
LSN24BIT            equ       0
FLOPPY              equ       0

* Default boot device statics
                    org       0
seglist             rmb       2                   pointer to segment list
blockloc            rmb       2                   pointer to memory requested
blockimg            rmb       2                   duplicate of the above
bootsize            rmb       2                   size in bytes
LSN0Ptr             rmb       2                   in-memory LSN0 pointer
size                equ       .

tylg                set       Systm+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

                    mod       eom,name,tylg,atrv,start,size

name                fcs       /Boot/
                    fcb       edition

*--------------------------------------------------------------------------
* HWInit - Initialize the device
*
* The result of P_NINIT is not tested here: boot_common ignores it, and
* P_RDSEC returns E$NotRdy for a card that was not found.
*
HWInit              lda       #NOSPAGE
                    sta       >IOPAGE             EPROM page $10, the public entries
                    clr       >IORAMPG            I/O RAM page 0: frames and variables
                    ldd       #IODEP0
                    std       >IODEP              no FARCALL frame yet
                    jmp       P_NINIT

*--------------------------------------------------------------------------
* HWTerm - Called when OS9Boot is loaded. It must begin with a module.
*
HWTerm              ldd       [blockimg,u]
                    cmpd      #M$ID12
                    lbne      NoBoot
                    clrb
                    rts

                    use       boot_common.asm

*--------------------------------------------------------------------------
* HWRead - Read a 256 byte sector from the device
*
*    Entry:
*       X  = bits 15-0 of LSN
*       blockloc,u = where to load the 256 byte sector
*
*    Exit:
*       X = ptr to data (i.e. ptr in blockloc,u). No return on an error.
*
HWRead              pshs      u
                    ldu       blockloc,u          the buffer
                    lda       #BOOTCF
                    clrb                          LSN bits 23-16
                    jsr       P_RDSEC             A, X, Y and U are kept, B = error
                    bcs       RdErr
                    leax      ,x                  LSN 0?
                    bne       HWRdOk
                    ldd       DD.BT+1,u           a boot file, inside the disk?
                    beq       NoBoot
                    tst       DD.TOT,u            65536 sectors or more?
                    bne       HWRdSz
                    cmpd      DD.TOT+1,u
                    bhs       NoBoot
HWRdSz              lda       DD.BSZ,u
                    cmpa      #$A0                and of a possible size?
                    bhs       NoBoot
HWRdOk              tfr       u,x                 X = ptr to data
                    clrb                          C = 0
                    puls      u,pc

* RdErr - print the error code in B. NoBoot - print its message.
* Then wait for a key on the 6850 and start again from reset.
RdErr               pshs      b
                    leax      MsgCF,pcr
                    jsr       [S.StringOut]
                    lda       ,s
                    lsra
                    lsra
                    lsra
                    lsra
                    bsr       PrNib
                    puls      a
                    bsr       PrNib
                    bra       Again
NoBoot              leax      MsgNoBt,pcr
                    jsr       [S.StringOut]
Again               lda       >UARTBase+1         drop an old character
Wait                lda       >UARTBase
                    lsra
                    bcc       Wait
                    jmp       [$FFFE]

PrNib               anda      #$0F
                    adda      #$90                0-9, A-F in ASCII
                    daa
                    adca      #$40
                    daa
                    jmp       [S.CharOut]

MsgCF               fcc       "CF "
                    fcb       0
MsgNoBt             fcc       "No OS9Boot"
                    fcb       0

Address             fdb       $0000

                    emod
eom                 equ       *
EOMSize             equ       *-Address

                    end
