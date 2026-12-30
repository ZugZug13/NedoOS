; Samples of MDX songs on the YM2608: conversion to its ADPCM, the upload, the choice of one of the 8 channels
; The encoder is the one in Yamaha's application manual of the YM2608 (table 5-1)
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; One ADPCM channel for the 8 of PCM8:
; - of the samples that start in the same tick only the loudest plays
; - it cuts off the one that is still playing
; - loudness = 8*log2(sum of the amplitudes in the first 1 KB that isn't silent) + 8*log2(note volume)
; - a key off stops the sample only if it belongs to the same channel
;
; Clicks, found by listening to the real chip, emulators don't have them:
; - with one channel for 8 the samples change quickly, most of them are cut off by the next one, and each cut needs a reset
; - the Delta-T part of the chip clicks at a reset (register 0x00) while a sample plays, even at level 0 (register 0x0B)
; - after samples that have ended by themselves clicks are rare
; - with L and R off (register 0x01) the click can't be heard
; - neither a pause between reset and start nor the stop sequence of the manual (0xA1, 0x00) helps
; So the order is: fade out, L and R off, reset, set up the new sample, start, wait 0.1 ms, L and R on. The fade-out only softens the cut

MDXSAMPLEBUFFER = 0x8000
MDXSAMPLEBUFFEREND = 0xc000
MDXMINSTEP = 127
MDXMAXSTEP = 24576
MDXSILENTBYTE = 0x08
MDXCODECTABLES = (MDXMSMSTATES+MDXMSMSTATECOUNT*MDXMSMSTATESIZE+255)/256*256
MDXCODECPAGESPERVALUE = 6 ;for each magnitude: products of the low byte (low, high), of the high byte (low at 0, high at 128), for the delta, then for the next step

	assert MDXCODECTABLES+8*MDXCODECPAGESPERVALUE*256 <= 0x10000

mdxopnalimitsamplelength
;cde = length
;out: zf=0 if the sample is too long, keeps cde
	ld a,c
	and 0xfc
	ret

mdxopnabeginsamples
	ld hl,MDXSAMPLEBUFFER
	ld (mdxloader.samplebufferpos),hl
	ld hl,0
	ld (mdxloader.samplebufferunit),hl
	jp mdxinitcodectables

mdxopnareservesample
;ix = MDXSAMPLE
;mdxloader.bytesleft = length
;out: cf=1 if the memory of the chip is full
	ld (ix+MDXSAMPLE.loudness),0
	ld hl,0x8000
	ld (mdxopnaconvertnibble.accumulator),hl
	ld hl,MDXMINSTEP
	ld (mdxopnaconvertnibble.step),hl
	ld hl,(mdxloader.bytesleft)
	ld a,(mdxloader.bytesleft+2)
	ld de,3
	add hl,de
	adc a,d
	rra : rr h : rr l
	rra : rr h : rr l
	rra
	ret c
	ex de,hl
	call mdxgetsamplebufferunit
	ld (mdxopnafinishsample.start),hl
	add hl,de
	ret

mdxopnafinishsample
;fills in the MDXSAMPLE at mdxloader.loadedsample
	ld hl,(mdxloader.samplebufferpos)
.fillloop
	ld a,l
	and 3
	jr z,.filled
	ld (hl),MDXSILENTBYTE
	inc hl
	jr .fillloop
.filled	ld (mdxloader.samplebufferpos),hl
	call mdxgetsamplebufferunit
.start=$+1
	ld de,0
	sub hl,de
	ret z ;the sample is behind the end of the file
	add hl,de
	dec hl
	ld ix,(mdxloader.loadedsample)
	ld (ix+MDXSAMPLE.start),de
	ld (ix+MDXSAMPLE.stop),hl
	ld (ix+MDXSAMPLE.isloaded),1
	ld hl,mdxdevicemask+DEVICE_OPNA_BIT/8
	set DEVICE_OPNA_BIT%8,(hl)
	ret

mdxopnafinishsamples
	call mdxuploadsamplebuffer
	ld de,0x0009 ;low byte of delta-N
	jp opnawritefm2

mdxopnaconvertchunk
;hl = number of bytes in mdxloader.samplechunk
	push hl
	ld a,(mdxloader.samplebufferpos+1)
	cp (MDXSAMPLEBUFFEREND-MDXSAMPLECHUNKSIZE)/256
	call nc,mdxuploadsamplebuffer
	pop hl
	ld iy,0
	ld bc,hl
	ld hl,mdxloader.samplechunk
	ld de,(mdxloader.samplebufferpos)
.loop	ld a,(hl)
	inc hl
	push af
	exx
	call mdxopnaconvertnibble
	add a,a
	add a,a
	add a,a
	add a,a
	ld (.firstnibble),a
	pop af
	rrca
	rrca
	rrca
	rrca
	call mdxopnaconvertnibble
	ld c,a
	ld a,(mdxdecodenibble.pcm+1)
	sub 0x80
	jr nc,$+3
	cpl
	srl a ;the sum of 1024 bytes has to fit into 16 bits
	ld e,a
	ld d,0
	add iy,de
	ld a,c
.firstnibble=$+1
	or 0
	exx
	ld (de),a
	inc de
	dec bc
	ld a,b
	or c
	jr nz,.loop
	ld (mdxloader.samplebufferpos),de
	ld hl,iy
;hl = sum of the amplitudes, one for each byte, only the first chunk that isn't silent counts for the loudness
	ld a,h
	or l
	ret z
	ld ix,(mdxloader.loadedsample)
	ld a,(ix+MDXSAMPLE.loudness)
	or a
	ret nz
	ld a,16*8
.logloop
	sub 8
	add hl,hl
	jr nc,.logloop
	ld l,a
	ld a,h
	rlca
	rlca
	rlca
	and 7
	or l
	ld (ix+MDXSAMPLE.loudness),a
	ret

mdxopnaconvertnibble
;a = MSM6258 value in bits 0-3
;out: a = YM2608 value
	call mdxdecodenibble
.accumulator=$+1
	ld de,0
	ld c,0
	sub hl,de
	jr nc,.positive
	ld c,8
	xor a
	sub l
	ld l,a
	sbc a,a
	sub h
	ld h,a
.positive
.step=$+1
	ld de,0
	ld a,MDXCODECTABLES/256
	sub hl,de
	jr c,.below4
	set 2,c
	add a,4*MDXCODECPAGESPERVALUE
	sbc hl,de
	jr c,.below4
	ld a,MDXCODECTABLES/256+7*MDXCODECPAGESPERVALUE
	set 1,c
	inc c
	jr .encoded
.below4	add hl,de
	add hl,hl
	sbc hl,de
	jr c,.bit1isclear
	set 1,c
	add a,2*MDXCODECPAGESPERVALUE
	jr .testbit0
.bit1isclear
	add hl,de
.testbit0
	add hl,hl
	sbc hl,de
	jr c,.encoded
	inc c
	add a,MDXCODECPAGESPERVALUE
.encoded
;follow the decoder of the YM2608
	ld h,a
	ld l,e
	ld a,(hl)
	inc h
	ld b,(hl)
	inc h
	ld l,d
	add a,(hl)
	ld (.delta),a
	set 7,l
	ld a,(hl)
	adc a,b
	ld (.delta+1),a
	inc h
	ld l,e
	ld a,(hl)
	inc h
	ld b,(hl)
	inc h
	ld l,d
	add a,(hl)
	ld e,a
	set 7,l
	ld a,(hl)
	adc a,b
	ld d,a
	jr nz,.notsmall
	ld a,e
	cp MDXMINSTEP
	jr nc,.stepready
	ld e,MDXMINSTEP
	jr .stepready
.notsmall
	cp MDXMAXSTEP/256
	jr c,.stepready
	ld de,MDXMAXSTEP
.stepready
	ld (.step),de
.delta=$+1
	ld de,0
	ld hl,(.accumulator)
	bit 3,c
	jr nz,.down
	add hl,de
	jr nc,.accumulatorready
	ld hl,0xffff
	jr .accumulatorready
.down	sub hl,de
	jr nc,.accumulatorready
	ld hl,0
.accumulatorready
	ld (.accumulator),hl
	ld a,c
	ret

mdxgetsamplebufferunit
;out: hl = address of mdxloader.samplebufferpos in the memory of the chip, in units of 4 bytes
;keeps de
	ld hl,(mdxloader.samplebufferpos)
	res 7,h
	srl h : rr l
	srl h : rr l
	ld bc,(mdxloader.samplebufferunit)
	add hl,bc
	ret

mdxuploadsamplebuffer
	ld hl,(mdxloader.samplebufferpos)
	res 7,h
	ld a,h
	or l
	ret z
	push hl
	call turnturbooff ;the delay below is fixed, waiting for the chip's ready flag would make the loop slower at 7 MHz and below
	ld de,0x0100
	call opnawritefm2
	ld de,0x6000
	call opnawritefm2
	ld de,0x0001
	call opnawritefm2
	ld hl,(mdxloader.samplebufferunit)
	ld d,l : ld e,0x02
	call opnawritefm2
	ld d,h : ld e,0x03
	call opnawritefm2
	ld de,0xff04
	call opnawritefm2
	ld de,0xff05
	call opnawritefm2
	ld de,0xff0c
	call opnawritefm2
	ld de,0xff0d
	call opnawritefm2
	ld bc,OPNA2_REG
	ld a,0x08
	out (c),a
	ld bc,OPNA2_DAT
	ld hl,MDXSAMPLEBUFFER
	pop de
	push de
.loop
	dup 2
	push af : pop af ;71 T per byte at 3.5 MHz are enough for the RAM
	edup
	ld a,(hl)
	inc hl
	out (c),a
	dec de
	ld a,d
	or e
	jr nz,.loop
	call mdxopnastopsample
	pop hl
	srl h : rr l
	srl h : rr l
	ld de,(mdxloader.samplebufferunit)
	add hl,de
	ld (mdxloader.samplebufferunit),hl
	ld hl,MDXSAMPLEBUFFER
	ld (mdxloader.samplebufferpos),hl
	jp turnturboon

mdxinitcodectables
;delta = step*(magnitude*2+1)/8, next step = step*scale/64. As factor*step/64 both are sums of the products for the two bytes of the step
	ld hl,MDXCODECTABLES
	ld de,mdxcodecfactors
	ld b,mdxcodecfactorsend-mdxcodecfactors
.factorloop
	push bc
	ld a,(de)
	ld c,a
	inc de
	push de
	ld de,0
.lowbyteloop
	push de
	ex de,hl
	xor a
	add hl,hl : rla
	add hl,hl : rla
	ex de,hl
	ld (hl),d
	inc h
	ld (hl),a
	dec h
	pop de
	ld a,e
	add a,c
	ld e,a
	jr nc,$+3
	inc d
	inc l
	jr nz,.lowbyteloop
	inc h
	inc h
	ld de,0
	ld b,MDXMAXSTEP/256+1
.highbyteloop
	ld (hl),e
	set 7,l
	ld (hl),d
	res 7,l
	inc l
	push hl
	ld l,c
	ld h,0
	add hl,hl
	add hl,hl
	add hl,de
	ex de,hl
	pop hl
	djnz .highbyteloop
	inc h
	ld l,b
	pop de
	pop bc
	djnz .factorloop
	ret

mdxopnaplaysample
;chooses the note that mdxopnastartsample starts when all channels are done
;ix = MDXCHANNEL
;iy = MDXSAMPLE
;bc = volume (0-15)
	ld hl,mdxvolumeloudness
	add hl,bc
	ld a,(hl)
	add a,(iy+MDXSAMPLE.loudness)
	ld hl,mdxplayer.newsampleloudness
	cp (hl)
	ret c
	ld (hl),a
	ld hl,mdxsamplelevels
	add hl,bc
	ld a,(hl)
	ld (mdxplayer.newsamplelevel),a
	ld (mdxplayer.newsample),iy
	ld (mdxplayer.newsamplechannel),ix
	ret

mdxopnastopchannelsample
;ix = MDXCHANNEL
	ld a,(mdxplayer.sampleowner)
	cp (ix+MDXCHANNEL.index)
	ret nz
mdxopnastopsample
;the order hides a click of the chip, see above
	ld a,(mdxplayer.samplelevel)
	ld e,0x0b
.fadeloop
	ld d,a
	call opnawritefm2
	sub 8
	jr nc,.fadeloop
	xor a
	ld (mdxplayer.samplelevel),a
	ld de,0x0001
	call opnawritefm2
	ld de,0x2100 ;the reset only works together with the bit for the external memory
	jp opnawritefm2

mdxopnastartsample
;called when all channels are done
	ld hl,(mdxplayer.newsamplechannel)
	ld a,h
	or a
	ret z
	ld ix,hl
	call mdxreportnote
	xor a
	ld (mdxplayer.newsamplechannel+1),a
	ld (mdxplayer.newsampleloudness),a
	ld a,(ix+MDXCHANNEL.index)
	ld (mdxplayer.sampleowner),a
	call mdxopnastopsample
	ld hl,(mdxplayer.newsample)
	ld de,MDXSAMPLE.stop+1
	add hl,de
	ld e,0x05
.addressloop
	ld d,(hl)
	dec hl
	call opnawritefm2
	dec e
	ld a,e
	dec a
	jr nz,.addressloop
	ld a,(mdxplayer.newsamplelevel)
	ld (mdxplayer.samplelevel),a
	ld d,a
	ld e,0x0b
	call opnawritefm2
	ld l,(ix+MDXCHANNEL.samplerate)
	ld h,0
	ld de,mdxsamplespeeds
	add hl,de
	ld d,(hl)
	ld e,0x0a
	call opnawritefm2
	ld de,0xa000
	call opnawritefm2
	ld b,100 ;0.1 ms at 14 MHz
	djnz $
	ld a,(ix+MDXCHANNEL.pan)
	and 0xc0
	jp pe,$+5
	xor 0xc0 ;left and right are the other way round on the YM2151
	ld d,a
	ld e,0x01
	jp opnawritefm2

mdxopnahandlers
	jp mdxopnalimitsamplelength
	jp mdxopnabeginsamples
	jp mdxopnareservesample
	jp mdxopnaconvertchunk
	jp mdxopnafinishsample
	jp mdxopnafinishsamples
	jp mdxopnaplaysample
	jp mdxopnastopchannelsample
	jp mdxopnastopsample
	assert $-mdxopnahandlers == mdxsamplehandlersend-mdxsamplehandlers

mdxsamplelevels ;for each PCM8 volume, it can be louder than the sample, the YM2608 can't
	db 31,47,63,79,95,127,159,191,255,255,255,255,255,255,255,255
mdxvolumeloudness ;for each PCM8 volume, in the unit of MDXSAMPLE.loudness
	db 0,5,8,11,13,16,19,21,24,27,29,32,35,37,40,43
mdxcodecfactors ;for each magnitude: (magnitude*2+1)*8, scale
	db 8,57,24,57,40,57,56,57,72,77,88,102,104,128,120,153
mdxcodecfactorsend
mdxsamplespeeds ;high byte of delta-N for 3906, 5208, 7813, 10417 and 15625 Hz
	db 0x12,0x18,0x24,0x30,0x48
