; Recomposer (RCP, R36, SC5) core for the GP MIDI players, next to common/smf.asm
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; References for the file format and the playback rules:
; RCPFormat.txt and rcp2mid.c by Valley Bell, https://github.com/ValleyBell/MidiConverters
; STed2 (2002-10-19), rcptomid.c by Daisuke Nagano, http://sted2.sourceforge.net/
; TiMidity++, rcp.c by Masanao Izumo, http://timidity.sourceforge.net/
; They disagree in some details. The output was compared with the MIDI files that rcp2mid and STed2 make of the same songs.
;
; Plays RCP v2 files directly. midsongload and midsongplay pick the format, the player calls them instead of smfload and smfplay.
; Uses the tick counter, tempo, smfinfo and the backend calls of smf.asm, which has to be included too.
; The player reserves "rcpplayer RCPPLAYER" in its uninitialised data.
; With "define RCPSYSEX" before the include the sysex commands are played too. Otherwise they are ignored except for the GS drum
; channels, and the player provides:
; smfdrumchannel - d = 0 for a melodic channel, otherwise a drum channel, e = channel; may clobber everything except ix
;
; The file has a header, then the tracks: a header of 44 bytes and events of 4 bytes (command, delay, two parameters).
; Tracks and events are always at offset 4*n+2, n is called position here: 16 bits are enough for files of 256 KB.
; Ticks are 16 bits and wrap around, delays and note lengths are single bytes, so the sign of a difference is always right.
;
; Port B (channels 17-32) is silent. An endless loop is played twice, then the song ends, see rcpfindend.

RCPMAXTRACKS = 36
RCPDEFAULTTRACKS = 18 ;for a track count of 0
RCPMAXLOOPS = 8 ;nested loops in a track
RCPMAXNOTES = 64 ;sounding notes in all tracks, more aren't played
RCPMAXTIMEBASE = 480
RCPMAXWALKEVENTS = 65535 ;per track, rcpfindend stops there
RCPTRACKHEADER = 44/4 ;in positions
RCPFIRSTTRACK = (0x586-2)/4
RCPTITLE = 0x20 ;offset in the file, padded with spaces
RCPTITLELENGTH = 64
	assert RCPTITLELENGTH <= smftitlelength ;rcpload copies all of it
RCPUSERSYSEX = 0x406+24 ;offset of the data of the first one, behind its name
RCPUSERSYSEXLENGTH = 24
RCPUSERSYSEXSTEP = 48
	assert RCPUSERSYSEXSTEP == 3*16 ;rcpsysex.user multiplies by it
RCPGSMODEL = 0x42 ;Roland model number of the GS devices

	struct RCPNOTE
next ds 2 ;next note of the track, 0 = none
endtick ds 2
key ds 1
channel ds 1
	ends
	assert RCPNOTE.next == 0 && RCPNOTE.endtick == 2 && RCPNOTE.key == 4 && RCPNOTE.channel == 5 ;stepped through with inc hl

	struct RCPLOOP
position ds 2 ;first event
returnposition ds 2 ;RCPTRACK.returnposition at the loop start
count ds 1 ;finished passes
	ends
	assert RCPLOOP.position == 0 && RCPLOOP.returnposition == 2 && RCPLOOP.count == 4 ;stepped through with inc hl

RCPTRACKON = 1 ;has a channel and isn't muted
RCPTRACKENDLESSBIT = 1 ;an endless loop has started its next pass
RCPTRACKMUTEDBIT = 2 ;muted in the track header, stays silent
RCPTRACKENDEDBIT = 7

	struct RCPTRACK
firstnote ds 2 ;sounding notes, sorted by the end tick, the same end in the order the ends were set
nexttick ds 2 ;tick of the next event
position ds 2 ;next event
endposition ds 2 ;behind the last event
headerposition ds 2 ;FC offsets count from here
returnposition ds 2 ;where a repeated measure returns to, 0 = not in one
channel ds 1 ;0-15
transposition ds 1 ;track and song together
flags ds 1
passbits ds 1 ;bit 0 for the outer loop and so on: 0 = the current pass has taken no time yet
loopdepth ds 1 ;number of active loops
loops ds RCPLOOP*RCPMAXLOOPS
rolanddevice ds 2 ;device and model number
rolandaddress ds 2 ;with RCPSYSEX bit 7 of the first byte is set until the song sets an address
yamahadevice ds 2 ;this pair and the next one are used only with RCPSYSEX (sjasmplus has no ifdef in a struct)
yamahaaddress ds 2 ;as rolandaddress
	ends
	assert RCPTRACK.yamahaaddress-RCPTRACK.rolanddevice == 6 ;the codes 88-8F in the messages at rcprolandsysex are offsets from rolanddevice
	assert RCPTRACK.firstnote == RCPNOTE.next ;the track is the list head, a note is found and inserted without a special case
	assert RCPTRACK < 128 ;ix+d

	struct RCPPLAYER
bpm ds 1
transposition ds 1
maxtracks ds 1
trackcount ds 1 ;all tracks in the file, smfinfo.trackcount has only those that send something
fileendposition ds 2
endtick ds 4 ;of the song, 28.4 fixed point as the tick counter
nowtick ds 2 ;integer part of the tick counter
freenotes ds 2 ;list of unused notes
trackheader ds 8
sysexparameters ds 2 ;of the current sysex command
sysexchannel ds 1
sysexsum ds 1
sysexstarted ds 1 ;0 = nothing has been sent yet
walktick ds 4;the rest is used only by rcpfindend
looptick ds 4*RCPMAXLOOPS ;start tick of each active loop
audible ds 1
tracks ds RCPTRACK*RCPMAXTRACKS
notes ds RCPNOTE*RCPMAXNOTES
	ends
	assert RCPPLAYER.sysexsum-RCPPLAYER.sysexparameters == 3 && RCPPLAYER.sysexsum-RCPPLAYER.sysexchannel == 1 ;rcpsysexdata.value counts back from the sum
	assert RCPPLAYER.sysexstarted == RCPPLAYER.sysexsum+1 ;rcpstartsysex clears both at once, rcpsysexdata.data steps with inc hl

ismidfile
;cde = file extension
;out: zf=1 if it is a MIDI or RCP file, zf=0 otherwise
;keeps cde, hl
	push hl
	ld hl,midextensions
	ld b,midextensioncount
.loop
	ld a,(hl)
	inc hl
	cp c
	jr nz,.skip2
	ld a,(hl)
	inc hl
	cp d
	jr nz,.skip1
	ld a,(hl)
	inc hl
	cp e
	jr z,.done
	jr .next
.skip2	inc hl
.skip1	inc hl
.next	djnz .loop
.done
	pop hl
	ret

midsongload
;the file is in the memory stream (memorystreamloadfile), its content picks the format, not the extension
;out: zf=1 if ready to play, zf=0 and hl = error string otherwise
	ld de,0
	ld h,d
	ld l,e
	call memorystreamseek
	ld a,(hl)
	ld hl,smfplay
	ld (midsongplay.playproc),hl
	cp 'R'
	jp nz,smfload
	ld hl,rcpplay
	ld (midsongplay.playproc),hl
	jr rcpload

midsongplay
;one frame
;out: zf=1 when the song has ended, zf=0 otherwise
.playproc=$+1
	jp 0

rcpload
;the first page of the file is at 0x8000, the memory stream is at its start
;out: zf=1 if ready to play, zf=0 and hl = error string otherwise
	call smfreset
	ld b,rcpsignaturesize
	ld de,rcpsignature
	call smfchecksignature
	jp nz,.unsupported
	ld hl,(memorystreamsize+0)
	ld de,(memorystreamsize+2)
	ld bc,2
	or a
	sbc hl,bc
	jr nc,$+3
	dec de
	ld a,d
	or a
	jp nz,.unsupported
	ld a,e
	cp 4
	jp nc,.unsupported ;the positions don't fit 16 bits
	rra : rr hl
	srl a : rr hl
	ld (rcpplayer.fileendposition),hl
;a file without a complete header has no tracks, so the size doesn't matter yet
	ld a,(0x8000+0x1c1)
	ld (rcpplayer.bpm),a
	ld a,(0x8000+0x1c5)
	ld (rcpplayer.transposition),a
	ld a,(0x8000+0x1e6)
	or a
	jr nz,$+4
	ld a,RCPDEFAULTTRACKS
	cp RCPMAXTRACKS
	jr c,$+4
	ld a,RCPMAXTRACKS
	ld (rcpplayer.maxtracks),a
	ld a,(0x8000+0x1c0)
	ld c,a
	ld a,(0x8000+0x1e7)
	ld b,a
	or c
	jr z,.unsupported
	ld hl,RCPMAXTIMEBASE
	sbc hl,bc
	jr c,.unsupported
	call smfsetdivision
	ld a,SMFFORMATRCP
	ld (smfinfo.format),a
;a title with non-ASCII characters is left out, GP shows the file name then
	ld hl,0x8000+RCPTITLE
	ld de,smftitlebuffer
	ld b,RCPTITLELENGTH
.titleloop
	ld a,(hl)
	or a
	jp m,.titledone
	ld (de),a
	inc hl
	inc de
	djnz .titleloop
	ld a,RCPTITLELENGTH
	ld (smfinfo.titlelength),a
.titledone
	call rcploadtracks
	ld a,(rcpplayer.trackcount)
	or a
	jr z,.unsupported
	call rcpfindend
	call rcploadtracks ;rewind
	ld hl,rcpplayer.notes
	ld (rcpplayer.freenotes),hl
	ld b,RCPMAXNOTES-1
.noteloop
	ld de,RCPNOTE
	ex de,hl
	add hl,de
	ex de,hl
	ld (hl),e
	inc hl
	ld (hl),d
	ex de,hl
	djnz .noteloop
	ld (hl),b
	inc hl
	ld (hl),b
	ld e,64
	call rcpsettempo
	xor a
	ret
.unsupported
	ld hl,rcpunsupportedstr
	or 1
	ret

rcploadtracks
;sets up all tracks and rcpplayer.trackcount, stops at the first one without a complete header
	xor a
	ld (rcpplayer.trackcount),a
	ld hl,rcpplayer.tracks
	ld de,rcpplayer.tracks+1
	ld bc,RCPTRACK*RCPMAXTRACKS-1
	ld (hl),a
	ldir
	ld ix,rcpplayer.tracks
	ld hl,RCPFIRSTTRACK
.trackloop
;hl = position of the track header
	ld (ix+RCPTRACK.headerposition),hl
	ld bc,RCPTRACKHEADER
	add hl,bc
	ret c
	ld (ix+RCPTRACK.position),hl
	ex de,hl
	ld hl,(rcpplayer.fileendposition)
	or a
	sbc hl,de
	ret c
	ld hl,(ix+RCPTRACK.headerposition)
	call rcpseek.position
	ld de,rcpplayer.trackheader
	ld bc,8
	call memorystreamread
;the size is a multiple of 4, its two low bits are bits 16 and 17
	ld hl,(rcpplayer.trackheader+0)
	xor a
	srl h : rr l : rra
	srl h : rr l : rra
	or h
	ld h,a
	ld bc,RCPTRACKHEADER
	sbc hl,bc
	ret c
	ld de,(ix+RCPTRACK.position)
	add hl,de
	jr nc,$+5
	ld hl,0xffff ;more than any file has, there is no next track
	push hl
	ld de,(rcpplayer.fileendposition)
	or a
	sbc hl,de
	jr nc,.cut
	add hl,de
	ex de,hl
.cut
	ld (ix+RCPTRACK.endposition),de
;channel: 0-15 port A, 16-31 port B, 255 none
	ld a,(rcpplayer.trackheader+4)
	ld c,a
	and 15
	ld (ix+RCPTRACK.channel),a
	ld b,1<<RCPTRACKMUTEDBIT
	ld a,(rcpplayer.trackheader+7)
	dec a ;only mode 1 is mute
	jr z,.hasflags
	ld b,0
	ld a,c
	cp 16
	jr nc,.hasflags
	ld b,RCPTRACKON
.hasflags
	ld (ix+RCPTRACK.flags),b
;transposition: 7 bits with sign, bit 7 marks a rhythm track, it ignores the song transposition too
	ld a,(rcpplayer.trackheader+5)
	add a,a
	jr c,.rhythm
	sra a
	ld hl,rcpplayer.transposition
	add a,(hl)
	ld (ix+RCPTRACK.transposition),a
.rhythm
	ld a,(rcpplayer.trackheader+6) ;start tick with sign
	ld (ix+RCPTRACK.nexttick+0),a
	rla
	sbc a,a
	ld (ix+RCPTRACK.nexttick+1),a
	ifdef RCPSYSEX
	ld hl,0x1610
	ld (ix+RCPTRACK.rolanddevice),hl
	ld h,0x4c
	ld (ix+RCPTRACK.yamahadevice),hl
	ld (ix+RCPTRACK.rolandaddress),0xff
	ld (ix+RCPTRACK.yamahaaddress),0xff
	endif
	ld bc,RCPTRACK
	add ix,bc
	ld hl,rcpplayer.trackcount
	inc (hl)
	ld a,(rcpplayer.maxtracks)
	cp (hl)
	pop hl
	jp nz,.trackloop
	ret

rcpfindend
;runs every track once without output to find the end of the song: the latest end of all tracks that can be heard at any time.
;A track ends after its last event, or after two passes of its endless loop. Shorter loops are repeated until the end
;out: rcpplayer.endtick, the progress delta is set, smfinfo.trackcount = tracks that can be heard and aren't empty,
;smfinfo.mode is set if there is a GS device
	ld hl,0
	ld (rcpplayer.endtick+0),hl
	ld (rcpplayer.endtick+2),hl
	xor a
	ld (rcpexecute.playmask),a
	ld ix,rcpplayer.tracks
	ld a,(rcpplayer.trackcount)
	ld b,a
.trackloop
	push bc
	call rcpseek
	ld hl,(ix+RCPTRACK.nexttick)
	ld (rcpplayer.walktick+0),hl
	add hl,hl
	sbc hl,hl
	ld (rcpplayer.walktick+2),hl
	ld a,(ix+RCPTRACK.flags)
	ld (rcpplayer.audible),a
	ld bc,RCPMAXWALKEVENTS
.eventloop
	push bc
	ld b,(ix+RCPTRACK.nexttick)
	ld c,(ix+RCPTRACK.loopdepth)
	push bc
	call rcpexecute
	pop bc
	ld a,(ix+RCPTRACK.loopdepth)
	dec a
	cp c
	call z,.storelooptick ;a loop start, it has no delay
	ld a,(ix+RCPTRACK.nexttick)
	sub b ;the delay
	ld hl,(rcpplayer.walktick+0)
	add a,l
	ld l,a
	jr nc,.storetick
	inc h
	jr nz,.storetick
	ld de,(rcpplayer.walktick+2)
	inc de
	ld (rcpplayer.walktick+2),de
.storetick
	ld (rcpplayer.walktick+0),hl
	ld hl,rcpplayer.audible
	ld a,(ix+RCPTRACK.flags)
	ld c,a
	or (hl)
	ld (hl),a
	ld a,c
	and (1<<RCPTRACKENDEDBIT)|(1<<RCPTRACKENDLESSBIT)
	pop bc
	jr nz,.trackdone
	dec bc
	ld a,b
	or c
	jr nz,.eventloop
.trackdone
;a = 1<<RCPTRACKENDLESSBIT if the track loops
;bc = events left, still RCPMAXWALKEVENTS if the first one has ended the track
	ld e,a
	inc bc
	ld a,b
	or c
	jr z,.empty
	ld a,(rcpplayer.audible)
	rra
	jr nc,.empty
	ld hl,smfinfo.trackcount
	inc (hl)
.empty
	ld a,e
	ld hl,(rcpplayer.walktick+0)
	ld de,(rcpplayer.walktick+2)
	cp 1<<RCPTRACKENDLESSBIT
	jr nz,.haslength
;the second pass: the end of the loop once more, minus its start
	add hl,hl : rl de
	push hl
	ld a,(ix+RCPTRACK.loopdepth)
	dec a
	call .getlooptick
	ld c,(hl)
	inc hl
	ld b,(hl)
	inc hl
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	ex (sp),hl ;(sp):bc = start of the loop
	or a
	sbc hl,bc
	ex de,hl
	pop bc
	sbc hl,bc
	ex de,hl
.haslength
;dehl = length, it can be negative
	ld a,(rcpplayer.audible)
	rra
	jr nc,.nexttrack
	bit 7,d
	jr nz,.nexttrack
	ld bc,(rcpplayer.endtick+0)
	or a
	sbc hl,bc
	ex de,hl
	ld bc,(rcpplayer.endtick+2)
	sbc hl,bc
	jr c,.nexttrack
	add hl,bc
	ex de,hl
	ld bc,(rcpplayer.endtick+0)
	add hl,bc
	jr nc,$+3
	inc de
	ld (rcpplayer.endtick+0),hl
	ld (rcpplayer.endtick+2),de
.nexttrack
	ld bc,RCPTRACK
	add ix,bc
	pop bc
	dec b
	jp nz,.trackloop
	ld a,RCPTRACKON
	ld (rcpexecute.playmask),a
	ld hl,(rcpplayer.endtick+0)
	ld de,(rcpplayer.endtick+2)
	add hl,hl : rl de
	add hl,hl : rl de
	add hl,hl : rl de
	add hl,hl : rl de
	ld (rcpplayer.endtick+0),hl
	ld (rcpplayer.endtick+2),de
	call smfgetprogress.ticks
	jp setprogressdelta
.storelooptick
;a = loop level
;keeps b
	call .getlooptick
	ld de,(rcpplayer.walktick+0)
	ld (hl),e
	inc hl
	ld (hl),d
	inc hl
	ld de,(rcpplayer.walktick+2)
	ld (hl),e
	inc hl
	ld (hl),d
	ret
.getlooptick
;a = loop level
;out: hl = address of its start tick
	add a,a
	add a,a
	add a,rcpplayer.looptick%256
	ld l,a
	adc a,rcpplayer.looptick/256
	sub l
	ld h,a
	ret

rcpplay
;one frame: advances the tick counter and handles every due event, track by track
;out: zf=1 when the song has ended, zf=0 otherwise
	call smfadvance
	ld hl,(smfplayer.tickcounter+0)
	ld de,(smfplayer.tickcounter+2)
	ld bc,(rcpplayer.endtick+0)
	or a
	sbc hl,bc
	ex de,hl
	ld bc,(rcpplayer.endtick+2)
	sbc hl,bc
	jr c,.playing
	xor a
	ret
.playing
	ld hl,(smfplayer.tickcounter+0)
	ld a,(smfplayer.tickcounter+2)
	ld b,4
.shiftloop
	rra
	rr hl
	djnz .shiftloop
	ld (rcpplayer.nowtick),hl
	ld ix,rcpplayer.tracks
	ld a,(rcpplayer.trackcount)
	ld b,a
.trackloop
	push bc
	call rcpplaytrack
	pop bc
	ld de,RCPTRACK
	add ix,de
	djnz .trackloop
	or 1
	ret

rcpplaytrack
;ix = track
;plays its due events, each after the notes that end at or before it, then releases the notes that end by now
	bit RCPTRACKENDEDBIT,(ix+RCPTRACK.flags)
	jr nz,.release
	call .isdue
	jp m,.release
	call rcpseek
	ld de,(ix+RCPTRACK.nexttick)
.eventloop
;de = tick of the next event
	call rcprelease
	call rcpexecute
	bit RCPTRACKENDEDBIT,(ix+RCPTRACK.flags)
	jr nz,.release
	call .isdue
	jp p,.eventloop
.release
	ld de,(rcpplayer.nowtick)
	jr rcprelease
.isdue
;out: de = tick of the next event, sf=0 if it is due
	ld de,(ix+RCPTRACK.nexttick)
	ld hl,(rcpplayer.nowtick)
	or a
	sbc hl,de
	ret

rcprelease
;ix = track
;de = tick
;sends the note offs for the notes that end at or before the tick
	ld hl,(ix+RCPTRACK.firstnote)
	ld a,h
	or a
	ret z
	inc hl
	inc hl
	ld a,e
	sub (hl)
	inc hl
	ld a,d
	sbc a,(hl)
	ret m
	push de
	dec hl
	dec hl
	dec hl
;move the note to the list of unused ones
	ld bc,(rcpplayer.freenotes)
	ld (rcpplayer.freenotes),hl
	ld e,(hl)
	ld (hl),c
	inc hl
	ld d,(hl)
	ld (hl),b
	ld (ix+RCPTRACK.firstnote),de
	inc hl
	inc hl
	inc hl
	ld c,(hl)
	inc hl
	ld e,(hl)
	ld b,0x80
	ld d,0
	call rcpsend.channel
	pop de
	jr rcprelease

rcpexecute
;ix = track, the memory stream is at its next event
;handles the event and moves on to the next one
	ld a,(ix+RCPTRACK.position+0)
	cp (ix+RCPTRACK.endposition+0)
	jr nz,.hasevent
	ld a,(ix+RCPTRACK.position+1)
	cp (ix+RCPTRACK.endposition+1)
	jp z,.endtrack
.hasevent
	inc (ix+RCPTRACK.position+0)
	jr nz,$+5
	inc (ix+RCPTRACK.position+1)
	ld hl,(memorystreamcurrentaddr)
	ld b,(hl)
	inc hl
	ld c,(hl)
	inc hl
	memory_stream_read_byte e ;an event at 4*n+2 can cross a page only here
	ld d,(hl)
	inc hl
	ld (memorystreamcurrentaddr),hl
;b = command, c = delay, e = parameter 1, d = parameter 2
	ld a,b
	cp 0xf0
	jp nc,.control
	ld hl,(ix+RCPTRACK.nexttick)
	ld a,c
	or a
	jr z,.nodelay
	ld (ix+RCPTRACK.passbits),0xff
	add a,l
	ld (ix+RCPTRACK.nexttick+0),a
	jr nc,.nodelay
	inc (ix+RCPTRACK.nexttick+1)
.nodelay
;hl = tick of the event
	ld a,b
	or a
	jp p,rcpnote
	cp 0xe6
	jr z,.setchannel
	cp 0xe7
	jr z,.settempo ;counts in silent tracks too
	and 0xf0
	cp 0xd0
	jp z,rcpdevicecommand ;these too
	ld a,(ix+RCPTRACK.flags)
.playmask=$+1 ;0 while rcpfindend runs
	and RCPTRACKON
	ret z
	ld a,b
	sub 0xe1
	cp 2
	jr c,.setprogram
	sub 0xea-0xe1
	cp rcpeventstatussize
	ifdef RCPSYSEX
	jp nc,rcpsysex
	else
	ret nc
	endif
;EA-EE: MIDI events with the parameters as data
	add a,rcpeventstatus%256
	ld l,a
	adc a,rcpeventstatus/256
	sub l
	ld h,a
	ld b,(hl)
	ld a,b
	and 0x60
	cp 0x40
	jr nz,$+4
	ld d,0 ;no second data byte, so it can't be a bad one
	ld c,e
	ld a,c
	or d
	ret m
	jr rcpsend
.setprogram
;E1 (a = 0) sets the bank LSB, E2 (a = 1) the MSB
	ld c,0
	dec a
	jr z,$+4
	ld c,0x20
	ld a,e
	or d
	ret m
	push de
	ld b,0xb0
	call rcpsend
	pop de
	ld c,e
	ld b,0xc0
	jr rcpsend
.setchannel
;1-16 port A, 17-32 port B, 0 = mute
	bit RCPTRACKMUTEDBIT,(ix+RCPTRACK.flags)
	ret nz
	res 0,(ix+RCPTRACK.flags)
	dec e
	ld a,e
	cp 16
	ret nc
	ld (ix+RCPTRACK.channel),a
	set 0,(ix+RCPTRACK.flags)
	ret
.settempo
	ld a,(.playmask)
	or a
	ret z
	ld a,e
	or a
	ret z
	jp rcpsettempo
.control
;F0-FF, these have no delay
	ld a,b
	cp 0xf8
	jp z,rcploopend
	cp 0xf9
	jp z,rcploopstart
	cp 0xfc
	jp z,rcpsamemeasure
	cp 0xfd
	jp z,rcpmeasureend
	cp 0xfe
	ret nz
.endtrack
	set RCPTRACKENDEDBIT,(ix+RCPTRACK.flags)
	ret
	assert RCPTRACKON == 1<<0 ;.setchannel

rcpsend
;ix = track
;b = status for channel 0, c = data 1, d = data 2
	ld e,(ix+RCPTRACK.channel)
.channel ;e = channel
	ld a,b
	or e
	ld b,a
	jp smfchannelevent

rcpnote
;ix = track
;hl = tick, b = key, e = length, d = velocity
	ld a,(rcpexecute.playmask)
	and (ix+RCPTRACK.flags)
	ret z
	ld a,d
	dec a
	cp 127
	ret nc ;velocity 0 or above 127: a pause
	ld a,e
	or a
	ret z ;length 0: a pause, even if the note sounds
	add a,l
	ld l,a
	jr nc,$+3
	inc h
	push de
	push hl ;end tick
	ld a,b
	add a,(ix+RCPTRACK.transposition)
	and 127
	ld b,a
	ld c,(ix+RCPTRACK.channel)
	push ix
	pop hl
.findloop
;hl = track or note, b = key, c = channel
	ld e,(hl)
	inc hl
	ld d,(hl)
	ld a,d
	or a
	jr z,.newnote
	ex de,hl
	push hl
	inc hl
	inc hl
	inc hl
	inc hl
	ld a,(hl)
	cp b
	jr nz,.nextnote
	inc hl
	ld a,(hl)
	cp c
.nextnote
	pop hl
	jr nz,.findloop
;the note sounds already: a tie, only its end changes. Take it out of the list, de = address of the link to it + 1
	inc hl
	ld a,(hl)
	ld (de),a
	dec hl
	dec de
	ld a,(hl)
	ld (de),a
	pop de
	pop bc
	jr rcpinsertnote
.newnote
	ld hl,(rcpplayer.freenotes)
	ld a,h
	or a
	jr z,.nofreenote
	ld e,(hl)
	inc hl
	ld d,(hl)
	ld (rcpplayer.freenotes),de
	inc hl
	inc hl
	inc hl
	ld (hl),b
	inc hl
	ld (hl),c
	ld de,-RCPNOTE.channel
	add hl,de
	pop de
	push bc
	call rcpinsertnote
	pop bc
	pop de
	ld c,b
	ld b,0x90
	jr rcpsend
.nofreenote
	pop hl
	pop de
	ret

rcpinsertnote
;ix = track
;hl = note that isn't in a list
;de = its end tick
;adds it to the notes of the track, behind those that end at or before the same tick
	push hl
	inc hl
	inc hl
	ld (hl),e
	inc hl
	ld (hl),d
	push ix
	pop hl
.loop
	ld c,(hl)
	inc hl
	ld b,(hl)
	dec hl
	ld a,b
	or a
	jr z,.insert
	push hl
	ld hl,RCPNOTE.endtick
	add hl,bc
	ld a,e
	sub (hl)
	inc hl
	ld a,d
	sbc a,(hl)
	pop hl
	jp m,.insert
	ld h,b
	ld l,c
	jr .loop
.insert
;between hl and bc
	pop de
	ld (hl),e
	inc hl
	ld (hl),d
	ex de,hl
	ld (hl),c
	inc hl
	ld (hl),b
	ret

rcpgetloop
;ix = track
;a = loop level, 0..RCPMAXLOOPS-1
;out: hl = address of its RCPLOOP, b = its bit in RCPTRACK.passbits
	push ix
	pop hl
	ld de,RCPTRACK.loops
	add hl,de
	ld e,RCPLOOP
	ld b,1
	or a
	ret z
.loop
	add hl,de
	sla b
	dec a
	jr nz,.loop
	ret

rcploopstart
;ix = track
	ld a,(ix+RCPTRACK.loopdepth)
	cp RCPMAXLOOPS
	ret nc
	inc (ix+RCPTRACK.loopdepth)
	call rcpgetloop
	ld de,(ix+RCPTRACK.position)
	ld (hl),e
	inc hl
	ld (hl),d
	inc hl
	ld de,(ix+RCPTRACK.returnposition)
	ld (hl),e
	inc hl
	ld (hl),d
	inc hl
	ld (hl),0
rcpstartpass
;ix = track
;b = bit of the loop
	ld a,b
	cpl
	and (ix+RCPTRACK.passbits)
	ld (ix+RCPTRACK.passbits),a
	ret

rcploopend
;ix = track
;c = number of passes, 0 and 127 and above mean endless
	ld a,(ix+RCPTRACK.loopdepth)
	or a
	ret z
	dec a
	call rcpgetloop
	push hl
	ld de,RCPLOOP.count
	add hl,de
	inc (hl)
	ld d,(hl)
	pop hl
	ld a,b
	and (ix+RCPTRACK.passbits)
	ld e,a ;0 = this pass took no time
	ld a,c
	dec a
	cp 126
	jr nc,.endless
	ld a,e
	or a
	jr z,.leave
	ld a,d
	cp c
	jr c,.repeat
.leave
	dec (ix+RCPTRACK.loopdepth)
	ret
.endless
	ld a,e
	or a
	jp z,rcpexecute.endtrack ;would hang
	set RCPTRACKENDLESSBIT,(ix+RCPTRACK.flags)
.repeat
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
	ld (ix+RCPTRACK.position),de
	ld e,(hl)
	inc hl
	ld d,(hl)
	ld (ix+RCPTRACK.returnposition),de
	call rcpstartpass
	jr rcpseek

rcpmeasureend
;ix = track
;FD: goes back behind the FC that started the repeated measure
	ld hl,(ix+RCPTRACK.returnposition)
	ld a,h
	or a
	ret z
.return
	ld (ix+RCPTRACK.position),hl
	ld (ix+RCPTRACK.returnposition+1),0
	jr rcpseek

rcpsamemeasure
;ix = track
;de = offset of the measure from the track header, the two low bits don't count
;FC: repeats an earlier measure. It returns if it is in a repeated measure itself, but if it is the first event there, it leads on
	ld hl,(ix+RCPTRACK.returnposition)
	ld a,h
	or a
	jr nz,rcpmeasureend.return
	ld hl,(ix+RCPTRACK.position)
	push hl
	ld b,0 ;up to 256 FCs
.chainloop
	srl de
	srl de
	ld hl,-RCPTRACKHEADER
	add hl,de
	jr nc,.ignore
	ld hl,(ix+RCPTRACK.headerposition)
	add hl,de
	jr c,.ignore
	ex de,hl
	ld hl,(ix+RCPTRACK.endposition)
	scf
	sbc hl,de
	jr c,.ignore
	ld (ix+RCPTRACK.position),de
	push bc
	call rcpseek
	pop bc
	ld a,(hl)
	cp 0xfc
	jr nz,.found
	inc hl
	inc hl
	memory_stream_read_byte e
	ld d,(hl)
	djnz .chainloop
.ignore
	pop hl
	ld (ix+RCPTRACK.position),hl
	jr rcpseek
.found
	pop hl
	ld (ix+RCPTRACK.returnposition),hl
	ret

rcpseek
;ix = track
;moves the memory stream to the next event of the track
;out: hl = its address
	ld hl,(ix+RCPTRACK.position)
.position ;hl = position
	xor a
	add hl,hl : rla
	add hl,hl : rla
	ld e,a
	set 1,l
	jp memorystreamseek

rcpcheckgs
;d = model number of a Roland device
;GS in the info window
	ld a,d
	cp RCPGSMODEL
	ret nz
	ld a,SMFMODEGS
	ld (smfinfo.mode),a
	ret

rcpdevicecommand
;ix = track, it can be silent
;b = command D0-DF, e = parameter 1, d = parameter 2
;D0, D1, DD and DF set the addresses of the track, D2, D3 and DE send data to them, DC sends a Roland message without an address
;without RCPSYSEX only the GS message that turns a channel into a drum channel and back is recognized: DF, DD and DE
	ld a,e
	or d
	ret m
	ld a,b
	cp 0xdf
	jr z,.rolanddevice
	cp 0xdd
	jr z,.rolandaddress
	ifdef RCPSYSEX
	cp 0xd1
	jr z,.yamahadevice
	cp 0xd0
	jr z,.yamahaaddress
	endif
	ld a,(rcpexecute.playmask)
	and (ix+RCPTRACK.flags)
	ret z
	ifndef RCPSYSEX
	ld a,b
	cp 0xde
	ret nz
	ld a,(ix+RCPTRACK.rolanddevice+1)
	cp RCPGSMODEL
	ret nz
;address 40 1n 15, the value is 0 for a melodic part or the number of the drum map
	ld a,(ix+RCPTRACK.rolandaddress+0)
	cp 0x40
	ret nz
	ld a,e
	cp 0x15
	ret nz
	ld a,(ix+RCPTRACK.rolandaddress+1)
	sub 0x10
	cp 0x10
	ret nc
;part n = 0 is channel 10, 1-9 are channels 1-9, A-F are channels 11-16
	cp 10
	jr nc,.haschannel
	dec a
	jp p,.haschannel
	ld a,9
.haschannel
	ld e,a
	jp smfdrumchannel
	else
	ld a,b
	ld c,0
	ld hl,rcpmt32sysex
	cp 0xdc
	jr z,.send
	ld c,(ix+RCPTRACK.rolandaddress)
	ld hl,rcprolandsysex
	cp 0xde
	jr z,.send
	ld c,(ix+RCPTRACK.yamahaaddress)
	ld hl,rcpyamahasysex
	cp 0xd2
	jr z,.send
	ld hl,rcpxgsysex
	cp 0xd3
	ret nz
.send
	bit 7,c
	ret nz ;the song hasn't set the address
	push hl
	call rcpstartsysex
	pop hl
	jp rcpsendsysex
	endif
.rolanddevice
	ld (ix+RCPTRACK.rolanddevice),de
	jr rcpcheckgs
.rolandaddress
	ld (ix+RCPTRACK.rolandaddress),de
	ret
	ifdef RCPSYSEX
.yamahadevice
	ld (ix+RCPTRACK.yamahadevice),de
	ret
.yamahaaddress
	ld (ix+RCPTRACK.yamahaaddress),de
	ret

rcpstartsysex
;ix = track
;e = parameter 1, d = parameter 2
;keeps b, de
	ld (rcpplayer.sysexparameters),de
	ld a,(ix+RCPTRACK.channel)
	ld (rcpplayer.sysexchannel),a
	ld hl,0
	ld (rcpplayer.sysexsum),hl ;and sysexstarted
	ret

rcpsysex
;ix = track, it isn't silent
;b = command, e = parameter 1, d = parameter 2
;90-97 user sysex, 98 track sysex, C0-CF Yamaha DX, TX and FB-01, the other commands do nothing
	call rcpstartsysex
	ld a,b
	sub 0x90
	cp 8
	jr c,.user
	jr z,.track
	sub 0xc0-0x90
	cp rcpdxgroupcount
	ret nc
	ld c,a
	ld a,e
	or d
	ret m
	ld a,c
	ld hl,rcptxsysex
	cp 0xc6-0xc0
	jp z,rcpsendsysex
	add a,rcpdxgroups%256
	ld l,a
	adc a,rcpdxgroups/256
	sub l
	ld h,a
	ld a,(hl)
	or a
	ret m
	ld hl,0xff00 ;no second byte, FF isn't sent
	ld l,a
	cp 0x20
	jr c,.hasgroup
	ld h,a
	ld l,0x10
.hasgroup
	ld (rcpdxsysex.group),hl
	ld hl,rcpplayer.sysexchannel
	set 4,(hl)
	ld hl,rcpdxsysex
	jr rcpsendsysex
.user
;a = number of the user sysex, its data is in the first page of the file
	add a,a
	add a,a
	add a,a
	add a,a
	ld l,a
	ld h,0
	ld e,l
	ld d,h
	add hl,hl
	add hl,de
	ld de,RCPUSERSYSEX
	add hl,de
	ld de,0
	call memorystreamseek
	ld b,RCPUSERSYSEXLENGTH
.userloop
	push bc
	push hl
	ld a,(hl)
	call rcpsysexdata
	pop hl
	pop bc
	jr z,.userdone
	inc hl
	djnz .userloop
	call rcpendsysex ;all bytes are used, there is no F7
.userdone
	jp rcpseek
.track
;the data is in the parameters of the F7 events that follow, those behind the end of the data do nothing in rcpexecute
	ld hl,(ix+RCPTRACK.position)
	ld de,(ix+RCPTRACK.endposition)
	or a
	sbc hl,de
	jp nc,rcpendsysex
	add hl,de
	inc hl
	ex de,hl
	ld hl,(memorystreamcurrentaddr)
	ld a,(hl)
	cp 0xf7
	jr nz,rcpendsysex
	ld (ix+RCPTRACK.position),de
	inc hl
	inc hl
	memory_stream_read_byte a
	ld e,(hl)
	inc hl
	ld (memorystreamcurrentaddr),hl
	push de
	call rcpsysexdata
	pop de
	ret z
	ld a,e
	call rcpsysexdata
	jr nz,.track
	ret

rcpsendsysex
;ix = track
;hl = message as for rcpsysexdata, but 88-8F are the bytes from RCPTRACK.rolanddevice on
	ld a,(hl)
	inc hl
	push hl
	ld e,a
	and 0xf8
	cp 0x88
	ld a,e
	jr nz,.send
	add a,RCPTRACK.rolanddevice-0x88
	ld (.offset),a
.offset=$+2
	ld a,(ix+0)
.send
	call rcpsysexdata
	pop hl
	jr nz,rcpsendsysex
	ret

rcpsysexdata
;ix = track
;a = next byte of a sysex as it is stored in the file: 00-7F data, 80 parameter 1, 81 parameter 2, 82 channel, 83 the checksum
;starts here, 84 checksum, F7 end, the others are ignored. A parameter above 7F is left out
;sends F0 before the first data byte, and F7 at the end if there was any data
;out: zf=1 at the end, zf=0 otherwise
	cp 0x80
	jr c,.data
	cp 0xf7
	jr z,rcpendsysex
	ld hl,rcpplayer.sysexsum
	sub 0x83
	jr c,.value
	jr z,.startsum
	dec a
	ret nz
	sub (hl)
	and 127
.data
	ld d,a
	ld hl,rcpplayer.sysexsum
	add a,(hl)
	ld (hl),a
	inc hl ;sysexstarted
	ld a,(hl)
	or a
	jr nz,.started
	inc (hl)
	push de
	ld d,0xf0
	call smfsysexbyte
	pop de
.started
	call smfsysexbyte
	or 1
	ret
.value
;a = -3 for parameter 1, -2 for parameter 2, -1 for the channel
	ld e,a
	ld d,0xff
	add hl,de
	ld a,(hl)
	or a
	jp p,.data
	ret
.startsum
	ld (hl),a
	inc a
	ret

rcpendsysex
;sends F7 if there was any data
;out: zf=1
	ld a,(rcpplayer.sysexstarted)
	or a
	ret z
	ld d,0xf7
	call smfsysexbyte
	xor a
	ret
	endif

rcpsettempo
;e = tempo in 1/64 of the song's BPM
;microseconds per quarter note = 60000000*64/(BPM*e), products below 256 count as 256 so that the result fits 24 bits
;keeps ix
	push ix
	ld d,0
	ld b,d
	ld a,(rcpplayer.bpm)
	ld c,a
	call uintmul16
	ld a,h
	or a
	jr nz,$+5
	ld hl,256
	exx
	ld hl,0xc000 ;3840000000 = 0xe4e1c000, sjasmplus would divide it as a negative number
	ld de,0xe4e1
	call uintdiv32
	ld (smfinfo.tempo+0),hl
	ld a,e
	ld (smfinfo.tempo+2),a
	ld a,255
	ld (smfinfo.tempochanged),a
	call smfsettempo
	pop ix
	ret

midextensions
	db "mid","rcp","r36","sc5"
midextensioncount = ($-midextensions)/3
rcpeventstatus
	db 0xd0,0xb0,0xc0,0xa0,0xe0 ;EA channel pressure, EB control change, EC program change, ED note pressure, EE pitch bend
rcpeventstatussize = $-rcpeventstatus
	ifdef RCPSYSEX
;messages for rcpsendsysex
rcprolandsysex
	db 0x41,0x88,0x89,0x12,0x83,0x8a,0x8b,0x80,0x81,0x84,0xf7 ;DE: device, model, address and data with checksum
rcpmt32sysex
	db 0x41,0x32,0x82,0x80,0x81,0xf7 ;DC
rcpyamahasysex
	db 0x43,0x8c,0x8d,0x8e,0x8f,0x80,0x81,0xf7 ;D2: device, model, address
rcpxgsysex
	db 0x43,0x10,0x4c,0x8e,0x8f,0x80,0x81,0xf7 ;D3: address
rcptxsysex
	db 0x43,0x75,0x82,0x10,0x80,0x81,0xf7 ;C6
rcpdxsysex
	db 0x43,0x82 ;the other C0-CF commands, rcpsysex adds 0x10 to the channel
.group	db 0,0
	db 0x80,0x81,0xf7
rcpdxgroups
;for C0-CF: the group, values from 0x20 on are the second byte for group 0x10, 0xff = no message (C4) or another one (C6)
	db 0x08,0x00,0x04,0x11,0xff,0x15,0xff,0x12,0x13,0x10,0x7b,0x7c,0x1b,0x18,0x19,0x1a
rcpdxgroupcount = $-rcpdxgroups
	endif
rcpsignature
	db "RCM-PC98"
rcpsignaturesize = $-rcpsignature
rcpunsupportedstr
	db "Unsupported RCP file!",0
