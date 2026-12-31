; Length and progress of FMP songs: goes silently from event to event through all channels until the song ends
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

FMPSCANBLOCK = 4096 ;notes and commands between two checks for ESC
FMPMAXSCANBLOCKS = 32 ;songs need up to 25, a damaged one could take minutes
FMPUNKNOWNLENGTH = 0xffffff
FMPTIMECOMMAND = 0xff ;in fmpparametercounts

	struct FMPLENGTH
time ds 3 ;of the whole song, as in FMPPLAYER.time
firstpasstime ds 3 ;the same as the whole time if there is no second pass
readsleft ds 2 ;in this block
blocksleft ds 1
	ends

fmpgetsonglength
;fmpcheckheader and fmpsecurefileend have to be called before, fmpinitchannels again afterwards
;out: zf=0 if loading was cancelled
	call fmpinitchannels
	ld a,(fmppvi.bufferpage)
	SETPGC000
	ld bc,(fmploader.lastposition)
	ld a,b
	cp 0x40
	jr c,$+5
	ld bc,0x4000
	ld hl,0x8000
	ld de,0xc000
	ldir ;the scan changes the loop counters in the song, all songs have them in the first 16 KB
	ld a,(memorystreampages)
	push af
	ld a,(opnawritefm1)
	push af
	ld a,(opnawritefm2)
	push af
	ld a,(fmppvi.bufferpage)
	ld (memorystreampages),a
	ld a,0xc9 ;ret opcode
	ld (opnawritefm1),a
	ld (opnawritefm2),a
	call fmpscansong
	pop bc ;pop af would spoil zf
	ld a,b
	ld (opnawritefm2),a
	pop bc
	ld a,b
	ld (opnawritefm1),a
	pop bc
	ld a,b
	ld (memorystreampages),a
	ret

fmpscansong
;also fills in fmpppz8.samples and fmpppz8.channels
;out: zf=0 if loading was cancelled
	ld hl,fmpppz8.samples
	ld de,fmpppz8.samples+1
	ld bc,FMPPPZ8.channels
	ld (hl),0
	ldir
	ld hl,FMPSCANBLOCK
	ld (fmplength.readsleft),hl
	ld a,FMPMAXSCANBLOCKS
	ld (fmplength.blocksleft),a
	xor a
.steploop
;a = ticks before the next one with an event
	ld (.ticks),a
	call fmpgetticktime
	ld a,(.ticks)
	call fmpmultiply
	add hl,de
	ld a,0
	adc a,a
	call fmpaddtime
	jp c,.unknown
	ld a,(fmpplayer.passesleft)
	cp FMPPASSES
	jr nz,.firstpassended
	ld hl,(fmpplayer.time)
	ld (fmplength.firstpasstime),hl
	ld a,(fmpplayer.time+2)
	ld (fmplength.firstpasstime+2),a
.firstpassended
	ld hl,(fmpplayer.waitingchannels)
	ld (.waitingchannels),hl
	ld a,255
	ld (.nextticks),a
	ld ix,fmpplayer.channels
.channelloop
	bit FMPSTATE_ENDED,(ix+FMPCHANNEL.state)
	jr nz,.next
	ld hl,(fmpplayer.waitingchannels)
	ld a,l
	and (ix+FMPCHANNEL.mask)
	jr nz,.next
	ld a,h
	and (ix+FMPCHANNEL.mask+1)
	jr nz,.next
	bit FMPSTATE_START,(ix+FMPCHANNEL.state)
	jr nz,.event
	ld a,(ix+FMPCHANNEL.ticksleft)
.ticks=$+1
	sub 0
	dec a
	ld (ix+FMPCHANNEL.ticksleft),a
	jr nz,.checkticks
.event	call fmpscanevent
	ld a,(ix+FMPCHANNEL.state)
	and (1<<FMPSTATE_ENDED)|(1<<FMPSTATE_START)
	jr nz,.next
	ld a,(ix+FMPCHANNEL.ticksleft)
.checkticks
	dec a
	ld hl,.nextticks
	cp (hl)
	jr nc,.next
	ld (hl),a
.next	ld a,(ix+FMPCHANNEL.index)
	ld de,FMPCHANNEL
	add ix,de
	cp FMPRHYTHMCHANNEL
	jr nz,.channelloop
	ld a,(fmpplayer.passesleft)
	or a
	jr z,.end
	ld hl,(fmplength.readsleft)
	bit 7,h
	jr z,.blockgoeson
	ld de,FMPSCANBLOCK
	add hl,de
	ld (fmplength.readsleft),hl
	ld hl,fmplength.blocksleft
	dec (hl)
	jr z,.unknown
.progresscallback=$+1
	call 0
	ret nz
.blockgoeson
	ld hl,(fmpplayer.waitingchannels)
.waitingchannels=$+1
	ld de,0
	sub hl,de
	ld a,0 ;a channel that was woken by a later one starts at the next tick
	jp nz,.steploop
.nextticks=$+1
	ld a,0
	jp .steploop
.unknown
	ld hl,FMPUNKNOWNLENGTH&0xffff
	ld (fmpplayer.time),hl
	ld a,l
	ld (fmpplayer.time+2),a
.end	ld hl,(fmpplayer.time)
	ld (fmplength.time),hl
	ld a,(fmpplayer.time+2)
	ld (fmplength.time+2),a
	xor a
	ret

fmpscanevent
;ix = FMPCHANNEL
	ld de,fmpreadtimeevent
	ld a,(ix+FMPCHANNEL.index)
	cp FMPRHYTHMCHANNEL
	jr nz,$+5
	ld de,fmpreadrhythmevent
	call fmpseekevent
	ld hl,(fmplength.readsleft)
	ld de,(fmpplayer.commandsleft)
	add hl,de
	ld de,-FMPMAXCOMMANDS
	add hl,de
	ld (fmplength.readsleft),hl
	ret

fmpreadtimeevent
;fmpreadevent without everything that has no influence on the length or on the samples to load
	ld de,fmpreadtimeevent
	push de
	call fmpcountcommand
	jp z,fmpcmdgiveup
	memory_stream_read_1 a
	ld c,a
	and 0x7f
	cp FMPFIRSTCOMMAND
	jr c,.note
	bit 7,c
	jp nz,fmpruncommand
	ld e,a
	ld d,0
	ld hl,fmpparametercounts-FMPFIRSTCOMMAND
	add hl,de
	ld b,(hl)
	inc b
	jp z,fmpruncommand
	djnz .skip
	ret
.skip	jp memorystreamskip
.note	pop de
	bit FMPENVELOPE_PPZ8,(ix+FMPCHANNEL.envelopeflags)
	jr z,.getlength
	cp FMPREST
	jr z,.getlength
	ld a,(ix+FMPCHANNEL.ppz8sample)
	cp FMPPVISAMPLES
	jr nc,.getlength
	ld e,a
	ld d,0
	ld hl,fmpppz8.samples
	add hl,de
	ld (hl),1
	ld hl,fmpppz8.channels
	ld a,(ix+FMPCHANNEL.mask)
	or (hl)
	ld (hl),a
.getlength
	ld a,(ix+FMPCHANNEL.defaultlength)
	bit 7,c
	jr nz,.setlength
	memory_stream_read_1 a
.setlength
	ld (ix+FMPCHANNEL.ticksleft),a
	jp fmpstoreposition

fmpshowlength
;fmploadsamples has to be called before, it uses the progress bar, too
	ld a,(fmplength.time+2)
	ld hl,(fmplength.time)
	and h
	and l
	inc a
	call nz,fmpprintlength
	ld hl,(fmplength.time+1)
	call fmpfitprogresssize
	ld a,b
	ld (fmpcounttick.shift),a
	ld a,l
	ld (fmpcounttick.size),a
	jp setprogressdelta

fmpfitprogresssize
;hl = size
;out: l = size that fits into a byte, b = number of shifts+1
	ld b,1
	jr .checksize
.loop	srl h
	rr l
	inc b
.checksize
	inc h
	dec h
	jr nz,.loop
	ret

fmpprintlength
	ld de,songlengthstr
	ld hl,(fmplength.firstpasstime)
	ld a,(fmplength.firstpasstime+2)
	call .printtime
	ld hl,(fmplength.time)
	ld bc,(fmplength.firstpasstime)
	sub hl,bc
	ld a,(fmplength.firstpasstime+2)
	ld b,a
	ld a,(fmplength.time+2)
	sbc a,b
	ld b,a
	or h
	or l
	ret z
	ld a,' ' : ld (de),a : inc de
	ld a,'+' : ld (de),a : inc de
	ld a,' ' : ld (de),a : inc de
	ld a,b
.printtime
	exx
	ld l,a
	ld h,0
	exx
	jp timetostring

fmpcounttick
;moves the progress bar
	call fmpgetticktime
	ex de,hl
	xor a
	call fmpaddtime
	ld hl,(fmpplayer.time+1)
.shift=$+1
	ld b,0
	jr .next
.loop	srl h
	rr l
.next	djnz .loop
	ld a,l
.size=$+1
	cp 0
	jp c,updateprogress
	ld a,(.size) ;a damaged song can play longer than its scan
	jp updateprogress

fmpgetticktime
;out: de = 256-timer B
	ld a,(fmpplayer.timerb)
	neg
	ld e,a
	ld d,0
	ret nz
	inc d
	ret

fmpaddtime
;ahl = time since the last call
;out: cf=1 if the sum doesn't fit
	ld de,(fmpplayer.time)
	add hl,de
	ld (fmpplayer.time),hl
	ld hl,fmpplayer.time+2
	adc a,(hl)
	ld (hl),a
	ret

fmpparametercounts ;FMPTIMECOMMAND = has influence on the length, or its parameters depend on the channel
	db FMPTIMECOMMAND ; 62 [Tempo]
	db FMPTIMECOMMAND ; 63 [Volume, Mixer]
	db FMPTIMECOMMAND ; 64 [End Of The Loop]
	db FMPTIMECOMMAND ; 65 [Leave The Loop]
	db 0              ; 66 [Tie]
	db 1              ; 67 [Gate Time]
	db FMPTIMECOMMAND ; 68 [Pitch Bend]
	db 1              ; 69 [Volume]
	db 0              ; 6A [Volume Down]
	db 0              ; 6B [Volume Up]
	db 1              ; 6C [Key On Delay]
	db 1              ; 6D [Detune]
	db 2              ; 6E [YM2608 Register]
	db FMPTIMECOMMAND ; 6F [Wake Other Channels]
	db FMPTIMECOMMAND ; 70 [Wait For Another Channel]
	db 1              ; 71 [Voice, Sample]
	db FMPTIMECOMMAND ; 72 [Default Length]
	db 1              ; 73 [Relative Volume, Noise]
	db FMPTIMECOMMAND ; 74 [Song Loop Or End]
	db FMPTIMECOMMAND ; 75 [LFOs On And Off]
	db 5              ; 76 [LFO P]
	db 5              ; 77 [LFO Q]
	db 5              ; 78 [LFO R]
	db FMPTIMECOMMAND ; 79 [Volume LFO, Envelope]
	db 0              ; 7A [Slur]
	db 1              ; 7B [Transpose]
	db FMPTIMECOMMAND ; 7C [Pan, Envelope Of The Song]
	db 1              ; 7D [No Effect]
	db FMPTIMECOMMAND ; 7E [Fade Out Or Relative Detune]
	db 2              ; 7F [LFO Delay]
