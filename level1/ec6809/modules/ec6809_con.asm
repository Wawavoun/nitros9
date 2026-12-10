;*----------------------------------------------------------------------------*
;* FILE / MODULE: ec6809_con.asm / ec6809_con
;*
;* PURPOSE: SCF console driver of the EC-6809: 6845 80 x 24 screen for
;*          output, PS/2 keyboard for input. Step 3 of the video + keyboard
;*          console, made of the two drivers first tested on their own
;*          (removed since; they are in the git history):
;*            - screen: ec6809_6845 edition 1, commit f8973a3e
;*            - keyboard: ec6809_kbd edition 1, commit 5571c552
;*          The H19 codes are listed in ec6809_con_memo.txt and below.
;*          The code of both parts is copied unchanged, except:
;*            - the keyboard IRQ reads the VIA at VIA0Base: the descriptor
;*              port is the 6845 ($EC00);
;*            - the pause key (Ctrl-W) is buffered as well as setting the
;*              pause. SCF ends a pause only when it reads the pause key,
;*              then any key resumes. Ctrl-C and Ctrl-Q stay out of the
;*              buffer.
;*
;* The descriptor's echo device (IT.D2P) is the device itself, so what is
;* typed is echoed on the screen.
;*
;* Load it after boot:  load ec6809_con con
;* Test:                iniz con  then  shell <>>>/con&
;*
;* Edition 1, 2026-Nov-26, Ph. Roehr
;* Edition 2, 2026-Nov-28, faster screen output, same behaviour:
;*   - after a cursor move only R14/R15 are written, unrolled (R12/R13
;*     too only when the screen origin moves: scroll, reset)
;*   - the video address is $E000 + (address AND $07FF), used as is with
;*     ,X (no 16-bit offset), and computed inline for each character
;*   - 128-byte key buffer: the static storage fits one 256-byte page
;* Edition 3, 2026-Nov-29: port A input latching on (VIA ACR bit 0). Without
;*   it the IRQ read the pins after the Arduino had already put the next
;*   byte there: an H19 arrow (ESC A) came in as "AA". The clock only
;*   changes ACR bits 7-6, so the latch bit stays set.
;*----------------------------------------------------------------------------*

            nam         ec6809_con
            ttl         SCF console driver of the EC-6809, screen and keyboard

            ifp1
            use         defsfile
            endc

;* Screen geometry. The video RAM holds 25.6 lines of 80 characters.
SCRCOL      equ         80              ; characters a line
SCRLIN      equ         24              ; lines on the screen
VRMASK      equ         $07             ; high byte mask, 2 KB video RAM

;* Keyboard.
CA1Flag     equ         %00000010       ; CA1 bit in the VIA IFR and IER
BSIZE       equ         128             ; input buffer, a power of 2
BMASK       equ         BSIZE-1         ; pointer wrap mask
BFULL       equ         BSIZE-1         ; full: further keys are dropped

;*---------------------------------------------------------------------------
;* Driver static storage.
;*---------------------------------------------------------------------------

            org         V.SCF
;* Screen
VGRADR      rmb         2               ; routine for the next character
VSCORG      rmb         2               ; screen origin, 6845 R12/R13
VCURPO      rmb         2               ; cursor address, 6845 R14/R15
VCOL        rmb         1               ; cursor column 0-79 (MUST precede VLIN)
VLIN        rmb         1               ; cursor line 0-23
VLINAD      rmb         2               ; address of the cursor line, column 0
VSAVCL      rmb         2               ; ESC j column and line
VINSRT      rmb         1               ; non zero: insert character mode
VREVRS      rmb         1               ; $80: reverse video
VGRAPH      rmb         1               ; $20: graphics characters
VNOWRP      rmb         1               ; non zero: no wrap at end of line
VCURSH      rmb         1               ; 6845 R10, cursor start and blink
VTRANS      rmb         1               ; non zero: control characters shown
VCRTAB      rmb         2               ; 6845 table R0-R15 in the descriptor
;* Keyboard
KPKT        rmb         3               ; F$IRQ packet: flip, mask, priority
IPTRH       rmb         1               ; input buffer next-in pointer (head)
IPTRT       rmb         1               ; input buffer next-out pointer (tail)
ICNT        rmb         1               ; input buffer byte count
SSigPID     rmb         1               ; SS.SSig process ID (MUST precede SSigSig)
SSigSig     rmb         1               ; SS.SSig signal code
INBUF       rmb         BSIZE           ; input buffer

DatSiz      equ         .

;*---------------------------------------------------------------------------
;* Module header.
;*---------------------------------------------------------------------------

Rev         set         0
Edition     set         3
TypLng      set         Drivr+Objct
AtrRev      set         ReEnt+Rev

            mod         ModSiz,ModNam,TypLng,AtrRev
            fdb         JmpTab          ; offset to driver jump table
            fdb         DatSiz          ; size of device static storage

            fcb         UPDAT.          ; capabilities

ModNam      fcs         "ec6809_con"
            fcb         Edition

;*---------------------------------------------------------------------------
;* Driver jump table.
;*---------------------------------------------------------------------------

JmpTab      lbra        CInit
            lbra        KRead
            lbra        VWrite
            lbra        CGetSt
            lbra        KSetSt
            lbra        CTerm

;*---------------------------------------------------------------------------
;* CInit - keyboard (VIA CA1, IRQ entry), then the 6845 and a clear screen.
;*
;* IN: U  static storage, Y  device descriptor
;* OUT: CC.C 0, or CC.C 1 and B = error from F$IRQ
;*---------------------------------------------------------------------------

CInit       clr         IPTRH,U         ; empty buffer
            clr         IPTRT,U
            clr         ICNT,U
            clr         SSigPID,U
            clr         V.ERR,U

            ldx         #VIA0Base       ; the VIA
            pshs        CC
            orcc        #IntMasks
            clr         VIADDRA,X       ; port A: all inputs
            lda         VIAPCR,X
            ora         #$01            ; CA1 active on the rising edge
            sta         VIAPCR,X
            lda         VIAACR,X
            ora         #$01            ; port A latched at the CA1 edge: the key
            sta         VIAACR,X        ;    is read as it was at the strobe
            lda         #CA1Flag        ; CA1 interrupt off for now
            sta         VIAIER,X
            lda         VIAREGA,X       ; drop a key already waiting (clears CA1)
            puls        CC

            pshs        Y               ; device descriptor, for the screen
            clr         KPKT,U          ; flip byte
            lda         #CA1Flag
            sta         KPKT+1,U        ; mask byte: CA1 in the IFR
            lda         #100
            sta         KPKT+2,U        ; priority
            ldd         #VIA0Base+VIAIFR ; status register to poll
            leax        KPKT,U
            leay        KIrq,PCR
            os9         F$IRQ           ; add to the IRQ polling table
            puls        Y
            bcs         CI90

            lda         #$80+CA1Flag    ; CA1 interrupt on
            sta         VIA0Base+VIAIER

            ldb         M$Opt,Y         ; the 6845 table follows the SCF table
            leax        M$DTyp,Y
            abx
            stx         VCRTAB,U
            lbsr        VReset          ; 6845, variables, clear screen, home
            clrb
CI90        rts

;*---------------------------------------------------------------------------
;* CTerm - CA1 interrupt off, IRQ entry removed. T1 is left alone. The
;* screen keeps its last contents.
;*---------------------------------------------------------------------------

CTerm       lda         #CA1Flag        ; clears IER bit 1 only
            sta         VIA0Base+VIAIER
            clr         SSigPID,U
            ldx         #0              ; remove the device from the polling table
            leay        KIrq,PCR
            os9         F$IRQ
            clrb
            rts

;*---------------------------------------------------------------------------
;* CGetSt - Get Status.
;*
;* IN: U  static storage, Y  path descriptor, A  status code
;*---------------------------------------------------------------------------

CGetSt      cmpa        #SS.Ready       ; keys waiting?
            bne         CG20
            ldb         ICNT,U          ; byte count (at most 255)
            beq         CG10            ; none
            ldx         PD.RGS,Y
            stb         R$B,X           ; count in caller's B
            clrb
            rts
CG10        comb
            ldb         #E$NotRdy
            rts

CG20        cmpa        #SS.ScSiz       ; screen size?
            bne         CG30
            ldx         PD.RGS,Y
            ldd         #SCRCOL
            std         R$X,X           ; columns
            ldd         #SCRLIN
            std         R$Y,X           ; lines
            clrb
            rts

CG30        cmpa        #SS.EOF         ; SCF devices never return EOF
            lbne        KS80            ; others: E$UnkSvc
            clrb
            rts


;*===========================================================================
;* Keyboard part (from ec6809_kbd edition 1).
;*===========================================================================

;*---------------------------------------------------------------------------
;* KRead - one character from the buffer, sleeping while it is empty.
;*
;* IN: U  static storage, Y  path descriptor
;* OUT: CC.C 0 and A = character, or CC.C 1 and B = error or signal
;*---------------------------------------------------------------------------

KRead       orcc        #IntMasks
            tst         ICNT,U          ; a key waiting?
            bne         KR50            ; .Y
            bsr         KSleep          ; .N
            beq         KRead           ; woken by the IRQ, look again
            coma                        ; a signal: return it as the error
            rts

KR50        leax        INBUF,U
            ldb         IPTRT,U
            abx                         ; X + B, B unsigned (B,X is signed)
            lda         ,X
            incb
            andb        #BMASK          ; wrap at BSIZE
            stb         IPTRT,U
            dec         ICNT,U
            andcc       #^(IntMasks+Carry)
            rts

;* Sleep until a key comes. Entered with IRQs masked.
;* OUT: Z = 1 woken normally, Z = 0 and B = signal or error to return.
;* The S$Wake sent by the IRQ stays in P$Signal: the kernel processes
;* signals only on the return to user state. It is not an error here.

KSleep      ldb         V.BUSY,U
            stb         V.WAKE,U
            andcc       #^IntMasks
            ldx         #0
            os9         F$Sleep         ; sleep until the IRQ wakes us
            ldx         >D.Proc
            ldb         P$State,X
            bitb        #Condem         ; process killed?
            bne         KSL20           ; .Y
            ldb         P$Signal,X      ; signal waiting?
            cmpb        #S$Wake         ; our own wake-up?
            bne         KSL10           ; .N, report it (B = 0 is no signal)
            clr         P$Signal,X      ; .Y, consumed here
            clrb
KSL10       tstb
            rts
KSL20       ldb         #E$PrcAbt
            rts

;*---------------------------------------------------------------------------
;* KIrq - a key is on port A.
;*
;* IN: U  static storage
;* OUT: CC.C 0, handled
;*---------------------------------------------------------------------------

KIrq        ldx         #VIA0Base
            lda         VIAREGA,X       ; the key; clears the CA1 flag
            beq         KQ50            ; NUL: no control check, buffer it

            ldb         #S$Intrpt
            cmpa        V.INTR,U        ; interrupt key?
            beq         KQ20
            ldb         #S$Abort
            cmpa        V.QUIT,U        ; quit key?
            beq         KQ20
            cmpa        V.PCHR,U        ; pause key?
            bne         KQ50
            ldx         V.DEV2,U        ; echo device static storage
            beq         KQ50
            sta         V.PAUS,X        ; pause its output, and buffer the key:
            bra         KQ50            ;    SCF reads it to start the pause

KQ20        lda         V.LPRC,U        ; signal the last process
            beq         KQ90
            os9         F$Send
            bra         KQ90            ; the key is not buffered

KQ50        ldb         ICNT,U
            cmpb        #BFULL          ; buffer full?
            bhs         KQ90            ; .Y, the key is dropped
            leax        INBUF,U
            ldb         IPTRH,U
            abx                         ; X + B, B unsigned (B,X is signed)
            sta         ,X
            incb
            andb        #BMASK          ; wrap at BSIZE
            stb         IPTRH,U
            inc         ICNT,U

            lda         SSigPID,U       ; data-ready signal wanted?
            beq         KQ90            ; .N
            clr         SSigPID,U       ; .Y, one signal only
            ldb         SSigSig,U
            os9         F$Send

KQ90        ldb         #S$Wake         ; wake the reader, if one sleeps
            lda         V.WAKE,U
            beq         KQ95
            os9         F$Send
KQ95        clr         V.WAKE,U
            andcc       #^Carry         ; handled
            rts

;*---------------------------------------------------------------------------
;* KSetSt - Set Status.
;*
;* IN: U  static storage, Y  path descriptor, A  status code
;*---------------------------------------------------------------------------

KSetSt      cmpa        #SS.SSig        ; signal on data ready
            bne         KS20
            lda         PD.CPR,Y        ; current process ID
            ldx         PD.RGS,Y
            ldb         R$X+1,X         ; signal code in LSB of caller's X
            pshs        CC
            orcc        #IntMasks
            tst         ICNT,U          ; data already here?
            bne         KS10            ; .Y, signal now
            std         SSigPID,U       ; .N, the IRQ sends it
            puls        CC
            clrb
            rts
KS10        puls        CC
            os9         F$Send
            clrb
            rts

KS20        cmpa        #SS.Relea       ; release the signal
            bne         KS80
            lda         PD.CPR,Y
            cmpa        SSigPID,U       ; ours?
            bne         KS30
            clr         SSigPID,U
KS30        clrb
            rts

KS80        comb                        ; SCF ignores E$UnkSvc for SS.Open,
            ldb         #E$UnkSvc       ;    SS.Close and SS.ComSt
            rts

;*===========================================================================
;* Screen part (from ec6809_6845 edition 1).
;*===========================================================================

;*---------------------------------------------------------------------------
;* VWrite - put one character on the screen.
;*
;* IN: U  static storage, Y  path descriptor (kept for SCF), A  character
;* OUT: CC.C 0
;*---------------------------------------------------------------------------

VWrite      pshs        Y
            jsr         [VGRADR,U]      ; normal character or ESC sequence
            puls        Y
            clrb
            rts

;* Make X the routine for the next character.
VState      stx         VGRADR,U
            rts

;*---------------------------------------------------------------------------
;* Reset: 6845 registers from the descriptor table, every variable, clear
;* screen, home. ESC z comes here too.
;*---------------------------------------------------------------------------

VReset      ldx         V.PORT,U
            ldy         VCRTAB,U
            clra                        ; register 0
VR10        ldb         ,Y+
            sta         ,X              ; register number
            stb         1,X             ; its value
            inca
            cmpa        #16             ; R0-R15
            bne         VR10
            ldy         VCRTAB,U
            lda         10,Y            ; R10, cursor start and blink
            sta         VCURSH,U
            ldd         #0
            std         VSCORG,U        ; as in the table (R12-R15 = 0)
            std         VCURPO,U
            std         VLINAD,U
            std         VCOL,U          ; column and line
            std         VSAVCL,U
            clr         VINSRT,U
            clr         VREVRS,U
            clr         VGRAPH,U
            clr         VNOWRP,U
            clr         VTRANS,U
            leax        VNorm,PCR
            stx         VGRADR,U
            lbra        VClrSc           ; clear screen and home

;*---------------------------------------------------------------------------
;* VCrtcO writes R12-R15 (screen origin and cursor), for a scroll.
;* VCrtcP writes R14-R15 (cursor) only, after a cursor move.
;* A and X destroyed. B and Y kept.
;*---------------------------------------------------------------------------

VCrtcO      ldx         V.PORT,U
            lda         #12             ; R12, origin high
            sta         ,X
            lda         VSCORG,U
            sta         1,X
            lda         #13             ; R13, origin low
            sta         ,X
            lda         VSCORG+1,U
            sta         1,X
            bra         VCP10

VCrtcP      ldx         V.PORT,U
VCP10       lda         #14             ; R14, cursor high
            sta         ,X
            lda         VCURPO,U
            sta         1,X
            lda         #15             ; R15, cursor low
            sta         ,X
            lda         VCURPO+1,U
            sta         1,X
            rts

;* X = VRAMBase + (X AND $07FF), the CPU address of a video address.
;* VRAMBase is 2 KB aligned ($E000). A and B kept.
VLimX       pshs        D
            tfr         X,D
            anda        #VRMASK
            ora         #VRAMBase/256
            tfr         D,X
            puls        D,PC

;*---------------------------------------------------------------------------
;* Normal state: print, or handle a control character.
;*---------------------------------------------------------------------------

VNorm       bita        #$60            ; $20-$7F or $A0-$FF?
            bne         VPrint          ; .Y, a character to show
            tst         VTRANS,U        ; control characters shown?
            bne         VPrint          ; .Y
            cmpa        #C$BSP
            lbeq        VLeft
            cmpa        #C$LF
            lbeq        VLinFd
            cmpa        #C$CR
            lbeq        VCarRt
            cmpa        #$09            ; horizontal tab
            lbeq        VHTab
            cmpa        #$1B            ; ESC
            bne         VRts            ; other controls, BEL included: nothing
            leax        VEsc,PCR
            lbra        VState

;* Put A at the cursor and move right. Insert mode shifts the end of the
;* line right first. At column 79: new line if wrap is on.
VPrint      tst         VINSRT,U
            bne         VInsCh
            pshs        A               ; X = CPU address of the cursor
            ldd         VCURPO,U
            anda        #VRMASK
            ora         #VRAMBase/256
            tfr         D,X
            puls        A
VPut        cmpa        #$5E            ; graphics offset from $5E up
            blo         VPut10
            adda        VGRAPH,U
VPut10      ora         VREVRS,U        ; reverse video
            sta         ,X
            ldb         VCOL,U
            cmpb        #SCRCOL-1       ; last column?
            blo         VRight          ; .N
            tst         VNOWRP,U        ; .Y, wrap?
            lbeq        VNewLn          ; .Y, CR and LF
            rts                         ; .N, stay on the last column

;* Insert mode: move the characters from the cursor to the end of the
;* line one place right (the last one is lost), then put A.
VInsCh      pshs        A
            ldx         VCURPO,U
            ldb         #SCRCOL-1
            subb        VCOL,U          ; characters to move
            abx                         ; X = last column of the line
            bsr         VLimX
            tstb
            beq         VIC30
VIC10       leax        -1,X
            cmpx        #VRAMBase       ; below the start of the video RAM?
            bhs         VIC20           ; .N
            lda         VRAMBase+$7FF   ; .Y, $7FF goes to $000
            sta         VRAMBase
            ldx         #VRAMBase+$7FF
            bra         VIC25
VIC20       lda         ,X
            sta         1,X
VIC25       decb
            bne         VIC10
VIC30       puls        A
            bra         VPut            ; X = the cursor

;*---------------------------------------------------------------------------
;* Cursor moves.
;*---------------------------------------------------------------------------

;* ESC C - one column right, not past column 79.
VRight      lda         VCOL,U
            cmpa        #SCRCOL-1
            bhs         VRts
            inc         VCOL,U
            ldd         VCURPO,U
            addd        #1
VSetCP      std         VCURPO,U
            lbra        VCrtcP

VRts        rts

;* BS, ESC D - one column left, not before column 0.
VLeft       tst         VCOL,U
            beq         VRts
            dec         VCOL,U
            ldd         VCURPO,U
            subd        #1
            bra         VSetCP

;* ESC B - one line down, no scroll.
VDown       lda         #SCRLIN-1
            cmpa        VLIN,U
            bls         VRts
            inc         VLIN,U
            bsr         VDown1
            lbra        VCrtcP

;* Cursor and line address one line down.
VDown1      ldd         VCURPO,U
            addd        #SCRCOL
            std         VCURPO,U
            ldd         VLINAD,U
            addd        #SCRCOL
            std         VLINAD,U
            rts

;* ESC A - one line up, no scroll.
VUp         lda         VLIN,U
            beq         VRts
VUp10       dec         VLIN,U
            ldd         VCURPO,U
            subd        #SCRCOL
            std         VCURPO,U
            ldd         VLINAD,U
            subd        #SCRCOL
            std         VLINAD,U
            lbra        VCrtcP

;* ESC I - reverse line feed. On line 0 the screen scrolls down.
VRevLF      lda         VLIN,U
            bne         VUp10
            ldd         VSCORG,U        ; origin one line up
            subd        #SCRCOL
            std         VSCORG,U
            bsr         VClrLn          ; clear that new top line
            inc         VLIN,U          ; so that VUp10 brings it back to 0
            lbsr        VCrtcO
            bra         VUp10

;* CR - column 0.
VCarRt      ldx         VLINAD,U
            stx         VCURPO,U
            clr         VCOL,U
            lbra        VCrtcP

;* CR then LF (wrap at end of line).
VNewLn      bsr         VCarRt

;* LF - one line down; from the last line the screen scrolls up.
VLinFd      bsr         VDown1
            lda         VLIN,U
            inc         VLIN,U
            cmpa        #SCRLIN-1       ; was it the last line?
            lbne        VCrtcP          ; .N
            ldd         VLINAD,U        ; .Y, clear the new line,
            bsr         VClrLn
            dec         VLIN,U          ;    stay on the last line
            ldd         VSCORG,U        ;    and move the origin one line
            addd        #SCRCOL
            std         VSCORG,U
            lbra        VCrtcO

;* Clear the 80 characters from video address D.
VClrLn      anda        #VRMASK
            ora         #VRAMBase/256
            tfr         D,X
            lda         #C$SPAC
            ldb         #SCRCOL
VCL10       sta         ,X
            leax        1,X
            cmpx        #VRAMBase+$800  ; end of the video RAM?
            bne         VCL20
            ldx         #VRAMBase
VCL20       decb
            bne         VCL10
            rts

;* HT - right to the next column multiple of 8, not past column 72.
VHTab       lbsr        VRight
            ldb         VCOL,U
            cmpb        #72
            bgt         VHT90
            bitb        #$07
            bne         VHTab
VHT90       rts

;* ESC H - home.
VHome       ldd         VSCORG,U
            std         VCURPO,U
            std         VLINAD,U
            clr         VCOL,U
            clr         VLIN,U
            lbra        VCrtcP

;* Cursor to column VCOL, line VLIN of the current screen.
VGoto       lda         VLIN,U
            ldb         #SCRCOL
            mul
            addd        VSCORG,U
            std         VLINAD,U
            addb        VCOL,U
            adca        #0
            std         VCURPO,U
            lbra        VCrtcP

;* ESC j - save the column and line.
VSavCu      ldd         VCOL,U
            std         VSAVCL,U
            rts

;* ESC k - back to the saved column and line.
VRstCu      ldd         VSAVCL,U
            std         VCOL,U
            bra         VGoto

;*---------------------------------------------------------------------------
;* Erasing. VFill writes spaces from video address X to Y, both included,
;* wrapping at $7FF.
;*---------------------------------------------------------------------------

VFill       lbsr        VLimX
            tfr         Y,D
            anda        #VRMASK
            ora         #VRAMBase/256
            pshs        D               ; last address
            lda         #C$SPAC
VF10        sta         ,X
            cmpx        ,S              ; last one done?
            beq         VF30
            leax        1,X
            cmpx        #VRAMBase+$800
            bne         VF10
            ldx         #VRAMBase
            bra         VF10
VF30        puls        D,PC

;* ESC E - clear the whole video RAM, then home.
VClrSc      ldx         #0
            ldy         #$07FF
            bsr         VFill
            bra         VHome

;* ESC K - erase to the end of the line.
VEraEL      ldx         VCURPO,U
            ldb         #SCRCOL-1
            subb        VCOL,U
            leay        B,X             ; B is 0-79, positive
            bra         VFill

;* ESC o - erase from the start of the line to the cursor.
VEraBL      ldx         VLINAD,U
            ldy         VCURPO,U
            bra         VFill

;* ESC l - erase the whole line.
VEraLn      ldx         VLINAD,U
            leay        SCRCOL-1,X
            bra         VFill

;* ESC b - erase from the start of the screen to the cursor.
VEraBS      ldx         VSCORG,U
            ldy         VCURPO,U
            bra         VFill

;* ESC J - erase from the cursor to the end of the screen.
VEraES      ldx         VCURPO,U
            ldy         VSCORG,U
            leay        SCRCOL*SCRLIN-1,Y
            bra         VFill

;* ESC N - delete the character at the cursor; the end of the line moves
;* one place left and a space comes in at column 79.
VDelCh      ldx         VCURPO,U
            lbsr        VLimX
            ldb         VCOL,U
VN10        cmpb        #SCRCOL-1
            beq         VN30
            cmpx        #VRAMBase+$7FF  ; next one at $000?
            bne         VN20
            lda         VRAMBase
            sta         VRAMBase+$7FF
            ldx         #VRAMBase
            bra         VN25
VN20        lda         1,X
            sta         ,X
            leax        1,X
VN25        incb
            bra         VN10
VN30        lda         #C$SPAC
            sta         ,X
            rts

;*---------------------------------------------------------------------------
;* Lines.
;*---------------------------------------------------------------------------

;* X = CPU address of screen line B, B = 80. A destroyed.
VLnAdr      lda         #SCRCOL
            mul
            addd        VSCORG,U
            anda        #VRMASK
            ora         #VRAMBase/256
            tfr         D,X
            ldb         #SCRCOL
            rts

;* Copy screen line B to line B+1. B kept.
VCpDn       pshs        B
            bsr         VLnAdr
VCD10       lda         ,X
            leax        SCRCOL,X
            lbsr        VLimX
            sta         ,X
            leax        -(SCRCOL-1),X
            lbsr        VLimX
            decb
            bne         VCD10
            puls        B,PC

;* Copy screen line B+1 to line B. B kept.
VCpUp       pshs        B
            bsr         VLnAdr
VCU10       leax        SCRCOL,X
            lbsr        VLimX
            lda         ,X
            leax        -SCRCOL,X
            lbsr        VLimX
            sta         ,X
            leax        1,X
            decb
            bne         VCU10
            puls        B,PC

;* ESC L - insert a line at the cursor line; the last line is lost.
VInsLn      ldb         #SCRLIN-2       ; line 22 goes to 23 first
VEL10       cmpb        VLIN,U
            blt         VEL20
            bsr         VCpDn
            decb
            bra         VEL10
VEL20       lbsr        VCarRt
            lbra        VEraLn          ; the cursor line is now empty

;* ESC M - delete the cursor line; the lines below move up and the last
;* line is cleared.
VDelLn      ldb         VLIN,U
VEM10       cmpb        #SCRLIN-1
            beq         VEM20
            bsr         VCpUp
            incb
            bra         VEM10
VEM20       lbsr        VCarRt
            ldx         VSCORG,U
            leax        SCRCOL*(SCRLIN-1),X
            leay        SCRCOL-1,X
            lbra        VFill

;*---------------------------------------------------------------------------
;* Modes.
;*---------------------------------------------------------------------------

VInsOn      lda         #1              ; ESC @ insert mode on
            sta         VINSRT,U
            rts
VInsOf      clr         VINSRT,U        ; ESC O insert mode off
            rts
VEscp       lda         #$80            ; ESC p reverse video on
            sta         VREVRS,U
            rts
VEscq       clr         VREVRS,U        ; ESC q reverse video off
            rts
VEscF       lda         #$20            ; ESC F graphics on
            sta         VGRAPH,U
            rts
VEscG       clr         VGRAPH,U        ; ESC G graphics off
            rts
VEscv       clr         VNOWRP,U        ; ESC v wrap on
            rts
VEscw       lda         #$FF            ; ESC w wrap off
            sta         VNOWRP,U
            rts

;*---------------------------------------------------------------------------
;* ESC sequences.
;*---------------------------------------------------------------------------

;* The character after ESC.
VEsc        leax        VEscY1,PCR      ; ESC Y line column
            cmpa        #'Y
            beq         VEsc90
            leax        VSkip1,PCR      ; ESC r speed: skipped
            cmpa        #'r
            beq         VEsc90
            leax        VEscX,PCR       ; ESC x n
            cmpa        #'x
            beq         VEsc90
            leax        VEscY,PCR       ; ESC y n
            cmpa        #'y
            beq         VEsc90
            leax        VNorm,PCR       ; one-character code: back to normal
            stx         VGRADR,U
            leax        VTab,PCR
VEsc10      tst         ,X              ; end of the table?
            beq         VRts2           ; .Y, unknown code: ignored
            cmpa        ,X
            beq         VEsc20
            leax        3,X
            bra         VEsc10
VEsc20      ldd         1,X             ; offset of the routine
            leax        VTab,PCR
            jmp         D,X
VEsc90      stx         VGRADR,U
VRts2       rts

;* ESC Y, first character: the line.
VEscY1      suba        #C$SPAC
            cmpa        #SCRLIN         ; out of range: keep the line
            bhs         VEY10
            sta         VLIN,U
VEY10       leax        VEscY2,PCR
            stx         VGRADR,U
            rts

;* ESC Y, second character: the column (79 at most).
VEscY2      suba        #C$SPAC
            cmpa        #SCRCOL
            blo         VEY20
            lda         #SCRCOL-1
VEY20       sta         VCOL,U
            leax        VNorm,PCR
            stx         VGRADR,U
            lbra        VGoto

;* ESC r: one character skipped.
VSkip1      leax        VNorm,PCR
            stx         VGRADR,U
            rts

;* ESC x n: 3 show control characters, 4 block cursor, 5 cursor off.
VEscX       leax        VNorm,PCR
            stx         VGRADR,U
            ldb         VCURSH,U
            cmpa        #'3
            bne         VEX10
            sta         VTRANS,U        ; non zero
            rts
VEX10       cmpa        #'4
            bne         VEX20
            andb        #$E0            ; start at scan line 0
            bra         VSetR10
VEX20       cmpa        #'5
            bne         VRts2
            andb        #$9F            ; blink bits 01: no cursor
            orb         #$20
            bra         VSetR10

;* ESC y n: 3 interpret control characters, 4 underline cursor, 5 cursor on.
VEscY       leax        VNorm,PCR
            stx         VGRADR,U
            ldb         VCURSH,U
            cmpa        #'3
            bne         VEY30
            clr         VTRANS,U
            rts
VEY30       cmpa        #'4
            bne         VEY40
            andb        #$60            ; start at scan line 8
            orb         #$08
            bra         VSetR10
VEY40       cmpa        #'5
            bne         VRts2
            orb         #$60            ; blink bits 11: blink 1/32
VSetR10     stb         VCURSH,U
            ldx         V.PORT,U
            lda         #10             ; R10
            sta         ,X
            stb         1,X
            rts

;* ESC z - reset.
VEscz       lbra        VReset

;* One-character ESC codes: character, offset of the routine from VTab.
VTab        fcb         'H
            fdb         VHome-VTab
            fcb         'C
            fdb         VRight-VTab
            fcb         'D
            fdb         VLeft-VTab
            fcb         'B
            fdb         VDown-VTab
            fcb         'A
            fdb         VUp-VTab
            fcb         'I
            fdb         VRevLF-VTab
            fcb         'j
            fdb         VSavCu-VTab
            fcb         'k
            fdb         VRstCu-VTab
            fcb         'E
            fdb         VClrSc-VTab
            fcb         '@
            fdb         VInsOn-VTab
            fcb         'O
            fdb         VInsOf-VTab
            fcb         'N
            fdb         VDelCh-VTab
            fcb         'K
            fdb         VEraEL-VTab
            fcb         'o
            fdb         VEraBL-VTab
            fcb         'l
            fdb         VEraLn-VTab
            fcb         'b
            fdb         VEraBS-VTab
            fcb         'J
            fdb         VEraES-VTab
            fcb         'M
            fdb         VDelLn-VTab
            fcb         'L
            fdb         VInsLn-VTab
            fcb         'p
            fdb         VEscp-VTab
            fcb         'q
            fdb         VEscq-VTab
            fcb         'F
            fdb         VEscF-VTab
            fcb         'G
            fdb         VEscG-VTab
            fcb         'z
            fdb         VEscz-VTab
            fcb         'v
            fdb         VEscv-VTab
            fcb         'w
            fdb         VEscw-VTab
            fcb         0               ; end of the table

            emod
ModSiz      equ         *

            end
