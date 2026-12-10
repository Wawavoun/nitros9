                    ifne      EC6809.D-1
EC6809.D            set       1

********************************************************************
* ec6809.d - NitrOS-9 System Definitions for the EC-6809
*
* This is a high level view of the EC-6809 memory map as setup by
* NitrOS-9.
*
*     $0000----> ==================================
*               |                                  |
*               |      NitrOS-9 Globals/Stack      |
*               |                                  |
*     $0500---->|==================================|
*               |                                  |
*                 . . . . . . . . . . . . . . . . .
*               |                                  |
*               |   RAM available for allocation   |
*               |       by NitrOS-9 and Apps       |
*               |                                  |
*                 . . . . . . . . . . . . . . . . .
*               |                                  |
*     $E000---->|==================================|
*               |                                  |
*  $E000-$EFFF  |    Memory Mapped I/O Region      |
*               |                                  |
*     $F000---->|==================================|
*               |                                  |
*  $F000-$FFFF  |               ROM                |
*               |                                  |
*               |==================================|
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*          2017/04/29  Boisy G. Pitre
* Started

                    nam       ec6809.d
                    ttl       NitrOS-9 System Definitions for the EC-6809

**********************************
* Ticks per second and the CPU clock
*
                    IFNDEF    TkPerSec
TkPerSec            SET       50
                    ENDC
ECLK                equ       1843200             E clock, Hz
T1Latch             equ       ECLK/TkPerSec-2     VIA T1 reload: N+2 E cycles a period


*************************************************
*
* NitrOS-9 Level 1 Section
*
*************************************************

HW.Page             set       $E0                 Device descriptor hardware page


********************************************************************
* EC-6809 Hardware Definitions
*

DATREGS             equ       $FFF0               DAT RAM CHIP (SWTPC REL init only)

S.CharOut           EQU       $FFE9
S.StringOut         EQU       $FFEB

* 6850 ACIA console on the I/O board.
UARTBase            equ       $EEA0

* 6845 CRTC and its 2 KB video RAM on the I/O board (ec6809_con driver).
CRTCBase            equ       $EC00               register select, data at $EC01
VRAMBase            equ       $E000               video RAM $E000-$E7FF

* 6522 VIA on the CPU board. T1 makes the system tick.
VIA0Base            equ       $EF80
VIAREGB             equ       0                   data reg B (ORB/IRB)
VIAREGA             equ       1                   data reg A (ORA/IRA)
VIADDRB             equ       2                   data dir reg B
VIADDRA             equ       3                   data dir reg A
VIAT1CL             equ       4                   T1 counter/latch low
VIAT1CH             equ       5                   T1 counter high, a write starts T1
VIAACR              equ       $0B                 auxiliary control register
VIAPCR              equ       $0C                 peripheral control register (CA1 edge)
VIAIFR              equ       $0D                 interrupt flag register
VIAIER              equ       $0E                 interrupt enable register

* 6522 VIA of the I/O board: I2C on PB6-PB7 (I/O EPROM). The boot ROMs also
* start its CB1 clock, 307200 Hz, for the 6850: 19200 baud with JP6 = CB1.
* With JP6 = E the 6850 runs at 115200 and does not use it.
* CB1 = E/(2*(CB1Div+2)): timer 2 clocks the free running shift register.
VIA2Base            equ       $EE90
VIAT2CL             equ       8                   T2 latch low
VIAT2CH             equ       9                   T2 counter high, a write starts T2
VIASR               equ       $0A                 shift register, a write starts CB1
VIASRFree           equ       %00010000           ACR: shift out, free running on T2
CB1Div              equ       1

********************************************************************
* I/O board EC6809-I2C_V6D: EPROM, NitrOS-9 part
* (level1/ec6809/ioeprom/io_eprom_cf.asm), CF cards and DS3231 RTC.
*
* The EPROM is a paged window at $E800-$E9FF. Pages $10-$3F of the
* AT28C256 are the NitrOS-9 part; pages $00-$0F are FLEX and are never
* called. Page $10 (NOSPAGE) holds the public entries. Select it from code
* outside the window, then JSR a slot; the slot returns with page $10
* still mapped. U is not used by FARCALL. Every EPROM variable is in I/O
* RAM page 0, so the EPROM uses no main RAM.
* Only one EPROM call may run at a time. Interrupt code may call it only
* while IODEP = IODEP0 (no frame active), and must put back the page it
* found in PAGEID. Clock2 GetTime, called every minute from the tick, does.

PAGEID              equ       $E800               first byte of every page: its number
IOPAGE              equ       $EEB0               I/O EPROM page latch
IORAMPG             equ       $EEC0               I/O RAM page latch
IODEP               equ       $EA00               FARCALL frame pointer, in I/O RAM
IODEP0              equ       $EC00               its value with no call active
NOSPAGE             equ       $10                 EPROM page of the NitrOS-9 entries

* CF entries. A = card where noted: 0 = IDE master, 1 = IDE slave. Errors
* are NitrOS-9 codes in B with C = 1. Sector entries: B = LSN bits 23-16,
* X = LSN bits 15-0, U = 256-byte buffer; A, X, Y and U are kept.
* Card flags: $00 usable, $01 no card, $02 not tested.
P_NINIT             equ       $E850               set up, probe both cards
P_CFINIA            equ       $E858               probe the cards not yet tested
P_CFINIT            equ       $E860               A = card, forced probe
P_CFSTAT            equ       $E868               A = card, B = its flag
P_RDSEC             equ       $E870               read one 256-byte sector
P_WRSEC             equ       $E878               write one 256-byte sector

* I2C and RTC entries: Z = 1 when it worked.
P_I2C_INIT          equ       $E880               free the bus
P_I2C_START         equ       $E888               start
P_I2C_RESTART       equ       $E890               repeated start
P_I2C_STOP          equ       $E898               stop
P_I2C_WRITE         equ       $E8A0               send B, Z = 1 on ACK
P_I2C_READ_ACK      equ       $E8A8               receive B with ACK
P_I2C_READ_NACK     equ       $E8B0               receive B, last byte
P_RTC_OK            equ       $E8B8               does the DS3231 answer
P_RTC_GET_BYTE      equ       $E8C0               DS3231 register A -> B
P_BCDHEX            equ       $E8C8               BCD A -> binary A
P_RTC_GET_TIME      equ       $E8D0               registers 0-6 to 0-6,X
P_RTC_SET_TIME      equ       $E8D8               registers 0-6 from 0-6,X
P_RTC_SET_BYTE      equ       $E8E0               B -> DS3231 register A

RTC.Addr            equ       $D0                 DS3231 I2C address, write

                    org       $DFC0
C.STACK             RMB       2                   TOP OF INTERNAL STACK / USER VECTOR
C.SWI3              RMB       2                   SOFTWARE INTERRUPT VECTOR #3
C.SWI2              RMB       2                   SOFTWARE INTERRUPT VECTOR #2
C.FIRQ              RMB       2                   FAST INTERRUPT VECTOR
C.IRQ               RMB       2                   INTERRUPT VECTOR
C.SWI               RMB       2                   SOFTWARE INTERRUPT VECTOR
SVCVO               RMB       2                   SUPERVISOR CALL VECTOR ORGIN
SVCVL               RMB       2                   SUPERVISOR CALL VECTOR LIMIT
LRARAM              RMB       16                  LRA ADDRESSES

Bt.Start            EQU       $F000               Start address of the boot ROM in memory
Bt.Size             EQU       $1000
Bt.Track            EQU       0
Bt.Sec              EQU       0

                    endc
