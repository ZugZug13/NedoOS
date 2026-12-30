; Samples of MDX songs that use PCM8 on the MoonSound: each of the 8 ADPCM channels has a voice of its own
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; - the MSM6258 has 12 bits, so nothing is lost in the 12-bit format of the OPL4: high byte of the first value, both low nibbles (the first one in bits 0-3), high byte of the second value
; - a voice can play 65536 values, so samples of 32 KB and more get 8 bits and half the rate, what is behind 64 KB is cut off
; - voices don't end by themselves, so there is a loop of silence behind each sample

MDXWAVEBUFFER = 0x8000
MDXWAVEHEADERS = MOONSOUNDROMSIZE
MDXWAVEDATASTART = MDXWAVEHEADERS+MOONRAMWAVETABLESIZE*MOONWAVEHEADERSIZE
MDXMAXWAVESAMPLESIZE = 65534
MDXWAVELEVEL = 0 ;for the balance with the other chips, 8 = 3 dB quieter

	struct MDXWAVESAMPLE ;MDXSAMPLE for the MoonSound
number ds 2
wave ds 1 ;low byte of the number
octaveshift ds 1 ;0x10 = half the rate
unused ds 3
isloaded ds 1
	ends

	assert MDXWAVESAMPLE == MDXSAMPLE && MDXWAVESAMPLE.isloaded == MDXSAMPLE.isloaded
	assert MDXMAXSAMPLES <= MOONRAMWAVETABLESIZE
	assert 85+MDXWAVELEVEL < 128

mdxopl4limitsamplelength
;cde = length
;out: cde = length that a voice can play, zf=1
	ld a,c
	or a
	jr nz,.cut
	ld hl,MDXMAXWAVESAMPLESIZE
	sub hl,de
	jr nc,.done
.cut	ld c,0
	ld de,MDXMAXWAVESAMPLESIZE
.done	xor a
mdxopl4finishsamples
	ret

mdxopl4beginsamples
	call opl4init
	ld hl,MDXWAVEDATASTART%65536
	ld (mdxloader.waveaddr),hl
	ld a,MDXWAVEDATASTART/65536
	ld (mdxloader.waveaddr+2),a
;1 MB cards have no memory or a mirror from 0x300000 on
	ld a,0x55
	ld d,0x30
	call .writebyte
	ld a,0xaa
	ld d,0x20
	call .writebyte
	call .setbuffer
	ld d,0x30
	call opl4readmemory
	ld a,(MDXWAVEBUFFER)
	cp 0x55
	ld a,0x40
	jr z,$+4
	ld a,0x30
	ld (mdxloader.waveramend),a
	ret
.writebyte
	ld (MDXWAVEBUFFER),a
	call .setbuffer
	jp opl4writememory
.setbuffer
	ld ix,MDXWAVEBUFFER
	ld bc,1
	ld hl,0
	ret

mdxopl4reservesample
;mdxloader.bytesleft = length
;out: cf=1 if the memory of the chip is full
	ld hl,(mdxloader.bytesleft)
	ld de,hl
	xor a
	bit 7,h
	jr nz,.is8bit
	add hl,hl
	add hl,de
	rla
.is8bit	ld de,3
	add hl,de
	adc a,d
	ld de,(mdxloader.waveaddr)
	add hl,de
	ld hl,mdxloader.waveaddr+2
	adc a,(hl)
	ld hl,mdxloader.waveramend
	cp (hl)
	ccf
	ret c
	ld hl,(mdxloader.waveaddr)
	ld (mdxloader.wavestart),hl
	ld a,(mdxloader.waveaddr+2)
	ld (mdxloader.wavestart+2),a
	ld hl,0
	ld (mdxloader.wavelength),hl
	ld a,(mdxloader.bytesleft+1)
	and 0x80
	ld (mdxloader.waveis8bit),a
	ret

mdxopl4convertchunk
;hl = number of bytes in mdxloader.samplechunk
	ld bc,hl
	ld (.chunksize),hl
	ld hl,mdxloader.samplechunk
	ld de,MDXWAVEBUFFER
.loop	ld a,(hl)
	inc hl
	push af
	exx
	call mdxdecodenibble
	ld a,l
	rrca
	rrca
	rrca
	rrca
	ld (.firstlownibble),a
	ld a,h
	xor 0x80
	exx
	ld (de),a
	inc de
	pop af
	exx
	rrca
	rrca
	rrca
	rrca
	call mdxdecodenibble
	ld a,l
.firstlownibble=$+1
	or 0
	exx
	ld (de),a
	inc de
	exx
	ld a,h
	xor 0x80
	exx
	ld (de),a
	inc de
	dec bc
	ld a,b
	or c
	jr nz,.loop
.chunksize=$+1
	ld bc,0
	ld hl,(mdxloader.wavelength)
	add hl,bc
	ld a,(mdxloader.waveis8bit)
	or a
	jr nz,.averagevalues
	add hl,bc
	ld (mdxloader.wavelength),hl
	jr .upload
.averagevalues
	ld (mdxloader.wavelength),hl
	ld hl,MDXWAVEBUFFER
	ld de,hl
.averageloop
	ld a,(hl)
	sra a
	ld (.half),a
	inc hl
	inc hl
	ld a,(hl)
	inc hl
	sra a
.half=$+1
	add a,0
	ld (de),a
	inc de
	dec bc
	ld a,b
	or c
	jr nz,.averageloop
.upload	ex de,hl
	res 7,h
	ld bc,hl
mdxuploadwavebuffer
;bc = number of bytes
	push bc
	ld hl,(mdxloader.waveaddr)
	ld a,(mdxloader.waveaddr+2)
	ld d,a
	ld ix,MDXWAVEBUFFER
	call opl4writememory
	pop bc
	ld hl,(mdxloader.waveaddr)
	add hl,bc
	ld (mdxloader.waveaddr),hl
	ret nc
	ld hl,mdxloader.waveaddr+2
	inc (hl)
	ret

mdxopl4finishsample
;fills in the MDXSAMPLE at mdxloader.loadedsample
	ld hl,(mdxloader.wavelength)
	ld a,h
	or l
	ret z ;the sample is behind the end of the file
	ld hl,0
	ld (MDXWAVEBUFFER+0),hl
	ld (MDXWAVEBUFFER+1),hl
	ld bc,3
	call mdxuploadwavebuffer
	ld hl,mdxwaveheaderend-5
	ld de,MDXWAVEBUFFER+MOONWAVEHEADERSIZE-5
	ld bc,5
	ldir
	ld a,(mdxloader.waveis8bit)
	or a
	ld a,(mdxloader.wavestart+2)
	jr nz,$+4
	or 0x40
	ld (MDXWAVEBUFFER+0),a
	ld hl,(mdxloader.wavestart)
	ld a,h
	ld (MDXWAVEBUFFER+1),a
	ld a,l
	ld (MDXWAVEBUFFER+2),a
	ld de,(mdxloader.wavelength)
	ld a,d
	ld (MDXWAVEBUFFER+3),a
	ld a,e
	ld (MDXWAVEBUFFER+4),a
	ld hl,0xfffe ;the loop has 2 values
	sub hl,de
	ld a,h
	ld (MDXWAVEBUFFER+5),a
	ld a,l
	ld (MDXWAVEBUFFER+6),a
	ld ix,(mdxloader.loadedsample)
	ld (ix+MDXWAVESAMPLE.isloaded),1
	ld hl,mdxdevicemask+DEVICE_MOONSOUND_BIT/8
	set DEVICE_MOONSOUND_BIT%8,(hl)
	ld a,(mdxloader.waveis8bit)
	rrca
	rrca
	rrca
	ld (ix+MDXWAVESAMPLE.octaveshift),a
	ld hl,ix
	ld de,-mdxplayer.samples
	add hl,de
	ld de,hl
	srl d : rr e
	ld bc,de
	srl b : rr c
	srl c
	set 7,c
	ld (ix+MDXWAVESAMPLE.wave),c
	add hl,de
	ld d,MDXWAVEHEADERS/65536
	ld ix,MDXWAVEBUFFER
	ld bc,MOONWAVEHEADERSIZE
	jp opl4writememory

mdxopl4playsample
;ix = MDXCHANNEL
;iy = MDXSAMPLE
;bc = volume (0-15)
	push bc
	call mdxreportnote
	call mdxopl4stopchannelsample
	ld hl,mdxwavepitches
	ld a,(ix+MDXCHANNEL.samplerate)
	add a,a
	ld c,a
	ld b,0
	add hl,bc
	ld a,(hl)
	sub (iy+MDXWAVESAMPLE.octaveshift)
	ld d,a
	ld a,(ix+MDXCHANNEL.index)
	add a,0x38-MDXFIRSTSAMPLECHANNEL
	ld e,a
	call opl4writewave
	inc hl
	ld d,(hl)
	ld a,e
	sub 0x38-0x20
	ld e,a
	call opl4writewave
	ld d,(iy+MDXWAVESAMPLE.wave)
	ld a,e
	sub 0x20-0x08
	ld e,a
	call opl4writewave
	in a,(MOON_STAT)
	and 3
	jr nz,$-4 ;the header is being loaded
	pop bc
	ld hl,mdxwavelevels
	add hl,bc
	ld a,(hl)
	add a,MDXWAVELEVEL
	scf
	rla ;at once, not gradually
	ld d,a
	ld a,e
	add a,0x50-0x08
	ld e,a
	call opl4writewave
	ld a,(ix+MDXCHANNEL.pan)
	and 0xc0
	rlca
	rlca
	ld c,a
	ld hl,mdxwavepans-1
	add hl,bc
	ld d,(hl)
	ld a,e
	add a,0x68-0x50
	ld e,a
	jp opl4writewave

mdxopl4stopchannelsample
;ix = MDXCHANNEL
	ld a,(ix+MDXCHANNEL.index)
	add a,0x50-MDXFIRSTSAMPLECHANNEL
	ld e,a
	ld d,0xff
	call opl4writewave
	ld a,(ix+MDXCHANNEL.index)
	add a,0x68-MDXFIRSTSAMPLECHANNEL
	ld e,a
	ld d,0
	jp opl4writewave

mdxopl4handlers
	jp mdxopl4limitsamplelength
	jp mdxopl4beginsamples
	jp mdxopl4reservesample
	jp mdxopl4convertchunk
	jp mdxopl4finishsample
	jp mdxopl4finishsamples
	jp mdxopl4playsample
	jp mdxopl4stopchannelsample
	jp opl4mute
	assert $-mdxopl4handlers == mdxsamplehandlersend-mdxsamplehandlers

mdxwavepitches ;registers 0x38 and 0x20 (bit 0 = high bit of the wave number) for 3906, 5208, 7813, 10417 and 15625 Hz
	db 0xd3,0x57,0xd7,0x1f,0xe3,0x57,0xe7,0x1f,0xf3,0x57
mdxwavelevels ;total level for each PCM8 volume, the loudest is 14 dB above the recorded level
	db 85,76,69,64,60,53,48,44,37,32,28,21,16,12,5,0
mdxwavepans ;key on, left, right, both
	db 0x89,0x87,0x80
mdxwaveheader ;the last 5 bytes: no LFO, no envelope, fast release
	db 0x00,0xf0,0xff,0x0f,0x00
mdxwaveheaderend
