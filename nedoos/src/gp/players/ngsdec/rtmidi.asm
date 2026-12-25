; SMF and RCP files on the real-time MIDI mode of VS1003, VS1033 and VS1053, part of mp3.asm
; 2026-12-24: LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

SMFMAXTRACKS = 64
smftitlebuffer equ titlestr
smftitlelength equ TITLELENGTH
MIDBARSPERFRAME = 8 ;events count too. midsongplay never catches up, so drawing must not make a frame late
	assert MIDBARSPERFRAME <= 127 ;isvisualizertimeup.barsleft is signed
MIDIMODESTARTFRAMES = 5 ;not documented, 100 ms were enough in tests
CODECMELODICBANK = 0x79
CODECDRUMBANK = 0x78
	assert CODECDRUMBANK == CODECMELODICBANK-1

loadmid
;de = file name
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
	call isonneogsdrive
	jp z,setneogsdriveerror
	call memorystreamloadfile
	ld hl,loadingerrorstr
	jr nz,.error
	ld a,(cardtablespage) ;rcpplayer is there
	SETPGC000
	call midsongload
	jr nz,.error
	call startmidiprogram
	jr z,.nocard
	call midprintinfo
	ld hl,midvisualizerlabelstr
	call setvisualizerlabel
	call midstartvisualizer
	ld hl,DEVICE_NEOGS_MASK
	xor a
	ret
.error
	ld (ERRORSTRINGADDR),hl
	ld a,(memorystreamerrorcode)
	or a
	call z,memorystreamfree ;a failed memorystreamloadfile has freed its pages already
	jp cleanupvars
.nocard
	call memorystreamfree
	jp setgserror

startmidiprogram
;out: zf=0 if successful, zf=1 if NeoGS doesn't answer
	ld (gsanswertimeout.callerstack),sp
	xor a
	ld (isdmaon),a
	ld a,(cardtablespage)
	SETPGC000
	ld hl,midiprogram
	ld de,midiprogram_end-midiprogram
	call uploadandstartprogram
	ld a,(vsversion)
	ld hl,vs1053miditable
	ld de,vs1053miditablesize
	cp SS_VER_VS1053
	jr z,.sendtable
	ld hl,vs1003miditable
	ld de,vs1003miditablesize
	cp SS_VER_VS1003
	jr z,.sendtable
	ld hl,vs1033miditable
	ld de,vs1033miditablesize
.sendtable
	call gssendblock
	ld b,MIDIMODESTARTFRAMES
.waitloop
	push bc
	YIELD
	pop bc
	djnz .waitloop
	or 1
	ret

playmid
;out: zf=0 if still playing, zf=1 otherwise
	ld (gsanswertimeout.callerstack),sp
	YIELD
	ld a,(cardtablespage) ;rcpplayer is there
	SETPGC000
	ld a,MIDBARSPERFRAME
	ld (isvisualizertimeup.barsleft),a
	call midsongplay
	ret z
	call midupdateui
	call visualizerdraw
	or 1
	ret

isvisualizertimeup
;hl = address of the level of the bar to draw
;out: cf=1 if no more bars can be drawn in this frame, otherwise the limit of the bar is cleared for the next notes
;keeps bc, de, hl
.barsleft=$+1 ;smfchannelevent counts it down, too
	ld a,0
	dec a
	ld (.barsleft),a
	rla
	ret c
	dec hl
	ld (hl),0
	inc hl
	ret

smfchannelevent
;b = status, c = data 1, d = data 2 (3-byte events), e = channel
	ld hl,isvisualizertimeup.barsleft
	dec (hl)
	ld a,b
	and 0xf0
	cp 0x90
	call z,midmarknote
midsendevent
;b = status, c = data 1, d = data 2 (3-byte events)
;keeps bc, de, hl
	ld a,b
	and 0xf0
	cp 0xa0
	ret z ;the codec doesn't support aftertouch
	cp 0xd0
	ret z
	cp 0xc0
	push af
	ld a,b
	call gssendbyte
	ld a,c
	call gssendbyte
	pop af
	ret z
	ld a,d
	jp gssendbyte

smfdrumchannel
;d = 0 for a melodic channel, otherwise a drum channel, e = channel
	ld a,d
	or a
	ld d,CODECMELODICBANK
	jr z,$+3
	dec d ;CODECDRUMBANK
	ld a,0xb0
	or e
	ld b,a
	ld c,0 ;bank select
	call midsendevent
	ld a,b
	add a,0xc0-0xb0
	ld b,a ;program change, on many devices a bank select has no effect without it
	jr midsendevent

smfsysexbyte
;the codec can't skip system exclusive messages, so they aren't sent
	ret

unloadmid
	call memorystreamfree
	jp resetgsandcheckanswer ;also ends all notes and the MIDI mode of the codec

loadingerrorstr
	db "Unable to load the file!",0
midvisualizerlabelstr
	db "Note Velocity",0
VISUALIZERLABELSIZE = $-midvisualizerlabelstr
