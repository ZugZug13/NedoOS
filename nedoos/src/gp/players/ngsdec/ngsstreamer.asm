; NeoGS code for mp3, ogg and aac files: passes the data on to the codec, it comes through the ports or by DMA
; LLM-generated code: the DMA mode written by Claude Opus (Anthropic) in Claude Code

	DEVICE ZXSPECTRUM128
	include "gsports.asm"
	include "gscodedefs.asm"
	include "vs10xx.asm"

	MACRO ATOZX
	out (ZXDATWR),a
	in a,(ZXSTAT)
	rlca
	jr c,$-3
	ENDM

	MACRO CALCFREEBUFFERSPACE
	ld a,h
	sub d
	and 0x7f
	ENDM

	MACRO LOAD256 IENABLED
.loadloop
	in a,(ZXSTAT)                         ;check if data or command is pending
	and M_CBIT|M_DBIT
	jr z,.loadloop
	rlca
	jr c,.loaddata
;got command
	IF IENABLED
	di
	ENDIF
	call processcommand
	IF IENABLED
	ei
	ENDIF
	inc e                                 ;a command between two blocks ends the macro, it may have moved the write pointer
	dec e
	jr nz,.loadloop
	jr .done
.loaddata
	in a,(ZXDATRD)
	ld (de),a
	inc e
	jr nz,.loadloop
	inc d
.done
	ENDM

RINGBUFFERPAGE = 2 ;32 KB page
DMATIMEOUT = 20000000/25/48 ;40 ms in passes of receivedma.waitloop

	org GSPROGSTART
begin   di
	ld sp,GSSTACKADDR
	call checkifngs
;uploading is done via interrupt handler
	ld hl,interrupthandler
	ld (GSINTERRUPTTABLEENTRYADDR),hl
	ld a,GSINTERRUPTTABLEENTRYADDR>>8
	ld i,a
	im 2
	call mutemod
	ld a,%10011100
	out (SCTRL),a
;set ngs to 10mhz
	ld d,C_10MHZ
	call ngssetfreq
;hw decoder reset
	ld a,M_MPXRS
	out (SCTRL),a
	WDC
;clear reset signal
	ld a,M_MPXRS|M_SETNCLR
	out (SCTRL),a
;go to 12mhz
	ld d,C_12MHZ
	call ngssetfreq
;write to a register after reset
	ld l,SCI_VOL
	ld de,SV_SILENCE
	call vswriteregister
;read chip id
	ld l,SCI_STATUS
	call vsreadregister
	ld a,e
	and SS_VER_MASK
	ld (vsversion),a
;set an arbitrary writable page for the ring buffer in 0x8000...0xffff
	ld a,RINGBUFFERPAGE
	out (MPAG),a
startnewstream
	call vssoftreset                      ;reset decoder setting SDI to compatibility mode
;start preloading
	ld a,255
	ld (streaminfobyte),a
	ld h,0x70
	ld de,0x8000                          ;de is ring buffer write pointer
preloadloop
	LOAD256 0
	ld a,d
	cp 0xdf
	jr c,preloadloop
;start uploading
	ld hl,0x8000                          ;hl is ring buffer read pointer
	ei
mainloop
	in a,(ZXSTAT)                         ;check if a command is pending
	rrca
	jr nc,.checkifcandownload
;handle command
	di
	call processcommand
	ei
	jr mainloop
.checkifcandownload
	CALCFREEBUFFERSPACE
	cp 3
	jr c,mainloop                         ;keep read and write addresses of the ring buffer at least 256 bytes apart
	LOAD256 1
	set 7,d
	jr mainloop

interrupthandler
	push af
	push bc
	ld a,d
	sub h
	and 0x7f
	cp 3
	jr c,.skipupload                      ;keep read and write addresses of the ring buffer at least 256 bytes apart
	in a,(SSTAT)
	rrca 
	jr nc,.skipupload                     ;update stream info if data is not requested
	ld b,32                               ;upload 32 bytes
.uploadloop
	ld a,(hl)
	out (MD_SEND),a
	inc hl
	djnz .uploadloop
	bit 7,h                               ;check if the address wrapped to 0x0000
	call z,updatestreaminfo
;blink LED
;	ld a,h
;	rlca
;	rlca
;	out (LEDCTR),a
.skipupload
	pop bc
	pop af
	ei
	ret

updatestreaminfo
	push hl
	push de
	ld l,SCI_HDAT1
	call vsreadregister
	push de
	ld l,SCI_HDAT0
	call vsreadregister
	pop bc
	ld a,b
	cp 255
	jr nz,.notmpeg
	ld a,d
	rrca
	rrca
	rrca
	rrca
	and %00001111
	ld b,a
	ld a,c
	rlca
	rlca
	rlca
	and %11110000
	or b
	add mp3bitratestringlookup%256
	ld l,a
	adc mp3bitratestringlookup/256
	sub l
	ld h,a
	ld a,e
	rrca
	and %01100000
	or (hl)
.setstreaminfo
	ld (streaminfobyte),a
	pop de
	pop hl
	set 7,h                               ;wrap the address to 0x8000
	ret
.notmpeg
	cp 'A'
	jr nz,.notaac
	ld a,c
	cp 'T'
	jr z,$+6
	cp 'D'
	jr nz,.unsupportedstream
	xor a
.getbitratestringindex
	ld hl,0x0380
	add hl,de
	rr h
	srl h
	ld l,h
	ld h,0
	ld de,bitratestringlookup
	add hl,de
	or (hl)
	jr .setstreaminfo
.notaac
	cp 'O'
	jr nz,.unsupportedstream
	ld a,c
	cp 'g'
	ld a,%01000000
	jr z,.getbitratestringindex
.unsupportedstream
	ld a,255
	jr .setstreaminfo

mp3bitratestringlookup
;lookup_index = (id<<6) | (layer<<4) | bitrate_index
	db 152,152,152,152,152,152,152,152,152,152,152,152,152,152,152,152
	db 152,128,129,130,131,132,133,134,135,136,137,138,139,140,141,152
	db 152,128,129,130,131,132,133,134,135,136,137,138,139,140,141,152
	db 152,131,133,134,135,136,137,138,139,140,141,142,143,144,145,152
	db 152,152,152,152,152,152,152,152,152,152,152,152,152,152,152,152
	db 152,128,129,130,131,132,133,134,135,136,137,138,139,140,141,152
	db 152,128,129,130,131,132,133,134,135,136,137,138,139,140,141,152
	db 152,131,133,134,135,136,137,138,139,140,141,142,143,144,145,152
	db 152,152,152,152,152,152,152,152,152,152,152,152,152,152,152,152
	db 152,128,129,130,131,132,133,134,135,136,137,138,139,140,141,152
	db 152,128,129,130,131,132,133,134,135,136,137,138,139,140,141,152
	db 152,131,133,134,135,136,137,138,139,140,141,142,143,144,145,152
	db 152,152,152,152,152,152,152,152,152,152,152,152,152,152,152,152
	db 152,131,132,133,134,135,136,137,138,139,141,143,144,145,147,152
	db 152,131,133,134,135,136,137,138,139,141,143,144,145,147,149,152
	db 152,131,135,137,139,141,143,144,145,146,147,148,149,150,151,152

bitratestringlookup
;lookup_index = (HDAT0*8/1024 + 7)/8
	db 0,0,1,2,3,4,5,6
	db 7,8,8,9,9,10,10,11
	db 11,12,12,13,13,14,14,15
	db 15,16,16,16,16,17,17,17
	db 17,18,18,18,18,19,19,19
	db 19,20,20,20,20,21,21,21
	db 21,22,22,22,22,23,23,23
	db 23,23,23,23,23,23,23,23
	db 23

	include "vscontrol.asm"

checkifngs
	in a,(GSCFG0)
	cp 255
	ret nz
.msgloop
	in a,(ZXSTAT)
	rrca
	call c,processcommand
	jr .msgloop

mutemod
	xor a
	out (VOL1),a
	out (VOL2),a
	out (VOL3),a
	out (VOL4),a
	out (VOL5),a
	out (VOL6),a
	out (VOL7),a
	out (VOL8),a
	ret

processcommand
	in a,(ZXCMD)
	cp CMDDMAON
	jp z,receivedma
	jr nc,.cmdreset                       ;received an invalid command, so the player crashed?
	add a,a
	ld (.commandtable),a
	out (CLRCBIT),a
.commandtable=$+1
	jr $
	jr .cmdreset
	jr .cmdgetfreebufferspace
	jr .cmdgetchipid
	jr .cmdrestartstream
	jr .cmdvolumeup
	jr .cmdvolumedown
	jr .cmdgetstreaminfo
	jr .cmdgetdmahash
	ret                                   ;CMDDMAOFF after a timeout in receivedma, DMA is already off
.cmdreset
	ld a,(vsversion)
	inc a
	jp z,0
	call vssoftreset
	ld d,C_20MHZ
	call ngssetfreq
	jp 0
.cmdgetfreebufferspace
	CALCFREEBUFFERSPACE
	ATOZX
	ret
.cmdgetchipid
	ld a,(vsversion)
	ATOZX
	ret
.cmdgetdmahash
	ld de,0x8000
	DATAHASH DMATESTSIZE
	ld a,l
	ATOZX
	ld a,h
	ATOZX
.cmdrestartstream
	ld sp,GSSTACKADDR
	jp startnewstream
.cmdvolumeup
	ld a,(volumevalue)
	or a
	ret z
	dec a
.setvolume
	push hl
	push de
	push bc
	ld e,a
	ld d,a
	ld (volumevalue),de
	ld l,SCI_VOL
	call vswriteregister
	pop bc
	pop de
	pop hl
	ret
.cmdvolumedown
	ld a,(volumevalue)
	cp SV_SILENCE>>8
	ret nc
	inc a
	jr .setvolume
.cmdgetstreaminfo
streaminfobyte=$+1
	ld a,255
	ATOZX
	ret

receivedma
;the main CPU writes DMABURSTSIZE bytes straight to the write pointer of the ring buffer. Interrupts are off, the codec
;plays from its own buffer meanwhile
;NeoGS mustn't be slower than the main CPU here. Everything else runs at 12mhz: the codec gets its data at a quarter of
;this clock, at most 3.5mhz are allowed until it doubles its own clock, and that starts with the first mp3 frame
	push de
	ld d,C_20MHZ
	call ngssetfreq
	pop de
	ld a,1                                ;DMA module for the main CPU
	out (DMA_MOD),a
	ld a,RINGBUFFERPAGE/2
	out (DMA_HAD),a
	ld a,d
	and 0x7f
	assert RINGBUFFERPAGE%2 == 0
	out (DMA_MAD),a
	xor a
	out (DMA_LAD),a
	ld a,0x80
	out (DMA_CST),a
	out (CLRCBIT),a                       ;now the main CPU may send
	ld bc,DMATIMEOUT
.waitloop
	in a,(ZXSTAT)
	rrca
	jr c,.stop
	dec bc                                ;if the main CPU crashed, it can't be reset while DMA is on
	ld a,b
	or c
	jr nz,.waitloop
.stop
	xor a
	out (DMA_CST),a
	in a,(ZXCMD)
	cp CMDDMAOFF
	jr nz,.notconfirmed
	out (CLRCBIT),a                       ;answer at once, the main CPU waits with its interrupts off
.notconfirmed
	push de
	ld d,C_12MHZ
	call ngssetfreq
	pop de
	inc d
	inc d
	assert DMABURSTSIZE == 2*256
	set 7,d
	ret

noper
	ds 18,0
	ret
end
	assert end <= GSSTACKADDR-256
	assert ({b FWPROCESS} == 0) || ({b FWBUSY} != 0) ;see gscodedefs.asm
	savebin "ngsstreamer.bin",begin,end-begin
