; Commands, program upload and reset of GeneralSound, part of mp3.asm
; Works with the standard GeneralSound firmware 1.05: all GSCMD* are its commands
;
; 2025-09-28: original player, moved here from mp3.asm
; 2026-12-24: refactored in GP style by Claude Opus (Anthropic) in Claude Code

GSCMDSTARTPROGRAM = 0x13
GSCMDUPLOADPROGRAM = 0x14
GSCMDNOP = 0x1f ;0x1e does nothing either, but the driver for drive N: in the kernel replaces it
GSCMDLOADMODULE = 0x30
GSCMDPLAYMODULE = 0x31
GSCMDGETSONGPOSITION = 0x60
GSCMDGETCHANNELNOTES = 0x63 ;bit 7 = 0 if the note was written after the last reading, slides write it on every tick
GSCMDGETCHANNELVOLUMES = 0x64 ;0..64, bit 7 as above
GSCMDOPENSTREAM = 0xd1
GSCMDCLOSESTREAM = 0xd2
GSCMDWARMRESET = 0xf3
GSCMDCOLDRESET = 0xf4
GSCMDSTOPMUSICENGINE = 0xf5
GSRESETFRAMES = 50

gssendbyte
;a = byte
;keeps bc, de, hl
;if the card doesn't answer, the function that has set gsanswertimeout.callerstack ends with zf=1
	out (GSDAT),a
	push de
	ld de,0
.waitloop
	in a,(GSCOM)
	rlca
	jr nc,.taken
	dec de
	ld a,d
	or e
	jr nz,.waitloop
	jr gsanswertimeout
.taken
	pop de
	ret

gssendblock
;hl = data
;de = size
;spoils a
	ld a,(hl)
	inc hl
	call gssendbyte
	dec de
	ld a,d
	or e
	jr nz,gssendblock
	ret

gssendcommand
;a = command
;keeps bc, de, hl
	out (GSCOM),a
waitgscommand
	push de
	ld de,0
.waitloop
	in a,(GSCOM)
	rrca
	jr nc,.taken
	dec de
	ld a,d
	or e
	jr nz,.waitloop
	jr gsanswertimeout
.taken
	pop de
	ret

gsanswertimeout
;ends the function that has set .callerstack
;out: zf=1
.callerstack=$+1
	ld sp,0
	jp endsongandresetgs

endsongandresetgs
;out: zf=1
	ld a,(isdmaon)
	or a
	ld a,DMANOANSWERINSONG
	call nz,storedmafailure
	call resetgsandcheckanswer
	xor a
	ret

resetgsandcheckanswer
;switches DMA off, too
;out: zf=0 if there is a reply from GS, zf=1 otherwise
	call hardresetgs
	ld a,b
	ld (isgsanswering),a
	or a
	ret

querygs
;a = command
;out: a = answer, cf=1 if NeoGS doesn't answer
;spoils bc
	out (GSCOM),a
	ld bc,0
.waitcommand
	in a,(GSCOM)
	rrca
	jr nc,readgsbyte
	dec bc
	ld a,b
	or c
	jr nz,.waitcommand
	scf
	ret
readgsbyte
;out: a = byte from NeoGS, cf=1 if NeoGS doesn't answer
;spoils bc
	ld bc,0
.waitdata
	in a,(GSCOM)
	rlca
	jr c,.ready
	dec bc
	ld a,b
	or c
	jr nz,.waitdata
	scf
	ret
.ready
	GD
	or a
	ret

hardresetgs
;out: b!=0 if got reply from GS, b==0 otherwise
	ld a,C_GRST
	out (GSCTR),a
	YIELD
	YIELD
	YIELD
warmresetgs
	SC GSCMDWARMRESET
	ld b,GSRESETFRAMES
waitgscommandframes
	push bc
	YIELD
	pop bc
	dec b
	ret z
	in a,(GSCOM)
	rrca
	jr c,waitgscommandframes
	ret

uploadandstartprogram
;hl = program for the card
;de = its size
	push hl
	ld bc,GSDAT
	ld hl,GSPROGSTART
	out (c),e
	SC GSCMDUPLOADPROGRAM
	WC
	out (c),d
	WD
	out (c),l
	WD
	out (c),h
	WD
	pop hl
.uploadloop
	outi
	WD
	dec de
	ld a,d
	or e
	jr nz,.uploadloop
	ld hl,GSPROGSTART
	out (c),l
	SC GSCMDSTARTPROGRAM
	WC
	out (c),h
	WD
	YIELD
	YIELD
	YIELD
	ret
