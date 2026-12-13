;*
;* I/O EPROM, NITROS-9 PART, FOR THE I/O BOARD EC6809-I2C_V6D
;* (82C55 IDE / COMPACT FLASH, DS3231 ON THE 6522). PAGES $10-$3F.
;*
;* PAGES $00-$0F OF THE CHIP (8 KB) ARE THE FLEX PART. THIS FILE BUILDS ONLY
;* THE CHIP BYTES $2000-$7FFF (24 KB) OF AN AT28C256:
;*   lwasm --6809 --format=raw -oio_eprom_cf.bin -lio_eprom_cf.lst io_eprom_cf.asm
;*
;* EACH PAGE IS ITS OWN ORG $E800. IN A RAW FILE THE PAGES FOLLOW EACH OTHER,
;* SO THE ORDER OF THE PAGES IN THIS FILE IS THEIR ORDER IN THE CHIP.
;*
;* NOTHING HERE CALLS A FLEX PAGE, AND NOTHING IS KEPT IN MAIN RAM. EVERY
;* VARIABLE AND THE FARCALL FRAMES ARE IN I/O RAM PAGE 0 ($EA00-$EBFF).
;*
;* THE NITROS-9 BOOT ROM SELECTS EPROM PAGE $10 AT $EEB0 AND I/O RAM
;* PAGE 0 AT $EEC0, STORES $EC00 AT $EA00, THEN CALLS P_NINIT.
;*
;* THE FIRST BYTE OF EVERY PAGE IS THE PAGE NUMBER, READ AT $E800.
;* FARCALL IS $E801-$E84A ON EVERY PAGE, THE SAME BYTES ON ALL OF THEM: THE
;* INSTRUCTION AFTER A LATCH WRITE IS FETCHED FROM THE NEW PAGE.
;*   JSR FARCALL / FCB PAGE / FDB ADDRESS
;* THE CALLEE SEES THE CALLER'S REGISTERS AND RETURNS WITH RTS. U IS NOT
;* USED BY FARCALL. AFTER THAT RTS THE CALLER PAGE IS MAPPED AGAIN.
;* ONLY ONE CALL MAY RUN AT A TIME. INTERRUPT CODE MAY CALL AN ENTRY ONLY
;* WHILE $EA00 HOLDS $EC00, AND MUST PUT BACK THE PAGE IT READ AT $E800.
;*
;* PAGE $10 HOLDS ONLY THE PUBLIC ENTRIES, 8 BYTES EACH. OUTSIDE THIS
;* EPROM, SELECT PAGE $10 AND JSR THE SLOT. THE SLOT RETURNS WITH PAGE $10
;* STILL MAPPED.
;*
;* CF ENTRIES: ERRORS ARE NITROS-9 CODES IN B WITH C = 1.
;* $E850 P_NINIT          PAGE $12  SET EVERY VARIABLE, RESET IDE, PROBE BOTH CARDS
;* $E858 P_CFINIA                   PROBE THE CARDS NOT YET TESTED
;* $E860 P_CFINIT                   A = CARD. FORCED PROBE OF THAT CARD
;* $E868 P_CFSTAT                   A = CARD. B = ITS FLAG
;* $E870 P_RDSEC          PAGE $13  READ ONE 256-BYTE SECTOR
;* $E878 P_WRSEC                    WRITE ONE 256-BYTE SECTOR
;* I2C AND RTC ENTRIES: Z = 1 WHEN IT WORKED.
;* $E880 P_I2C_INIT       PAGE $11  FREE THE BUS
;* $E888 P_I2C_START                START
;* $E890 P_I2C_RESTART              REPEATED START
;* $E898 P_I2C_STOP                 STOP
;* $E8A0 P_I2C_WRITE                SEND B. Z = 1 ON ACK
;* $E8A8 P_I2C_READ_ACK             RECEIVE B, SEND ACK
;* $E8B0 P_I2C_READ_NACK            RECEIVE B, SEND NACK
;* $E8B8 P_RTC_OK                   DOES THE DS3231 ANSWER ?
;* $E8C0 P_RTC_GET_BYTE             A = REGISTER. B = ITS VALUE
;* $E8C8 P_BCDHEX                   BCD IN A, BINARY IN A
;* $E8D0 P_RTC_GET_TIME             X = BUFFER. REGISTERS 0-6, ONE TRANSFER
;* $E8D8 P_RTC_SET_TIME             X = BUFFER. REGISTERS 0-6, CLEAR OSF
;* $E8E0 P_RTC_SET_BYTE             A = REGISTER, B = VALUE
;* NEXT FREE PUBLIC SLOT IS $E8E8. DO NOT INSERT IN FRONT OF A SLOT.
;*
;* CARD 0 = IDE MASTER, CARD 1 = IDE SLAVE.
;* CARD FLAGS: $00 USABLE, $01 NO CARD OR IT FAILED, $02 NOT TESTED.
;*
;* THE CARD WORKS IN 16-BIT MODE AND ONLY D0-D7 ARE WIRED. ONE BLOCK OF
;* 512 BYTES IS 256 WORDS, SO IT HOLDS ONE 256-BYTE SECTOR IN THE LOW
;* BYTES. SECTOR N IS LBA N.
;*
;* 12/2026  CF AND I2C CODE AFTER DV2CFG_EPROM_I2C.asm (FLEX).
;*          IN FARCALL, ORCC #$50 COMES BEFORE STY DESTMP: AN IRQ BETWEEN THE
;*          TWO COULD CHANGE DESTMP THROUGH THE MINUTE READ OF THE RTC.
;* 12/2026  FASTER SECTORS: DATA LOOPS UNROLLED 4 TIMES WITH DP = $EE
;*          (22 CYCLES A BYTE, WAS 31), COMMAND REGISTERS WRITTEN WITH THE
;*          82C55 PUT IN WRITE MODE ONCE. THE WRITE TRY MOVED TO PAGE $14.

PAGEID          EQU     $E800
PAGEREG         EQU     $EEB0

PG_PUB          EQU     $10
PG_I2C          EQU     $11
PG_INIT         EQU     $12
PG_SEC          EQU     $13
PG_WR           EQU     $14

;* I/O RAM PAGE 0, $EA00-$EBFF. IODEP IS THE NEXT FARCALL FRAME, $EC00
;* WHEN NO CALL RUNS. THE FRAMES, 6 BYTES EACH, GROW DOWN FROM $EBFF.

IODEP           EQU     $EA00
DESTMP          EQU     $EA02

;* CF VARIABLES. NINIT CLEARS $EA10-$EA2F.

CFRAM           EQU     $EA10
CFCRD           EQU     CFRAM+0         ; CARD OF THE CURRENT COMMAND, 0 OR 1
CFOK0           EQU     CFRAM+2         ; FLAG OF CARD 0
CFOK1           EQU     CFRAM+3         ; FLAG OF CARD 1. MUST FOLLOW CFOK0
CFLBA0          EQU     CFRAM+4         ; LBA BITS 7-0
CFLBA1          EQU     CFRAM+5         ; LBA BITS 15-8
CFLBA2          EQU     CFRAM+6         ; LBA BITS 23-16
CFTRYS          EQU     CFRAM+7         ; TRIES LEFT
CFLST           EQU     CFRAM+8         ; STATUS REGISTER AT THE LAST BAD TRY
CFLER           EQU     CFRAM+9         ; ERROR REGISTER AT THE LAST BAD TRY

CFOP            EQU     CFRAM+10        ; CNT_RD OR CNT_WR

;* ERROR COUNTERS SINCE THE BOOT, 16 BITS, HIGH BYTE FIRST, STOP AT $FFFF.
;* CARD 0 AT $EA20, CARD 1 AT $EA28.
CFCNT           EQU     CFRAM+16
CNT_RD          EQU     0               ; BAD TRIES OF A READ
CNT_WR          EQU     2               ; BAD TRIES OF A WRITE
CNT_GU          EQU     4               ; SECTORS GIVEN UP, ERROR RETURNED
CFCSIZ          EQU     8               ; BYTES FOR ONE CARD
CFEND           EQU     CFCNT+CFCSIZ*2

CFNTRY          EQU     3               ; TRIES FOR ONE SECTOR

;* NITROS-9 ERROR CODES

ERUNIT          EQU     $F0             ; E$UNIT, CARD NUMBER NOT 0 OR 1
ERREAD          EQU     $F4             ; E$READ
ERWRIT          EQU     $F5             ; E$WRITE
ERSNR           EQU     $F6             ; E$NOTRDY, NO USABLE CARD

;* 82C55 AT $EE80. PORT A = CF D0-D7, PORT C = CF ADDRESS AND CONTROL.

P8A             EQU     $EE80
P8C             EQU     $EE82
P8CTL           EQU     $EE83
MODERD          EQU     $92             ; A AND B INPUT, C OUTPUT
MODEWR          EQU     $80             ; A, B AND C OUTPUT

;* PORT C BITS. CS0, WR, RD AND RST ARE INVERTED ON THE BOARD: 1 = ACTIVE

IDECS0          EQU     $08
IDEWR           EQU     $20
IDERD           EQU     $40
IDERST          EQU     $80

;* CF REGISTERS AS PORT C VALUES

ADDATA          EQU     IDECS0+0
ADERR           EQU     IDECS0+1        ; READ: ERROR REGISTER
ADFEAT          EQU     IDECS0+1        ; WRITE: FEATURES
ADSCNT          EQU     IDECS0+2
ADLBA0          EQU     IDECS0+3
ADLBA1          EQU     IDECS0+4
ADLBA2          EQU     IDECS0+5
ADLBA3          EQU     IDECS0+6
ADSTAT          EQU     IDECS0+7        ; READ: STATUS
ADCMD           EQU     IDECS0+7        ; WRITE: COMMAND

CFCRDS          EQU     $20             ; READ SECTOR
CFCWRS          EQU     $30             ; WRITE SECTOR
CFCSTF          EQU     $EF             ; SET FEATURES
FEAT16          EQU     $81             ; 16-BIT DATA TRANSFERS
LBA3MST         EQU     $E0             ; LBA MODE, MASTER
LBA3SLV         EQU     $F0             ; LBA MODE, SLAVE

STBSY           EQU     %10000000
STRDY           EQU     %01000000
STDF            EQU     %00100000       ; WRITE FAULT
STDRQ           EQU     %00001000
STERR           EQU     %00000001

;* TIMEOUTS IN POLLS OF THE STATUS REGISTER, ABOUT 35 US EACH AT 1.8432 MHZ

TMOLNG          EQU     $FFFF           ; ABOUT 2.5 S
TMOSHT          EQU     $4000           ; ABOUT 0.6 S. READY WITH BUSY OFF, PROBE

;* 6522 AT $EE90. PB6 = SCL, PB7 = SDA, OPEN DRAIN BY THE DIRECTION BIT:
;* DDR = 1 PULLS THE LINE LOW, DDR = 0 LEAVES IT TO THE PULL-UP.

V2ORB           EQU     $EE90
V2DDRB          EQU     $EE92
SDA             EQU     %10000000
SCL             EQU     %01000000
I2CW            EQU     $D0             ; DS3231, WRITE
I2CR            EQU     $D1             ; DS3231, READ
RTCST           EQU     $0F             ; DS3231 STATUS, BIT 7 = OSF

;*--------------------------------------------------------------------
;* FARPAG N. START OF EVERY PAGE: PAGE NUMBER AT $E800, FARCALL AT $E801.

FARPAG          MACRO
                ORG     $E800
                FCB     \1              ; THIS PAGE'S NUMBER, READ BACK AS PAGEID
                PSHS    CC,A,B,X,Y      ; RETURN PC IS AT 7,S. U IS NOT USED
                LDX     7,S             ; FCB PAGE, THEN FDB ADDRESS
                LDA     ,X+             ; DESTINATION PAGE, KEPT IN A
                LDY     ,X++            ; DESTINATION ADDRESS
                STX     7,S             ; RETURN SKIPS THE FCB AND THE FDB
                ORCC    #$50            ; MASK IRQ BEFORE DESTMP AND S ARE USED
                STY     DESTMP
                TFR     S,X             ; X = S AT THE SAVED REGISTERS
                LDS     IODEP           ; $EC00, OR THE FRAME BELOW AN OUTER CALL
                LDB     PAGEID
                PSHS    X,Y,D           ; 1 PAGE, 2 CALLER S, 4 DESTINATION
                STS     IODEP
                STA     PAGEREG         ; NEXT OPCODE IS FETCHED FROM THE NEW PAGE
                LDS     2,S             ; SAVED REGS. PULS LEAVES THE RETURN PC
                PULS    CC,A,B,X,Y
                JSR     [DESTMP]
                PSHS    CC,A            ; RESULT. S IS 2 BELOW THE RETURN PC
                ORCC    #$50
                STS     DESTMP
                LDS     IODEP
                LDA     1,S             ; CALLER PAGE
                LEAS    6,S             ; DROP THIS FRAME
                STS     IODEP
                STA     PAGEREG         ; NEXT OPCODE IS FETCHED FROM THE CALLER PAGE
                LDS     DESTMP
                PULS    CC,A
                RTS
                ENDM

FARCALL         EQU     $E801

;* SLOT PAGE,ROUTINE. ONE 8-BYTE PUBLIC ENTRY.

SLOT            MACRO
                JSR     FARCALL
                FCB     \1
                FDB     \2
                RTS
                FCB     0
                ENDM

;*--------------------------------------------------------------------
;* PAGE $10. PUBLIC ENTRIES ONLY.

                FARPAG  PG_PUB
                FILL    $00,$E850-*     ; SPARE. KEEPS P_NINIT AT $E850

P_NINIT         SLOT    PG_INIT,NINIT
P_CFINIA        SLOT    PG_INIT,CFINIA
P_CFINIT        SLOT    PG_INIT,CFINIT
P_CFSTAT        SLOT    PG_INIT,CFSTAT
P_RDSEC         SLOT    PG_SEC,RDSEC
P_WRSEC         SLOT    PG_SEC,WRSEC
P_I2C_INIT      SLOT    PG_I2C,I2C_INIT
P_I2C_START     SLOT    PG_I2C,I2C_START
P_I2C_RESTART   SLOT    PG_I2C,I2C_RESTART
P_I2C_STOP      SLOT    PG_I2C,I2C_STOP
P_I2C_WRITE     SLOT    PG_I2C,I2C_WRITE
P_I2C_READ_ACK  SLOT    PG_I2C,I2C_READ_ACK
P_I2C_READ_NACK SLOT    PG_I2C,I2C_READ_NACK
P_RTC_OK        SLOT    PG_I2C,RTC_OK
P_RTC_GET_BYTE  SLOT    PG_I2C,RTC_GET_BYTE
P_BCDHEX        SLOT    PG_I2C,BCDHEX
P_RTC_GET_TIME  SLOT    PG_I2C,RTC_GET_TIME
P_RTC_SET_TIME  SLOT    PG_I2C,RTC_SET_TIME
P_RTC_SET_BYTE  SLOT    PG_I2C,RTC_SET_BYTE

P10END          EQU     *
                FILL    $00,$EA00-*

;*--------------------------------------------------------------------
;* PAGE $11. I2C BY SOFTWARE ON THE 6522, THEN THE DS3231.
;* BETWEEN START AND STOP, EVERY ROUTINE LEAVES SCL AND SDA LOW, EXCEPT
;* START, WHICH LEAVES SCL HIGH. NO LIMIT ON HOW SLOW THE CLOCK IS, SO
;* IRQS NEED NOT BE MASKED.

                FARPAG  PG_I2C

;* I2C_INIT. BOTH LINES RELEASED. A SLAVE STOPPED IN THE MIDDLE OF A READ
;* BY A RESET CAN HOLD SDA LOW: CLOCK IT OUT, THEN STOP.
;* Z = 1 WHEN THE BUS IS FREE. A DESTROYED.

I2C_INIT        CLR     V2DDRB          ; ALL PINS INPUT
                CLR     V2ORB           ; LOW WHEN A PIN IS AN OUTPUT
                PSHS    B
                LDB     #9
I2CI1           LDA     V2ORB
                BMI     I2CI2           ; SDA IS HIGH
                LDA     #SCL
                STA     V2DDRB
                NOP
                NOP
                CLR     V2DDRB
                DECB
                BNE     I2CI1
I2CI2           LDA     #SCL            ; SCL LOW, THEN SDA LOW, THEN STOP
                STA     V2DDRB
                LDA     #SCL|SDA
                STA     V2DDRB
                BSR     I2C_STOP
                PULS    B               ; THEN TEST THE BUS

;* I2CFRE. Z = 1 AND A = 0 WHEN BOTH LINES ARE HIGH.
I2CFRE          LDA     V2ORB
                ANDA    #SCL|SDA
                EORA    #SCL|SDA
                RTS

;* I2C_START. SDA FALLS WHILE SCL IS HIGH. Z = 0 WHEN THE BUS IS NOT FREE.
I2C_START       BSR     I2CFRE
                BNE     I2CS1
                LDA     #SDA
                STA     V2DDRB
                CLRA
I2CS1           RTS

;* I2C_RESTART. REPEATED START. SCL AND SDA ARE LOW ON ENTRY.
I2C_RESTART     LDA     #SCL
                STA     V2DDRB          ; SDA HIGH
                NOP
                CLR     V2DDRB          ; SCL HIGH
                NOP
                BRA     I2C_START

;* I2C_STOP. SDA RISES WHILE SCL IS HIGH. Z = 1. A DESTROYED.
I2C_STOP        LDA     #SDA
                STA     V2DDRB          ; SCL HIGH, SDA LOW
                NOP
                NOP
                CLR     V2DDRB          ; SDA HIGH
                CLRA
                RTS

;* I2C_WRITE. SEND B, BIT 7 FIRST. Z = 1 AND A = 0 ON ACK. B AND X KEPT.
I2C_WRITE       PSHS    B,X
                LDX     #8
                LDA     #SCL|SDA
                STA     V2DDRB          ; SCL LOW BEFORE SDA MOVES
I2CW1           LDA     #SCL            ; A 1: SDA RELEASED
                ASLB
                BCS     I2CW2
                LDA     #SCL|SDA        ; A 0: SDA LOW
I2CW2           STA     V2DDRB
                ANDA    #SDA
                STA     V2DDRB          ; SCL RISES
                NOP
                NOP
                ORA     #SCL
                STA     V2DDRB          ; SCL FALLS
                LEAX    -1,X
                BNE     I2CW1
                LDA     #SCL
                STA     V2DDRB          ; SDA TO THE SLAVE
                NOP
                CLR     V2DDRB          ; SCL RISES
                NOP
                LDB     V2ORB           ; SDA LOW = ACK
                STA     V2DDRB          ; SCL FALLS
                LDA     #SCL|SDA
                STA     V2DDRB
                TFR     B,A
                ANDA    #SDA
                PULS    B,X,PC          ; PULS KEEPS Z

;* I2C_READ_ACK, I2C_READ_NACK. RECEIVE B. Z = 1. A DESTROYED. X KEPT.
I2C_READ_ACK    BSR     I2CRB
                LDA     #SCL|SDA
                STA     V2DDRB          ; SDA LOW = ACK
                LDA     #SDA
                STA     V2DDRB          ; SCL RISES
                NOP
                NOP
                BRA     I2CRE
I2C_READ_NACK   BSR     I2CRB
                CLR     V2DDRB          ; SCL RISES, SDA STAYS HIGH
                NOP
                NOP
                LDA     #SCL
                STA     V2DDRB          ; SCL FALLS
I2CRE           LDA     #SCL|SDA
                STA     V2DDRB
                CLRA
                RTS

;* I2CRB. EIGHT BITS INTO B. SCL IS LOW AND SDA RELEASED ON EXIT.
I2CRB           PSHS    X
                LDX     #8
                LDA     #SCL
                STA     V2DDRB          ; SDA TO THE SLAVE
I2CRB1          NOP
                CLR     V2DDRB          ; SCL RISES
                NOP
                LDA     V2ORB
                ASLA                    ; SDA INTO C
                ROLB
                LDA     #SCL
                STA     V2DDRB          ; SCL FALLS
                LEAX    -1,X
                BNE     I2CRB1
                PULS    X,PC

;* RTCADR. START, DS3231 ADDRESS FOR WRITE, THEN REGISTER A.
;* Z = 1 OK. A DESTROYED. B KEPT.
RTCADR          PSHS    A,B
                JSR     I2C_START
                BNE     RTCA1
                LDB     #I2CW
                JSR     I2C_WRITE
                BNE     RTCA1
                LDB     ,S
                JSR     I2C_WRITE
RTCA1           PULS    A,B,PC

;* RTCRD. RTCADR, THEN TURN THE BUS FOR READING.
RTCRD           BSR     RTCADR
                BNE     RTCR1
                PSHS    B
                JSR     I2C_RESTART
                LDB     #I2CR
                JSR     I2C_WRITE
                PULS    B
RTCR1           RTS

;* RTC_OK. Z = 1 WHEN THE DS3231 ANSWERS. A DESTROYED.
RTC_OK          CLRA
                BSR     RTCADR

;* RTCEND. STOP, KEEPING THE Z OF THE CALLER. A DESTROYED.
RTCEND          PSHS    CC
                LBSR    I2C_STOP
                PULS    CC,PC

;* RTC_GET_BYTE. REGISTER A INTO B. Z = 1 OK. A DESTROYED.
RTC_GET_BYTE    BSR     RTCRD
                BNE     RTCEND
                BSR     I2C_READ_NACK
                BRA     RTCEND

;* RTC_SET_BYTE. B INTO REGISTER A. Z = 1 OK. A DESTROYED.
RTC_SET_BYTE    BSR     RTCADR
                BNE     RTCEND
                LBSR    I2C_WRITE
                BRA     RTCEND

;* RTC_GET_TIME. REGISTERS 0-6 INTO THE 7 BYTES AT X, IN BCD: SECOND,
;* MINUTE, HOUR, DAY OF WEEK, DAY, MONTH, YEAR. THE DS3231 HOLDS THE TIME
;* STILL DURING THE TRANSFER. Z = 1 OK. A DESTROYED.
RTC_GET_TIME    PSHS    B,X
                CLRA
                BSR     RTCRD
                BNE     RTCG2
                LDA     #6
RTCG1           PSHS    A
                JSR     I2C_READ_ACK
                STB     ,X+
                PULS    A
                DECA
                BNE     RTCG1
                JSR     I2C_READ_NACK
                STB     ,X
                CLRA                    ; Z = 1
RTCG2           BSR     RTCEND
                PULS    B,X,PC

;* RTC_SET_TIME. THE SAME 7 BYTES INTO REGISTERS 0-6. THEN CLEAR OSF, SO
;* THE TIME COUNTS AS VALID. Z = 1 OK. A DESTROYED.
RTC_SET_TIME    PSHS    B,X
                CLRA
                BSR     RTCADR
                BNE     RTCG2
                LDA     #7
RTCS1           LDB     ,X+
                PSHS    A
                LBSR    I2C_WRITE
                PULS    A
                BNE     RTCG2
                DECA
                BNE     RTCS1
                BSR     RTCEND
                LDA     #RTCST
                BSR     RTC_GET_BYTE
                BNE     RTCS2
                ANDB    #$7F
                LDA     #RTCST
                BSR     RTC_SET_BYTE
RTCS2           PULS    B,X,PC

;* BCDHEX. BCD IN A, BINARY IN A. B KEPT.
BCDHEX          PSHS    B
                TFR     A,B
                ANDB    #$0F
                PSHS    B
                LSRA
                LSRA
                LSRA
                LSRA
                LDB     #10
                MUL
                ADDB    ,S+
                TFR     B,A
                PULS    B,PC

P11END          EQU     *
                FILL    $00,$EA00-*

;*--------------------------------------------------------------------
;* CFPRIM X. THE CF REGISTER ROUTINES, ONE COPY ON EACH PAGE THAT USES THEM.
;* THE LETTER KEEPS THE NAMES APART.

CFPRIM          MACRO

;* CFWR. WRITE A TO CF REGISTER B. A KEPT. B DESTROYED.
CFWR\1          PSHS    A
                LDA     #MODEWR
                STA     P8CTL           ; THIS ALSO CLEARS PORT C
                LDA     ,S
                STA     P8A
                STB     P8C             ; ADDRESS
                ORB     #IDEWR
                STB     P8C
                EORB    #IDEWR          ; WR OFF FIRST, DATA AND ADDRESS HOLD
                STB     P8C
                CLR     P8C
                PULS    A,PC

;* CFRD. READ CF REGISTER B INTO A. B DESTROYED.
CFRD\1          LDA     #MODERD
                STA     P8CTL
                STB     P8C
                ORB     #IDERD
                STB     P8C
                LDA     P8A
                EORB    #IDERD
                STB     P8C
                CLR     P8C
                RTS

;* CFWBSY. WAIT FOR BUSY OFF. A = STATUS. C = 1 ON TIMEOUT. B, X DESTROYED.
CFWBSY\1        LDX     #TMOLNG
CFWB1\1         LDB     #ADSTAT
                BSR     CFRD\1
                TSTA
                BPL     CFWB2\1
                LEAX    -1,X
                BNE     CFWB1\1
                COMB                    ; C = 1
                RTS
CFWB2\1         ANDCC   #$FE
                RTS

;* CFWRDY. WAIT FOR BUSY OFF, THEN FOR READY. SAME EXIT AS CFWBSY.
CFWRDY\1        BSR     CFWBSY\1
                BCS     CFWR3\1
                LDX     #TMOSHT
CFWR1\1         LDB     #ADSTAT
                BSR     CFRD\1
                ANDA    #STBSY|STRDY
                CMPA    #STRDY
                BEQ     CFWR3\1         ; C = 0
                LEAX    -1,X
                BNE     CFWR1\1
                COMB
CFWR3\1         RTS

;* CFSEL. SELECT THE CARD IN CFCRD. A, B DESTROYED.
CFSEL\1         LDA     #LBA3MST
                TST     CFCRD
                BEQ     CFSE1\1
                LDA     #LBA3SLV
CFSE1\1         LDB     #ADLBA3
                BRA     CFWR\1

                ENDM

;* CFSECT X. COMMAND AND END OF A SECTOR TRANSFER, FOR PAGES $13 AND $14.

CFSECT          MACRO

;* CFCMD. SEND COMMAND A FOR THE SECTOR IN CFLBA0-2, THEN WAIT FOR DRQ.
;* THE 82C55 IS PUT IN WRITE MODE ONCE FOR THE 5 REGISTERS.
;* C = 1 ON AN ERROR OR A TIMEOUT. A, B, X DESTROYED.
CFCMD\1         PSHS    A
                JSR     CFSEL\1
                JSR     CFWRDY\1
                BCS     CFCM3\1
                LDA     #MODEWR
                STA     P8CTL           ; THIS ALSO CLEARS PORT C
                LDA     #1
                LDB     #ADSCNT
                BSR     CFCW\1
                LDA     CFLBA0
                LDB     #ADLBA0
                BSR     CFCW\1
                LDA     CFLBA1
                LDB     #ADLBA1
                BSR     CFCW\1
                LDA     CFLBA2
                LDB     #ADLBA2
                BSR     CFCW\1
                LDA     ,S
                LDB     #ADCMD
                BSR     CFCW\1
                LDX     #TMOLNG
CFCM1\1         LDB     #ADSTAT
                JSR     CFRD\1
                TSTA
                BMI     CFCM2\1         ; BUSY
                BITA    #STERR|STDF
                BNE     CFCMER\1
                BITA    #STDRQ
                BNE     CFCMOK\1
CFCM2\1         LEAX    -1,X
                BNE     CFCM1\1
CFCMER\1        COMB                    ; C = 1
CFCM3\1         PULS    A,PC
CFCMOK\1        ANDCC   #$FE
                PULS    A,PC

;* CFCW. WRITE A TO CF REGISTER B, THE 82C55 ALREADY IN WRITE MODE.
;* THE SAME BUS CYCLE AS CFWR. A KEPT, B DESTROYED.
CFCW\1          STA     P8A
                STB     P8C             ; ADDRESS
                ORB     #IDEWR
                STB     P8C
                EORB    #IDEWR          ; WR OFF FIRST, DATA AND ADDRESS HOLD
                STB     P8C
                CLR     P8C
                RTS

;* CFDONE. AFTER THE LAST BYTE: NO ERROR, AND THE CARD WANTS NO MORE DATA.
;* C = 1 ON AN ERROR.
CFDONE\1        CLR     P8C
                JSR     CFWBSY\1
                BCS     CFDN1\1
                BITA    #STERR|STDF|STDRQ
                BEQ     CFDN1\1         ; C = 0
                COMB
CFDN1\1         RTS

                ENDM

;* CFPRM2 X. THE TWO ROUTINES ONLY PAGE $12 USES.

CFPRM2          MACRO

;* CFSETF. SET FEATURES, 16-BIT TRANSFERS. A CARD THAT REFUSES THE
;* FEATURE IS IN 16-BIT MODE ANYWAY: ONLY A TIMEOUT IS AN ERROR.
CFSETF\1        LDA     #FEAT16
                LDB     #ADFEAT
                BSR     CFWR\1
                LDA     #CFCSTF
                LDB     #ADCMD
                BSR     CFWR\1
                BRA     CFWBSY\1

;* CFRST. HARD RESET OF BOTH CARDS. A, X DESTROYED.
CFRST\1         LDA     #MODERD
                STA     P8CTL
                LDA     #IDERST
                STA     P8C
                LDX     #25             ; 8 CYCLES A TURN, OVER 100 US
                BSR     CFDLY\1
                CLR     P8C
                LDX     #1152           ; 5 MS
CFDLY\1         LEAX    -1,X
                BNE     CFDLY\1
                RTS
                ENDM

;*--------------------------------------------------------------------
;* PAGE $12. START-UP AND CARD PROBE.

                FARPAG  PG_INIT

;* NINIT. CALLED ONCE BY THE BOOT ROM. SET EVERY VARIABLE, FREE THE I2C
;* BUS, RESET THE IDE BUS, THEN CFINIA. A, X DESTROYED.
NINIT           LDX     #CFRAM
NIN1            CLR     ,X+
                CMPX    #CFEND
                BNE     NIN1
                LDD     #$0202
                STD     CFOK0           ; BOTH CARDS NOT TESTED
                JSR     FARCALL
                FCB     PG_I2C
                FDB     I2C_INIT
                LDX     #5760           ; 25 MS AFTER POWER-ON
                JSR     CFDLYI
                JSR     CFRSTI

;* CFINIA. PROBE EACH CARD WHOSE FLAG IS $02.
;* C = 0, B = 0 WHEN A CARD IS USABLE. ELSE C = 1, B = E$NOTRDY.
;* A, X DESTROYED.
CFINIA          LDA     CFOK0
                CMPA    #2
                BNE     CFA1
                CLR     CFCRD
                BSR     PROBE
CFA1            LDA     CFOK1
                CMPA    #2
                BNE     CFA2
                LDA     #1
                STA     CFCRD
                BSR     PROBE
CFA2            LDA     CFOK0
                ANDA    CFOK1           ; BIT 0 = 1 ONLY WHEN BOTH ARE $01
                BEQ     CFGOOD
CFNRDY          COMB
                LDB     #ERSNR
                RTS
CFGOOD          CLRB
                RTS

;* CFINIT. A = CARD. PROBE IT WHATEVER ITS FLAG. THE BUS IS NOT RESET.
;* C = 0, B = 0 WHEN IT IS USABLE. ELSE C = 1 AND THE ERROR. A, X DESTROYED.
CFINIT          CMPA    #1
                BHI     CFUNIT
                STA     CFCRD
                BSR     PROBE
                TST     ,X              ; X = ITS FLAG
                BNE     CFNRDY
                BRA     CFGOOD

;* CFSTAT. A = CARD. B = ITS FLAG, C = 0. A, X KEPT.
CFSTAT          CMPA    #1
                BHI     CFUNIT
                PSHS    X
                LDX     #CFOK0
                LDB     A,X
                ANDCC   #$FE
                PULS    X,PC
CFUNIT          COMB
                LDB     #ERUNIT
                RTS

;* CFFAIL. A TRY OF A SECTOR FAILED. B = COUNTER, CNT_RD OR CNT_WR. COUNT
;* IT, THEN GET THE CARD READY FOR THE NEXT TRY. A, B, X DESTROYED.
CFFAIL          BSR     CFINC
                LDB     #ADSTAT
                JSR     CFRDI
                STA     CFLST
                LDB     #ADERR
                JSR     CFRDI
                STA     CFLER
                LDA     CFLST
                BITA    #STBSY|STDRQ    ; COMMAND NOT FINISHED ?
                BEQ     CFF1
                JSR     CFRSTI          ; YES: ONLY A RESET STOPS IT
CFF1            JSR     CFSELI
                JSR     CFWRDYI
                JMP     CFSETFI

;* CFINC. ADD 1 TO COUNTER B OF THE CARD IN CFCRD. STOPS AT $FFFF.
;* A, B, X DESTROYED.
CFINC           LDX     #CFCNT
                TST     CFCRD
                BEQ     CFIN1
                LEAX    CFCSIZ,X
CFIN1           ABX
                LDD     ,X
                ADDD    #1
                BEQ     CFIN2
                STD     ,X
CFIN2           RTS

;* PROBE. TEST THE CARD IN CFCRD AND SET ITS FLAG. X = ADDRESS OF THE FLAG.
;* A MASTER ALONE ANSWERS STATUS $00 FOR THE MISSING SLAVE: NOT READY.
;* A FLOATING BUS CANNOT GIVE BACK TWO DIFFERENT REGISTERS.
PROBE           JSR     CFSELI
                JSR     CFWRDYI
                BCS     PRBAD
                LDA     #$55
                LDB     #ADLBA0
                BSR     CFWRI
                COMA
                LDB     #ADLBA1
                BSR     CFWRI
                LDB     #ADLBA0
                BSR     CFRDI
                CMPA    #$55
                BNE     PRBAD
                LDB     #ADLBA1
                BSR     CFRDI
                CMPA    #$AA
                BNE     PRBAD
                JSR     CFSETFI
                BCS     PRBAD
                BITA    #STRDY
                BEQ     PRBAD
                CLRB                    ; $00 USABLE
                BRA     PRSET
PRBAD           LDB     #$01            ; $01 NO CARD
PRSET           LDX     #CFOK0
                LDA     CFCRD
                LEAX    A,X
                STB     ,X
                RTS

                CFPRIM  I
                CFPRM2  I

P12END          EQU     *
                FILL    $00,$EA00-*

;*--------------------------------------------------------------------
;* PAGE $13. ONE SECTOR.

                FARPAG  PG_SEC

;* RDSEC, WRSEC. A = CARD, B = LSN BITS 23-16, X = LSN BITS 15-0,
;* U = 256-BYTE BUFFER, NOT IN $E000-$FFFF.
;* C = 0, B = 0 WHEN IT WORKED. ELSE C = 1 AND B = E$UNIT, E$NOTRDY,
;* E$READ OR E$WRITE. A, X, Y, U KEPT.
RDSEC           PSHS    A,B,X,Y,U
                LDY     #RDTRY
                BRA     RWSEC
WRSEC           PSHS    A,B,X,Y,U
                LDY     #WRTRYF
RWSEC           CLR     CFOP            ; CNT_RD
                CMPY    #RDTRY
                BEQ     RW0
                LDB     #CNT_WR
                STB     CFOP
RW0             LDB     #ERUNIT
                CMPA    #1
                BHI     RWERR
                LDB     #ERSNR
                LDX     #CFOK0
                TST     A,X
                BNE     RWERR
                STA     CFCRD
                LDA     1,S
                STA     CFLBA2
                LDD     2,S
                STA     CFLBA1
                STB     CFLBA0
                LDA     #CFNTRY
                STA     CFTRYS
RW1             LDU     6,S             ; THE BUFFER
                JSR     ,Y
                BCC     RWOK
                LDB     CFOP
                JSR     FARCALL
                FCB     PG_INIT
                FDB     CFFAIL
                DEC     CFTRYS
                BNE     RW1
                LDB     #CNT_GU
                JSR     FARCALL
                FCB     PG_INIT
                FDB     CFINC
                LDB     #ERREAD
                TST     CFOP
                BEQ     RWERR
                LDB     #ERWRIT
RWERR           STB     1,S
                COMB
                PULS    A,B,X,Y,U,PC
RWOK            CLR     1,S
                CLRB                    ; C = 0
                PULS    A,B,X,Y,U,PC

                CFSECT  S

;* RDTRY. READ THE SECTOR IN CFLBA0-2 TO U, ONE TRY. C = 1 ON AN ERROR.
;* LOOP UNROLLED 4 TIMES WITH DP = $EE: 22 CYCLES A BYTE (31 BEFORE).
;* AN IRQ MAY COME IN THE LOOP: THE KERNEL SETS DP = 0 ITSELF, AND RTI
;* GIVES $EE BACK. Y KEPT.
RDTRY           LDA     #CFCRDS
                BSR     CFCMDS
                BCS     RDT2
                LDA     #MODERD
                STA     P8CTL
                PSHS    DP
                LDA     #$EE
                TFR     A,DP
                SETDP   $EE
                LDA     #ADDATA
                STA     P8C             ; ADDRESS STAYS FOR THE WHOLE SECTOR
                LDA     #ADDATA+IDERD
                LDX     #256/4
RDT1            STA     P8C             ; RD ON
                LDB     P8A
                STB     ,U+
                LDB     #ADDATA
                STB     P8C             ; RD OFF
                STA     P8C
                LDB     P8A
                STB     ,U+
                LDB     #ADDATA
                STB     P8C
                STA     P8C
                LDB     P8A
                STB     ,U+
                LDB     #ADDATA
                STB     P8C
                STA     P8C
                LDB     P8A
                STB     ,U+
                LDB     #ADDATA
                STB     P8C
                LEAX    -1,X
                BNE     RDT1
                SETDP   $00
                PULS    DP
                BRA     CFDONES
RDT2            RTS

;* WRTRYF. THE WRITE TRY IS ON PAGE $14 (NO ROOM LEFT HERE).
WRTRYF          JSR     FARCALL
                FCB     PG_WR
                FDB     WRTRY
                RTS

                CFPRIM  S

P13END          EQU     *
                FILL    $00,$EA00-*

;*--------------------------------------------------------------------
;* PAGE $14. WRITE ONE TRY, CALLED FROM PAGE $13 (RWSEC THROUGH WRTRYF).

                FARPAG  PG_WR

;* WRTRY. WRITE THE SECTOR IN CFLBA0-2 FROM U, ONE TRY. C = 1 ON AN ERROR.
;* LOOP UNROLLED 4 TIMES WITH DP = $EE: 22 CYCLES A BYTE (31 BEFORE).
WRTRY           LDA     #CFCWRS
                BSR     CFCMDW
                BCS     WRT2
                LDA     #MODEWR
                STA     P8CTL
                PSHS    DP
                LDA     #$EE
                TFR     A,DP
                SETDP   $EE
                LDA     #ADDATA
                STA     P8C
                LDA     #ADDATA+IDEWR
                LDX     #256/4
WRT1            LDB     ,U+
                STB     P8A
                STA     P8C             ; WR ON
                LDB     #ADDATA
                STB     P8C             ; WR OFF, DATA HOLD
                LDB     ,U+
                STB     P8A
                STA     P8C
                LDB     #ADDATA
                STB     P8C
                LDB     ,U+
                STB     P8A
                STA     P8C
                LDB     #ADDATA
                STB     P8C
                LDB     ,U+
                STB     P8A
                STA     P8C
                LDB     #ADDATA
                STB     P8C
                LEAX    -1,X
                BNE     WRT1
                SETDP   $00
                PULS    DP
                BRA     CFDONEW
WRT2            RTS

                CFSECT  W
                CFPRIM  W

P14END          EQU     *
                FILL    $00,$EA00-*

;*--------------------------------------------------------------------
;* PAGES $15-$3F ARE FREE, FILLED WITH $00.

                FILL    $00,($40-$15)*512

                END
