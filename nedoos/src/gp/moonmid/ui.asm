; MIDI info window of the GP MIDI players (moonmid, pt3): the title in cp866, the header fields, live tempo and voices
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; The player includes common/smf.asm, common/decimal.asm and common/muldiv.asm, reserves
; "midui MIDUI" in its uninitialised data, stores GPSETTINGS.drawcustomui in drawcustomui.callback at playerinit,
; shows midiplayerwindowloading while loading, calls midprintinfo after smfload succeeded and midupdateui after
; every smfplay that didn't end the song.
; With "DEFINE MIDUIVOICES" before the include the window also shows mmidvoicecount, the player's count of the
; voices in use (at most OPL4MAXWAVECHANNELS).

MIDUITEMPOFRAMES = 25 ;the tempo field is checked and redrawn at most this often
MIDUIVOICESFRAMES = 45 ;the voices field likewise
MIDPPQSTRLENGTH = 9 ;"32767 PPQ"
MIDTEMPOSTRLENGTH = 20 ;"65535 BPM, 32767 PPQ"
MIDVOICESSTRLENGTH = 2 ;the count, "/24" is drawn with the window

	struct MIDUI
tempodelay ds 1 ;frames to the next check of the tempo field
temposhown ds 2 ;the BPM in tempostr
tracksstr ds 4 ;up to 3 digits
ppqstr ds MIDPPQSTRLENGTH+1
tempostr ds MIDTEMPOSTRLENGTH+1
voicesdelay ds 1 ;the voices fields are used only with MIDUIVOICES (sjasmplus has no ifdef in a struct)
voicesshown ds 1 ;the count in voicesstr
voicesstr ds MIDVOICESSTRLENGTH+1
	ends

	assert midui.tempostr/256 == (midui.tempostr+MIDTEMPOSTRLENGTH)/256 ;midsettempostr compares low bytes
	ifdef MIDUIVOICES
	assert OPL4MAXWAVECHANNELS == 24 ;midvoicesmaxstr
	assert OPL4MAXWAVECHANNELS < 100 && MIDVOICESSTRLENGTH == 2 ;midsetvoicesstr pads the count to two digits
	endif

midprintinfo
;fills the info window fields after smfload and switches to the info window
	ld hl,smftitlebuffer
	ld a,(smfinfo.titlelength)
	ld b,a
	call maskshiftjis
	call cp1251tocp866
	ld a,(smfinfo.format)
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

maskshiftjis
;hl = zero-terminated string, b = its length in bytes
;out: hl = string, b = its new length
;if the string looks like Shift-JIS replaces every Japanese character with one '?', in place
	push hl
	push bc
	call isshiftjis
	pop bc
	pop hl
	ret nc
	push hl
	ld d,h
	ld e,l
	ld c,0
.loop
	ld a,(hl)
	inc hl
	cp 0x80
	jr c,.store
	call isshiftjislead
	jr nc,.mask
	inc hl
	dec b
	jr nz,$+3
	inc b ;cut in the middle of a character, end the loop
.mask
	ld a,'?'
.store
	ld (de),a
	inc de
	inc c
	djnz .loop
	ld b,c
	pop hl
	ret

isshiftjis
;hl = zero-terminated string, b = its length in bytes
;out: cf=1 if it has a character with the lead byte 0x81-0x83 (kana, symbols) right before one with 0x81-0x9f,
;cp1251 has rare letters and punctuation there
	inc b
	jr .next
.loop
	ld a,(hl)
	inc hl
	call isshiftjislead
	jr nc,.next
	dec b
	jr z,.no ;cut in the middle of a character
	cp 0x84
	ld a,(hl)
	inc hl
	jr nc,.next
	cp 0x40
	jr c,.next
	ld a,(hl)
	sub 0x81
	cp 0x9f-0x81+1
	ret c
.next
	djnz .loop
.no
	or a
	ret

isshiftjislead
;a = byte
;out: cf=1 if it's the first byte of a two-byte character, 0x81-0x9f or 0xe0-0xfc
;keeps a
	cp 0x81
	ccf
	ret nc
	cp 0xa0
	ret c
	cp 0xe0
	ccf
	ret nc
	cp 0xfd
	ret

cp1251tocp866
;hl = string, b = its length in bytes (0 = empty), zeroes inside it are converted too
;converts in place: control characters become spaces, trailing spaces are cut by moving the terminator
	ld d,h
	ld e,l
	inc b
	jr .next
.loop	ld a,(hl)
	cp 0x80
	jr nc,.high
	cp 0x7f
	jr z,.space
	cp ' '
	jr nc,.store
.space	ld a,' '
	jr .store
.high	cp 0xc0
	jr c,.table
	sub 0x40 ;letters C0-EF go to 80-AF
	cp 0xb0
	jr c,.store
	add a,0x30 ;letters F0-FF go to E0-EF
	jr .store
.table	push hl
	add a,(cp1251table-0x80)%256
	ld l,a
	adc a,(cp1251table-0x80)/256
	sub l
	ld h,a
	ld a,(hl)
	pop hl
.store	ld (hl),a
	inc hl
	cp ' '
	jr z,.next
	ld d,h
	ld e,l
.next	djnz .loop
	xor a
	ld (de),a
	ret

cp1251table
;0x80-0xBF: exact cp866 characters where they exist, look-alikes otherwise, '?' when nothing fits
	db "?",0x83,",",0xa3,'"',".++E%?<?",0x8a,"??" ;80-8F: Dje Gje lowquote gje lowdquote ellipsis dagger ddagger euro permille Lje lsaquo Nje Kje Tshe Dzhe
	db "?",0x27,0x27,'"','"',0xf9,"--???>?",0xaa,"??" ;90-9F: dje 4 quotes bullet endash emdash (98) tm lje rsaquo nje kje tshe dzhe
	db " ",0xf6,0xf7,"J",0xfd,0x83,"|?",0xf0,"c",0xf2,'"',"--R",0xf4 ;A0-AF: nbsp Ushort ushort Je currency Gheup brokenbar section Yo copyright UkrIe laquo not shy registered Yi
	db 0xf8,"+Ii",0xa3,"u?",0xfa,0xf1,0xfc,0xf3,'"',"jSs",0xf5 ;B0-BF: degree plusminus UkrI ukri gheup micro pilcrow middot yo numero ukrie raquo je Dze dze yi
cp1251tablesize = $-cp1251table
	assert cp1251tablesize == 64 ;cp1251tocp866 looks up 0x80-0xBF

drawcustomui
.callback=$+1
	jp 0

midformattextstr db "Format:",0
midtrackstextstr db "Tracks:",0
midtempotextstr db "Tempo:",0
midformatstr db "SMF0",0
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
