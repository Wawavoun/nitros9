********************************************************************
* rb1770desc - EC-6809 WD1770 floppy device descriptor (D0, D1)
*
* 3.5" 720 KB: 80 cylinders, 2 sides, MFM, 18 sectors of 256 bytes,
* step 6 ms. Build with -DDNum=0 or 1.
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/05  Philippe Roehr
* Created from rb1773desc for rb1770_ec6809.

                    nam       rb1770desc
                    ttl       EC-6809 WD1770 floppy device descriptor

                    ifp1
                    use       defsfile
                    endc

tylg                set       Devic+Objct
atrv                set       ReEnt+rev
rev                 set       $00

                    ifndef    DNum
DNum                set       0
                    endc
Type                set       TYP.CCF+TYP.3       3.5", CoCo/OS-9 format
                    ifndef    Density
Density             set       DNS.MFM
                    endc
Step                set       STP.6ms
                    ifndef    Cyls
Cyls                set       80
                    endc
                    ifndef    Sides
Sides               set       2
                    endc
                    ifndef    Verify
Verify              set       1                   1 = no write verify (0 = re-read each sector)
                    endc
                    ifndef    SectTrk
SectTrk             set       18
                    endc
                    ifndef    SectTrk0
SectTrk0            set       18
                    endc
                    ifndef    Interlv
Interlv             set       3
                    endc
                    ifndef    SAS
SAS                 set       8
                    endc

                    mod       eom,name,tylg,atrv,mgrnam,drvnam

                    fcb       DIR.!SHARE.!PEXEC.!PWRIT.!PREAD.!EXEC.!UPDAT. mode byte
                    fcb       HW.Page             extended controller address
                    fdb       $EC04               WD1770 (status port $EC08, latch $EC0C)
                    fcb       initsize-*-1        initalization table size
                    fcb       DT.RBF              device type:0=scf,1=rbf,2=pipe,3=scf
                    fcb       DNum                drive number
                    fcb       Step                step rate
                    fcb       Type                drive device type
                    fcb       Density             media density:0=single,1=double
                    fdb       Cyls                number of cylinders (tracks)
                    fcb       Sides               number of sides
                    fcb       Verify              verify disk writes:0=on
                    fdb       SectTrk             # of sectors per track
                    fdb       SectTrk0            # of sectors per track (track 0)
                    fcb       Interlv             sector interleave factor
                    fcb       SAS                 minimum size of sector allocation
initsize            equ       *

name                fcb       'D,'0+DNum+$80
mgrnam              fcs       /RBF/
drvnam              fcs       /rb1770_ec6809/

                    emod
eom                 equ       *
                    end
