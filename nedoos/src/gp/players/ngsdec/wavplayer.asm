; WAV files on General Sound and NeoGS, part of mp3.asm
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; ngsdec/wavcode.asm runs on the card and plays 8 bits, so it gets only the high bytes of 16-bit samples. With DMA it gets all data and
; plays about 14 bits

	struct WAVVARS
position ds 4 ;of the current chunk in the file
filesize ds 4
rate ds 2
isstereo ds 1
is16bit ds 1
framesize ds 1 ;in the file, 0 = no format chunk yet
datasize ds 4 ;from the start of the sector that has the first sample
datanotread ds 4
progressshift ds 1
readptr ds 2 ;next data in the buffer
dataleft ds 2 ;bytes in the buffer
isstarted ds 1
	ends

loadwav
;the file is open
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
	call wavreadheaders
	ld hl,wavwrongtypestr
	jr nz,.error
	call wavselecttransfermode
	jp nz,gsfailederror.closefile
	call wavstartcard
	jr c,.cancelled
	jp z,gsfailederror.closefile
	call wavinitui
	call wavreaddata.readnext
	ld hl,DEVICE_NEOGS_MASK
	ld a,(vsversion)
	cp SS_VER_VS1103+1
	jr c,$+5
	ld hl,DEVICE_GS_MASK
	xor a
	ret
.error
	ld (ERRORSTRINGADDR),hl
.cancelled
	call closestream_file
	jp cleanupvars

wavreadheaders
;finds the format and the data of the file
;out: zf=1 if the file can be played, the next read starts at the sector with the first sample then
	ld a,(filehandle)
	ld b,a
	OS_GETFILESIZE
	ld (wavvars.filesize),hl
	ld (wavvars.filesize+2),de
	ld hl,0
	ld (wavvars.position),hl
	ld (wavvars.position+2),hl
	xor a
	ld (wavvars.framesize),a
	call wavreadchunkheader
	jr c,.unsupported
	ld hl,wavriffstr
	call wavcheckid
	ret nz
	ld de,8
	add ix,de
	ld hl,wavwavestr
	call wavcheckid
	ret nz
	ld a,12
	ld (wavvars.position),a
	ld a,WAVMAXCHUNKS
.chunkloop
	ld (.chunksleft),a
	call wavreadchunkheader
	jr c,.unsupported
	ld hl,wavdatastr
	call wavcheckid
	jr z,.founddata
	ld hl,wavfmtstr
	call wavcheckid
	jr nz,.nextchunk
	call wavreadformat
	ret nz
.nextchunk
	ld hl,(ix+4)
	ld de,(ix+6)
	ld bc,8+1 ;the next chunk starts at an even address
	add hl,bc
	res 0,l
	jr nc,.sizeset
	inc de
	ld a,d
	or e
	jr z,.unsupported
.sizeset
	ld bc,(wavvars.position)
	add hl,bc
	ld (wavvars.position),hl
	ld hl,(wavvars.position+2)
	adc hl,de
	ld (wavvars.position+2),hl
	jr c,.unsupported
.chunksleft=$+1
	ld a,0
	dec a
	jr nz,.chunkloop
.unsupported
	or 255
	ret
.founddata
	ld hl,(wavvars.position)
	ld bc,8
	add hl,bc
	ld (wavvars.position),hl
	jr nc,.positionset
	ld hl,wavvars.position+2
	inc (hl)
	jr nz,.positionset
	inc hl
	inc (hl)
.positionset
;the size can be wrong if the file was cut or written as a stream, so it is limited to the rest of the file
	ld hl,(wavvars.filesize)
	ld de,(wavvars.position)
	or a
	sbc hl,de
	ex de,hl
	ld hl,(wavvars.filesize+2)
	ld bc,(wavvars.position+2)
	sbc hl,bc
	ex de,hl
	ld a,l
	sub (ix+4)
	ld a,h
	sbc a,(ix+5)
	ld a,e
	sbc a,(ix+6)
	ld a,d
	sbc a,(ix+7)
	jr c,.datasizeset
	ld hl,(ix+4)
	ld de,(ix+6)
.datasizeset
	ld a,(wavvars.framesize)
	or a
	jr z,.unsupported
	dec a
	cpl
	and l
	ld l,a
	or h
	or d
	or e
	jr z,.unsupported
	push de
	push hl
	call wavseek
	ld bc,hl
	ld de,WAVBUFFER
	add hl,de
	ld (wavvars.readptr),hl
	ld hl,0
	or a
	sbc hl,bc
	ld (wavvars.dataleft),hl ;negative, the first read adds the bytes before the first sample too
	pop hl
	pop de
	add hl,bc
	jr nc,$+3
	inc de
	ld (wavvars.datasize),hl
	ld (wavvars.datasize+2),de
	ld (wavvars.datanotread),hl
	ld (wavvars.datanotread+2),de
	xor a
	ret

wavreadformat
;ix = format chunk
;out: zf=1 if it is supported
;keeps ix
	ld a,(ix+5)
	or (ix+6)
	or (ix+7)
	jr nz,.sizeok
	ld a,(ix+4)
	cp 16
	jr c,.unsupported
.sizeok
	ld hl,(ix+8)
	ld de,1
	or a
	sbc hl,de
	jr z,.ispcm
	ld de,0xfffe-1 ;WAVE_FORMAT_EXTENSIBLE has the type in another place
	or a
	sbc hl,de
	ret nz
	ld hl,(ix+32)
	dec hl
	ld a,h
	or l
	ret nz
.ispcm
	ld hl,(ix+10)
	dec hl
	ld a,h
	or a
	ret nz
	ld a,l
	cp 2
	jr nc,.unsupported
	ld (wavvars.isstereo),a
	ld b,a
	ld a,(ix+14)
	or (ix+15)
	ret nz
	ld hl,(ix+12)
	ld (wavvars.rate),hl
	ld a,h
	or l
	jr z,.unsupported
	ld de,WAVMAXRATE+1
	sbc hl,de
	jr nc,.unsupported
	ld hl,(ix+22)
	ld a,l
	sub 8
	jr z,.has8bits
	sub 8
	ret nz
	inc a
	inc b
.has8bits
	ld (wavvars.is16bit),a
	ld a,h
	or a
	ret nz
	inc b
	ld a,0x80
	rlca
	djnz $-1
	ld (wavvars.framesize),a
	ld hl,(ix+20)
	cp l
	ret nz
	ld a,h
	or a
	ret
.unsupported
	or 255
	ret

wavreadchunkheader
;out: ix = data at wavvars.position, cf=1 if the file ends before the end of a chunk header
;the position can be wrong in a damaged file. The OS opens files for writing too, so a seek behind the end would enlarge the file
	ld hl,(wavvars.position)
	ld de,(wavvars.filesize)
	or a
	sbc hl,de
	ld hl,(wavvars.position+2)
	ld de,(wavvars.filesize+2)
	sbc hl,de
	ccf
	ret c
	call wavseek
	push hl
	ld de,BUFADDR
	ld hl,WAVHEADERREADSIZE
	call readstream_file
	pop de
	ld ix,BUFADDR
	add ix,de
	or a
	sbc hl,de
	ret c
	ld de,8
	sbc hl,de
	ret

wavseek
;reading from the start of a sector is faster
;out: hl = offset of wavvars.position in the sector
	ld hl,(wavvars.position)
	ld de,(wavvars.position+2)
	push hl
	ld l,0
	res 0,h
	ld a,(filehandle)
	ld b,a
	OS_SEEKHANDLE
	pop hl
	ld a,h
	and 1
	ld h,a
	ret

wavcheckid
;hl = 4 characters
;ix = chunk
;out: zf=1 if they are the same
	push ix
	pop de
	ld b,4
.checkloop
	ld a,(de)
	cp (hl)
	ret nz
	inc de
	inc hl
	djnz .checkloop
	ret

wavselecttransfermode
;sets isdmaon. The test needs gscode on the card
;out: zf=1 if the card is ready, zf=0 if it doesn't answer anymore
	xor a
	ld (isdmaon),a
	ld a,(vsversion)
	cp SS_VER_VS1103+1
	jr nc,.done ;General Sound
	ld hl,(selecttransfermode.setting)
	ld a,h
	or l
	ret z
	ld a,(hl)
	cp NEOGSDMA_OFF+1
	jp c,selecttransfermode
	cp NEOGSDMA_FAILED
	jp nc,selecttransfermode ;tested already
	assert NEOGSDMA_TESTED > NEOGSDMA_FAILED
	call startstreamcode
	call selecttransfermode
	ret nz
	call gscodereset
.done
	xor a
	ret

wavstartcard
;out: zf=0 if successful, cf=1 if ESC was pressed, zf=1 and cf=0 if the card doesn't answer
	ld (gsnotanswering.stack),sp
	ld a,(cardtablespage)
	SETPGC000
	ld hl,0
	ld de,(wavvars.rate)
	exx
	ld hl,37500
	ld de,0
	exx
	call uintdiv32 ;rate*65536/37500
	ld ix,wavcode+3
	ld (ix+WAVPARAMS.step),hl
	ld a,(wavvars.isstereo)
	ld (ix+WAVPARAMS.isstereo),a
	inc a
	ld c,a
	ld a,(isdmaon)
	or a
	jr z,$+6
	ld a,(wavvars.framesize)
	ld c,a
	ld a,e
	or a
	jr z,$+3
	ld a,c
	ld (ix+WAVPARAMS.shortstep),a
	add a,c
	ld (ix+WAVPARAMS.longstep),a
	ld a,(wavvars.is16bit)
	ld c,a
	ld a,(isdmaon)
	and c
	add a,c ;WAVFULL16BIT if DMA
	ld (ix+WAVPARAMS.is16bit),a
;The firmware may still be testing its memory after GP has detected the card, that takes up to 10 seconds
	ld a,0xf3 ;warm start
	out (GSCOM),a
	ld bc,VSYNC_FREQ*15
.waitloop
	push bc
	YIELD
	call drawloadingprogress
	pop bc
	scf
	ret nz
	in a,(GSCOM)
	rrca
	jr nc,.isready
	dec bc
	ld a,b
	or c
	jr nz,.waitloop
	jp gsnotanswering
.isready
	ld a,0xf5 ;keeps the music engine off, it would write into the program
	call gssendcommand
	ld hl,wavcode_end-wavcode
	ld a,l
	out (GSDAT),a
	ld a,0x14
	call gssendcommand
	ld a,h
	call gssendbyte
	ld hl,WAVPROGSTART
	ld a,l
	call gssendbyte
	ld a,h
	call gssendbyte
	ld hl,wavcode
	ld de,wavcode_end-wavcode
	call gssendblock
	ld hl,WAVPROGSTART
	ld a,l
	out (GSDAT),a
	ld a,0x13
	call gssendcommand
	ld a,h
	call gssendbyte
	xor a
	ld (wavvars.isstarted),a
	inc a
	ret

wavinitui
	ld hl,wav8bitstr
	ld a,(wavvars.is16bit)
	or a
	jr z,$+5
	ld hl,wav16bitstr
	ld (mp3codectext+CUSTOMUIPRINTTEXT.straddr),hl
	ld hl,wavstereostr
	ld a,(wavvars.isstereo)
	or a
	jr nz,$+5
	ld hl,wavmonostr
	ld (mp3modetext+CUSTOMUIPRINTTEXT.straddr),hl
	ld hl,wavformatlabelstr
	ld (mp3codeclabel+CUSTOMUIPRINTTEXT.straddr),hl
	ld hl,wavratelabelstr
	ld (mp3bitratelabel+CUSTOMUIPRINTTEXT.straddr),hl
	ld hl,wavratestr
	ld (mp3bitratetext+CUSTOMUIPRINTTEXT.straddr),hl
	ex de,hl
	ld hl,(wavvars.rate)
	call hltodecimalstring
	ld hl,wavhzstr
	ld bc,4
	ldir
	ld hl,mp3playerwindowui
	ld (CUSTOMUIADDR),hl
;scale the size to 8 bits for updateprogress
	ld hl,(wavvars.datasize)
	ld de,(wavvars.datasize+2)
	ld b,0
.shiftloop
	ld a,d
	or e
	or h
	jr z,.shiftdone
	call wavshiftright
	inc b
	jr .shiftloop
.shiftdone
	ld a,b
	ld (wavvars.progressshift),a
	ld a,l
	jp setprogressdelta

wavshiftright
	srl d
	rr e
	rr h
	rr l
	ret

wavreaddata
;moves the rest of the data in front of the buffer, then reads the next part of the file
	ld hl,(wavvars.readptr)
	ld bc,(wavvars.dataleft)
	ex de,hl
	ld hl,WAVBUFFER
	or a
	sbc hl,bc
	ld (wavvars.readptr),hl
	ex de,hl
	ld a,b
	or c
	jr z,.readnext
	ldir
.readnext
	ld de,WAVREADSIZE
	ld a,(isdmaon)
	or a
	jr z,$+5
	ld de,WAVDMAREADSIZE
	ld hl,(wavvars.datanotread+2)
	ld a,h
	or l
	ld hl,(wavvars.datanotread)
	jr nz,.sizeset
	ld a,h
	or l
	ret z ;everything has been read
	sbc hl,de
	add hl,de
	jr nc,.sizeset
	ex de,hl
.sizeset
	push de
	ex de,hl
	ld de,WAVBUFFER
	call readstream_file
	pop bc
	or a
	sbc hl,bc
	jr z,.readok
;read error: the song ends
	ld hl,0
	ld (wavvars.dataleft),hl
	ld (wavvars.datanotread),hl
	ld (wavvars.datanotread+2),hl
	ret
.readok
	ld hl,(wavvars.dataleft)
	add hl,bc
	ld (wavvars.dataleft),hl
	ld hl,(wavvars.datanotread)
	or a
	sbc hl,bc
	ld (wavvars.datanotread),hl
	ld hl,(wavvars.datanotread+2)
	ld bc,0
	sbc hl,bc
	ld (wavvars.datanotread+2),hl
	ld a,h
	or l
	ld hl,(wavvars.datanotread)
	or h
	or l
	call z,wavpadlastpage
;update progress
	ld hl,(wavvars.datasize)
	ld de,(wavvars.datanotread)
	or a
	sbc hl,de
	ex de,hl
	ld hl,(wavvars.datasize+2)
	ld bc,(wavvars.datanotread+2)
	sbc hl,bc
	ex de,hl
	ld a,(wavvars.progressshift)
	or a
	jr z,.shiftdone
	ld b,a
	call wavshiftright
	djnz $-3
.shiftdone
	ld a,l
	jp updateprogress

wavpadlastpage
;the card takes only complete pages or bursts: repeats the last frame up to the end of it
	ld hl,(wavvars.readptr)
	ld bc,(wavvars.dataleft)
	add hl,bc
	ld de,hl
	ld a,(wavvars.framesize)
	ld c,a
	ld b,0
	or a
	sbc hl,bc
	ld bc,512
	ldir
	call wavgetpageshift
	ld b,a
	ld c,255
	ld hl,(wavvars.dataleft)
	add hl,bc
	ld l,0
	cpl
	and h
	ld h,a
	ld (wavvars.dataleft),hl
	ret

playwav
;sends at most WAVPAGESPERCALL pages
;out: zf=0 if still playing, zf=1 otherwise
	ld (gsnotanswering.stack),sp
	call wavgetpagesleft
	jr nz,.hasdata
	call wavreaddata
	ld a,(isdmaon)
	or a
	jr z,.hasdata
	YIELD ;the bursts have to start right after a timer interrupt, see playdma
.hasdata
	ld a,WAVCMDGETFREEBUFFERSPACE
	call querygs
	jp c,gsfailed
	ld c,a
	call wavgetpagesleft
	jr z,.waitforend
	ld b,a
	ld a,(isdmaon)
	or a
	ld a,b
	jr nz,.senddma
	cp c
	jr c,$+3
	ld a,c
	cp WAVPAGESPERCALL+1
	jr c,$+4
	ld a,WAVPAGESPERCALL
	or a
	jr z,.bufferfull
	call wavsendpages
	or 1
	ret
.senddma
	srl c ;free bursts
	cp c
	jr c,$+3
	ld a,c
.burstspercall=$+1
	ld c,0
	cp c
	jr c,$+3
	ld a,c
	or a
	jr z,.bufferfull
	ld b,a
	ld hl,wavvars.dataleft+1
	assert DMABURSTSIZE == 2*256
	add a,a
	neg
	add a,(hl)
	ld (hl),a
	ld hl,(wavvars.readptr)
	ld (dmaburst.source),hl
.burstloop
	push bc
	call dmaburst
	pop bc
	jp c,gsfailed
	djnz .burstloop
	ld hl,(dmaburst.source)
	ld (wavvars.readptr),hl
	call wavgetpagesleft
	jr z,.returntoui ;the next call reads the file first
	YIELD
.returntoui
	or 1
	ret
.waitforend
	ld a,c
	cp WAVBUFFEREMPTY
	ret z
.bufferfull
	ld hl,wavvars.isstarted
	ld a,(hl)
	or a
	ld (hl),1
	ld a,WAVCMDPLAY
	call z,gssendcommand
	YIELD
	or 1
	ret

wavgetpageshift
;out: a = 1 if 512 bytes in the buffer are one page for the card or one burst, otherwise 0
	ld a,(isdmaon)
	or a
	ret nz
	ld a,(wavvars.is16bit)
	ret

wavgetpagesleft
;out: a = number of complete pages for the card or bursts in the buffer, zf=1 if 0
;keeps bc
	call wavgetpageshift
	rrca ;cf=1 if 512 bytes
	ld a,(wavvars.dataleft+1)
	jr nc,$+4
	srl a
	or a
	ret

	macro WAVSENDPAGES bits
.pageloop
	ld b,128
.pairloop
	if bits == 16
	inc hl
	endif
	ld d,(hl)
	inc hl
	if bits == 16
	inc hl
	endif
	ld e,(hl)
	inc hl
	in a,(GSCOM)
	rrca
	jr c,.isbusy
.send
;the card takes both bytes when it sees the command bit
	out (c),d
	ld a,e
	out (GSCOM),a
	djnz .pairloop
	dec ixl
	jr nz,.pageloop
	ld (wavvars.readptr),hl
	jp waitgscommand
.isbusy
	dup 12 ;longer than an interrupt of the card, waitgscommand is much slower
	in a,(GSCOM)
	rrca
	jr nc,.send
	edup
	call waitgscommand
	jr .send
	endm

wavsendpages
;a = number of pages, not 0
	ld ixl,a
	ld c,a
	ld a,(wavvars.is16bit)
	or a
	ld a,c
	jr z,$+3
	add a,a
	ld hl,wavvars.dataleft+1
	neg
	add a,(hl)
	ld (hl),a
	ld a,(wavvars.is16bit)
	or a
	ld hl,(wavvars.readptr)
	ld c,GSDAT
	jp nz,wavsendpages16bit
	WAVSENDPAGES 8

wavsendpages16bit
	WAVSENDPAGES 16

wavriffstr db "RIFF"
wavwavestr db "WAVE"
wavfmtstr db "fmt "
wavdatastr db "data"
wavwrongtypestr db "Only PCM WAV files up to 48 kHz are supported!",0
wavloadingstr db "Loading WAV file...",0
wavplayerwindowloading
	PROGRESSIVELOADINGWINDOWTEMPLATE wavloadingstr,musicprogress+1
wavformatlabelstr db "Format:",0
wavratelabelstr db "   Rate:",0
wav8bitstr db "PCM, 8 bits",0
wav16bitstr db "PCM, 16 bits",0
wavstereostr db "Stereo",0
wavmonostr db "Mono",0
wavhzstr db " Hz",0
wavratestr ds 5+4
