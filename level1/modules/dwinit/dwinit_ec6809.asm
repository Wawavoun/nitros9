********************************************************************
* dwinit_ec6809.asm - DriveWire Init for the EC-6809
*
* Sets up a 68681 DUART port of the EC-6809 CPU board for DriveWire:
* 8 data bits, no parity, 1 stop bit, polled (no 68681 interrupt), with
* hardware flow control done by the 68681 itself:
*   RxRTS (MR1 bit 7)  RTS is negated when the receive FIFO is full
*   TxCTS (MR2 bit 4)  a character is sent only while CTS is asserted
* The server must use RTS/CTS. DriveWire 4, in config.xml of the instance:
*   SerialFlowControl_RTSCTS_IN  = true  (the PC asserts RTS = our CTS)
*   SerialFlowControl_RTSCTS_OUT = true  (the PC waits while we drop RTS)
* Without RTSCTS_IN the PC leaves its RTS off and the 68681 sends nothing;
* DWWrite then gives up after its timeout instead of hanging.
*
* DWPort  port base: $EF60 port A (default), $EF68 port B
* DWACR   ACR value: $00 = baud rate set 1 (default), $80 = set 2
* DWCSR   clock select value (default $CC = 38400 in set 1)
*         3.6864 MHz crystal. Set 1: $BB 9600, $CC 38400.
*         Set 2: $BB 9600, $CC 19200. DriveWire 4 starts at 38400.
*
* The port must not be used by sc68681 at the same time (deiniz t1a for
* port A).
*
* The ACR (baud rate set) and the IMR (interrupt mask) are shared by both
* ports and cannot be read back. sc68681 keeps their copies in the data
* module sc68681m. When sc68681m is in memory, DWInit works on those
* copies, with interrupts masked: in the IMR it clears only this port's
* two bits, so sc68681 can go on using the other port (T1B while
* DriveWire is on port A), and it writes DWACR to the ACR copy as well as
* to the chip. Without sc68681m nobody else uses the chip: IMR = 0.
* DWACR must be the set sc68681 uses ($00 = set 1 in sc68681m edition 4),
* or the other port changes speed.
*
* Entry: Y = device descriptor, U = device memory (dwio Init)
* Exit:  carry clear, the init cannot fail; A, X, Y, U preserved
*
* Edition 2026-12-12: sc68681m copies used, no more "clr IMR" (it turned
* off the interrupts of the other port).

                    ifndef    DWPort
DWPort              equ       $EF60
                    endc
                    ifndef    DWACR
DWACR               equ       $00
                    endc
                    ifndef    DWCSR
DWCSR               equ       $CC
                    endc
DWChip              equ       DWPort&$FFF0  68681 chip base
                    ifeq      DWPort&8
DWIMRb              equ       $03       IMR bits of port A (TxRDYA, RxRDYA)
                    else
DWIMRb              equ       $30       IMR bits of port B (TxRDYB, RxRDYB)
                    endc
* In sc68681m (offsets from its module header): the IMR copy, then the ACR copy
DWSIMR              equ       V.SCF
DWSACR              equ       V.SCF+1

DWIBody             pshs      a,x,y,u
                    ldx       #DWPort
                    lda       #$20      reset receiver
                    sta       2,x
                    lda       #$30      reset transmitter
                    sta       2,x
                    lda       #$40      reset error status
                    sta       2,x
                    lda       #$10      MR pointer to MR1
                    sta       2,x
                    lda       #$93      MR1: RxRTS, no parity, 8 bits
                    sta       0,x
                    lda       #$17      MR2: TxCTS, 1 stop bit
                    sta       0,x
                    lda       #DWCSR    Rx and Tx clock
                    sta       1,x
                    ldx       #DWChip
                    lda       #DWACR    ACR: baud rate set, no IP change IRQ
                    sta       4,x
                    lda       #(DWPort&8)/8+1 OP0 (port A) or OP1 (port B)
                    sta       14,x      assert RTS; the 68681 drops it when full
                    ldx       #DWPort
                    lda       #$05      enable receiver and transmitter
                    sta       2,x
flush@              lda       1,x       drop what is already in the Rx FIFO
                    bita      #$01
                    beq       done@
                    lda       3,x
                    bra       flush@
done@
* IMR: this port's interrupts off, DriveWire polls
                    IFGT      Level-1
                    ldx       >D.Proc   Level 2: link as the system process,
                    pshs      x         the name is in the system's map
                    ldx       >D.SysPrc (IOMan runs Init with the caller
                    stx       >D.Proc   current, as in sc68681)
                    ENDC
                    leax      DWShNam,pcr
                    clra                any type
                    os9       F$Link    U = sc68681m header
                    bcs       noshr@
                    pshs      cc
                    orcc      #IntMasks the IRQ of the other port changes IMR too
                    lda       #DWACR
                    sta       DWSACR,u  ACR copy = what the chip has now
                    lda       DWSIMR,u
                    anda      #^DWIMRb  only this port's bits off
                    sta       DWSIMR,u
                    sta       >DWChip+5
                    puls      cc
                    os9       F$UnLink
                    bra       shrok@
noshr@              clr       >DWChip+5 no sc68681m: no other user of the IMR
shrok@
                    IFGT      Level-1
                    puls      x
                    stx       >D.Proc
                    ENDC
                    andcc     #$FE      clear carry, the init cannot fail
                    puls      a,x,y,u,pc

DWShNam             fcs       /sc68681m/

* Entry point at the end, next to dwio's Init: its "bsr DWInit" would not
* reach the start of this code
DWInit              lbra      DWIBody
