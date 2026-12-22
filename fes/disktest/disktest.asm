; SPDX-License-Identifier: GPL-2.0-or-later
;
; Bootable SV-801 disk test for the SVI-328. mkdisk.py builds the .dsk from it.
;
; It checks every 256-byte sector on tracks 1-38 against a known pattern,
; checks what the last run wrote on track 39, writes that track again with a
; run number one higher, and reads it back. Green is a pass, red a failure.
; Then it shows the keyboard matrix live.
;
; The BASIC ROM reads the first 128-byte sector to C100h and jumps there (as
; z88dk's lib/target/svi/classic/bootstrap.asm relies on). Track 0 is FM,
; 18 x 128 bytes; the test sits in its other 17 sectors.

FDCCMD  equ 30h
FDCTRK  equ 31h
FDCSEC  equ 32h
FDCDAT  equ 33h
FDCIRQ  equ 34h                 ; R: bit 7 INTRQ, bit 6 DRQ. W: drive, motor
FDCDEN  equ 38h                 ; bit 0 FM, bit 1 side

VDPDAT  equ 80h
VDPREG  equ 81h
PPICR   equ 98h                 ; PPI reads: 98h A, 99h B, 9Ah C
PPICW   equ 96h                 ; PPI port C write: bits 0-3 keyboard row

PROG    equ 9000h
BUF     equ 0A000h
STACK   equ 0D000h

SECTORS equ 17
WTRACK  equ 39

        org 0C100h
boot:   di
        ld sp, STACK
        ld hl, PROG
        ld d, 2                 ; sector
bnext:  ld a, d
        out (FDCSEC), a
        ld a, 80h
        out (FDCCMD), a
        ld c, FDCDAT
        ld b, 20
bwait:  djnz bwait
bpoll:  in a, (FDCIRQ)
        add a, a
        jr c, bdone
        jp p, bpoll
        ini
        jr bpoll
bdone:  in a, (FDCCMD)
        and 1Ch
        jr nz, bfail
        inc d
        ld a, d
        cp 19
        jr c, bnext
        jp PROG
bfail:  ld a, 0F8h              ; red screen: the test itself didn't load
        out (VDPREG), a
        ld a, 87h
        out (VDPREG), a
        jr $
bootend:
        ds 128 - (bootend - boot)

        org PROG
start:  call vinit
        ld hl, 0
        ld (bad), hl
        ld (total), hl
        ld hl, tscreen
        call puts

        xor a
        out (FDCDEN), a         ; MFM, side 0

; tracks 1-38: the pattern mkdisk.py wrote, run number 0
        ld a, 1
        ld (track), a
rtrack: ld a, (track)
        call seek
        ld de, 3*40+14
        call at
        ld a, (track)
        call hex
        xor a
        ld (run), a
        call chktrk
        ld de, 3*40+22
        call shobad
        ld a, (track)
        inc a
        ld (track), a
        cp WTRACK
        jr c, rtrack
        call tally

; track 39: what the last run left there
        call seek39
        ld a, 1
        call rdsec
        ld a, (BUF+4)
        ld (run), a
        call chktrk
        ld de, 5*40+22
        call shobad
        call tally

; write it again with the next run number
        ld a, (run)
        inc a
        ld (run), a
        ld de, 9*40+14
        call at
        ld a, (run)
        call hex
        ld a, 1
wnext:  ld (sector), a
        call mkpat
        call wrsec
        ld a, (sector)
        inc a
        cp SECTORS+1
        jr c, wnext
; go away and come back, so the reads can't come from the sector buffer
        ld a, 1
        ld (track), a
        call seek
        ld a, 1
        call rdsec
        call seek39
        call chktrk
        ld de, 7*40+22
        call shobad
        call tally

        ld hl, (total)
        ld a, h
        or l
        ld hl, tpass
        ld b, 12h               ; black on green
        jr z, result
        ld hl, tfail
        ld b, 0F8h              ; white on red
result: ld a, b
        out (VDPREG), a
        ld a, 87h
        out (VDPREG), a
        call puts

; keyboard matrix, rows 0-10
keys:   ld de, 15*40+2
        call at
        ld b, 0
krow:   in a, (PPICR+2)
        and 0F0h
        or b
        out (PPICW), a
        push bc
        ld b, 10
kwait:  djnz kwait
        in a, (PPICR+1)
        call hex
        ld a, ' '
        call putc
        pop bc
        inc b
        ld a, b
        cp 11
        jr c, krow
        jr keys

; ---- pattern --------------------------------------------------------------
; Sector = "SV", track, sector, run, then x = 5x + 1 from track*8+sector+run
mkpat:  ld hl, BUF+100h
        ld (hl), 'S'
        inc l
        ld (hl), 'V'
        inc l
        ld a, (track)
        ld (hl), a
        inc l
        add a, a
        add a, a
        add a, a
        ld c, a
        ld a, (sector)
        ld (hl), a
        inc l
        add a, c
        ld c, a
        ld a, (run)
        ld (hl), a
        inc l
        add a, c
        ld c, a
mploop: ld a, c
        add a, a
        add a, a
        add a, c
        inc a
        ld c, a
        ld (hl), a
        inc l
        jr nz, mploop
        ret

; read and compare a track's 17 sectors; adds bad ones to (bad)
chktrk: ld a, 1
ctnext: ld (sector), a
        call mkpat
        ld a, (sector)
        call rdsec
        jr nz, ctbad
        ld hl, BUF
        ld de, BUF+100h
ctcmp:  ld a, (de)
        cp (hl)
        jr nz, ctbad
        inc e
        inc l
        jr nz, ctcmp
        jr ctok
ctbad:  ld hl, (bad)
        inc hl
        ld (bad), hl
ctok:   ld a, (sector)
        inc a
        cp SECTORS+1
        jr c, ctnext
        ret

tally:  ld hl, (bad)
        ld de, (total)
        add hl, de
        ld (total), hl
        ld hl, 0
        ld (bad), hl
        ret

shobad: call at
        ld a, (bad+1)
        call hex
        ld a, (bad)
        jp hex

; ---- FD1793 ---------------------------------------------------------------
seek39: ld a, WTRACK
        ld (track), a
seek:   out (FDCDAT), a
        ld a, 13h               ; seek, slowest step
        out (FDCCMD), a
        call short
skwait: in a, (FDCCMD)
        rra
        jr c, skwait
        ret

short:  ld b, 40
        djnz $
        ret

; A = sector, to BUF. NZ on error.
rdsec:  out (FDCSEC), a
        ld hl, BUF
        ld a, 80h
        out (FDCCMD), a
        ld c, FDCDAT
        call first
        jr nz, giveup
rdloop: in a, (FDCIRQ)
        add a, a
        jr c, rddone
        jp p, rdloop
        ini
        jr rdloop
rddone: in a, (FDCCMD)
        and 9Ch
        ret

; (sector) from BUF+100h. A bad write shows when it is read back.
wrsec:  ld a, (sector)
        out (FDCSEC), a
        ld hl, BUF+100h
        ld a, 0A0h
        out (FDCCMD), a
        ld c, FDCDAT
        call first
        jr nz, giveup
wrloop: in a, (FDCIRQ)
        add a, a
        jr c, rddone
        jp p, wrloop
        outi
        jr wrloop

; wait for the first DRQ or INTRQ, about a second at most. NZ if neither came.
first:  call short
        ld de, 0
fwait:  in a, (FDCIRQ)
        and 0C0h
        jr nz, fgot
        call fpause
        dec de
        ld a, d
        or e
        jr nz, fwait
        inc a
        ret
fgot:   xor a
        ret
fpause: ret

giveup: ld a, 0D0h              ; force interrupt
        out (FDCCMD), a
        call short
        or 1
        ret

; ---- screen: 40 x 24 text, names at 0000h, patterns at 0800h ---------------
vinit:  in a, (VDPREG+4)        ; reset the address latch, drop its interrupt
        ld hl, vregs
        ld bc, 0880h
viloop: ld a, (hl)
        out (VDPREG), a
        inc hl
        ld a, c
        out (VDPREG), a
        inc c
        djnz viloop
        ld de, 0
        call at
        ld bc, 1000h
viclr:  xor a
        out (VDPDAT), a
        dec bc
        ld a, b
        or c
        jr nz, viclr
        ld de, 0800h + ' '*8
        call at
        ld hl, font
        ld bc, fontend - font
vifont: ld a, (hl)
        out (VDPDAT), a
        inc hl
        dec bc
        ld a, b
        or c
        jr nz, vifont
        ret

vregs:  db 0, 0D0h, 0, 0, 1, 0, 0, 0F4h

at:     ld a, e                 ; DE = VRAM address to write
        out (VDPREG), a
        ld a, d
        or 40h
        out (VDPREG), a
        ret

putc:   out (VDPDAT), a
        ret

hex:    push af
        rrca
        rrca
        rrca
        rrca
        call hexd
        pop af
hexd:   and 0Fh
        cp 10
        jr c, hexn
        add a, 'A'-'0'-10
hexn:   add a, '0'
        jr putc

; lines of: address word, text, 0. FFFFh ends.
puts:   ld e, (hl)
        inc hl
        ld d, (hl)
        inc hl
        ld a, d
        and e
        inc a
        ret z
        call at
ptnext: ld a, (hl)
        inc hl
        or a
        jr z, puts
        call putc
        jr ptnext

tscreen:
        dw 1*40+2
        db "FES SVI-328 DISK TEST", 0
        dw 3*40+2
        db "READ  TRACK     BAD", 0
        dw 5*40+2
        db "LAST RUN        BAD", 0
        dw 7*40+2
        db "WRITE           BAD", 0
        dw 9*40+2
        db "RUN NUMBER", 0
        dw 13*40+2
        db "KEYBOARD ROWS 0 TO A", 0
        dw 0FFFFh
tpass:  dw 11*40+2
        db "PASS", 0
        dw 0FFFFh
tfail:  dw 11*40+2
        db "FAIL", 0
        dw 0FFFFh

font:   incbin "font.bin"       ; characters 20h-5Fh, from mkdisk.py
fontend:

bad     equ BUF+200h
total   equ BUF+202h
track   equ BUF+204h
sector  equ BUF+205h
run     equ BUF+206h
