; Standard MIDI File core for the GP MIDI players, moved here from the MIDI code of pt3.asm and moonmid
; 2026-12-21: fixed and refactored in GP style by Claude Opus (Anthropic) in Claude Code
;
; Header, track table, timing, event parsing, prescan, progress and the metadata in smfinfo.
; The player provides:
; smfchannelevent - b = status 0x80-0xEF, c = data 1, d = data 2 (3-byte events only), e = channel, ix = track
; smfsysexbyte    - d = byte; F0 packets give their F0 first, F7 packets give only their data
; Both may clobber everything except ix; they must not touch the memory stream or the 0x8000 page.
; common/rcp.asm uses the same two, and smfreset, smfsetdivision, smfsettempo and smfadvance from here.
; The player sets SMFMAXTRACKS (64 in the existing players), smftitlebuffer and smftitlelength (the buffer
; holds smftitlelength+1 bytes), and reserves "smfinfo SMFINFO" and "smfplayer SMFPLAYER" in its uninitialised data.
; smfload leaves the raw title in smftitlebuffer, zero-terminated, and an empty string when the file has none.

SMFDEFAULTTEMPO = 500000 ;microseconds per quarter note
SMFFRAMEuS = 20480 ;fudged: a Pentagon frame (71680 T at 3.5 MHz) instead of 1000000/VSYNC_FREQ = 20408, which played 0.35% slow

SMFMODENONE = 0
SMFMODEGM = 1
SMFMODEGS = 2
SMFMODEXG = 3

SMFFORMATRCP = 3

	struct SMFINFO
format ds 1 ;0-2, SMFFORMATRCP for the files of common/rcp.asm
trackcount ds 1 ;1..SMFMAXTRACKS, in RCP files the tracks that send something
division ds 2 ;the header word: ticks per quarter note, or SMPTE when bit 15 is set
mode ds 1 ;SMFMODE*: GS or XG wins over GM, otherwise the first reset found
tempo ds 3 ;microseconds per quarter note: the last tempo at tick 0 after smfload, then updated by playback
tempochanged ds 1 ;set by every tempo event in playback, the player clears it
titlelength ds 1 ;raw bytes in smftitlebuffer before its terminator, 0 = no title
	ends

	assert smftitlelength >= 1 && smftitlelength <= 255 ;smfscantitle counts the copy in b

	struct SMFTRACK
lastcommand ds 1
nexteventtick ds 4 ;28.4 fixed point, as the tick counter
streamoffset ds 4 ;bit 7 of the last byte is set when the track has ended
	ends

	struct SMFPLAYER
modepattern ds 2 ;prescan: smfmatchmode's position in smfmodepatterns, 0 = no match in this packet, 1 = at its first byte
tickcounter ds 4
ticksperupdate ds 4
ticksperqnoteXupdatelen ds 4
stepremainder ds 3 ;ticksperqnoteXupdatelen mod tempo, carried from frame to frame by smfadvance
stepfraction ds 3 ;the carried remainder plus negtempo; a carry out of its 24 bits adds one more unit
negtempo ds 3 ;2^24 - tempo
tracks ds SMFTRACK*SMFMAXTRACKS
	ends

smfload
;the file is in the memory stream (memorystreamloadfile)
;out: zf=1 if ready to play, zf=0 and hl = error string otherwise
	call smfreset
	call memorystreamstart
	ld b,smfheadersigsize
	ld de,smfheadersig
	call smfchecksignature
	ld hl,smfinvalidstr
	ret nz
	memory_stream_read_2 c,a
	ld (smfinfo.format),a
	ld b,a
	memory_stream_read_2 d,a
	ld (smfinfo.trackcount),a
	ld hl,smfunsupportedstr
	ld e,a
	ld a,c
	or d
	ret nz ;format or track count over 255
	ld a,2
	cp b
	sbc a,a
	ret nz ;format 3 and up
	ld a,e
	dec a
	add a,-SMFMAXTRACKS
	sbc a,a
	ret nz ;no tracks or more than SMFMAXTRACKS
	memory_stream_read_2 b,c
	call smfsetdivision
	call smfloadtracks
	ld hl,smfunsupportedstr
	ret nz
	call smfprescan
;rewind
	ld de,0
	ld hl,smfheadersigsize+6
	call memorystreamseek
	call smfloadtracks
	ld hl,smfunsupportedstr
	ret nz
	ld hl,SMFDEFAULTTEMPO%65536
	ld de,SMFDEFAULTTEMPO/65536
	call smfsettempo
	xor a
	ret

smfreset
;clears smfplayer, smfinfo and the title, and sets smfinfo.tempo to the default
	ld hl,smfplayer
	ld de,smfplayer+1
	ld bc,SMFPLAYER-1
	ld (hl),0
	ldir
	ld hl,smfinfo
	ld de,smfinfo+1
	ld bc,SMFINFO-1
	ld (hl),0
	ldir
	xor a
	ld (smftitlebuffer),a
	ld hl,SMFDEFAULTTEMPO%65536
	ld (smfinfo.tempo),hl
	ld a,SMFDEFAULTTEMPO/65536
	ld (smfinfo.tempo+2),a
	ret

smfsetdivision
;bc = ticks per quarter note
;smfsettempo has to be called afterwards
	ld (smfinfo.division),bc
	ld de,SMFFRAMEuS
	call uintmul16
	add hl,hl : rl de
	add hl,hl : rl de
	add hl,hl : rl de
	add hl,hl : rl de
	ld (smfplayer.ticksperqnoteXupdatelen+0),hl
	ld (smfplayer.ticksperqnoteXupdatelen+2),de
	ret

smfchecksignature
;b = byte count
;de = signature
;out: zf=1 if ok, zf=0 otherwise
	ld hl,(memorystreamcurrentaddr)
.loop	memory_stream_read_byte c
	ld a,(de)
	cp c
	ret nz
	inc de
	djnz .loop
	ld (memorystreamcurrentaddr),hl
	ret

smfloadtracks
;out: zf=1 if ok, zf=0 otherwise
	ld ix,smfplayer.tracks
	ld iy,(smfinfo.trackcount)
.loop	ld b,smftracksigsize
	ld de,smftracksig
	call smfchecksignature
	ret nz
	call memorystreamread4
	ld l,b
	ld h,c
	push hl
	ld e,a
	push de
	call memorystreamgetpos
	push de
	push hl
	ld hl,(memorystreamcurrentaddr)
	call smfreadvarint
	ld (memorystreamcurrentaddr),hl
	ex de,hl
	xor a
	add hl,hl : rl c : rla
	add hl,hl : rl c : rla
	add hl,hl : rl c : rla
	add hl,hl : rl c : rla
	ld (ix+SMFTRACK.nexteventtick+0),hl
	ld (ix+SMFTRACK.nexteventtick+2),c
	ld (ix+SMFTRACK.nexteventtick+3),a
	ld (ix+SMFTRACK.lastcommand),0 ;the rewind starts playback without a running status, as the prescan did
	call memorystreamgetpos
	ld (ix+SMFTRACK.streamoffset+0),hl
	ld (ix+SMFTRACK.streamoffset+2),de
	pop hl
	pop de
	pop bc
	add hl,bc
	ex de,hl
	pop bc
	adc hl,bc
	ex de,hl
	call memorystreamseek
	ld bc,SMFTRACK
	add ix,bc
	dec iyl
	jp nz,.loop
	ret

smfadvance
;advances the tick counter by one frame and updates the progress
;the step is the truncated quotient; the remainder adds up in stepfraction and gives one more unit (1/16 tick)
;whenever it reaches the tempo, so the average step is exact
	ld hl,(smfplayer.stepfraction+0)
	ld de,(smfplayer.stepremainder+0)
	add hl,de
	ld a,(smfplayer.stepfraction+2)
	ld c,a
	ld a,(smfplayer.stepremainder+2)
	adc a,c
	jr nc,.storefraction
	ld de,(smfplayer.negtempo+0)
	add hl,de
	ld c,a
	ld a,(smfplayer.negtempo+2)
	adc a,c ;no carry: the carried remainder stays below the tempo
	scf
.storefraction
	ld (smfplayer.stepfraction+0),hl
	ld (smfplayer.stepfraction+2),a
	ld hl,(smfplayer.tickcounter+0)
	ld de,(smfplayer.ticksperupdate+0)
	adc hl,de
	ld (smfplayer.tickcounter+0),hl
	ex de,hl
	ld hl,(smfplayer.tickcounter+2)
	ld bc,(smfplayer.ticksperupdate+2)
	adc hl,bc
	ld (smfplayer.tickcounter+2),hl
	ex de,hl
	call smfgetprogress.ticks
	jp updateprogress

smfplay
;one frame: advances the tick counter and handles every due event
;out: zf=1 when every track has ended, zf=0 otherwise
	call smfadvance
	ld ix,smfplayer.tracks
	ld a,(smfinfo.trackcount)
	ld b,a
	ld c,0
.trackloop
	bit 7,(ix+SMFTRACK.streamoffset+3)
	jr nz,.skiptrack
	ld c,255
	ld hl,(smfplayer.tickcounter+0)
	ld de,(ix+SMFTRACK.nexteventtick+0)
	sub hl,de
	ld hl,(smfplayer.tickcounter+2)
	ld de,(ix+SMFTRACK.nexteventtick+2)
	sbc hl,de
	jr c,.skiptrack
	push bc
	call smfplaytrack
	pop bc
.skiptrack
	ld de,SMFTRACK
	add ix,de
	djnz .trackloop
	ld a,c
	or a
	ret

smfgetprogress
;out: a = progress for updateprogress
	ld hl,(smfplayer.tickcounter+0)
	ld de,(smfplayer.tickcounter+2)
.ticks
;dehl = ticks
	ld a,e
	add hl,hl : rla
	add hl,hl : rla
	ret

smfreadvarint
;hl = memory stream addr
;out: cde = number, hl = memory stream addr
	ld de,0
	ld c,0
.loop	memory_stream_read_byte b
.addbyte ;b = a byte already read, cde = the number so far
	ld a,e
	rrca
	xor b
	and 0x80
	xor b
	rr c
	rr de
	ld c,d
	ld d,e
	ld e,a
	bit 7,b
	jr nz,.loop
	ret

	macro smfreadevent playback
;ix = track
;hl = memory stream address
;playback = 1 sends the events to the player and goes on with .eventloop while the next one is due,
;0 only walks over one event (prescan)
	if playback
	ld b,(hl) ;.eventloop has checked the page
	inc hl
	else
	memory_stream_read_byte b
	endif
	bit 7,b
	jr z,.runningstatus
	memory_stream_read_byte c
	jr .gotcommand
.runningstatus
	ld c,b
	ld b,(ix+SMFTRACK.lastcommand)
.gotcommand
	ld a,b
	rrca
	rrca
	rrca
	rrca
	and 7
	ld e,a
	add a,a
	add a,e
	ld (.commandtable),a
.commandtable=$+1
	jr $
	jp .read3 ; 8 Note Off
	jp .read3 ; 9 Note On
	jp .read3 ; A Polyphonic Pressure
	jp .read3 ; B Control Change
	jp .read2 ; C Program Change
	jp .read2 ; D Channel Pressure
	jp .read3 ; E Pitch Bend
;;;;;;;;;;;;;;;;;;; F System
	ld a,b
	cp 0xff
	jr z,.meta
	cp 0xf0
	jr z,.sysex
	cp 0xf7 ;a sysex continuation or escape: only its data is sent
	jp nz,.finalize
.sysex
;c = the first byte of the data length
	if playback
	cp 0xf0
	jr nz,.sysexlength
	push bc
	ld (memorystreamcurrentaddr),hl
	ld d,a
	call smfsysexbyte
	ld hl,(memorystreamcurrentaddr)
	pop bc
.sysexlength
	else
;the mode resets are matched in F0 packets only, an F7 packet can't be told from an escape
	cp 0xf0
	ld de,1
	jr z,$+3
	dec e
	ld (smfplayer.modepattern),de
	endif
	ld b,c
	ld de,0
	ld c,0
	call smfreadvarint.addbyte ;the data length, a sysex over 64 KB isn't supported
.sysexloop
	ld a,d
	or e
	jr z,.skipdone
	dec de
	memory_stream_read_byte a
	if playback
	push de
	ld (memorystreamcurrentaddr),hl
	ld d,a
	call smfsysexbyte
	ld hl,(memorystreamcurrentaddr)
	pop de
	else
	call smfmatchmode
	endif
	jr .sysexloop
.meta
	ld a,c
	cp 0x2f
	jr z,.endoftrack
	cp 0x51
	jr z,.tempo
	if !playback
	cp 0x03
	jr z,.title
	endif
	call smfreadvarint
.skip
;de = byte count
	ld a,e
	or d
	jr z,.skipdone
	ld a,e
	dec de
	inc d
	ld c,d
	ld b,a
.skiploop
	bit 6,h
	call nz,memorystreamnextpage
	inc hl
	djnz .skiploop
	dec c
	jr nz,.skiploop
.skipdone
	ld (memorystreamcurrentaddr),hl
	jr .finalize
.endoftrack
	set 7,(ix+SMFTRACK.streamoffset+3)
	ret
.tempo
	call smfreadvarint
	if playback
	memory_stream_read_byte a
	memory_stream_read_byte d
	memory_stream_read_byte e
	ld (memorystreamcurrentaddr),hl
	ex de,hl
	ld (smfinfo.tempo+0),hl
	ld (smfinfo.tempo+2),a
	ld e,a
	ld d,0
	ld a,255
	ld (smfinfo.tempochanged),a
	push ix
	call smfsettempo
	pop ix
	jr .finalize
	else
;playback starts at the default tempo, smfinfo gets the one it has after tick 0
	ld a,(ix+SMFTRACK.nexteventtick+0)
	or (ix+SMFTRACK.nexteventtick+1)
	or (ix+SMFTRACK.nexteventtick+2)
	or (ix+SMFTRACK.nexteventtick+3)
	ld de,3
	jr nz,.skip
	memory_stream_read_byte a
	ld (smfinfo.tempo+2),a
	memory_stream_read_byte a
	ld (smfinfo.tempo+1),a
	memory_stream_read_byte a
	ld (smfinfo.tempo+0),a
	jr .skipdone
.title
	call smfreadvarint
	call smfscantitle
	jr .skip
	endif
.read3
	memory_stream_read_byte d
.read2
;only channel events set the running status, so a data byte after a meta or sysex continues the last channel event
	ld (ix+SMFTRACK.lastcommand),b
	ld (memorystreamcurrentaddr),hl
	if playback
	ld a,b
	and 0x0f
	ld e,a
	call smfchannelevent
	endif
.finalize
	ld hl,(memorystreamcurrentaddr)
	if playback
	memory_stream_read_byte b
	ld a,b
	or a
	jp z,.eventloop ;no delta: the next event is due too
	jp m,.longdelta
	ld (memorystreamcurrentaddr),hl
	add a,a
	ld l,a
	ld h,0
	ld b,h
	ld c,h
	add hl,hl
	add hl,hl
	add hl,hl
	jr .adddelta
.longdelta
	ld de,0
	ld c,e
	call smfreadvarint.addbyte
	else
	call smfreadvarint
	endif
	ld (memorystreamcurrentaddr),hl
	ex de,hl
	xor a
	add hl,hl : rl c : rla
	add hl,hl : rl c : rla
	add hl,hl : rl c : rla
	add hl,hl : rl c : rla
	ld b,a
.adddelta ;bchl = delta in 28.4
	ld de,(ix+SMFTRACK.nexteventtick+0)
	add hl,de
	ld (ix+SMFTRACK.nexteventtick+0),hl
	if playback
	ex de,hl
	endif
	ld hl,(ix+SMFTRACK.nexteventtick+2)
	adc hl,bc
	ld (ix+SMFTRACK.nexteventtick+2),hl
	endm

smfplaytrack
;ix = track with a due event
;handles all its due events; the end of the track returns from smfreadevent, its position isn't needed any more
	ld hl,(ix+SMFTRACK.streamoffset+0)
	ld de,(ix+SMFTRACK.streamoffset+2)
	call memorystreamseek
.eventloop
;hl = memory stream address of a due event
;stored after the page check, because F1-FE events read their delta from this address again
	bit 6,h
	call nz,memorystreamnextpage
	ld (memorystreamcurrentaddr),hl
	smfreadevent 1
	ld bc,hl ;bcde = tick of the next event
	ld hl,(smfplayer.tickcounter+0)
	or a
	sbc hl,de
	ld hl,(smfplayer.tickcounter+2)
	sbc hl,bc
	ld hl,(memorystreamcurrentaddr)
	jp nc,.eventloop
	call memorystreamgetpos
	ld (ix+SMFTRACK.streamoffset+0),hl
	ld (ix+SMFTRACK.streamoffset+2),de
	ret

smfprescan
;walks every track to its end and sets the progress delta from the longest one
	ld ix,smfplayer.tracks
	ld a,(smfinfo.trackcount)
	ld b,a
	ld c,0
.trackloop
	push bc
	ld hl,(ix+SMFTRACK.streamoffset+0)
	ld de,(ix+SMFTRACK.streamoffset+2)
	call memorystreamseek
.eventloop
	call smfscanevent
	bit 7,(ix+SMFTRACK.streamoffset+3)
	jr z,.eventloop
	ld hl,(ix+SMFTRACK.nexteventtick+0)
	ld de,(ix+SMFTRACK.nexteventtick+2)
	call smfgetprogress.ticks
	pop bc
	cp c
	jr c,$+3
	ld c,a
	ld de,SMFTRACK
	add ix,de
	djnz .trackloop
	ld a,c
	jp setprogressdelta

smfscanevent
;ix = track
	ld hl,(memorystreamcurrentaddr)
	smfreadevent 0
	ret

smfscantitle
;de = length of an FF 03 meta, hl = memory stream address, ix = track
;copies the first non-empty one in track 0 to smftitlebuffer, cut to smftitlelength bytes
;out: de = bytes left to skip, hl = memory stream address
	ld a,(smfinfo.titlelength)
	or a
	ret nz
	ld a,d
	or e
	ret z
	ld a,ixl
	cp smfplayer.tracks%256
	ret nz
	ld a,ixh
	cp smfplayer.tracks/256
	ret nz
	ld b,smftitlelength
	ld a,d
	or a
	jr nz,.cut
	ld a,e
	cp b
	jr nc,.cut
	ld b,e
.cut
	ld a,e
	sub b
	ld e,a
	jr nc,$+3
	dec d
	ld a,b
	ld (smfinfo.titlelength),a
	push de
	ld de,smftitlebuffer
.copyloop
	memory_stream_read_byte a
	ld (de),a
	inc de
	djnz .copyloop
	xor a
	ld (de),a
	pop de
	ret

smfmatchmode
;a = a data byte of an F0 packet
;keeps de and hl
	push hl
	ld c,a
	ld hl,(smfplayer.modepattern)
	ld a,h
	or a
	jr nz,.compare
	or l
	jr z,.done ;no reset can match in this packet
;the first byte picks the pattern
	ld hl,smfmodepatterns
	ld b,smfmodepatterncount
.selectloop
	ld a,c
	cp (hl)
	inc hl
	jr z,.selected
	inc hl
	inc hl
	djnz .selectloop
	jr .nomatch
.selected
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	jr .store
.compare
	ld a,c
	and (hl)
	inc hl
	cp (hl)
	inc hl
	jr nz,.nomatch
	ld a,(hl)
	or a
	jr nz,.store ;more bytes to match
	inc hl
	ld a,(smfinfo.mode)
	cp SMFMODEGS
	jr nc,.nomatch ;keep a GS or XG reset found earlier
	ld a,(hl)
	ld (smfinfo.mode),a
.nomatch
	ld hl,0
.store
	ld (smfplayer.modepattern),hl
.done
	pop hl
	ret

smfsettempo
;dehl = qnote duration in microseconds, 0 counts as 1 (uintdiv32 never returns for a zero divisor)
;uses the alternate registers, ix and iy
	ld a,d
	or e
	or h
	or l
	jr nz,$+3
	inc l
;negtempo = 2^24 - tempo, and the carried remainder restarts at 0
	push de
	push hl
	ex de,hl
	ld c,l
	ld hl,0
	or a
	sbc hl,de
	ld (smfplayer.negtempo+0),hl
	ld (smfplayer.stepfraction+0),hl
	ld a,0
	sbc a,c
	ld (smfplayer.negtempo+2),a
	ld (smfplayer.stepfraction+2),a
	pop hl
	pop de
	exx
	ld hl,(smfplayer.ticksperqnoteXupdatelen+0)
	ld de,(smfplayer.ticksperqnoteXupdatelen+2)
	call uintdiv32
	ld (smfplayer.ticksperupdate+0),hl
	ld (smfplayer.ticksperupdate+2),de
;the remainder is the dividend minus quotient*tempo, which uintdiv32 leaves in its .templo/.temphi slots
	ld hl,(smfplayer.ticksperqnoteXupdatelen+0)
	ld de,(uintdiv32.templo)
	or a
	sbc hl,de
	ld (smfplayer.stepremainder+0),hl
	ld hl,(smfplayer.ticksperqnoteXupdatelen+2)
	ld de,(uintdiv32.temphi)
	sbc hl,de
	ld a,l
	ld (smfplayer.stepremainder+2),a ;below the tempo, so it fits 24 bits
	ret

smfheadersig
	db "MThd",0,0,0,6
smfheadersigsize = $-smfheadersig
smftracksig
	db "MTrk"
smftracksigsize = $-smftracksig
smfmodepatterns
;the first data byte of each reset and the pattern for the rest
	db 0x7e
	dw smfmodegm
	db 0x41
	dw smfmodegs
	db 0x43
	dw smfmodexg
smfmodepatterncount = ($-smfmodepatterns)/3
;(mask, value) pairs, then 0 and the mode; mask 0x80 value 0 is any device number
smfmodegm
	db 0x80,0x00,0xff,0x09,0xfd,0x01,0,SMFMODEGM ;F0 7E dev 09 01 (GM2: 09 03)
smfmodegs
	db 0x80,0x00,0xff,0x42,0xff,0x12,0xff,0x40,0xff,0x00,0xff,0x7f,0,SMFMODEGS ;F0 41 dev 42 12 40 00 7F
smfmodexg
	db 0xf0,0x10,0xff,0x4c,0xff,0x00,0xff,0x00,0xff,0x7e,0xff,0x00,0,SMFMODEXG ;F0 43 1n 4C 00 00 7E 00
smfinvalidstr
	db "Invalid MIDI file!",0
smfunsupportedstr
	db "Unsupported MIDI file!",0
