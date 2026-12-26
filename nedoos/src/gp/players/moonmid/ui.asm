; MIDI info window of the GP MIDI players (moonmid, pt3): the title, the header fields, live tempo and voices, and the bars of
; the MIDI channels
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; The player includes common/smf.asm, common/decimal.asm and common/muldiv.asm, reserves
; "midui MIDUI" in its uninitialised data, stores GPSETTINGS.drawcustomui in drawcustomui.callback at playerinit,
; shows midiplayerwindowloading while loading, calls midprintinfo after midsongload succeeded and midupdateui after
; every midsongplay that didn't end the song.
; For the bars it includes common/barvisualizer.asm, calls midstartvisualizer after midprintinfo and midmarknote for every note on.
; Its isvisualizertimeup has to clear the limit of the bar when it returns cf=0, hl is the address of the level.
; With "define MIDUIVOICES" before the include the window also shows mmidvoicecount, the player's count of the
; voices in use (at most OPL4MAXWAVECHANNELS).

MIDUITEMPOFRAMES = 25 ;the tempo field is checked and redrawn at most this often
MIDUIVOICESFRAMES = 45 ;the voices field likewise
MIDPPQSTRLENGTH = 9 ;"32767 PPQ"
MIDTEMPOSTRLENGTH = 20 ;"65535 BPM, 32767 PPQ"
MIDVOICESSTRLENGTH = 2 ;the count, "/24" is drawn with the window
MIDUICHANNELS = 16 ;MIDI channels, one bar for each
	assert MIDUICHANNELS <= VISUALIZERMAXCHANNELS

	struct MIDUIBAR
limit ds 1 ;level of the loudest note since the bar was drawn, 0 = none; isvisualizertimeup clears it
level ds 1 ;level of the bar and its events, see barvisualizer.asm
	ends
	assert MIDUIBAR == 2 && MIDUIBAR.level == MIDUIBAR.limit+1 ;midmarknote doubles the channel number and steps to the level with inc l

	struct MIDUI
tempodelay ds 1 ;frames to the next check of the tempo field
temposhown ds 2 ;the BPM in tempostr
tracksstr ds 4 ;up to 3 digits
ppqstr ds MIDPPQSTRLENGTH+1
tempostr ds MIDTEMPOSTRLENGTH+1
voicesdelay ds 1 ;the voices fields are used only with MIDUIVOICES (sjasmplus has no ifdef in a struct)
voicesshown ds 1 ;the count in voicesstr
voicesstr ds MIDVOICESSTRLENGTH+1
bars ds MIDUIBAR*MIDUICHANNELS
	ends

	assert midui.tempostr/256 == (midui.tempostr+MIDTEMPOSTRLENGTH)/256 ;midsettempostr compares low bytes
	assert midui.bars/256 == (midui.bars+MIDUIBAR*MIDUICHANNELS-1)/256 ;midmarknote calculates only the low byte
	ifdef MIDUIVOICES
	assert OPL4MAXWAVECHANNELS == 24 ;midvoicesmaxstr
	assert OPL4MAXWAVECHANNELS < 100 && MIDVOICESSTRLENGTH == 2 ;midsetvoicesstr pads the count to two digits
	endif

midprintinfo
;fills the info window fields after smfload and switches to the info window
	ld hl,smftitlebuffer
	ld a,(smfinfo.titlelength)
	ld b,a
	call masktitle
	ld hl,midformatstr
	ld a,(smfinfo.format)
	cp SMFFORMATRCP
	jr nz,$+5
	ld hl,midrcpstr
	ld (midformattext+CUSTOMUIPRINTTEXT.straddr),hl
	add a,'0'
	ld (midformatstr+3),a
	ld de,midui.tracksstr
	ld a,(smfinfo.trackcount)
	call atodecimalstring
	ld a,(smfinfo.mode)
	add a,a
	add a,a
	add a,midmodestrs%256
	ld l,a
	adc a,midmodestrs/256
	sub l
	ld h,a
	ld (midmodetext+CUSTOMUIPRINTTEXT.straddr),hl
	ld hl,(smfinfo.division)
	ld de,midui.ppqstr
	call hltodecimalstring
	ld hl,midppqunitstr
	ld bc,midppqunitstrsize
	ldir
	call midgetbpm
	call midsettempostr
	ifdef MIDUIVOICES
	ld a,(mmidvoicecount)
	call midsetvoicesstr
	ld a,MIDUIVOICESFRAMES
	ld (midui.voicesdelay),a
	endif
	ld a,MIDUITEMPOFRAMES ;the tempo at tick 0 sets tempochanged in the first frame, check it later
	ld (midui.tempodelay),a
	ld hl,midinfowindowui
	ld (CUSTOMUIADDR),hl
	ret

midstartvisualizer
	ld hl,midui.bars
	ld de,midui.bars+1
	ld bc,MIDUIBAR*MIDUICHANNELS-1
	ld (hl),b
	ldir
	ld a,MIDUICHANNELS
	ld hl,midui.bars+MIDUIBAR.level
	ld de,MIDUIBAR
	call visualizerstart
	ld a,1^2
	ld (visualizerdraw.fallchange),a
	ret

midmarknote
;d = velocity, e = channel
;the bars show the velocity only, the volume and expression of the channel are ignored
;the loudest note counts if several start before the bar is drawn; does nothing for velocity 0, a note off
;keeps bc, de
	ld a,e
	add a,a
	add a,midui.bars%256
	ld l,a
	ld h,midui.bars/256
	ld a,d
	rrca
	rrca
	and 0x1f ;velocity/4
	cp (hl) ;MIDUIBAR.limit
	ret c
	ret z
	ld (hl),a
	inc l
	ld a,(hl)
	or (1<<VISUALIZEREVENTBIT)|(1<<VISUALIZERNOTEBIT)
	ld (hl),a
	ret

visualizergetlimit
;hl = address of the level of a bar, its limit is the byte before (the spectrum in pt3 has such pairs too)
;out: c = level for the bar, 0..VISUALIZERMAXLEVEL. A quiet note doesn't lower the bar of a loud one, it goes on falling
;keeps b, de, hl
	dec hl
	ld c,(hl)
	inc hl
	ld a,(hl)
	and VISUALIZERLEVELMASK
	ret z
	dec a
	cp c
	ret c
	ld c,a
	ret

midupdateui
;redraws the live fields that changed: the tempo once per MIDUITEMPOFRAMES frames, the voices once per MIDUIVOICESFRAMES
	ifdef MIDUIVOICES
	ld hl,midui.voicesdelay
	dec (hl)
	call z,midupdatevoices
	endif
	ld hl,midui.tempodelay
	dec (hl)
	ret nz
	ld (hl),MIDUITEMPOFRAMES
midupdatetempo
;redraws the tempo field when the integer BPM has changed
	ld hl,smfinfo.tempochanged
	ld a,(hl)
	or a
	ret z
	ld (hl),0
	call midgetbpm
	ld de,(midui.temposhown)
	or a
	sbc hl,de
	ret z
	add hl,de
	call midsettempostr
	ld ix,midtempoui
	jp drawcustomui

midgetbpm
;out: hl = BPM of smfinfo.tempo, rounded, at most 65535; a tempo of 0 counts as 1 microsecond
	ld hl,(smfinfo.tempo)
	ld a,(smfinfo.tempo+2)
	ld e,a
	or h
	or l
	jr nz,$+3
	inc l
	ld d,0
	push de
	push hl
	srl e
	rr h
	rr l
	ld bc,60000000%65536
	add hl,bc
	ex de,hl
	ld bc,60000000/65536
	adc hl,bc
	ex de,hl
	exx
	pop hl
	pop de
	exx
	call uintdiv32
	ld a,d
	or e
	ret z
	ld hl,65535
	ret

	ifdef MIDUIVOICES
midupdatevoices
;hl = midui.voicesdelay
;redraws the voices field when the count has changed
	ld (hl),MIDUIVOICESFRAMES
	ld a,(mmidvoicecount)
	ld hl,midui.voicesshown
	cp (hl)
	ret z
	call midsetvoicesstr
	ld ix,midvoicesui
	jp drawcustomui

midsetvoicesstr
;a = voices in use
;the field is the count right-aligned to two digits, " 9"
	ld (midui.voicesshown),a
	ld de,midui.voicesstr
	cp 10
	jr nc,.digits
	ld hl,midui.voicesstr
	ld (hl),' '
	inc de
.digits	jp atodecimalstring
	endif

midsettempostr
;hl = BPM
;the field is "N BPM, " and then "N PPQ" or "SMPTE", padded to MIDTEMPOSTRLENGTH
	ld (midui.temposhown),hl
	ld de,midui.tempostr
	call hltodecimalstring
	ld hl,midbpmstr
	ld bc,midbpmstrsize
	ldir
	ld hl,midsmptestr
	ld a,(smfinfo.division+1)
	rla
	jr c,.copyppq
	ld hl,midui.ppqstr
.copyppq
	ld a,(hl)
	or a
	jr z,.pad
	ld (de),a
	inc hl
	inc de
	jr .copyppq
.pad	ex de,hl
.padloop
	ld a,l
	cp (midui.tempostr+MIDTEMPOSTRLENGTH)%256
	jr z,.done
	ld (hl),' '
	inc hl
	jr .padloop
.done	ld (hl),0
	ret

masktitle
;hl = string, b = its length in bytes (0 = empty)
;converts in place: control characters become spaces, characters above 0x7f become '?', trailing spaces are cut
;the encoding is unknown, 0x81-0x90 is taken as the first byte of a two-byte Shift-JIS character
;(0x91-0x9f can be one too, but Western titles have quotes and dashes there)
	ld d,h
	ld e,l
	push de ;the end of the title without trailing spaces
	inc b
	jr .next
.loop
	ld a,(hl)
	inc hl
	cp 0x80
	jr nc,.high
	cp 0x7f
	jr z,.space
	cp ' '+1
	jr nc,.store
.space
	ld a,' '
	ld (de),a
	inc de
	jr .next
.high
	sub 0x81
	cp 0x90-0x81+1
	ld a,'?'
	jr nc,.store
	inc hl
	dec b
	jr nz,.store
	inc b ;cut in the middle of a character, end the loop
.store
	ld (de),a
	inc de
	pop af
	push de
.next
	djnz .loop
	pop hl
	ld (hl),b
	ret

drawcustomui
.callback=$+1
	jp 0

midformattextstr db "Format:",0
midtrackstextstr db "Tracks:",0
midtempotextstr db "Tempo:",0
midformatstr db "SMF0",0
midrcpstr db "RCP",0
midsmptestr db "SMPTE",0
midbpmstr db " BPM, "
midbpmstrsize = $-midbpmstr
midppqunitstr db " PPQ",0
midppqunitstrsize = $-midppqunitstr
	assert 5+midppqunitstrsize <= MIDPPQSTRLENGTH+1 ;midprintinfo writes up to 5 digits and the unit
	assert 5+midbpmstrsize+MIDPPQSTRLENGTH <= MIDTEMPOSTRLENGTH ;midsettempostr pads to it
	ifdef MIDUIVOICES
midvoicestextstr db "Voices:",0
midvoicesmaxstr db "/24",0
	endif
midmodestrs db 0,0,0,0," GM",0," GS",0," XG",0 ;printed right after midformatstr
	assert $-midmodestrs == (SMFMODEXG+1)*4 ;midprintinfo picks smfinfo.mode*4

midiplayerwindowloading
	PROGRESSIVEPLAYERWINDOWTEMPLATE 0,musicprogress+1
midinfowindowui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,6,8,66,7
	CUSTOMUISETCOLOR ,15
	CUSTOMUISEPARATOR ,7,13,64,196,196,196
	CUSTOMUIPLAYERWINDOWTITLE ,8,8
	CUSTOMUISONGTITLE ,8,10,titlestr
	CUSTOMUIPLAYPROGRESS ,8,11,musicprogress+1
	CUSTOMUIPLAYTIME ,67,8
	CUSTOMUISETCOLOR ,COLOR_PANEL_FILE
	CUSTOMUIPRINTTEXT ,10,14,midformattextstr
	ifdef MIDUIVOICES
	CUSTOMUIPRINTTEXT ,44,15,midvoicestextstr
	CUSTOMUIPRINTTEXT ,54,15,midvoicesmaxstr
	endif
	CUSTOMUIPRINTTEXT ,10,15,midtrackstextstr
	CUSTOMUIPRINTTEXT ,45,14,midtempotextstr
midformattext
	CUSTOMUIPRINTTEXT ,18,14,midformatstr
midmodetext
	CUSTOMUIPRINTTEXT ,255,255,0 ;at the cursor, after the format
	CUSTOMUIPRINTTEXT ,18,15,midui.tracksstr
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,7,17,66,196,196,196
	CUSTOMUIVERTICALLINE ,74,9,8
midtempoui
	CUSTOMUISETCOLOR ,COLOR_PANEL_FILE
	CUSTOMUIPRINTTEXT ,52,14,midui.tempostr
	ifdef MIDUIVOICES
midvoicesui
	CUSTOMUISETCOLOR ,COLOR_PANEL_FILE
	CUSTOMUIPRINTTEXT ,52,15,midui.voicesstr
	endif
	CUSTOMUIDRAWEND
