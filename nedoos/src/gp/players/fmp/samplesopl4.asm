; Samples of FMP songs for PPZ8, the PCM driver of the PC-98, on the MoonSound
; FMP has no channels for PPZ8: a song turns off tone and noise of an SSG channel, then its notes go to PPZ8 and the SSG is silent. Each of the 3 has a voice of its own
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; - a PVI file has the ADPCM of the YM2608, it is decoded to the 12-bit format of the OPL4: high byte of the first value, both low nibbles (the first one in bits 0-3), high byte of the second value
; - a voice can play 65536 values, so longer samples get 8 bits and a half or a quarter of the rate
; - voices don't end by themselves, so there is a loop of silence behind each sample
; - sample N has the wave header N in the RAM

FMPPPZ8NAMEOFFSET = 18 ;in front of the signature of the song
FMPPPZ8BOOST = 45 ;for the balance with the other chips, 8 = 3 dB louder. The highest volumes can't get louder than the chip
FMPPPZ8CHUNK = 0x8000
FMPPPZ8CHUNKUNITS = 32
FMPPPZ8MAXUNITS = 4095 ;with a quarter of the rate
FMPWAVEBUFFER = 0x9000
FMPWAVEHEADERS = MOONSOUNDROMSIZE
FMPWAVEDATA = FMPWAVEHEADERS+MOONRAMWAVETABLESIZE*MOONWAVEHEADERSIZE
FMPLASTWAVEBANK = 0x3d ;high byte of the address, the longest sample still fits behind it
FMPDECODERTABLES = 0xc000 ;8 pages for each magnitude, see fmpinitdecodertables
FMPMINSTEP = 127
FMPMAXSTEP = 24576

	struct FMPPPZ8
samples ds FMPPVISAMPLES ;0 = can't be played, 1 = at its own rate, 2 = a half, 3 = a quarter of it. The scan sets 1 for the samples of the song
channels ds 1 ;the ones that play samples, as in the low byte of FMPCHANNEL.mask
devicemask ds 1 ;DEVICE_MOONSOUND_MASK if samples are loaded
tablespage ds 1
sample ds 1
rateshift ds 1 ;of this sample
unitsleft ds 2 ;of this sample
loadedunits ds 2 ;of all samples
adpcmsize ds 2 ;of the other file, for the loading bar
waveaddr ds 3
wavestart ds 3 ;of this sample
wavelength ds 2 ;in values
	ends

	assert FMPPVISAMPLES <= MOONRAMWAVETABLESIZE
	assert MOONWAVEHEADERSIZE == 12 && FMPWAVEHEADERS%65536 == 0 ;fmpwritewaveheader multiplies by shifting
	assert FMPPPZ8MAXUNITS*64/4 < 65535
	assert DEVICE_MOONSOUND_MASK < 256
	assert FMPPPZ8.channels == FMPPVISAMPLES ;fmpscansong clears both

fmploadppz8samples
;fmpgetsonglength has to be called before, fmploadsamples replaces the header of the file
;out: zf=0 if loading was cancelled or if the file is missing, ERRORSTRINGADDR is set then
	xor a
	ld (fmpppz8.devicemask),a
	ld h,a
	ld l,a
	ld (fmpppz8.loadedunits),hl
.moonsoundstatus=$+1
	ld a,0
	cp 2
	jp nz,.nosamples
	ld hl,fmpppz8.samples
	ld bc,FMPPVISAMPLES
	ld a,1
	cpir
	jp nz,.nosamples
	ld a,(fmpplayer.songflags)
	and 1<<FMPSONGFLAG_PPZ8
	ret z
	ld de,-FMPPVINAMEOFFSET
	call fmpgetpvipath
	ld hl,0
	jr z,.hasadpcmsize
	call fmpopenpvi
	ret nz
	call fmpaddpviname
	call fmpgetloadingsize
	push hl
	call closestream_file
	pop hl
.hasadpcmsize
	ld (fmpppz8.adpcmsize),hl
	ld de,-FMPPPZ8NAMEOFFSET
	call fmpgetpvipath
	ret z
	call fmpopenpvi
	ret nz
	call fmpaddpviname
	ld a,DEVICE_MOONSOUND_MASK
	ld (fmpppz8.devicemask),a
	ld a,(fmpppz8.channels)
	ld hl,pcmchannelsstr
.channelloop
	add a,a
	jr nc,$+3
	inc (hl)
	jr nz,.channelloop
	call opl4init
	ld a,(fmppvi.bufferpage)
	SETPG8000
	ld a,(fmpppz8.tablespage)
	SETPGC000
	call fmpinitdecodertables
	ld hl,FMPWAVEDATA%65536
	ld (fmpppz8.waveaddr),hl
	ld a,FMPWAVEDATA/65536
	ld (fmpppz8.waveaddr+2),a
	ld hl,(fmpppz8.adpcmsize)
	ld bc,FMPPVISAMPLES*256
.sizeloop
	push hl
	call fmpgetppz8samplesize
	pop de
	add hl,de
	inc c
	djnz .sizeloop
	call fmpsetloadingsize
	xor a
.sampleloop
	ld (fmpppz8.sample),a
	call .loadsample
	jr nz,.finish
	ld a,(fmpppz8.sample)
	inc a
	cp FMPPVISAMPLES
	jr nz,.sampleloop
.finish
	push af
	call closestream_file
	pop af
	ret
.nosamples
	xor a
	ret

.loadsample
;out: zf=0 if loading was cancelled
	ld c,a
	call fmpgetppz8samplesize
	ld a,h
	or l
	jp z,.setsample
	ld (fmpppz8.unitsleft),hl
	ld a,(fmpppz8.waveaddr+2)
	cp FMPLASTWAVEBANK+1
	jp nc,.nosample
	ld a,h
	ld bc,0x0013 ;inc de opcode
	cp 1024/256
	jr c,.hasrate
	ld bc,0x0100
	cp 2048/256
	jr c,.hasrate
	inc b
.hasrate
	ld a,b
	ld (fmpppz8.rateshift),a
	ld a,c
	ld (fmpconvertchunk.lownibbles),a
	ex de,hl
	xor a
	dup 5
	add hl,hl
	rla
	edup
	ld de,FMPPVIHEADER
	add hl,de
	adc a,0
	ld e,a
	ld d,0
	ld a,(filehandle)
	ld b,a
	OS_SEEKHANDLE
	or a
	jp nz,.nosample
	ld hl,FMPMINSTEP
	ld (fmpdecodenibble.step),hl
	ld hl,0x8000
	ld (fmpdecodenibble.pcm),hl
	ld hl,0
	ld (fmpppz8.wavelength),hl
	ld hl,(fmpppz8.waveaddr)
	ld (fmpppz8.wavestart),hl
	ld a,(fmpppz8.waveaddr+2)
	ld (fmpppz8.wavestart+2),a
.chunkloop
	ld hl,(fmpppz8.unitsleft)
	ld de,FMPPPZ8CHUNKUNITS
	or a
	sbc hl,de
	jr nc,.wholechunk
	add hl,de
	ex de,hl
	ld hl,0
.wholechunk
	ld (fmpppz8.unitsleft),hl
	ld hl,(fmpppz8.loadedunits)
	add hl,de
	ld (fmpppz8.loadedunits),hl
	ex de,hl
	dup 5
	add hl,hl
	edup
	ld de,FMPPPZ8CHUNK
	call readstream_file
	ld a,l
	and 0xfc ;fmpconvertchunk needs whole groups of values
	ld l,a
	or h
	jr z,.endofsample
	call fmpconvertchunk
	ld hl,(fmpppz8.loadedunits)
	call fmpupdateloading
	ret nz
	ld hl,(fmpppz8.unitsleft)
	ld a,h
	or l
	jr nz,.chunkloop
.endofsample
	ld hl,(fmpppz8.wavelength)
	ld a,h
	or l
	jr z,.setsample
	call fmpwritewaveheader
	ld a,(fmpppz8.rateshift)
	inc a
	jr .setsample
.nosample
	xor a
.setsample
	ld hl,fmpppz8.samples
	ld de,(fmpppz8.sample)
	ld d,0
	add hl,de
	ld (hl),a
	xor a
	ret

fmpgetppz8samplesize
;c = number of the sample
;out: hl = size, de = start, in units of 32 bytes, hl = 0 if there is nothing to load
;keeps bc
	ld hl,fmpppz8.samples
	ld d,0
	ld e,c
	add hl,de
	ld a,(hl)
	or a
	jr z,.nosample
	ld hl,fmppvi.header.samples
	dup FMPPVISAMPLE
	add hl,de
	edup
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	or h
	jr z,.nosample ;an unused entry
	sbc hl,de
	jr c,.nosample
	inc hl
	ld a,h
	cp (FMPPPZ8MAXUNITS+1)/256
	ret c
	ld hl,FMPPPZ8MAXUNITS
	ret
.nosample
	ld hl,0
	ret

fmpconvertchunk
;hl = number of bytes at FMPPPZ8CHUNK, a multiple of 4
	push hl
	ld bc,hl
	ld hl,FMPPPZ8CHUNK
	ld de,FMPWAVEBUFFER
.loop	ld a,(hl)
	inc hl
	push af
	exx
	rrca
	rrca
	rrca
	rrca
	call fmpdecodenibble
	ld a,l
	rrca
	rrca
	rrca
	rrca
	and 0x0f
	ld (.firstlownibble),a
	ld a,h
	xor 0x80
	exx
	ld (de),a
	inc de
	pop af
	exx
	call fmpdecodenibble
	ld a,l
	and 0xf0
.firstlownibble=$+1
	or 0
	exx
	ld (de),a
.lownibbles
	inc de ;nop for 8 bits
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
	ld hl,-FMPWAVEBUFFER
	add hl,de
	ld bc,hl
	pop hl
	add hl,hl
	ld a,(fmpppz8.rateshift)
	or a
	jr z,.upload
.halvingloop
	push af
	srl b
	rr c
	push bc
	ld hl,FMPWAVEBUFFER
	ld de,hl
.averageloop
	ld a,(hl)
	inc hl
	sra a
	ld (.half),a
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
	pop bc
	pop af
	dec a
	jr nz,.halvingloop
	ld hl,bc
.upload
	ld de,(fmpppz8.wavelength)
	add hl,de
	ld (fmpppz8.wavelength),hl
fmpuploadwavebuffer
;bc = number of bytes
	push bc
	ld hl,(fmpppz8.waveaddr)
	ld a,(fmpppz8.waveaddr+2)
	ld d,a
	ld ix,FMPWAVEBUFFER
	call opl4writememory
	pop bc
	ld hl,(fmpppz8.waveaddr)
	add hl,bc
	ld (fmpppz8.waveaddr),hl
	ret nc
	ld hl,fmpppz8.waveaddr+2
	inc (hl)
	ret

fmpwritewaveheader
	ld hl,0
	ld (FMPWAVEBUFFER+0),hl
	ld (FMPWAVEBUFFER+1),hl
	ld bc,3
	call fmpuploadwavebuffer
	ld hl,fmpwaveheader
	ld de,FMPWAVEBUFFER+MOONWAVEHEADERSIZE-5
	ld bc,5
	ldir
	ld a,(fmpppz8.rateshift)
	or a
	ld a,(fmpppz8.wavestart+2)
	jr nz,$+4
	or 0x40 ;12 bits
	ld (FMPWAVEBUFFER+0),a
	ld hl,(fmpppz8.wavestart)
	ld a,h
	ld (FMPWAVEBUFFER+1),a
	ld a,l
	ld (FMPWAVEBUFFER+2),a
	ld de,(fmpppz8.wavelength)
	ld a,d
	ld (FMPWAVEBUFFER+3),a
	ld a,e
	ld (FMPWAVEBUFFER+4),a
	ld hl,0xfffe ;the loop has 2 values
	sub hl,de
	ld a,h
	ld (FMPWAVEBUFFER+5),a
	ld a,l
	ld (FMPWAVEBUFFER+6),a
	ld hl,(fmpppz8.sample)
	ld h,0
	add hl,hl
	add hl,hl
	ld de,hl
	add hl,hl
	add hl,de
	ld d,FMPWAVEHEADERS/65536
	ld ix,FMPWAVEBUFFER
	ld bc,MOONWAVEHEADERSIZE
	jp opl4writememory

fmpinitdecodertables
;change of the value = step*(magnitude*2+1)/8, next step = step*scale/64. As factor*step/64 both are sums of the products for the two bytes of the step
;each factor has 4 pages: products of the low byte (low, high), products of the high byte (low, high)
	ld ix,fmpdecoderfactors
	ld hl,FMPDECODERTABLES
	ld b,fmpdecoderfactorsend-fmpdecoderfactors
.factorloop
	push bc
	ld a,(ix)
	inc ix
	exx
	ld l,a
	ld h,0
	add hl,hl
	add hl,hl
	ex de,hl
	ld c,0
	call .filltable
	ld c,d
	ld d,e
	ld e,0
	call .filltable
	exx
	pop bc
	djnz .factorloop
	ret
.filltable
;cde = 256*product for 1
;hl' = table, moves to the next one
;keeps cde
	ld hl,0
	ld b,l
.loop	ld a,h
	exx
	ld (hl),a
	inc h
	exx
	ld a,b
	exx
	ld (hl),a
	dec h
	inc l
	exx
	add hl,de
	adc a,c
	ld b,a
	exx
	ld a,l
	or a
	exx
	jr nz,.loop
	exx
	inc h
	inc h
	exx
	ret

fmpdecodenibble
;a = ADPCM value in bits 0-3
;out: hl = PCM value, unsigned, 0x8000 = silence
	ld l,a
	ex af,af'
	ld a,l
	and 7
	add a,a
	add a,a
	add a,a
	add a,FMPDECODERTABLES/256
	ld h,a
.step=$+1
	ld de,0
	call .multiply
	push bc
	call .multiply
	ld a,b
	or a
	jr nz,.notsmall
	ld a,c
	cp FMPMINSTEP
	jr nc,.stepready
	ld c,FMPMINSTEP
	jr .stepready
.notsmall
	cp FMPMAXSTEP/256
	jr c,.stepready
	ld bc,FMPMAXSTEP
.stepready
	ld (.step),bc
	pop de
.pcm=$+1
	ld hl,0
	ex af,af'
	bit 3,a
	jr nz,.down
	add hl,de
	jr nc,.pcmready
	ld hl,0xffff
	jr .pcmready
.down	sub hl,de
	jr nc,.pcmready
	ld hl,0
.pcmready
	ld (.pcm),hl
	ret
.multiply
;de = step
;h = first page of the factor, moves to the next one
;out: bc = product
	ld l,e
	ld c,(hl)
	inc h
	ld b,(hl)
	inc h
	ld l,d
	ld a,(hl)
	add a,c
	ld c,a
	inc h
	ld a,(hl)
	adc a,b
	ld b,a
	inc h
	ret

fmpplayppz8sample
;ix = FMPCHANNEL
	call fmpmuteppz8sample
	ret z
	ld a,e
	add a,0x68-0x50
	ld e,a
	ld d,0
	call opl4writewave
	ld a,(ix+FMPCHANNEL.ppz8sample)
	cp FMPPVISAMPLES
	ret nc
	ld c,a
	ld b,0
	ld hl,fmpppz8.samples
	add hl,bc
	ld a,(hl)
	or a
	ret z
	push bc
	push de
	call fmpgetwavepitch
	pop de
	ld a,e
	sub 0x68-0x38
	ld e,a
	ld d,h
	call opl4writewave
	ld a,e
	sub 0x38-0x20
	ld e,a
	ld d,l
	call opl4writewave
	pop bc
	ld a,c
	or 0x80
	ld d,a
	ld a,e
	sub 0x20-0x08
	ld e,a
	call opl4writewave
	in a,(MOON_STAT)
	and 3
	jr nz,$-4 ;the header is being loaded
	call fmpwriteppz8volume
	ld a,e
	add a,0x68-0x50
	ld e,a
	ld d,0x80 ;key on, both sides
	call opl4writewave
	jp fmpreportppz8note

fmpwriteppz8volume
;ix = FMPCHANNEL
;out: as fmpmuteppz8sample
	ld d,0xff
	ld a,(ix+FMPCHANNEL.volume)
	cp 2
	jr c,fmpwriteppz8level
	ld a,FMPMAXSSGVOLUME
	sub (ix+FMPCHANNEL.volume)
	jr nc,$+3
	xor a
	add a,a
	add a,a
	add a,a ;3 dB
	sub FMPPPZ8BOOST
	jr nc,$+3
	xor a
	scf
	rla ;at once, not gradually
	ld d,a
	jr fmpwriteppz8level

fmpmuteppz8sample
;the sample goes on silently, as in PPZ8
;ix = FMPCHANNEL
;out: zf=1 if no samples are loaded, otherwise e = register
	ld d,0xff
fmpwriteppz8level
;d = total level*2+1
	ld a,(fmpppz8.devicemask)
	or a
	ret z
	ld a,(ix+FMPCHANNEL.registeroffset)
	and 3
	add a,0x50
	ld e,a
	call opl4writewave
	or 1
	ret

fmpgetwavepitch
;ix = FMPCHANNEL
;a = FMPPPZ8.samples of the sample
;out: h = register 0x38, l = register 0x20
	add a,9
	ld (.octaveoffset),a
	ld hl,(ix+FMPCHANNEL.pitch)
	xor a
	ld b,(ix+FMPCHANNEL.octave)
	inc b
	jr .nextoctave
.octaveloop
	add hl,hl
	rla
.nextoctave
	djnz .octaveloop
	ld e,l
	ld l,h
	ld h,a
	ld bc,(ix+FMPCHANNEL.detune) ;in PPZ8 it is 64 times as big as in the pitch
	dup 4
	add hl,bc
	edup
;hle = 16*pitch for PPZ8
	ld b,14
.normalizeloop
	bit 7,h
	jr nz,.normalized
	sla e
	adc hl,hl
	djnz .normalizeloop
	inc b
.normalized
;the pitch 0x8000 is a rate of 15973 Hz. As F-number with 15 bits behind the point that is 0x8000*1.44877/2, 371/512 = 1.4492/2
	ld de,hl
	srl h
	rr l
	ld a,371/2
	ld c,8
.multiplyloop
	rra
	jr nc,$+3
	add hl,de
	rr h
	rr l
	dec c
	jr nz,.multiplyloop
	bit 7,h
	jr nz,.hasoctave
	add hl,hl
	dec b
.hasoctave
	ld a,b
.octaveoffset=$+1
	sub 0
	add a,a
	add a,a
	add a,a
	add a,a
	ld c,a
	ld a,h
	rrca
	rrca
	rrca
	rrca
	and 7
	or c
	dup 4
	add hl,hl
	edup
	ld l,h
	set 0,l ;high bit of the wave number
	ld h,a
	ret

fmpdecoderfactors ;for each magnitude: (magnitude*2+1)*8, scale
	db 8,57,24,57,40,57,56,57,72,77,88,102,104,128,120,153
fmpdecoderfactorsend
fmpwaveheader ;the last 5 bytes: no LFO, no envelope, fast release
	db 0x00,0xf0,0xff,0x0f,0x00
