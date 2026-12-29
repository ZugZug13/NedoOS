; Sound Tracker (STC) and Sound Tracker Pro (STP) player, uses the register buffer, note table and AY output of ptsplay.asm
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; Plays the files directly. The song is played once, then bit 7 of SETUP is set, as ptsplay does it.
; stplay is the common part of all formats, stcinit, stpinit and ascinit (ascplay.asm) set the addresses of the routines that differ.
; Follows the original players with these exceptions:
; - notes above 95 sound like note 95, the originals read behind their note tables
; - STC: missing samples and ornaments are ignored and the song ends at a missing pattern, the original searches on forever
; - STP: a sample or ornament that is shorter than the one before goes to its loop after a frame, the original plays what is behind it
;
; STC file, all offsets are from its start:
; 0  speed
; 1  offset of the positions: last position, then pattern number and transposition for each
; 3  offset of the ornaments: number and 32 notes each
; 5  offset of the patterns: number and offsets of the channels A, B and C each
; 7  text and size, not used
; 27 samples: number, 32 lines, loop position+1 (0 = no loop), loop length-1 each
; Sample line: bits 0-3 volume, bits 4-7 bits 8-11 of the tone offset; bits 0-4 noise, bit 5 add the tone offset, bit 6 no tone,
; bit 7 no noise; bits 0-7 of the tone offset
; Channel data: 00-5F note, 60-6F sample, 70-7F ornament, 80 sound off, 81 empty row, 82 ornament 0, 83-8E envelope shape 3-14 and
; period, A1-FE rows to wait after each row, FF end of the pattern. Notes, 80 and 81 end the row
;
; STP file:
; 0  speed
; 1  offset of the positions: number of positions, loop position, then offset in the pattern table and transposition for each
; 3  offset of the pattern table: addresses of the channels A, B and C for each pattern
; 5  offset of the ornament table: 16 addresses of loop position, size and notes
; 7  offset of the sample table: 15 addresses of loop position (negative = no loop), size and lines
; 9  number of addresses to relocate or 0, not used
; 10 "KSA SOFTWARE COMPILATION OF " and 25 characters of the title, or nothing
; then the first pattern. The original player adds its load address to the addresses in the tables, some files were saved after that
; Sample line: bits 0-3 volume, bit 4 no tone, bit 7 no noise; bit 0 envelope, bits 1-5 noise; tone offset (2 bytes)
; Some files start with the code of the original player, the song is behind it.
; Channel data: 00 end of the pattern, 01-60 note, 61-6F sample, 70-7F ornament, 80-BF rows to wait after each row, C0-CF envelope
; shape (0 = keep it) and period, D0-DF sound off, E0-EF empty row, F0 tone slide per frame, F1-FF attenuation. Notes, D0-EF end the row

STNOTES = 96

STCSAMPLES = 27 ;offset in the file
STCSAMPLELINES = 32
STCSAMPLELOOP = STCSAMPLELINES*3 ;offset in the sample
STCSAMPLESIZE = 1+STCSAMPLELOOP+2
STCORNAMENTSIZE = 1+STCSAMPLELINES
STCMAXSAMPLES = 16 ;also ornaments

STPID = 10 ;offset in the file, the first pattern is here if there is no title
STPTITLE = STPID+28
STPTITLELENGTH = 25
STPPLAYERSIZE = 0x768 ;code of the original player

STCENVELOPENEW = 1 ;its command hasn't been played yet
STCENVELOPERUNNING = 2
	assert STCENVELOPERUNNING == STCENVELOPENEW+1 ;stcsound tells them apart with dec a and inc
STPENVELOPEON = 16 ;bit of the volume register

	struct STCHANNEL
address ds 2 ;next byte in the pattern
sample ds 2 ;0 = none (STC)
ornament ds 2
note ds 1
sampleline ds 1 ;next line, also for the ornament in STC
linesleft ds 1 ;0 = silent. Otherwise STC: lines to play+1, STP: 1
rowstowait ds 1 ;after each row
rowsleft ds 1 ;to wait
envelope ds 1 ;0 = off, STCENVELOPENEW, STCENVELOPERUNNING or STPENVELOPEON
;only STP
ornamentline ds 1
attenuation ds 1
slidestep ds 1
slide ds 2
;only ASC
	ds 17 ;see ASCCHANNEL
	ends

	struct STPLAYER
speed ds 1
framesleft ds 1 ;to the next row
fileoffset ds 2 ;added to the addresses in the file
positions ds 2 ;pattern and transposition for each
patterns ds 2
ornaments ds 2
samples ds 2 ;STP
transposition ds 1
envelopeshape ds 1 ;STC: written to the AY in every frame if it isn't 0
envelopeperiod ds 1
channels ds STCHANNEL*3
	ends
	assert STPLAYER.envelopeperiod == STPLAYER.envelopeshape+1 ;stplay and stcreadrow access them together

stplayer = VARS1+VRS.ChanA ;ptsplay clears its variables for each of its songs
	assert VRS.ChanA+STPLAYER <= VRS.AYREGS ;stplayer needs another place if it grows

stinit
;hl = stcinit, stpinit or ascinit
;MDLADDR = file, ix = its size
;out: cf=1 if the song is ready to play, cf=0 otherwise
	ld (.initformat),hl
	ld hl,VARS
	ld de,VARS+1
	ld bc,VARS2-VARS-1
	ld (hl),b
	ldir
	xor a
	ld (SETUP),a
	ld bc,ix
	ld a,b
	cp MDLADDR/256 ;larger files don't fit in the buffer
	ret nc
.initformat=$+1
	call 0
	ret nc
	ld a,1
	ld (stplayer+STPLAYER.framesleft),a
	ld a,(stnextposition.lastposition)
	inc a
	call setprogressdelta
	ld hl,VARS1+VRS.CurPos
	ld (hl),-1
	call stsetposition
	ccf
	ret

streadheader
;reads the part of the header that is the same in STC and STP
;bc = file size
;out: cf=1 if it is valid, a = first byte of the positions, de = address behind it, bc = file size, hl = address of the next offset in the header
	push bc
	ld hl,.firstoctave
	call stcreatenotetable
	pop bc
	ld a,(MDLADDR+6)
	cp 0xc3 ;third jp of the original STP player. In a song it's the high byte of an offset, which can't be that large
	jr nz,.hassong
;move the song to the start
	ld hl,-STPPLAYERSIZE
	add hl,bc
	ret nc
	push hl
	ld hl,MDLADDR+STPPLAYERSIZE
	ld de,MDLADDR
	ldir
	pop bc
.hassong
	ld a,(MDLADDR)
	cp 1
	ccf
	ret nc
	ld (stplayer+STPLAYER.speed),a
	ld hl,MDLADDR+1
	call stgetpointer
	ret nc
	ld a,(de)
	inc de
	ret
.firstoctave ;the periods of Sound Tracker, not the same as the ST table of PT3
	dw 0x0ef8,0x0e10,0x0d60,0x0c80,0x0bd8,0x0b28,0x0a88,0x09f0,0x0960,0x08e0,0x0858,0x07e0

stcinit
;bc = file size
;out: cf=1 if the header is valid, cf=0 otherwise
	call streadheader
	ret nc
	ld (stnextposition.lastposition),a
	ld (stplayer+STPLAYER.positions),de
	call stgetpointer
	ret nc
	ld (stplayer+STPLAYER.ornaments),de
	call stgetpointer
	ret nc
	ld (stplayer+STPLAYER.patterns),de
	ld hl,MDLADDR
	ld (stplayer+STPLAYER.fileoffset),hl
	ld hl,stcispatternend
	ld (stplay.ispatternend),hl
	ld hl,stcfindpattern
	ld (stsetposition.findpattern),hl
	ld hl,stcreadrow
	ld (stplay.readchannelrow),hl
	ld hl,stcsound
	ld (stplay.playchannel),hl
	ld ix,stplayer+STPLAYER.channels
	ld b,3
.channelloop
	push bc
	ld hl,(stplayer+STPLAYER.ornaments)
	inc hl
	ld (ix+STCHANNEL.ornament),hl ;in case there is no ornament 0
	xor a
	call stcsetornament
	ld bc,STCHANNEL
	add ix,bc
	pop bc
	djnz .channelloop
	scf
	ret

stpinit
;bc = file size
;out: cf=1 if the header is valid, cf=0 otherwise
	call streadheader
	ret nc
	sub 1
	ccf
	ret nc
	ld (stnextposition.lastposition),a
	inc de
	ld (stplayer+STPLAYER.positions),de
	call stgetpointer
	ret nc
	ld (stplayer+STPLAYER.patterns),de
	call stgetpointer
	ret nc
	ld (stplayer+STPLAYER.ornaments),de
	call stgetpointer
	ret nc
	ld (stplayer+STPLAYER.samples),de
	ld hl,.idstr
	ld de,MDLADDR+STPID
	ld b,.idstrend-.idstr
.idloop
	ld a,(de)
	cp (hl)
	jr nz,.notitle
	inc de
	inc hl
	djnz .idloop
	ld de,MDLADDR+STPTITLE
	ld b,STPTITLELENGTH
	call settitle
	ld hl,MDLADDR+STPTITLE+STPTITLELENGTH
	jr .hasfirstpattern
.notitle
	ld hl,MDLADDR+STPID
.hasfirstpattern
;hl = address of the first pattern, all addresses in the file differ from the real ones by the same amount
	ld de,(stplayer+STPLAYER.patterns)
	ex de,hl
	ld bc,(hl)
	ex de,hl
	or a
	sbc hl,bc
	ld (stplayer+STPLAYER.fileoffset),hl
	ld hl,stpispatternend
	ld (stplay.ispatternend),hl
	ld hl,stpfindpattern
	ld (stsetposition.findpattern),hl
	ld hl,stpreadrow
	ld (stplay.readchannelrow),hl
	ld hl,stpsound
	ld (stplay.playchannel),hl
	ld ix,stplayer+STPLAYER.channels
	ld b,3
.channelloop
	xor a
	call stpsetsample
	xor a
	call stpsetornament
	ld de,STCHANNEL
	add ix,de
	djnz .channelloop
	scf
	ret
.idstr
	db "KSA SOFTWARE"
.idstrend

stgetpointer
;hl = address of an offset in the file
;bc = file size
;out: cf=1 if the offset is inside the file, de = address in the file, hl = address behind the offset
	ld de,(hl)
	inc hl
	inc hl
	ex de,hl
	or a
	sbc hl,bc
	add hl,bc ;sets cf if the subtraction did
	set 7,h
	ex de,hl
	ret
	assert MDLADDR == 0x8000 ;stgetpointer adds it with set 7,h

stcreatenotetable
;hl = tone periods of the first octave
	ld de,NT_
	ld bc,12*2
	ldir
	ld hl,NT_
	ld b,STNOTES-12
.noteloop
	ld c,(hl)
	inc hl
	ld a,(hl)
	inc hl
	srl a
	rr c
	ex de,hl
	ld (hl),c
	inc hl
	ld (hl),a
	inc hl
	ex de,hl
	djnz .noteloop
	ret

stgetperiod
;a = note
;out: hl = tone period
;keeps bc, de
	cp STNOTES
	jr c,$+4
	ld a,STNOTES-1
	add a,a
	add a,NT_%256
	ld l,a
	adc a,NT_/256
	sub l
	ld h,a
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	ret

stnextposition
;out: cf=1 if the song has ended, cf=0 otherwise
	ld hl,VARS1+VRS.CurPos
	ld a,(hl)
.lastposition=$+1
	cp 0
	scf
	ret z
stsetposition
;hl = address of the position before
;out: cf=1 if the pattern doesn't exist, cf=0 otherwise
	inc (hl)
	ld l,(hl)
	ld h,0
	add hl,hl
	ld de,(stplayer+STPLAYER.positions)
	add hl,de
	ld c,(hl)
	inc hl
	ld a,(hl)
	ld (stplayer+STPLAYER.transposition),a
	ld a,c
	ld hl,(stplayer+STPLAYER.patterns)
.findpattern=$+1
	call 0
	scf
	ret nz
	ld ix,stplayer+STPLAYER.channels
	ld b,3
.channelloop
	ld de,(hl)
	inc hl
	inc hl
	push hl
	ld hl,(stplayer+STPLAYER.fileoffset)
	add hl,de
	ld (ix+STCHANNEL.address),hl
	pop hl
	ld de,STCHANNEL
	add ix,de
	djnz .channelloop
	or a
	ret

stplay
;plays one frame, called by the interrupt
	ld a,(SETUP)
	add a,a
	ret c ;the song has ended
	ld a,255
	ld (VARS1+VRS.AYREGS+EnvTp),a ;don't write the shape
	ld hl,stplayer+STPLAYER.framesleft
	dec (hl)
	jr nz,.playsounds
	ld a,(stplayer+STPLAYER.speed)
	ld (hl),a
;a pattern can only end when channel A has no rows to wait
	ld a,(stplayer+STPLAYER.channels+STCHANNEL.rowsleft)
	or a
	jr nz,.readrow
.ispatternend=$+1
	call 0
	jr nz,.readrow
	call stnextposition
	jr nc,.readrow
	ld hl,SETUP
	set 7,(hl)
	jp MUTE
.readrow
	ld ix,stplayer+STPLAYER.channels
	ld b,3
.rowloop
	push bc
	dec (ix+STCHANNEL.rowsleft)
.readchannelrow=$+1
	call m,0
	ld bc,STCHANNEL
	add ix,bc
	pop bc
	djnz .rowloop
.playsounds
	xor a
	ld (VARS1+VRS.AYREGS+Mixer),a
	ld ix,stplayer+STPLAYER.channels
	ld iy,VARS1+VRS.AYREGS+TonA
	ld de,VARS1+VRS.AYREGS+AmplA
	ld b,3
.soundloop
	push bc
	push de
	ld hl,VARS1+VRS.AYREGS+Mixer
	srl (hl) ;the routines set the bits of channel C
.playchannel=$+1
	call 0
	pop de
	ld (de),a
	inc de
	inc iy
	inc iy
	ld bc,STCHANNEL
	add ix,bc
	pop bc
	djnz .soundloop
	ld hl,(stplayer+STPLAYER.envelopeshape)
	ld a,l
	or a
	jp z,ROUT
	ld (VARS1+VRS.AYREGS+EnvTp),a
	ld a,h
	ld (VARS1+VRS.AYREGS+Env),a
	jp ROUT

stcispatternend
;out: zf=1 if the next position has to be played, zf=0 otherwise
	ld hl,(stplayer+STPLAYER.channels+STCHANNEL.address)
	ld a,(hl)
	inc a
	ret

stcfindpattern
;a = pattern number
;hl = address of the patterns
;out: zf=1 and hl = address of its channels if found, zf=0 otherwise
	ld de,3*2
	ld b,d
stcfind
;a = number to find
;b = number of entries, 0 = 256
;hl = address of the first entry
;de = size of an entry-1
;out: zf=1 and hl = address behind the number if found, zf=0 otherwise
	cp (hl)
	inc hl
	ret z
	add hl,de
	djnz stcfind
	ret

stcsetornament
;a = ornament number
;ix = channel
;keeps hl
	push hl
	ld hl,(stplayer+STPLAYER.ornaments)
	ld de,STCORNAMENTSIZE-1
	ld b,STCMAXSAMPLES
	call stcfind
	jr nz,.notfound
	ld (ix+STCHANNEL.ornament),hl
.notfound
	pop hl
	ret

stcreadrow
;ix = channel
	ld hl,(ix+STCHANNEL.address)
.commandloop
	ld a,(hl)
	inc hl
	cp STNOTES
	jr c,.note
	sub 0x70
	jr c,.sample
	cp 0x10
	jr c,.ornament
	sub 0x80-0x70
	jr z,.soundoff
	dec a
	jr z,.rowdone
	dec a
	jr z,.ornament
	cp 0x8f-0x82
	jr c,.envelope
	sub 0xa1-0x82
	jr nc,$+3
	xor a
	ld (ix+STCHANNEL.rowstowait),a
	jr .commandloop
.sample
	add a,0x10
	push hl
	ld hl,MDLADDR+STCSAMPLES
	ld de,STCSAMPLESIZE-1
	ld b,STCMAXSAMPLES
	call stcfind
	jr nz,.samplenotfound
	ld (ix+STCHANNEL.sample),hl
.samplenotfound
	pop hl
	jr .commandloop
.ornament
	call stcsetornament
	ld (ix+STCHANNEL.envelope),0
	jr .commandloop
.envelope
	add a,2
	ld e,a
	ld d,(hl)
	inc hl
	ld (stplayer+STPLAYER.envelopeshape),de
	xor a
	call stcsetornament
	ld (ix+STCHANNEL.envelope),STCENVELOPENEW
	jr .commandloop
.note
	ld (ix+STCHANNEL.note),a
	ld (ix+STCHANNEL.sampleline),0
	ld a,STCSAMPLELINES+1
.soundoff
	ld (ix+STCHANNEL.linesleft),a
.rowdone
	ld (ix+STCHANNEL.address),hl
	ld a,(ix+STCHANNEL.rowstowait)
	ld (ix+STCHANNEL.rowsleft),a
	ret

stcsound
;plays the next line of the sample
;ix = channel
;iy = address of its tone period
;out: a = volume register
	ld a,(ix+STCHANNEL.linesleft)
	or a
	ret z
	dec a
	ld (ix+STCHANNEL.linesleft),a
	ret z
	ld hl,(ix+STCHANNEL.sample)
	ld b,a
	ld a,h
	or a
	ret z
	ld a,(ix+STCHANNEL.sampleline)
	dec b
	jr nz,.hasline
;the last line of the sample isn't played, the loop starts instead of it
	push hl
	ld de,STCSAMPLELOOP
	add hl,de
	ld a,(hl)
	inc hl
	ld b,(hl)
	pop hl
	dec a
	jp m,.sampleend
	inc b
	inc b
	ld (ix+STCHANNEL.linesleft),b
	jp z,.sampleend
	and STCSAMPLELINES-1
.hasline
	ld c,a
	ld b,0
	inc a
	and STCSAMPLELINES-1
	ld (ix+STCHANNEL.sampleline),a
	add hl,bc
	add hl,bc
	add hl,bc
	ld a,(hl)
	ld (.volume),a
	rrca
	rrca
	rrca
	rrca
	and 15
	ld d,a
	inc hl
	ld b,(hl)
	inc hl
	ld e,(hl)
;de = tone offset, b = noise and flags, c = line
	ld hl,VARS1+VRS.AYREGS+Mixer
	bit 6,b
	jr z,$+4
	set 2,(hl)
	bit 7,b
	jr z,.hasnoise
	set 5,(hl)
	jr .noisedone
.hasnoise
	ld a,b
	and 31
	ld (VARS1+VRS.AYREGS+Noise),a
.noisedone
	push bc
	ld hl,(ix+STCHANNEL.ornament)
	ld b,0
	add hl,bc
	pop bc
	ld a,(hl)
	add a,(ix+STCHANNEL.note)
	ld hl,stplayer+STPLAYER.transposition
	add a,(hl)
	call stgetperiod
	bit 5,b
	jr nz,.addoffset
	or a
	sbc hl,de
	jr .toneready
.addoffset
	add hl,de
.toneready
	ld (iy),hl
;an envelope that was played before also cancels a new one of another channel
	ld b,0
	ld a,(ix+STCHANNEL.envelope)
	or a
	jr z,.envelopedone
	ld b,16
	dec a
	jr z,.newenvelope
	xor a
	ld (stplayer+STPLAYER.envelopeshape),a
	jr .envelopedone
.newenvelope
	inc (ix+STCHANNEL.envelope)
.envelopedone
.volume=$+1
	ld a,0
	and 15
	or b
	ret
.sampleend
	xor a
	ld (ix+STCHANNEL.linesleft),a
	ret

stpispatternend
;all three channels have to be at the end, some have fewer rows than others
;out: zf=1 if the next position has to be played, zf=0 otherwise
	ld hl,(stplayer+STPLAYER.channels+STCHANNEL.address)
	ld a,(hl)
	ld hl,(stplayer+STPLAYER.channels+STCHANNEL+STCHANNEL.address)
	or (hl)
	ld hl,(stplayer+STPLAYER.channels+STCHANNEL*2+STCHANNEL.address)
	or (hl)
	ret

stpfindpattern
;a = offset in the pattern table
;hl = address of the table
;out: zf=1, hl = address of the channels
	ld e,a
	ld d,0
	add hl,de
	cp a
	ret

stpsetsample
;a = sample number
;ix = channel
;keeps b, hl
	push hl
	ld hl,(stplayer+STPLAYER.samples)
	call stpgetaddress
	ld (ix+STCHANNEL.sample),hl
	pop hl
	ret

stpsetornament
;a = ornament number
;ix = channel
;keeps b, hl
	push hl
	ld hl,(stplayer+STPLAYER.ornaments)
	call stpgetaddress
	ld (ix+STCHANNEL.ornament),hl
	pop hl
	ret

stpgetaddress
;a = number of the entry
;hl = address of the table
;out: hl = address of the sample or ornament
;keeps b
	add a,a
	ld e,a
	ld d,0
	add hl,de
	ld de,(hl)
	ld hl,(stplayer+STPLAYER.fileoffset)
	add hl,de
	ret

stpreadrow
;ix = channel
	ld hl,(ix+STCHANNEL.address)
.commandloop
	ld a,(hl)
	or a
	jr z,.patternend
	inc hl
	cp STNOTES+1
	jr c,.note
	sub 0x70
	jr c,.sample
	cp 0x10
	jr c,.ornament
	sub 0x80-0x70
	cp 0x40
	jr c,.rowstowait
	sub 0xc0-0x80
	cp 0x10
	jr c,.envelope
	sub 0xd0-0xc0
	cp 0x10
	jr c,.soundoff
	sub 0xe0-0xd0
	cp 0x10
	jr c,.rowdone
	sub 0xf0-0xe0
	jr z,.slide
	dec a
	ld (ix+STCHANNEL.attenuation),a
	jr .commandloop
.sample
	add a,0x70-0x61
	call stpsetsample
	jr .commandloop
.ornament
	call stpsetornament
	ld (ix+STCHANNEL.envelope),0
.stopslide
	ld (ix+STCHANNEL.slidestep),0
	jr .commandloop
.rowstowait
	ld (ix+STCHANNEL.rowstowait),a
	jr .commandloop
.envelope
	or a
	jr z,.sameenvelope
	ld (VARS1+VRS.AYREGS+EnvTp),a
	ld a,(hl)
	ld (VARS1+VRS.AYREGS+Env),a
.sameenvelope
	inc hl
	ld de,.emptyornament
	ld (ix+STCHANNEL.ornament),de
	ld (ix+STCHANNEL.ornamentline),0
	ld (ix+STCHANNEL.envelope),STPENVELOPEON
	jr .stopslide
.slide
	ld a,(hl)
	inc hl
	ld (ix+STCHANNEL.slidestep),a
	jr .commandloop
.patternend
	ld (ix+STCHANNEL.address),hl
	ld (ix+STCHANNEL.rowsleft),a ;look again in the next row
	ret
.note
	dec a
	ex de,hl
	ld hl,stplayer+STPLAYER.transposition
	add a,(hl)
	ex de,hl
	ld (ix+STCHANNEL.note),a
	xor a
	ld (ix+STCHANNEL.sampleline),a
	ld (ix+STCHANNEL.ornamentline),a
	ld (ix+STCHANNEL.slide),a
	ld (ix+STCHANNEL.slide+1),a
	inc a
	jr .setsound
.soundoff
	xor a
.setsound
	ld (ix+STCHANNEL.linesleft),a
.rowdone
	ld (ix+STCHANNEL.address),hl
	ld a,(ix+STCHANNEL.rowstowait)
	ld (ix+STCHANNEL.rowsleft),a
	ret
.emptyornament
	db 0,1,0

stpsound
;plays the next line of the sample and ornament
;ix = channel
;iy = address of its tone period
;out: a = volume register
	ld a,(ix+STCHANNEL.linesleft)
	or a
	jr nz,.playing
	ld hl,VARS1+VRS.AYREGS+Mixer
	set 2,(hl)
	set 5,(hl)
	ret
.playing
	ld a,(ix+STCHANNEL.slidestep)
	ld e,a
	add a,a
	sbc a,a
	ld d,a
	ld hl,(ix+STCHANNEL.slide)
	add hl,de
	ld (ix+STCHANNEL.slide),hl
	push hl
	ld hl,(ix+STCHANNEL.ornament)
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
	ld a,(ix+STCHANNEL.ornamentline)
	ld c,a
	ld b,0
	add hl,bc
	inc a
	cp d
	jr c,$+3
	ld a,e
	ld (ix+STCHANNEL.ornamentline),a
	ld a,(hl)
	add a,(ix+STCHANNEL.note)
	call stgetperiod
	pop de
	add hl,de
	push hl
	ld hl,(ix+STCHANNEL.sample)
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
	ld a,(ix+STCHANNEL.sampleline)
	ld c,a
	add hl,bc
	add hl,bc
	add hl,bc
	add hl,bc
	inc a
	cp d
	jr c,.hasnextline
	ld a,e
	bit 7,a
	jr z,.hasnextline
	ld (ix+STCHANNEL.linesleft),b ;this was the last one
.hasnextline
	ld (ix+STCHANNEL.sampleline),a
	ld bc,(hl)
	inc hl
	inc hl
	ld de,(hl)
	pop hl
	add hl,de
	ld (iy),hl
;c = volume and flags, b = noise and envelope flag
	ld hl,VARS1+VRS.AYREGS+Mixer
	bit 4,c
	jr z,$+4
	set 2,(hl)
	bit 7,c
	jr z,.hasnoise
	set 5,(hl)
	jr .noisedone
.hasnoise
	ld a,b
	rrca
	and 31
	ld (VARS1+VRS.AYREGS+Noise),a
.noisedone
	ld a,c
	and 15
	sub (ix+STCHANNEL.attenuation)
	jr nc,$+3
	xor a
	bit 0,b
	ret z
	or (ix+STCHANNEL.envelope)
	ret
