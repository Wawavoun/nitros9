********************************************************************
* dwwrite_ec6809.asm - DriveWire Write for the EC-6809 68681 DUART
*
* Send bytes via the 68681 port at DWPort (see dwinit_ec6809.asm).
* Polls TxRDY (bit 2 of SR) before each byte, with a $7FFF countdown
* (about 0.5 s): if the 68681 cannot send, the rest of the packet is
* dropped instead of hanging the system (the read then times out).
*
* Entry:
*    X  = starting address of data to send
*    Y  = number of bytes to send
*
* Exit:
*    X  = address of last byte sent + 1
*    Y  = 0
*    All others preserved

                    ifndef    DWPort
DWPort              equ       $EF60
                    endc

DWWrite             pshs      cc,a,b    preserve registers
                  IFEQ    NOINTMASK
                    orcc      #IntMasks mask interrupts
                  ENDC
tx@                 ldd       #$7FFF    initialize timeout
                    pshs      d
poll@               lda       >DWPort+1 read SR
                    anda      #%00000100 TxRDY set?
                    bne       go@       yes, send
                    ldd       ,s        decrement timeout
                    subd      #1
                    std       ,s
                    bne       poll@     keep polling if not timed out
                    leas      2,s       discard timeout counter
                    tfr       y,d       bytes not sent
                    leax      d,x       X = address of last byte + 1
                    ldy       #0        Y = 0, as after a full send
                    puls      cc,a,b,pc
go@                 leas      2,s       discard timeout counter
                    lda       ,x+       load byte from buffer
                    sta       >DWPort+3 write THR
                    leay      -1,y      decrement byte counter
                    bne       tx@       loop if more to send
                    puls      cc,a,b,pc
