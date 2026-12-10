********************************************************************
* Clock2 - EC-6809 DS3231 RTC driver, I/O board EC6809-I2C_V6D
*
* The DS3231 is on the I2C bus made by software on the I/O board 6522. It
* is reached through the public entries of the NitrOS-9 part of the I/O
* board EPROM (level1/ec6809/ioeprom/io_eprom_cf.asm), page $10:
*   P_RTC_GET_TIME, P_RTC_SET_TIME (registers 0-6, one transfer), P_BCDHEX
* The RTC must run in 24-hour mode. Years are 2000-2099.
* If the RTC does not answer, the time is left as it is.
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/10
* Created. The seven registers are read or
* written in one I2C transfer: a shorter minute read at IRQ level, and all
* fields belong to the same second.

                    nam       Clock2
                    ttl       EC-6809 DS3231 RTC driver

                    ifp1
                    use       defsfile
                    endc

tylg                set       Sbrtn+Objct
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       1

RTC.Base            equ       $0000

                    mod       eom,name,tylg,atrv,JmpTable,RTC.Base

name                fcs       "Clock2"
                    fcb       edition

* Three Entry Points:
*   - Init
*   - GetTime
*   - SetTime
JmpTable
                    lbra      Init
                    bra       GetTime             RTC Get Time
                    nop

* SetTime. D.Year-D.Sec go to DS3231 registers 0-6, in BCD.
* Called by F$STime, in system state. IRQs stay masked so the minute
* GetTime cannot come in the middle.
SetTime             pshs      u,y,x,d,cc
                    orcc      #IntMasks
                    leas      -7,s                registers 0-6
                    leau      ,s
                    leay      WrTab,pcr
                    ldx       #D.Time
SetLoop             ldb       ,y+                 offset in D.Time, or $FF for day of week
                    bmi       SetDow
                    lda       b,x
                    tstb                          D.Year is years since 1900
                    bne       SetBCD
                    suba      #100
                    bhs       SetBCD
                    adda      #100                before 2000: keep the two digits
SetBCD              bsr       ToBCD
                    bra       SetPut
SetDow              lda       #1                  day of week, not kept by OS-9
SetPut              sta       ,u+
                    tst       -1,y                the year, offset 0, is the last one
                    bne       SetLoop
                    bsr       PageN
                    leax      ,s
                    jsr       P_RTC_SET_TIME
                    leas      7,s
                    puls      cc,d,x,y,u,pc

* DS3231 register order 0-6: offsets of sec, min, hour in D.Time, $FF for
* the day of week, then day, month, year. D.Year is offset 0 and the last.
WrTab               fcb       D.Sec-D.Time,D.Min-D.Time,D.Hour-D.Time,$FF
                    fcb       D.Day-D.Time,D.Month-D.Time,D.Year-D.Time

* ToBCD. A = 0-99 binary. A returns the BCD value. B destroyed.
ToBCD               clrb
TB1                 cmpa      #10
                    blo       TB2
                    suba      #10
                    addb      #$10
                    bra       TB1
TB2                 pshs      b
                    adda      ,s+
                    rts

* PageN - map the EPROM public entries.
PageN               lda       #NOSPAGE
                    sta       >IOPAGE
                    rts

* GetTime. Called from the clock tick, once a minute, at IRQ level.
* It runs only when no EPROM call is active (IODEP = IODEP0). Then the
* interrupted code is outside the EPROM or in a page $10 slot, and the page
* found in PAGEID is put back. When the RTC cannot be read, the minute is
* counted in software: this Level 1 clock advances minutes only through
* GetTime.
GetTime             pshs      u,y,x,d
                    ldd       >IODEP
                    cmpd      #IODEP0
                    bne       GetSoft             an EPROM call is active
                    lda       >PAGEID             page now mapped
                    pshs      a
                    bsr       PageN
                    bsr       ReadRTC
                    puls      a                   Z is kept
                    sta       >IOPAGE             back to the page found
                    beq       GetEx               RTC read
GetSoft             bsr       SoftMin
GetEx               puls      d,x,y,u,pc

* ReadRTC. EPROM page $10 must be mapped. D.Time changes only when the
* RTC answered. The copy runs with IRQs masked, so no tick sees half a time.
* Exit: Z = 1 when D.Time was set from the RTC. A, B, X, Y, U destroyed.
ReadRTC             leas      -13,s               0-6 registers, 7-12 in D.Time order
                    leax      ,s
                    jsr       P_RTC_GET_TIME      Z = 1 when it answered
                    bne       RdFail
                    leay      RdTab,pcr
                    leau      7,s
RdLoop              ldb       ,y+                 DS3231 register
                    lda       b,x
                    anda      ,y+                 drop the control bits
                    jsr       P_BCDHEX            A = binary, B and X kept
                    sta       ,u+
                    tstb                          register 0 is the last one
                    bne       RdLoop
                    lda       7,s
                    adda      #100                D.Year is years since 1900
                    sta       7,s
                    leau      7,s                 the six fields
                    ldx       #D.Time
                    ldb       #6
                    pshs      cc
                    orcc      #IntMasks
RdCopy              lda       ,u+
                    sta       ,x+
                    decb
                    bne       RdCopy
                    puls      cc
                    leas      13,s
                    orcc      #Zero               RTC read
                    rts
RdFail              leas      13,s                LEAS keeps Z = 0
                    rts

* Register and mask, in D.Time order: year, month, day, hour, min, sec.
RdTab               fcb       6,$FF,5,$1F,4,$3F,2,$3F,1,$7F,0,$7F

* Init. Called by the clock init inside the first F$STime, made by SysGo
* before the shell starts, after the default time was stored. No other
* EPROM call can be active then. Read the RTC so
* the time is right at once. The clock init has already set D.Sec = 59
* and D.Tick = 1 to force a GetTime on the next tick. When the RTC is
* read, D.Tick is set to a full second instead; when it is not, the
* default time and the forced GetTime are kept.
Init                pshs      u,y,x,d,cc
                    bsr       PageN               EPROM page $10
                    bsr       ReadRTC
                    bne       InitEx              no RTC, keep the default time
                    ifgt      Level-1
                    lda       #TkPerSec           Level 2 has no D.TSec
                    else
                    lda       >D.TSec             a full second before the next count
                    endc
                    sta       >D.Tick
InitEx              puls      cc,d,x,y,u,pc

* SoftMin. Advance D.Time by one minute, seconds = 0.
* Same code as clock2_soft. DP is 0 at IRQ level.
SoftMin             lda       <D.Min              grab current minute
                    inca                          minute+1
                    cmpa      #60                 End of hour?
                    blo       UpdMin              no, Set start of minute
                    ldd       <D.Day              get day, hour
                    incb                          hour+1
                    cmpb      #24                 End of Day?
                    blo       UpdHour             ..no
                    inca                          day+1
                    leax      <months-1,pcr       point to months table with offset-1: Jan = +1
                    ldb       <D.Month            this month
                    cmpa      b,x                 end of month?
                    bls       UpdDay              ..no, update the day
                    cmpb      #2                  yes, is it Feb?
                    bne       NoLeap              ..no, ok
                    ldb       <D.Year             else get year
                    andb      #$03                check for leap year: good until 2099
                    cmpd      #$1D00              29th on leap year?
                    beq       UpdDay              ..yes, skip it
NoLeap              ldd       <D.Year             else month+1
                    incb                          month+1
                    cmpb      #13                 end of year?
                    blo       UpdMonth            ..no
                    inca                          year+1
                    ldb       #$01                set month to jan
UpdMonth            std       <D.Year             save year, month
                    lda       #$01                day=1st
UpdDay              clrb                          hour=midnite
UpdHour             std       <D.Day              save day,hour
                    clra                          minute=00
UpdMin              clrb                          seconds=00
                    std       <D.Min              save min,secs
                    rts
months              fcb       31,28,31,30,31,30,31,31,30,31,30,31 Days in each month

                    emod
eom                 equ       *
                    end
