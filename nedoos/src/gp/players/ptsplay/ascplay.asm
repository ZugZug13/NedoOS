; ASC Sound Master (ASC) player, a third format of stplay.asm: ascinit sets the routines that differ
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; Follows version 2 of the original player. Version 1 plays F2, F3, F5-F7, F9 and FB differently, a file doesn't say its version.
; Exceptions, version 2 reads the wrong memory in these cases:
; - if channel B or C is shorter than A, it waits for the end of the pattern
; - a channel that sets no sample or ornament plays number 0
; Version 0 files (AS0) have a shorter header and are refused.
;
; ASC file:
; 0  speed
; 1  loop position, not used
; 2  offset of the patterns: offsets of the channels A, B and C for each, from the start of this table
; 4  offset of the samples: 32 offsets from the start of this table, then the lines
; 6  offset of the ornaments: the same
; 8  number of positions, then a pattern number for each
; then 19 characters of the compiler and 44 of the title, or nothing. The patterns follow
; Sample line: bit 7 loop start, bit 6 loop end, bit 5 last line, bits 0-4 signed noise step; signed tone step;
; bits 4-7 volume, bit 3 no noise, bits 1-2 command (1 envelope, 2 volume down, 3 volume up), bit 0 no tone
; The noise step changes the envelope period instead if the line has the envelope and no noise
; Ornament line: the same first byte, signed note step
; Channel data: 00-55 note (with a period if the envelope is on), 56-5D empty row, 5E leave the loop of the sample at its end,
; 5F sound off, 60-9F rows to wait after each row, A0-BF sample, C0-DF ornament, E0 envelope on, E1-EF volume, F0 noise,
; F1 the next note continues the sample, F2 the ornament, F3 both, F4 speed, F5 slide up, F6 slide down, F7 slide to the note in
; this many frames and continue the sample, F9 the same with a new sample, F8 FA FC FE envelope shape, FB volume slide,
; FF end of the pattern. Notes and 56-5F end the row
; Some files start with the code of the original player, the song is behind it.

ASCNOTES = 86
ASCPOSITIONS = 9 ;offset in the file
ASCTITLELENGTH = 44
ASCTITLESIZE = 19+ASCTITLELENGTH
ASCTABLESIZE = 32*2 ;samples and ornaments, also their first offset

ASCPLAYERINIT = 0x53 ;offsets in the code of the original player
ASCPLAYERTITLE = 0x27

	struct ASCCHANNEL
address ds 2
sample ds 2 ;for the next note
ornament ds 2
note ds 1
leaveloop ds 1
isplaying ds 1
rowstowait ds 1
rowsleft ds 1
envelope ds 1 ;0 or STPENVELOPEON
;not in STCHANNEL
sampleline ds 2
sampleloop ds 2
ornamentline ds 2
ornamentloop ds 2
noteoffset ds 1
toneoffset ds 2
volume ds 1
volumeoffset ds 1
basenoise ds 1
noise ds 1
slide ds 2 ;1/16 of the tone period
slidestep ds 2
slideframes ds 1 ;0 = no slide, negative = endless
volumeslide ds 1 ;bits 3-7 frames for a step, bit 0 down
volumeslideleft ds 1
	ends
	assert ASCCHANNEL == STCHANNEL ;stplay.asm steps through the channels
	assert ASCCHANNEL.address == STCHANNEL.address && ASCCHANNEL.rowsleft == STCHANNEL.rowsleft ;used by stplay.asm

ascinit
;bc = file size
;out: cf=1 if the header is valid, cf=0 otherwise
	call ascreadheader
	jr c,.hasheader
	ld a,(MDLADDR+14)
	xor 0xc3 ;jp of the original player
	ret nz
	push bc
	ld de,MDLADDR+ASCPLAYERTITLE
	ld b,ASCTITLELENGTH
	call settitle
	pop bc
	ld hl,(MDLADDR+0x7c) ;offset of the song in version 2
	ld a,(MDLADDR+11)
	cp 0x18
	jr z,.hassongoffset
	ld hl,(MDLADDR+0x71) ;address of the song in version 1
	ld de,(MDLADDR+12)
	or a
	sbc hl,de
	ld de,ASCPLAYERINIT
	add hl,de
.hassongoffset
	ex de,hl
	ld hl,bc
	scf
	sbc hl,de
	ccf
	ret nc
;move the song to the start
	inc hl
	ld bc,hl
	push bc
	ld hl,MDLADDR
	add hl,de
	ld de,MDLADDR
	ldir
	pop bc
	call ascreadheader
	ret nc
.hasheader
	ld a,(stnextposition.lastposition)
	add a,ASCPOSITIONS+1+ASCTITLESIZE
	ld hl,(MDLADDR+2)
	sub l
	or h
	jr nz,.notitle
	ld de,MDLADDR-ASCTITLELENGTH
	add hl,de
	ex de,hl
	ld b,ASCTITLELENGTH
	call settitle
.notitle
;a channel can play before it sets a sample and an ornament
	ld ix,stplayer+STPLAYER.channels
	ld b,3
.channelloop
	xor a
	ld de,(stplayer+STPLAYER.samples)
	call ascgetaddress
	ld (ix+ASCCHANNEL.sample),de
	ld (ix+ASCCHANNEL.sampleloop),de
	xor a
	ld de,(stplayer+STPLAYER.ornaments)
	call ascgetaddress
	ld (ix+ASCCHANNEL.ornament),de
	ld (ix+ASCCHANNEL.ornamentline),de
	ld (ix+ASCCHANNEL.ornamentloop),de
	ld de,ASCCHANNEL
	add ix,de
	djnz .channelloop
	ld hl,stcispatternend
	ld (stplay.ispatternend),hl
	ld hl,ascfindpattern
	ld (stsetposition.findpattern),hl
	ld hl,ascreadrow
	ld (stplay.readchannelrow),hl
	ld hl,ascsound
	ld (stplay.playchannel),hl
	ld hl,.firstoctave
	call stcreatenotetable
;most periods are rounded
	ld hl,NT_+12*2
	ld de,.roundedup
	ld c,.roundedupend-.roundedup
.byteloop
	ld a,(de)
	inc de
	ld b,8
.noteloop
	rrca
	jr nc,$+3
	inc (hl)
	inc hl
	inc hl
	djnz .noteloop
	dec c
	jr nz,.byteloop
	scf
	ret
.firstoctave
	dw 0x0edc,0x0e07,0x0d3e,0x0c80,0x0bcc,0x0b22,0x0a82,0x09ec,0x095c,0x08d6,0x0858,0x07e0
.roundedup ;a bit for each note from 12 on
	db %00000010,%00100000,%00100100,%00000111,%01010011,%00011001,%10000101,%01010111,%11111010,%00000001
.roundedupend

ascreadheader
;bc = file size
;out: cf=1 if the header is valid, cf=0 otherwise
;keeps bc
	ld hl,MDLADDR
	ld a,(hl)
	cp 1
	ccf
	ret nc
	ld (stplayer+STPLAYER.speed),a
	ld l,8
	ld a,(hl)
	sub 1
	ccf
	ret nc
	ld (stnextposition.lastposition),a
	ld l,2
	call stgetpointer
	ret nc
	ld (stplayer+STPLAYER.patterns),de
	ld (stplayer+STPLAYER.fileoffset),de
	call .gettable
	ret nc
	ld (stplayer+STPLAYER.samples),de
	call .gettable
	ld (stplayer+STPLAYER.ornaments),de
	ret
.gettable
;out: cf=1 if the table is valid, de = its address, hl = address of the next offset
	call stgetpointer
	ret nc
	ld a,(de)
	xor ASCTABLESIZE
	ret nz
	inc de
	ld a,(de)
	dec de
	cp 1
	ret
	assert MDLADDR%256 == 0

ascfindpattern
;hl = address of the patterns
;out: zf=1, hl = address of the channels
	ex de,hl
	ld a,(VARS1+VRS.CurPos)
	ld hl,MDLADDR+ASCPOSITIONS
	add a,l
	ld l,a
	jr nc,$+3
	inc h
	ld a,(hl)
	ld l,a
	add a,a
	add a,l
	ld l,a
	ld h,0
	add hl,hl
	add hl,de
	xor a
	ld (stplayer+STPLAYER.channels+ASCCHANNEL.basenoise),a
	ld (stplayer+STPLAYER.channels+ASCCHANNEL+ASCCHANNEL.basenoise),a
	ld (stplayer+STPLAYER.channels+ASCCHANNEL*2+ASCCHANNEL.basenoise),a
	ret

ascgetaddress
;a = number of the sample or ornament
;de = address of the table
;out: de = address of the first line
;keeps bc, hl
	push hl
	add a,a
	ld l,a
	ld h,0
	add hl,de
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	add hl,de
	ex de,hl
	pop hl
	ret

ascgetslide
;ix = channel
;out: hl = slide in units of the tone period
;keeps bc, de
	ld hl,(ix+ASCCHANNEL.slide)
	ld a,h
	rla
	sbc a,a
	dup 4
	add hl,hl
	rla
	edup
	ld l,h
	ld h,a
	ret

ascreadrow
;ix = channel
	xor a
	ld (ix+ASCCHANNEL.slideframes),a
	ld (ix+ASCCHANNEL.volumeslideleft),a
	ld c,a ;bit 0 = continue the sample, bit 1 = continue the ornament
	ld hl,(ix+ASCCHANNEL.address)
.commandloop
	ld a,(hl)
	inc hl
	cp ASCNOTES
	jp c,.note
	sub 0x60
	jr c,.rowend
	sub 0xa0-0x60
	jr c,.rowstowait
	sub 0xc0-0xa0
	jr c,.sample
	sub 0xe0-0xc0
	jr c,.ornament
	sub 0xf0-0xe0
	jr c,.volume
	jp z,.noise
	cp 4
	jp c,.continue
	jp z,.speed
	cp 7
	jp c,.slide
	jp z,.noteslide
	cp 9
	jp z,.noteslide
	cp 11
	jr z,.volumeslide
	cp 15
	jr z,.patternend
	bit 0,a
	jr nz,.commandloop
	ld (VARS1+VRS.AYREGS+EnvTp),a
	jr .commandloop
.rowend
	inc a
	jr nz,.notsoundoff
	ld (ix+ASCCHANNEL.isplaying),a
.notsoundoff
	inc a
	jp nz,.rowdone
	set 0,(ix+ASCCHANNEL.leaveloop)
	jp .rowdone
.patternend
;channel A decides when the pattern ends, B and C wait here if they are shorter
	dec hl
	ld (ix+ASCCHANNEL.address),hl
	ld (ix+ASCCHANNEL.rowsleft),0
	ret
.rowstowait
	add a,0xa0-0x60
	ld (ix+ASCCHANNEL.rowstowait),a
	jr .commandloop
.sample
	add a,0xc0-0xa0
	ld de,(stplayer+STPLAYER.samples)
	call ascgetaddress
	ld (ix+ASCCHANNEL.sample),de
	jr .commandloop
.ornament
	add a,0xe0-0xc0
	ld de,(stplayer+STPLAYER.ornaments)
	call ascgetaddress
	ld (ix+ASCCHANNEL.ornament),de
	jp .commandloop
.volume
	ld d,0
	add a,0xf0-0xe0
	jr nz,.hasvolume
	ld d,STPENVELOPEON
	ld a,15
.hasvolume
	ld (ix+ASCCHANNEL.volume),a
	ld (ix+ASCCHANNEL.envelope),d
	jp .commandloop
.noise
	ld a,(hl)
	inc hl
	ld (ix+ASCCHANNEL.basenoise),a
	jp .commandloop
.continue
	or c
	ld c,a
	jp .commandloop
.speed
	ld a,(hl)
	inc hl
	ld (stplayer+STPLAYER.speed),a
	ld (stplayer+STPLAYER.framesleft),a
	jp .commandloop
.volumeslide
	ld a,(hl)
	inc hl
	add a,a
	add a,a
	rlca
	jr nc,$+6
	xor 0xf8
	add a,8
	ld (ix+ASCCHANNEL.volumeslide),a
	ld (ix+ASCCHANNEL.volumeslideleft),a
	jp .commandloop
.slide
	cp 6
	ld a,(hl)
	inc hl
	jr z,$+4
	neg
	push hl
	ld l,a
	add a,a
	sbc a,a
	ld h,a
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,hl
	ld (ix+ASCCHANNEL.slidestep),hl
	pop hl
	ld (ix+ASCCHANNEL.slideframes),-1
	jp .commandloop
.noteslide
	ld b,(hl)
	inc hl
	ld e,(hl)
	cp 7
	jr nz,.newsample
	set 0,c
	jr .hasslide
.newsample
	ld a,e
	cp ASCNOTES
	jr nc,.hasslide
	xor a
	ld (ix+ASCCHANNEL.slide),a
	ld (ix+ASCCHANNEL.slide+1),a
.hasslide
	push hl
	push bc
	call ascgetslide
	ld a,e
	cp ASCNOTES
	jr nc,.hasdistance
	ex de,hl
	call stgetperiod
	push hl
	ld a,(ix+ASCCHANNEL.note)
	call stgetperiod
	add hl,de
	pop de
	or a
	sbc hl,de
.hasdistance
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,hl
	push hl
	sbc a,a
	ld d,a ;255 if the period grows
	jr z,.ispositive
	xor a
	sub l
	ld l,a
	sbc a,a
	sub h
	ld h,a
.ispositive
;hl = hl/b, a = remainder
	ld a,b
	neg
	ld c,a
	ld b,17
	xor a
.divideloop
	adc a,a
	add a,c
	jr c,.fits
	sub c
	or a
.fits
	adc hl,hl
	djnz .divideloop
	ld e,a
	inc d
	ld d,b
	ex (sp),hl
	jr z,.slideup
	or a
	sbc hl,de
	ex (sp),hl
	xor a
	sub l
	ld l,a
	sbc a,a
	sub h
	ld h,a
	ex (sp),hl
	jr .slideready
.slideup
	add hl,de
.slideready
	ld (ix+ASCCHANNEL.slide),hl
	pop hl
	ld (ix+ASCCHANNEL.slidestep),hl
	pop bc
	pop hl
	ld (ix+ASCCHANNEL.slideframes),b
	jp .commandloop
.note
	ld (ix+ASCCHANNEL.note),a
	ld a,(ix+ASCCHANNEL.basenoise)
	ld (ix+ASCCHANNEL.noise),a
	ld a,(ix+ASCCHANNEL.slideframes)
	dec a
	jp p,.keepslide
	xor a
	ld (ix+ASCCHANNEL.slide),a
	ld (ix+ASCCHANNEL.slide+1),a
.keepslide
	bit 0,c
	jr nz,.keepsample
	xor a
	ld (ix+ASCCHANNEL.volumeoffset),a
	ld (ix+ASCCHANNEL.toneoffset),a
	ld (ix+ASCCHANNEL.toneoffset+1),a
	ld (ix+ASCCHANNEL.leaveloop),a
	inc a
	ld (ix+ASCCHANNEL.isplaying),a
	ld de,(ix+ASCCHANNEL.sample)
	ld (ix+ASCCHANNEL.sampleline),de
.keepsample
	bit 1,c
	jr nz,.keepornament
	ld (ix+ASCCHANNEL.noteoffset),0
	ld de,(ix+ASCCHANNEL.ornament)
	ld (ix+ASCCHANNEL.ornamentline),de
.keepornament
	ld a,(ix+ASCCHANNEL.envelope)
	or a
	jr z,.rowdone
	ld a,(hl)
	inc hl
	ld (VARS1+VRS.AYREGS+Env),a
.rowdone
	ld (ix+ASCCHANNEL.address),hl
	ld a,(ix+ASCCHANNEL.rowstowait)
	ld (ix+ASCCHANNEL.rowsleft),a
	ret

ascchangevolume
;a = 1 or -1
;ix = channel
	add a,(ix+ASCCHANNEL.volumeoffset)
	cp 16
	ret z
	cp -16
	ret z
	ld (ix+ASCCHANNEL.volumeoffset),a
	ret

ascgetnoisestep
;c = first byte of the line
;out: a = signed step
	ld a,c
	and 31
	xor 16
	sub 16
	ret

ascsound
;plays the next line of the sample and ornament
;ix = channel
;iy = address of its tone period
;out: a = volume register
	ld a,(ix+ASCCHANNEL.isplaying)
	or a
	ret z
	ld a,(ix+ASCCHANNEL.volumeslideleft)
	or a
	jr z,.volumeslidedone
	sub 8
	cp 8
	jr nc,.nostep
	rra
	sbc a,a
	add a,a
	inc a
	call ascchangevolume
	ld a,(ix+ASCCHANNEL.volumeslide)
.nostep
	ld (ix+ASCCHANNEL.volumeslideleft),a
.volumeslidedone
	ld hl,(ix+ASCCHANNEL.sampleline)
	ld c,(hl)
	bit 7,c
	jr z,.nosampleloopstart
	ld (ix+ASCCHANNEL.sampleloop),hl
.nosampleloopstart
	inc hl
	ld e,(hl)
	inc hl
	ld b,(hl)
	inc hl
;b = volume, mixer and command, c = flags and noise step, e = tone step
	bit 6,c
	jr z,.nosampleloop
	ld a,(ix+ASCCHANNEL.leaveloop)
	or a
	jr nz,.nosampleloop
	ld hl,(ix+ASCCHANNEL.sampleloop)
	jr .hasnextline
.nosampleloop
	bit 5,c
	jr z,.hasnextline
	ld (ix+ASCCHANNEL.isplaying),0
.hasnextline
	ld (ix+ASCCHANNEL.sampleline),hl
	ld a,e
	add a,a
	sbc a,a
	ld d,a
	ld hl,(ix+ASCCHANNEL.toneoffset)
	add hl,de
	ld (ix+ASCCHANNEL.toneoffset),hl
;mixer
	ld a,b
	and %1001
	add a,a
	add a,a
	ld hl,VARS1+VRS.AYREGS+Mixer
	or (hl)
	ld (hl),a
;command
	call ascgetnoisestep
	ld d,a
	ld a,b
	and %1110
	cp %1010 ;envelope without noise
	ld a,d
	jr z,.changeenvelope
	add a,(ix+ASCCHANNEL.noise)
	ld (ix+ASCCHANNEL.noise),a
	jr .noisechanged
.changeenvelope
	ld hl,VARS1+VRS.AYREGS+Env
	add a,(hl)
	ld (hl),a
.noisechanged
	ld a,b
	and %110
	sub %100
	jr c,.volumechanged
	dec a
	call ascchangevolume
.volumechanged
;ornament
	ld hl,(ix+ASCCHANNEL.ornamentline)
	ld c,(hl)
	bit 7,c
	jr z,.noornamentloopstart
	ld (ix+ASCCHANNEL.ornamentloop),hl
.noornamentloopstart
	inc hl
	ld a,(hl)
	inc hl
	add a,(ix+ASCCHANNEL.noteoffset)
	ld (ix+ASCCHANNEL.noteoffset),a
	bit 6,c
	jr z,.noornamentloop
	ld hl,(ix+ASCCHANNEL.ornamentloop)
.noornamentloop
	ld (ix+ASCCHANNEL.ornamentline),hl
	call ascgetnoisestep
	add a,(ix+ASCCHANNEL.noise)
	ld (ix+ASCCHANNEL.noise),a
	bit 3,b
	jr nz,.noisedone
	add a,(ix+ASCCHANNEL.slide+1)
	and 31
	ld (VARS1+VRS.AYREGS+Noise),a
.noisedone
;tone
	ld a,(ix+ASCCHANNEL.note)
	add a,(ix+ASCCHANNEL.noteoffset)
	cp ASCNOTES
	jr c,.hasnote
	rla
	sbc a,a
	cpl
	and ASCNOTES-1
.hasnote
	call stgetperiod
	ld de,(ix+ASCCHANNEL.toneoffset)
	add hl,de
	ex de,hl
	call ascgetslide
	add hl,de
	ld (iy),hl
	ld a,(ix+ASCCHANNEL.slideframes)
	or a
	jr z,.slidedone
	jp m,.endlessslide
	dec (ix+ASCCHANNEL.slideframes)
.endlessslide
	ld hl,(ix+ASCCHANNEL.slide)
	ld de,(ix+ASCCHANNEL.slidestep)
	add hl,de
	ld (ix+ASCCHANNEL.slide),hl
.slidedone
;volume
	ld a,b
	rrca
	rrca
	rrca
	rrca
	and 15
	add a,(ix+ASCCHANNEL.volumeoffset)
	jp p,.notnegative
	xor a
.notnegative
	cp 16
	jr c,$+4
	ld a,15
	ld d,a
	ld c,b
	ld b,(ix+ASCCHANNEL.volume)
	inc b
	xor a
	add a,d
	djnz $-1
	rrca
	rrca
	rrca
	rrca
	and 15
	bit 2,c
	ret nz
	bit 1,c
	ret z
	or (ix+ASCCHANNEL.envelope)
	ret
