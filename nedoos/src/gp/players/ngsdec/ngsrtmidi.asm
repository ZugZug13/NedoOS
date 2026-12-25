; NeoGS code for MIDI files: passes MIDI bytes on to the real-time MIDI mode of the codec (VS1003, VS1033, VS1053)
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; rtmidi.asm sends a table from patches.asm when this code has started, then the MIDI bytes. There are no commands, any command ends it.
; If the codec stops taking data, the queue fills up and the main CPU gets no answer for its next byte, it has the time limit.

	DEVICE ZXSPECTRUM128
	include "gsports.asm"
	include "gscodedefs.asm"
	include "vs10xx.asm"

;The VS1053 cuts notes if many of them arrive faster than on a MIDI cable, its data request doesn't prevent that
CABLETICKS = 12 ;320 microseconds per byte, the interrupts come at 37500 Hz

	org GSPROGSTART
begin   di
	ld sp,GSSTACKADDR
	ld hl,interrupthandler
	ld (GSINTERRUPTTABLEENTRYADDR),hl
	ld a,GSINTERRUPTTABLEENTRYADDR>>8
	ld i,a
	im 2
	xor a
	out (VOL1),a
	out (VOL2),a
	out (VOL3),a
	out (VOL4),a
	out (VOL5),a
	out (VOL6),a
	out (VOL7),a
	out (VOL8),a
;hw decoder reset, as in ngsstreamer.asm
	ld a,%10011100
	out (SCTRL),a
	ld d,C_10MHZ
	call ngssetfreq
	ld a,M_MPXRS
	out (SCTRL),a
	WDC
	ld a,M_MPXRS|M_SETNCLR
	out (SCTRL),a
	ld d,C_12MHZ
	call ngssetfreq
	ld l,SCI_STATUS
	call vsreadregister
	ld a,e
	and SS_VER_MASK
	ld (vsversion),a
	call vssoftreset
	ld b,0                                ;2 ms for the PLL of the codec
.pllloop
	WDC
	djnz .pllloop
;load the table
.blockloop
	call receiveword
	ld l,e                                ;register
	inc e
	jr z,.loaded                          ;the end mark
	call receiveword
	ld bc,de
.wordloop
	push bc
	call receiveword
	call vswriteregister
	pop bc
	dec bc
	ld a,b
	or c
	jr nz,.wordloop
	jr .blockloop
.loaded
	ld hl,midiqueue                       ;hl is queue read pointer
	ld de,hl                              ;de is queue write pointer
	ld c,1                                ;c is ticks until the next byte
	ei
mainloop
	in a,(ZXSTAT)
	rrca
	jr c,reset
	rlca
	rlca
	jr nc,mainloop
	ld a,e
	inc a
	cp l
	jr z,mainloop                         ;the queue is full, the main CPU has to wait
	in a,(ZXDATRD)
	ld (de),a
	inc e
	jr mainloop

reset
;the codec stays in reset, this ends its MIDI mode
	di
	ld a,M_MPXRS
	out (SCTRL),a
	ld d,C_20MHZ
	call ngssetfreq
	jp 0

interrupthandler
	push af
	dec c
	jr nz,.done
	inc c                                 ;try again after the next tick if nothing can be sent
	ld a,l
	cp e
	jr z,.done
	in a,(SSTAT)
	rrca
	jr nc,.done
	ld c,CABLETICKS
	xor a                                 ;every MIDI byte has a 0 before it
	out (MD_SEND),a
	WDC
	ld a,(hl)
	inc l
	out (MD_SEND),a
.done
	pop af
	ei
	ret

receiveword
;out: de = word
	call .receivebyte
	ld e,d
.receivebyte
	in a,(ZXSTAT)
	rlca
	jr nc,.receivebyte
	in a,(ZXDATRD)
	ld d,a
	ret

	include "vscontrol.asm"

noper
	ds 18,0
	ret
end
midiqueue = (end+255)&0xff00                  ;256 bytes, the pointers wrap in their low bytes
	assert midiqueue+256 <= GSSTACKADDR-256
	assert ({b FWPROCESS} == 0) || ({b FWBUSY} != 0) ;see gscodedefs.asm
	savebin "ngsrtmidi.bin",begin,end-begin
