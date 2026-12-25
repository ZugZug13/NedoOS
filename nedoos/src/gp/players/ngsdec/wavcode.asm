; General Sound and NeoGS code for WAV files: 8-bit samples from a 32 KB ring buffer to the DAC, resampled to the 37500 Hz of the interrupts
; with linear interpolation in 4 steps
; On NeoGS the data can also come by DMA, then 16-bit samples are played with about 14 bits
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; Written for the 12 MHz of the original General Sound, 320 clocks per interrupt. NeoGS runs at 24 MHz, its turbo mode: its CPU is made
; for 20 MHz, but receiving the data is what limits the sample rate.
; The main CPU sends two bytes at a time: the first one to the data port, the second one to the command port. A command without a data
; byte is a real command, see WAVCMD*. Every unknown one returns to the firmware, which finds it still pending and executes it.
;
; Some cards don't keep an interrupt until it is taken, it is over after about 30 clocks: no di while the music is playing

	DEVICE ZXSPECTRUM128
	include "gsports.asm"
	include "gscodedefs.asm"

RINGBUFFERPAGE = 2 ;32 KB page
DACTABLE = 0x6000 ;the hardware sends every byte read from here to the DAC, bits 8 and 9 of the address are the channel
LEFTCHANNEL = DACTABLE/256
RIGHTCHANNEL = DACTABLE/256+2
DACCENTER = 0x80
FADESTEPDELAY = 80 ;110 microseconds per step at 12 MHz, at most 128 steps
NGSDACDELAY = 8 ;nops
LOWVOLUME = 1 ;the channels with the high bytes have volume 63, so 1/64 of a low byte is the right part of it
DMATIMEOUT = 24000000/25/48 ;40 ms in passes of receivedma.waitloop, longer because of the interrupts
HANDLERSTACKADDR = GSSTACKADDR-2 ;of the interrupt handlers, the main program has nothing on the stack while they are on

	org WAVPROGSTART
begin	jp start
params	WAVPARAMS

	macro PLAYSAMPLES
;hl' = current frame in the ring buffer, ix = fraction of its position
;de', bc' = addresses of the next samples in DACTABLE
	ex af,af'
	exx
	ld a,(de)                             ;left, the DAC gets it here, always after the same time
	ld a,(bc)                             ;right
	endm

	macro INTERRUPTEND
	ld d,LEFTCHANNEL
	exx
	ex af,af'
	ei
	ret
	endm

	macro AVERAGE current
;a = next sample, out: a = (current+next)/2, cf = the lost bit
	add a,current
	rra
	endm

	macro AVERAGE3TO1 near
;a = the average and cf from AVERAGE, out: a = (average+near)/2
	adc a,near
	rra
	endm

;NeoGS reads the right channel for its DAC twice, right after the interrupt and 53 clocks of 24 MHz later. The new sample must not come
;in between, or the DAC gets a mix of both. The left channel follows 320 clocks after the interrupt. So NeoGS starts at these nops
	ds NGSDACDELAY
stereohandler
	PLAYSAMPLES
.step=$+1
	ld de,0
	add ix,de
	ld a,l
	jr c,.longstep
.shortstepsize=$+1
	add a,0
	ld l,a
	jr c,.nextpage
.loadframe
	ld e,(hl)
	inc l
	ld c,(hl)
	ld a,ixh
	add a,a
	jr c,.secondhalf
	jp m,.quarter
;0/4
	dec l
	INTERRUPTEND
.longstep
.longstepsize=$+1
	add a,0
	ld l,a
	jp nc,.loadframe
.nextpage
	inc h
	set 7,h                               ;wrap the address to 0x8000
	ld a,h
	ld (readpage),a
.writepage=$+1
	cp 0x80
	jp nz,.loadframe
	jp bufferempty
.quarter
	inc l
	jr z,.nextframeinnextpage
	ld a,(hl)
	AVERAGE e
	AVERAGE3TO1 e
	ld e,a
	inc l
	ld a,(hl)
	AVERAGE c
	AVERAGE3TO1 c
	ld c,a
	dec l
	dec l
	dec l
	INTERRUPTEND
.secondhalf
	jp m,.threequarters
	inc l
	jr z,.nextframeinnextpage
	ld a,(hl)
	AVERAGE e
	ld e,a
	inc l
	ld a,(hl)
	AVERAGE c
	ld c,a
	dec l
	dec l
	dec l
	INTERRUPTEND
.threequarters
	inc l
	jr z,.nextframeinnextpage
	ld a,(hl)
	AVERAGE e
	AVERAGE3TO1 (hl)
	ld e,a
	inc l
	ld a,(hl)
	AVERAGE c
	AVERAGE3TO1 (hl)
	ld c,a
	dec l
	dec l
	dec l
	INTERRUPTEND
.nextframeinnextpage
;not enough time for all steps, it is always 2/4 here. If the next page hasn't been received yet, it is 0/4
	inc h
	set 7,h
	ld a,(.writepage)
	cp h
	jr z,.restoreaddress
	ld a,(hl)
	AVERAGE e
	ld e,a
	inc l
	ld a,(hl)
	AVERAGE c
	ld c,a
.restoreaddress
	ld l,254
	dec h
	set 7,h
	INTERRUPTEND

	ds NGSDACDELAY
monohandler
	PLAYSAMPLES
.step=$+1
	ld de,0
	add ix,de
	ld a,l
	jr c,.longstep
.shortstepsize=$+1
	add a,0
	ld l,a
	jr c,.nextpage
.loadframe
	ld e,(hl)
	ld a,ixh
	add a,a
	jr c,.secondhalf
	jp m,.quarter
;0/4
	ld c,e
	INTERRUPTEND
.longstep
.longstepsize=$+1
	add a,0
	ld l,a
	jp nc,.loadframe
.nextpage
	inc h
	set 7,h                               ;wrap the address to 0x8000
	ld a,h
	ld (readpage),a
.writepage=$+1
	cp 0x80
	jp nz,.loadframe
	jp bufferempty
.quarter
	inc l
	jr z,.nextframeinnextpage
	ld a,(hl)
	AVERAGE e
	AVERAGE3TO1 e
	ld e,a
	ld c,a
	dec l
	INTERRUPTEND
.secondhalf
	jp m,.threequarters
	inc l
	jr z,.nextframeinnextpage
	ld a,(hl)
	AVERAGE e
	ld e,a
	ld c,a
	dec l
	INTERRUPTEND
.threequarters
	inc l
	jr z,.nextframeinnextpage
	ld a,(hl)
	AVERAGE e
	AVERAGE3TO1 (hl)
	ld e,a
	ld c,a
	dec l
	INTERRUPTEND
.nextframeinnextpage
	inc h
	set 7,h
	ld a,(.writepage)
	cp h
	jr z,.restoreaddress
	ld a,(hl)
	AVERAGE e
	ld e,a
.restoreaddress
	ld c,e
	dec l
	dec h
	set 7,h
	INTERRUPTEND

bufferempty
;the DAC keeps the last samples until there is data. Loads them again for fadeout
	ld (.nextframe),hl
	ld de,waithandler
	ld (GSINTERRUPTTABLEENTRYADDR),de
	dec h
	set 7,h
	ld l,254
	ld e,(hl)
	inc l
	ld c,(hl)
.nextframe=$+1
	ld hl,0
	INTERRUPTEND

waithandler
	ex af,af'
	exx
	ld a,(stereohandler.writepage)
	cp h
	jr z,.nodata
	push hl
.playhandler=$+1
	ld hl,stereohandler                   ;or monohandler, NGSDACDELAY before it if NeoGS
	ld (GSINTERRUPTTABLEENTRYADDR),hl
	pop hl
.loadframe=$+1
	jp stereohandler.loadframe            ;or monohandler.loadframe
.nodata
	exx
	ex af,af'
	ei
	ret

	macro HALFSUM
;de = near sample, hl = other sample, out: hl = (near+other)/2, de = near/2
	sra d
	rr e
	sra h
	rr l
	add hl,de
	endm

	macro HALFSUM3TO1
;hl = the result of HALFSUM, de = near/2, out: hl = (average+near)/2
	sra h
	rr l
	add hl,de
	endm

	macro PLAYSAMPLE16 channel
;hl = sample
;The FPGA reads the left channels twice from 320 clocks after the interrupt on, the right ones from 0 to 90 clocks after it. So the left
;sample has to be ready in time, the right one must not be too early
	ld d,channel
	ld e,h
	ld a,(de)
	inc d
	ld e,l
	ld a,(de)
	endm

	macro SKIPLASTFRAME framesize,skipaddr
;the next frame can be in a page that hasn't been received yet or behind the end of the ring buffer
	ld a,l
	cp 256-framesize
	jr nz,.hasnextframe
	ld a,(nextframe16.writepage)
	dec a
	cp h
	jp z,skipaddr
	ld a,h
	inc a
	jp z,skipaddr
.hasnextframe
	endm

	macro NEXTFRAME16 bytesread
;sp = hl'+bytesread
	ld hl,-bytesread
	add hl,sp
	ld sp,HANDLERSTACKADDR
	jp nextframe16
	endm

stereo16handler
;hl' = current frame in the ring buffer, ix = fraction of its position. The stack pointer reads the samples, that is the fastest way
	ex af,af'
	exx
.play
	ld a,ixh
	add a,a
	jr c,.secondhalf
	jp m,.quarter
.noaverage
	ld sp,hl
	pop hl
	PLAYSAMPLE16 LEFTCHANNEL
	pop hl
	PLAYSAMPLE16 RIGHTCHANNEL
	NEXTFRAME16 4
.quarter
	SKIPLASTFRAME 4,stereo16handler.noaverage
	ld sp,hl
	pop de
	pop bc
	pop hl
	HALFSUM
	HALFSUM3TO1
	PLAYSAMPLE16 LEFTCHANNEL
	pop hl
	ld d,b
	ld e,c
	HALFSUM
	HALFSUM3TO1
	PLAYSAMPLE16 RIGHTCHANNEL
	NEXTFRAME16 8
.secondhalf
	jp m,.threequarters
	SKIPLASTFRAME 4,stereo16handler.noaverage
	ld sp,hl
	pop de
	pop bc
	pop hl
	HALFSUM
	PLAYSAMPLE16 LEFTCHANNEL
	pop hl
	ld d,b
	ld e,c
	HALFSUM
	PLAYSAMPLE16 RIGHTCHANNEL
	NEXTFRAME16 8
.threequarters
	SKIPLASTFRAME 4,stereo16handler.noaverage
	ld sp,hl
	pop hl
	pop bc
	pop de
	HALFSUM
	HALFSUM3TO1
	PLAYSAMPLE16 LEFTCHANNEL
	pop de
	ld h,b
	ld l,c
	HALFSUM
	HALFSUM3TO1
	PLAYSAMPLE16 RIGHTCHANNEL
	NEXTFRAME16 8

mono16handler
	ex af,af'
	exx
.play
	ld a,ixh
	add a,a
	jr c,.secondhalf
	jp m,.quarter
.noaverage
	ld sp,hl
	pop hl
	PLAYSAMPLE16 LEFTCHANNEL
	PLAYSAMPLE16 RIGHTCHANNEL
	NEXTFRAME16 2
.quarter
	SKIPLASTFRAME 2,mono16handler.noaverage
	ld sp,hl
	pop de
	pop hl
	HALFSUM
	HALFSUM3TO1
	jr .playaverage
.secondhalf
	jp m,.threequarters
	SKIPLASTFRAME 2,mono16handler.noaverage
	ld sp,hl
	pop de
	pop hl
	HALFSUM
	jr .playaverage
.threequarters
	SKIPLASTFRAME 2,mono16handler.noaverage
	ld sp,hl
	pop hl
	pop de
	HALFSUM
	HALFSUM3TO1
.playaverage
	PLAYSAMPLE16 LEFTCHANNEL
	PLAYSAMPLE16 RIGHTCHANNEL
	NEXTFRAME16 4

nextframe16
.step=$+1
	ld de,0
	add ix,de
	ld a,l
	jr c,.longstep
.shortstepsize=$+1
	add a,0
	ld l,a
	jr c,.nextpage
.done
	exx
	ex af,af'
	ei
	ret
.longstep
.longstepsize=$+1
	add a,0
	ld l,a
	jr nc,.done
.nextpage
	inc h
	set 7,h                               ;wrap the address to 0x8000
	ld a,h
	ld (readpage),a
.writepage=$+1
	cp 0x80
	jr nz,.done
	ld de,waithandler16
	ld (GSINTERRUPTTABLEENTRYADDR),de
	jr .done

waithandler16
;the DAC keeps the last samples until there is data
	ex af,af'
	exx
	ld a,(nextframe16.writepage)
	cp h
	jr z,nextframe16.done
.playhandler=$+1
	ld de,stereo16handler                 ;or mono16handler
	ld (GSINTERRUPTTABLEENTRYADDR),de
.play=$+1
	jp stereo16handler.play               ;or mono16handler.play

start	di
	ld sp,GSSTACKADDR
	ld hl,(params+WAVPARAMS.step)
	ld (stereohandler.step),hl
	ld (monohandler.step),hl
	ld (nextframe16.step),hl
	ld a,(params+WAVPARAMS.shortstep)
	ld (stereohandler.shortstepsize),a
	ld (monohandler.shortstepsize),a
	ld (nextframe16.shortstepsize),a
	ld a,(params+WAVPARAMS.longstep)
	ld (stereohandler.longstepsize),a
	ld (monohandler.longstepsize),a
	ld (nextframe16.longstepsize),a
	ld a,(params+WAVPARAMS.isstereo)
	or a
	ld hl,stereohandler
	jr nz,.handlerset
	ld hl,monohandler.loadframe
	ld (waithandler.loadframe),hl
	ld hl,mono16handler
	ld (waithandler16.playhandler),hl
	ld hl,mono16handler.play
	ld (waithandler16.play),hl
	ld hl,monohandler
.handlerset
	in a,(GSCFG0)
	ld (config),a
	inc a
	jr z,.clockset                        ;not NeoGS
;changes one clock bit at a time: 10, 20, 24 MHz
	dec a
	or C_10MHZ
	out (GSCFG0),a
	xor C_10MHZ^C_20MHZ
	out (GSCFG0),a
	xor C_20MHZ^C_24MHZ
	out (GSCFG0),a
	ld de,-NGSDACDELAY
	add hl,de
.clockset
	ld (waithandler.playhandler),hl
	xor a
	call filldactable
	ld a,RINGBUFFERPAGE
	out (MPAG),a
	exx
	ld hl,0x8000
	ld de,LEFTCHANNEL*256+DACCENTER
	ld bc,RIGHTCHANNEL*256+DACCENTER
	exx
	ld ix,0
	ld hl,waithandler
	ld (GSINTERRUPTTABLEENTRYADDR),hl
	ld a,GSINTERRUPTTABLEENTRYADDR>>8
	ld i,a
	im 2
	ld a,(params+WAVPARAMS.is16bit)
	cp WAVFULL16BIT
	call z,start16bit
	or a
	jr z,.receiverset
	ld hl,receive16bit
	ld (mainloop.receiver),hl
.receiverset
	ld hl,0x8000                          ;hl is ring buffer write pointer
	ld c,ZXDATRD
	jr mainloop

start16bit
;both bytes of a sample are played, on two channels per side
	ld hl,waithandler16
	ld (GSINTERRUPTTABLEENTRYADDR),hl
	ld hl,0                               ;silence before the first frame, see fadeout
	ld (0xfffc),hl
	ld (0xfffe),hl
	ld a,LOWVOLUME
	out (VOL2),a
	out (VOL4),a
	ld a,0x80                             ;the samples are signed
	call filldactable
	ld hl,DACTABLE+0x100
.fillloop
	ld a,l
	rrca
	rrca
	and 0x3f
	add a,DACCENTER-0x20
	ld (hl),a
	set 1,h
	ld (hl),a
	res 1,h
	inc l
	jr nz,.fillloop
	xor a
	ret

mainloop
.receiver=$+1
	jp receive8bit                        ;or receive16bit

	macro RECEIVE bits
.waitloop
	in a,(ZXSTAT)
	rrca
	jr nc,.waitloop
	add a,a
	jp p,processcommand
	if bits == 16
;the high bytes of 16-bit samples are signed
	in a,(ZXDATRD)
	xor 0x80
	ld (hl),a
	inc l
	in a,(ZXCMD)
	out (CLRCBIT),a                       ;the main CPU can send the next two bytes now
	xor 0x80
	else
	ini                                   ;never changes h because l is even, b isn't used
	in a,(ZXCMD)
	out (CLRCBIT),a
	endif
	ld (hl),a
	inc l
	jp nz,.waitloop
	inc h
	set 7,h
	ld a,h
	ld (stereohandler.writepage),a
	ld (monohandler.writepage),a
	jr .waitloop
	endm

receive8bit
	RECEIVE 8
receive16bit
	RECEIVE 16

processcommand
	in a,(ZXCMD)
	cp WAVCMDGETFREEBUFFERSPACE
	jr z,.getfreebufferspace
	cp CMDDMAON
	jr z,receivedma
	cp CMDDMAOFF                          ;after a timeout in receivedma, DMA is already off
	jr z,.taken
	cp WAVCMDPLAY
	jr nz,returntofirmware
	ei
.taken
	out (CLRCBIT),a
	jr mainloop
.getfreebufferspace
;in pages of 256 bytes, WAVBUFFEREMPTY if everything has been played
readpage=$+1
	ld a,0x80
	sub h
	dec a
	and 0x7f
	out (ZXDATWR),a
	out (CLRCBIT),a
	jr mainloop

receivedma
;the main CPU writes DMABURSTSIZE bytes straight to the write pointer of the ring buffer. The music continues meanwhile
	ld a,1                                ;DMA module for the main CPU
	out (DMA_MOD),a
	ld a,RINGBUFFERPAGE/2
	out (DMA_HAD),a
	ld a,h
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
	inc h
	inc h
	assert DMABURSTSIZE == 2*256
	set 7,h
	ld a,h
	ld (stereohandler.writepage),a
	ld (monohandler.writepage),a
	ld (nextframe16.writepage),a
	jp mainloop

returntofirmware
;the command is still pending, the firmware executes it
	di
	call fadeout
	ld a,(config)
	inc a
	jr z,.clockset
	dec a
	ld b,a
	or C_10MHZ
	xor C_10MHZ^C_20MHZ
	out (GSCFG0),a
	ld a,b
	or C_10MHZ
	out (GSCFG0),a
	ld a,b
	out (GSCFG0),a
.clockset
	xor a
	out (MPAG),a
;Warm start as command 0xf3 does it, a cold start would test all memory. It needs the list of the memory pages, which the firmware has
;below WAVPROGSTART. In all known versions (1.04, 1.05a and 1.10 of NeoGS) the command is: out (CLRCBIT),a : jp address
	ld hl,(FWCOMMANDF3)
	ld a,(hl)
	cp 0xd3
	jr nz,.coldstart
	inc hl
	ld a,(hl)
	cp CLRCBIT
	jr nz,.coldstart
	inc hl
	ld a,(hl)
	cp 0xc3
	jr nz,.coldstart
	inc hl
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	jp (hl)
.coldstart
	jp 0

fadeout
;moves both channels slowly to the center, a jump would be a click
	exx
	ld a,(params+WAVPARAMS.is16bit)
	cp WAVFULL16BIT
	jr nz,.hassamples
;the last played frame isn't known, but the next one is close to it. Behind the end of the data it is the one before
	ld a,(nextframe16.writepage)
	cp h
	jr nz,.hasframe
	dec h
	set 7,h
	ld l,252
.hasframe
	inc l
	ld a,(hl)
	xor 0x80
	ld e,a
	ld c,a
	ld a,(params+WAVPARAMS.isstereo)
	or a
	jr z,.stopinterpolation
	inc l
	inc l
	ld a,(hl)
	xor 0x80
	ld c,a
.stopinterpolation
	xor a
	call filldactable
	ld a,(DACTABLE+0x100+DACCENTER)
	ld a,(DACTABLE+0x300+DACCENTER)
	ld d,LEFTCHANNEL
	ld b,RIGHTCHANNEL
.hassamples
	ld h,128
.fadeloop	ld a,e
	call .movetocenter
	ld e,a
	ld a,c
	call .movetocenter
	ld c,a
	ld a,(de)
	ld a,(bc)
	ld l,FADESTEPDELAY
	dec l
	jr nz,$-1
	dec h
	jr nz,.fadeloop
	ret
.movetocenter
	cp DACCENTER
	ret z
	inc a
	ret c
	dec a
	dec a
	ret

filldactable
;a = value for xor
;spoils hl
	ld (.xorvalue),a
	ld hl,DACTABLE
.fillloop
	ld a,l
.xorvalue=$+1
	xor 0
	ld (hl),a
	inc l
	jr nz,.fillloop
	inc h
	bit 2,h
	jr z,.fillloop
	ret

config	db 0
end
	assert end <= GSSTACKADDR-256
	savebin "wavcode.bin",begin,end-begin
