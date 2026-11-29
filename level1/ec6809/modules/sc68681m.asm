;*-----------------------------------------------------------------------------
;*
;* sc68681m : Shared memory module
;*
;* Copies of the 68681 write-only registers shared by the port A and
;* port B instances of sc68681.
;*
;* 2026-May-04 by Ph.Roehr
;* 2026-Aug-06 IPCR dual-port registration
;* 2026-Nov-24 edition 3: hardware CTS, no IPCR registration any more
;* 2026-Nov-29 edition 4: ACR copy $00, baud rate set 1: IT.BAU 7 is 38400
;*                        (as DriveWire on the same port; set 2 gave 19200)
;*
;*-----------------------------------------------------------------------------

                    ifp1
                    use       defsfile
                    endc

                    nam       sc68681m
                    ttl       Shared data sc68681 driver instances

tylg                set       Data
atrv                set       ReEnt+rev
rev                 set       $00
edition             set       $04

                    mod       eom,name,tylg,atrv,start,size

name                fcs       /sc68681m/
                    fcb       edition

                    fill      $00,V.SCF-*

                    org       V.SCF
ARTINT              fcb       $00         ; IMR $05 register copy
ARTACR              fcb       $00         ; ACR $04 register copy ACR(7)=0: set 1
size                equ       *

start
                    emod
eom                 equ       *

                    end
