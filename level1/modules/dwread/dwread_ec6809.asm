********************************************************************
* dwread_ec6809.asm - DriveWire Read for the EC-6809 68681 DUART
*
* Receive bytes from the 68681 port at DWPort (see dwinit_ec6809.asm).
* Polls RxRDY (bit 0 of SR) with a $7FFF countdown timeout per byte,
* about 0.4 s at 1.8432 MHz.
*
* Entry:
*    X  = starting address where data is to be stored
*    Y  = number of bytes expected
*
* Exit:
*    CC = carry set on framing error, Z set if all bytes received
*    X  = starting address of data received
*    Y  = checksum
*    U is preserved.  All accumulators are clobbered

                    ifndef    DWPort
DWPort              equ       $EF60
                    endc

DWRead              pshs      d,x,u
                    pshs      cc
                    tfr       x,u       U now points to receive buffer
                    ldx       #$0000    initialize checksum
                  IFEQ    NOINTMASK
                    orcc      #IntMasks
                  ENDC
*
rx@                 ldd       #$7FFF    initialize timeout
                    pshs      d
poll@               ldb       >DWPort+1 read SR
                    bitb      #%00000001 RxRDY set?
                    bne       got@      yes, byte waiting
                    ldd       ,s        decrement timeout
                    subd      #1
                    std       ,s
                    bne       poll@     keep polling if not timed out
                    leas      2,s       discard timeout counter
                    bra       err@
*
got@                leas      2,s       discard timeout counter
                    bitb      #%01000000 framing error on this byte?
                    bne       frm@
                    ldb       >DWPort+3 read RHR
                    stb       ,u+       store in buffer
                    abx                 accumulate checksum
                    leay      ,-y       decrement byte count
                    bne       rx@       next byte
                    bra       ok@
*
frm@                ldb       >DWPort+3 drop the bad byte
                    lda       #$40      reset error status
                    sta       >DWPort+2
                    puls      cc
                    andcc     #~Zero    ~Z = not all bytes received
                    orcc      #Carry    C = framing error
                    bra       exit@
*
err@                puls      cc
                    andcc     #~(Zero+Carry) ~Z = not all bytes received, ~C = no framing error
                    bra       exit@
*
ok@                 puls      cc
                    orcc      #Zero     Z = all bytes received
                    andcc     #~Carry   ~C = no framing error
exit@               tfr       x,y       return checksum in Y
                    puls      d,x,u,pc
