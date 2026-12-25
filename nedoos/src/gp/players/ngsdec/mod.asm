; MOD files played by the firmware of GeneralSound, part of mp3.asm
;
; 2025-09-28: original player, moved here from mp3.asm
; getmodtype follows the firmware, https://github.com/psbhlw/gs-firmware/blob/6c783a56147511b43d197e4079e993c2b94b4f12/firmware/src/PLAY.a80#L27
; 2026-12-24: LLM-generated code: window and bars written, the rest refactored in GP style by Claude Opus (Anthropic) in Claude Code

MODCHANNELS = 4 ;the firmware plays no more
MODSILENTNOTE = 127
MODSAMPLESOFFSET = 20
MODSAMPLEINFOSIZE = 30
MODSAMPLELENGTHOFFSET = 22 ;in the sample info, big-endian, in words
MODSAMPLECOUNT = 31
MODOLDSAMPLECOUNT = 15
MODTYPEOFFSET = 1080
MODSONGLENGTHOFFSET = 950
MOD15SAMPLESSONGLENGTHOFFSET = 470

loadmod
;de = file name
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
	call opensongfile
	jp nz,cleanupvars
	ld (.savedsp),sp
	ld a,(filehandle)
	ld b,a
	OS_GETFILESIZE
	ld a,e
	ld de,0x7fff
	add hl,de
	adc a,0
	add hl,hl
	rla
	call setprogressdelta
	ld hl,BUFSIZE
	ld de,BUFADDR
	call readstream_file
	push hl
	call printmodinfo
	call getmodtype
	ld a,(BUFADDR+MODSONGLENGTHOFFSET)
	jr z,$+5
	ld a,(BUFADDR+MOD15SAMPLESSONGLENGTHOFFSET)
	ld (.pattnum),a
	ld hl,titlestr
	ld de,BUFADDR
	ld b,TITLELENGTH+1
.copytitleloop
	ld a,(de)
	ld (hl),a
	inc de
	inc hl
	dec b
	or a
	jr nz,.copytitleloop
	dec hl
.filltitleloop
	ld (hl),' '
	inc hl
	djnz .filltitleloop
	ld (hl),0
	SC GSCMDLOADMODULE
	WC
	SC GSCMDOPENSTREAM
	WC
	pop bc
	ld d,0
.uploadnextchunk
	inc d
	push de
	ld hl,BUFADDR
	ld a,c
	dec bc
	inc b
	ld c,b
	ld b,a
.uploadloop
	ld a,(hl)
	out (GSDAT),a
	WD
	inc hl
	djnz .uploadloop
	dec c
	jr nz,.uploadloop
	ld a,d
	call updateprogress
	call drawloadingprogress
	jr nz,.cancelloading
	ld hl,BUFSIZE
	ld de,BUFADDR
	call readstream_file
	ld bc,hl
	pop de
	ld a,b
	or c
	jr nz,.uploadnextchunk
	call closestream_file
	SC GSCMDCLOSESTREAM
	WC
	ld a,1
	out (GSDAT),a
	SC GSCMDPLAYMODULE
	WC
	call initprogress
.pattnum=$+1
	ld a,0
	call setprogressdelta
	ld hl,modplayerwindowui
	ld (CUSTOMUIADDR),hl
	ld hl,modvisualizerlabelstr
	call setvisualizerlabel
	call midstartvisualizer ;clears the levels
	ld a,MODCHANNELS
	ld hl,midui.bars+MIDUIBAR.level
	ld de,MIDUIBAR
	call visualizerstart
	xor a
	ld (currentposition),a
	ld hl,DEVICE_GS_MASK
	ret
.cancelloading
.savedsp=$+1
	ld sp,0
	call closestream_file
;cold reset because warm reset hangs randomly if stream is not closed
	SC GSCMDCOLDRESET
	WC
	jp cleanupvars

printmodinfo
;the start of the file has to be in the file buffer
	call getmodtype
	ld b,MODOLDSAMPLECOUNT
	ld hl,soundtrackerstr
	jr nz,.settracker
	ld b,MODSAMPLECOUNT
	ld a,(BUFADDR+MODTYPEOFFSET)
	ld hl,protrackerstr
	cp 'M'
	jr z,.settracker
	ld hl,fasttrackerstr
	cp '4'
	jr z,.settracker
	ld hl,startrekkerstr
.settracker
	ld (modtrackertext+CUSTOMUIPRINTTEXT.straddr),hl
	ld ix,BUFADDR+MODSAMPLESOFFSET
	ld c,0
	ld hl,0
	ld iyl,0
.sampleloop
	ld d,(ix+MODSAMPLELENGTHOFFSET+0)
	ld e,(ix+MODSAMPLELENGTHOFFSET+1)
	ld a,d
	or e
	jr z,$+3
	inc c
	add hl,de
	jr nc,$+4
	inc iyl
	ld de,MODSAMPLEINFOSIZE
	add ix,de
	djnz .sampleloop
;iyl:hl words to KB, rounded up
	ld de,1024/2-1
	add hl,de
	ld a,iyl
	adc a,0
	rra
	ld l,h
	ld h,a
	rr l
	push hl
	ld a,c
	ld de,modinstrumentcountstr
	call atodecimalstring
	pop hl
	ld de,modsamplesizestr
	call hltodecimalstring
	ld hl,kbytestr
	ld bc,3
	ldir
	ret

unloadmod
	SC GSCMDWARMRESET
	WC
	ret

playmod
;out: zf=0 if still playing, zf=1 otherwise
	ld a,MODCHANNELS
	ld (isvisualizertimeup.barsleft),a
	call visualizerdraw
	YIELD
	SC GSCMDGETSONGPOSITION
	WC
	WN
	GD
	push af
	call updateprogress
	call updatemodbars
	pop af
;check if the position is increasing monotonically
	ld hl,currentposition
	cp (hl)
	ld (hl),a
	ccf
	sbc a
	ret

updatemodbars
	ld a,(visualizerdraw.isactive)
	or a
	ret z
	ld hl,modnotes
	SC GSCMDGETCHANNELNOTES
	call .readchannels
	SC GSCMDGETCHANNELVOLUMES
	call .readchannels
	ld hl,modnotes
	ld e,0
.channelloop
	ld a,(hl)
	cp MODSILENTNOTE
	jr nc,.nextchannel ;also if the note isn't new
	push hl
	ld bc,modvolumes-modnotes
	add hl,bc
	ld a,(hl)
	add a,a
	jp p,$+5
	ld a,127
	ld d,a
	call midmarknote
	pop hl
.nextchannel
	inc hl
	inc e
	ld a,e
	cp MODCHANNELS
	jr nz,.channelloop
	ret
.readchannels
	WC
	ld b,MODCHANNELS
.readloop
	WN
	GD
	ld (hl),a
	inc hl
	djnz .readloop
	ret

getmodtype
;out: zf=0 for SoundTracker 4/15 file, zf=1 otherwise
	LD A,(BUFADDR+1080)
	CP "M"
	JR Z,TTY1
	CP "4"
	JR Z,TTY1
	CP "F"
	JR Z,TTY1
	ret
TTY1	LD A,(BUFADDR+1081)
	CP "."
	JR Z,TTY2
	CP "L"
	JR Z,TTY2
	CP "!"
	JR Z,TTY2
	CP "C"
	JR Z,TTY2
	ret
TTY2	LD A,(BUFADDR+1082)
	CP "K"
	ret z
	CP "T"
	ret z
	CP "H"
	ret

loadingtitlestr
	db "Loading tracker module...",0
modplayerwindowloading
	PROGRESSIVELOADINGWINDOWTEMPLATE loadingtitlestr,musicprogress+1

soundtrackerstr db "SoundTracker",0
protrackerstr db "ProTracker",0
fasttrackerstr db "FastTracker",0
startrekkerstr db "StarTrekker",0
modtrackerlabelstr db "Tracker:",0
modchannelcountstr db "Channels: ",'0'+MODCHANNELS,0
modinstrumentstextstr db "Instruments: "
modinstrumentcountstr ds 3
modsamplestextstr db "Samples: "
modsamplesizestr ds 4+3
kbytestr db "KB",0
modvisualizerlabelstr db "Channels",0

modplayerwindowui
	INFOWINDOWTEMPLATE titlestr,musicprogress+1
	CUSTOMUIPRINTTEXT ,9,14,modtrackerlabelstr
modtrackertext
	CUSTOMUIPRINTTEXT ,18,14,protrackerstr
	CUSTOMUIPRINTTEXT ,8,15,modchannelcountstr
	CUSTOMUIPRINTTEXT ,49,14,modinstrumentstextstr
	CUSTOMUIPRINTTEXT ,53,15,modsamplestextstr
	CUSTOMUIDRAWEND
