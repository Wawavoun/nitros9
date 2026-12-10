*******************************************************************
* REL - Relocation routine
*
* $Id$
*
* This module MUST occupy the last 256 bytes of ROM ($FF00-$FFFF)
* due to the way the Corsham board is designed.
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2017/05/08  Boisy G. Pitre
* Created for Corsham 6809
*
*          2026/12/07  EC-6809
* V6 CPU board option (-DV6=1): DAT init for 8 KB blocks, 32 tasks.
* Without it the V5 code below is unchanged.
*
*          2026/12/07  EC-6809
* CharOut drops the character when CTS is off (no terminal on the
* 6850), so the boot no longer hangs without minicom.
*
*          2026/12/10  EC-6809
* Starts the CB1 clock of the I/O board VIA: 6850 at 19200 with JP6 = CB1.
*

    nam REL
    ttl Relocation routine

    IFP1
    use defsfile
    ENDC

tylg    set Systm+Objct
atrv    set ReEnt+rev
rev set $05
edition     set 5

Begin   mod eom,name,tylg,atrv,start,size

    org 0
size    equ .   REL doesn't require any memory

name    fcs /REL/
    fcb edition

*************************************************************************
* Entry point for Level 1

Start

* Wait a bit for hardware to calm after powerup before doing anything

 LDX #$1FFF
xx66 leax -1,x
 bne xx66


****************************************************************
* This code initializes the DAT in a SWTPC or Corsham 6809 board
*
* This code is not needed in the PT69-x computers but causes them
* no problems. By adding this code PTMON can be used in all PT69-x
* boards as well as any SS50 processor using the SWTPC DAT circuit
* such as the Corsham 6809 board.
******************************************************************

TSTPAT  EQU     $55AA       TEST PATTERN FOR SWTPC DAT INIT

        IFNE    V6

* EC-6809 V6 CPU board: 8 slots of 8 KB, 32 tasks. The DAT entry of
* task t, slot s is written at $FF00 + 8*t + s, from any task. Reads
* of $FF00-$FFFF still give this ROM. Identity map in all 32 tasks:
* slot n -> block n, so $0000-$DFFF is physical $00000-$0DFFF as on V5.
* Slot 7 is not translated while ROMOFF = 0 (I/O and ROM).
* Same code as RESET0 in ESS541_CPU_V6.asm.

DSTART  LDX     #$FF00      DAT ENTRY OF TASK 0, SLOT 0
DATLP   TFR     X,D         B = 8 * TASK + SLOT
        ANDB    #%00000111  B = SLOT = BLOCK NUMBER
        STB     ,X+         STORE IN DAT, NEXT ENTRY
        CMPX    #$0000      PAST $FFFF ?
        BNE     DATLP       NO - DO NEXT ENTRY (256 IN ALL)
        CLR     $FE00       TASK 0, ROMOFF = 0 (ROM AT $F000)

        ELSE

DSTART  LDX     #$FFFF+1    POINT TO DAT RAM END + 1
        LDA     #$10        STORE FIRST VALUE + 1


* INITIALIZE DAT RAM --- LOADS $00-$0F IN LOCATIONS $FFF0-$FFFF
* OF DAT RAM

DATLP   DECA                PREPARE NEXT VALUE
        STA     ,-X         POINT TO NEXT RAM LOCATION THEN STORE
        BNE     DATLP       ALL 16 LOCATIONS INITIALIZED ?

        ENDC

* NOTE: IX NOW CONTAINS $0000, DAT RAM IS NO LONGER
*       ADDRESSED, AND LOGICAL ADDRESSES NOW EQUAL
*       PHYSICAL ADDRESSES.

        LDS     #$8000      Put it here to finish init

 
* DAT Initialization is complete at this point

* Start the CB1 clock of the I/O board VIA, as FLEX does (JP6 = CB1)
        ldx     #VIA2Base
        lda     #VIASRFree
        sta     VIAACR,x
        ldd     #CB1Div
        stb     VIAT2CL,x
        sta     VIAT2CH,x
        ldb     #$55
        stb     VIASR,x

* Initialize UART
        ldx #UARTBase   POINT TO CONTROL PORT ADDRESS
        lda #3  RESET ACIA PORT CODE
        sta ,x  STORE IN CONTROL REGISTER
        lda #$11    SET 8 DATA, 2 STOP AN 0 PARITY
        sta ,x  STORE IN CONTROL REGISTER
        tst 1,x ANYTHING IN DATA REGISTER?

                leax PowMSg,pcr Print a "Dat Init message
                bsr StringOut

* Initialization is complete at this point
* Jump into Kernel at $F011

        jmp $F011   jump into Krn

PowMsg          fcb $d,$a
                fcc "EC-6809 V6, NitrOS-9 CF boot"
                fcb $d,$a,0         new line: SysGo's banner follows


* Entry
* A = character to output
* If CTS is off (no terminal: USB not connected or minicom not
* running), the 6850 holds TDRE at 0 and we would wait forever: the
* character is dropped instead, so the system boots without a terminal.
CharOut     pshs    b   SAVE A ACCUM AND IX
fetch@      ldb UARTBase    FETCH PORT STATUS
        bitb    #8  /CTS HIGH (NO TERMINAL) ?
        bne done@   YES - DROP THE CHARACTER
        bitb    #2  TEST TDRE, OK TO XMIT ?
        beq fetch@  IF NOT LOOP UNTIL RDY
        sta UARTBase+1  XMIT CHAR.
done@       puls    b,pc    restore and leave

* Entry
* X = nil terminated string
StringOut       pshs    a,x
loop@       lda ,x+
        beq done@
        bsr CharOut
        bra loop@
done@       puls    a,x,pc

        fill    $39,$100-*-EOMSize

EOMTop      EQU *

* I/O routines jump table (known locations)
LFFE9       fdb $FF00+CharOut
LFFEB       fdb $FF00+StringOut

        EMOD
eom     EQU *

                    fdb       $0000
Vectors     fdb $0100       SWI3
        fdb $0103       SWI2
        fdb $010F       FIRQ
        fdb $010C       IRQ
        fdb $0106       SWI
        fdb $0109       NMI
        fdb $FF00+Start start of REL

EOMSize     equ *-EOMTop

        end
