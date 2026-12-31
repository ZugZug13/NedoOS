; Samples of FMP songs: finds and loads the PVI file, uploads it to the RAM of the YM2608
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

FMPPVIVERSION = 0x2a ;older songs don't name a PVI file
FMPPVINAMEOFFSET = 10 ;in front of the signature of the song
FMPPVINAMELENGTH = 8
FMPPVINAMESLENGTH = 2*(FMPPVINAMELENGTH+4)+3 ;one for the ADPCM channel, one for PPZ8
FMPPVISAMPLES = 128
FMPPVICHUNK = 0x8000
FMPPVICHUNKSIZE = 0x4000
FMPADPCMRAMSIZE = 0x2000 ;in units of 32 bytes

	struct FMPPVISAMPLE
start ds 2
end ds 2
	ends

	struct FMPPVIHEADER
signature ds 8
pitch ds 2 ;for all samples
unknown ds 6
samples ds FMPPVISAMPLE*FMPPVISAMPLES
	ends

	struct FMPPVI
songnameaddr ds 2
bufferpage ds 1
loadedunits ds 2 ;as in FMPSAMPLE.start
header FMPPVIHEADER
	ends

fmploadsamples
;fmpcheckheader and fmpsettitle have to be called before, the path replaces the raw title
;out: zf=0 if loading was cancelled or if the file is missing, ERRORSTRINGADDR is set then
	ld hl,0
	ld (fmppvi.loadedunits),hl
	ld de,-FMPPVINAMEOFFSET
	call fmpgetpvipath
	ret z
	call fmpopenpvi
	ret nz
	ld hl,pcmchannelsstr
	inc (hl)
	ld a,(fmpppz8.devicemask)
	or a
	jr nz,.hasppz8 ;only a PC-9801-86 can play PPZ8, fmploadppz8samples has set the rest
	ld hl,speakboardstr ;a PC-9801-86 has no memory for ADPCM samples
	ld (playerwindowui.board+CUSTOMUIPRINTTEXT.straddr),hl
	call fmpaddpviname
	call fmpgetloadingsize
	call fmpsetloadingsize
.hasppz8
	ld hl,fmpuploadregisters
	ld b,(fmpuploadregistersend-fmpuploadregisters)/2
.registerloop
	push bc
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
	call opnawritefm2
	pop bc
	djnz .registerloop
.chunkloop
	ld a,(fmppvi.bufferpage)
	SETPG8000
	ld de,FMPPVICHUNK
	ld hl,FMPPVICHUNKSIZE
	call readstream_file
	ld a,h
	or l
	jr z,.finish
	push hl
	call fmpuploadchunk
	pop hl
	ld de,31
	add hl,de
	xor a
	dup 3
	add hl,hl
	rla
	edup
	ld l,h
	ld h,a
	ld de,(fmppvi.loadedunits)
	add hl,de
	ld (fmppvi.loadedunits),hl
	dup 3
	srl h
	rr l
	edup
	ld de,(fmpppz8.loadedunits)
	add hl,de
	call fmpupdateloading
	jr nz,.finish
	ld a,(fmppvi.loadedunits+1)
	cp FMPADPCMRAMSIZE/256
	jr nz,.chunkloop ;the rest of a bigger file doesn't fit
.finish
	push af
	call fmpstopsample
	call closestream_file
	pop af
	ret

fmpgetpvipath
;de = position of the name, from the signature of the song
;out: path of the PVI file in fmploader.rawtitle, zf=1 if the song doesn't name one
	ld a,(fmploader.version)
	cp FMPPVIVERSION
	jr c,.nofile
	push de
	ld hl,(fmppvi.songnameaddr)
	ld de,fmploader.rawtitle
	ld bc,de ;end of the folder
.copypathloop
	ld a,(hl)
	inc hl
	ld (de),a
	inc de
	cp '/'
	jr nz,$+4
	ld bc,de
	or a
	jr nz,.copypathloop
	ld (fmpopenpvi.nameaddr),bc
	pop de
	push bc
	ld hl,(fmploader.signatureposition)
	add hl,de
	call fmpseek
	pop de
	ld b,FMPPVINAMELENGTH
.nameloop
	memory_stream_read_byte a
	cp ' '+1
	jr c,.nameend
	ld (de),a
	inc de
	djnz .nameloop
.nameend
	ld a,b
	cp FMPPVINAMELENGTH
	ret z
	ld hl,fmppviextensionstr
	ld bc,fmppviextensionstrend-fmppviextensionstr
	ldir
	ret
.nofile
	xor a
	ret

fmpopenpvi
;fmpgetpvipath has to be called before
;out: zf=0 if the file is missing or damaged, ERRORSTRINGADDR is set then
.nameaddr=$+1
	ld hl,0
	ld de,pvinamestr
	ld bc,FMPPVINAMELENGTH+fmppviextensionstrend-fmppviextensionstr
	ldir
	ld de,fmploader.rawtitle
	call openstream_file
	or a
	jr nz,.missing
	ld de,fmppvi.header
	ld hl,FMPPVIHEADER
	call readstream_file
	ld de,-FMPPVIHEADER
	add hl,de
	jr nc,.damaged
	ld hl,(fmppvi.header.signature)
	ld de,'VP'
	sub hl,de
	ret z
.damaged
	call closestream_file
.missing
	ld hl,pvierrorstr
	ld (ERRORSTRINGADDR),hl
	or h ;zf=0
	ret

fmpaddpviname
;adds the name of the open file to the info window
	ld hl,pvinamesstr
	ld (playerwindowui.pviname+CUSTOMUIPRINTTEXT.straddr),hl
	ld de,pvinamestr
	ld a,(hl)
	or a
	jr z,.copyname
.compareloop
	ld a,(de)
	cp (hl)
	jr nz,.addname
	inc hl
	inc de
	or a
	jr nz,.compareloop
	ret ;both parts of the song use the same file
.addname
	xor a
	ld bc,FMPPVINAMESLENGTH
	cpir
	dec hl
	ex de,hl
	ld hl,plusstr
	ld bc,3
	ldir
	ex de,hl
.copyname
	ex de,hl
	ld hl,pvinamestr
	ld bc,FMPPVINAMELENGTH+fmppviextensionstrend-fmppviextensionstr
	ldir
	ret

fmpgetloadingsize
;out: hl = size of the open file for the loading bar, in units of 256 bytes. The upload is faster than fmpconvertchunk, that takes 32 bytes as a unit
	ld a,(filehandle)
	ld b,a
	OS_GETFILESIZE
	ld a,d
	or a
	jr nz,.toobig
	ld a,e
	cp FMPADPCMRAMSIZE/2048
	jr nc,.toobig
	ld l,h
	ld h,a
	inc hl
	ret
.toobig	ld hl,FMPADPCMRAMSIZE/8
	ret

fmpsetloadingsize
;hl = size of both files, the bar can't start again for the second one
	call fmpfitprogresssize
	ld a,b
	ld (fmpupdateloading.shift),a
	ld a,l
	jp setprogressdelta

fmpupdateloading
;hl = position
;out: zf=0 if ESC was pressed
.shift=$+1
	ld b,0
	jr .next
.loop	srl h
	rr l
.next	djnz .loop
	ld a,l
	call updateprogress
.progresscallback=$+1
	jp 0

fmpuploadchunk
;hl = size of the data at FMPPVICHUNK, the chip goes on behind the previous chunk
	push hl
	call turnturbooff ;the delay below is fixed, waiting for the chip's ready flag would make the loop slower at 7 MHz and below
	ld bc,OPNA2_REG
	ld a,0x08
	out (c),a
	ld bc,OPNA2_DAT
	ld hl,FMPPVICHUNK
	pop de
.loop
	dup 2
	push af : pop af ;71 T per byte at 3.5 MHz are enough for the RAM
	edup
	ld a,(hl)
	inc hl
	out (c),a
	dec de
	ld a,d
	or e
	jr nz,.loop
	jp turnturboon

fmpsetpvisample
;a = number of the sample+128
	add a,a
	ld l,a
	ld h,0
	add hl,hl
	ld de,fmppvi.header.samples
	add hl,de
	ld de,fmpplayer.sample
	ld bc,FMPPVISAMPLE
	ldir
	ld hl,(fmppvi.header.pitch)
	ld (fmpplayer.sample.pitch),hl
	ret

fmpuploadregisters ;value and register: reset, write to the RAM in 1-bit mode from 0 to the end, no limit
	dw 0x0100,0x6000,0x0001,0x0002,0x0003,0xff04,0xff05,0xff0c,0xff0d
fmpuploadregistersend
plusstr
	db " + "
fmppviextensionstr
	db ".PVI",0
fmppviextensionstrend
