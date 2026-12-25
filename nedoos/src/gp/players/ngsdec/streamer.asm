; mp3, ogg and aac on the codec of NeoGS, part of mp3.asm
;
; 2025-09-28: original player, moved here from mp3.asm
; 2026-12-24: LLM-generated code: DMA written, the rest refactored in GP style by Claude Opus (Anthropic) in Claude Code

DMABURSTSPERFRAME = 6 ;11 ms on ATM2, more would lose timer interrupts
	assert BUFSIZE%DMABURSTSIZE == 0
BYTESBETWEENUIPOLLS = 4096 ;power of 2
	assert BUFSIZE%BYTESBETWEENUIPOLLS == 0
MP3MINFREEBUFFERPAGES = 6
MP3PADDINGFRAMESIZE = 417 ;128 kbps, 44100 Hz
MP3PADDINGFRAMESIDEINFO = 0x8f40 ;main_data_begin = 129, the first frame has 0 because there is no frame before it

loadmp3
;de = file name
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
	call isonneogsdrive
	jp z,setneogsdriveerror
	ld hl,mp3playerwindowui
	ld (CUSTOMUIADDR),hl
	call setdefaultstreaminfoui
	call opensongfile
	jp nz,cleanupvars
	ld a,(filehandle)
	ld b,a
	OS_GETFILESIZE
	ld a,e
	call setprogressdelta
	call startmp3program
	call selecttransfermode
	jp nz,closefileandsetgserror
	ld hl,firstpaddingframedata
	ld (paddingframedataptr),hl
	ld hl,0
	ld (paddingframecount),hl
	ld (bufferdataleft),hl
	ld hl,DEVICE_NEOGS_MASK
	xor a
	ret

unloadmp3
	call closestream_file
	call exitmp3program
;the firmware clears the command bit again while it starts, a real command could get lost
	SC GSCMDNOP
	ld b,GSRESETFRAMES
	call waitgscommandframes
	ld a,b
	or a
	ret nz
	jp resetgsandcheckanswer

playmp3
;out: zf=0 if still playing, zf=1 otherwise
isdmaon=$+1
	ld a,0
	or a
	jp nz,playmp3dma
bufferreadptr=$+1
	ld hl,0
bufferdataleft=$+1
	ld bc,0
	ld a,c
	or b
	jr nz,.checkifcanupload
.readfilechunk
	call ispaddingsent
	ret z
	call fillmp3buffer
	ld hl,BUFADDR
	ld bc,BUFSIZE/256 ;b = 0: 256 bytes
	jr .checkifcanupload
.uploaddataloop
	ld a,(hl)
	out (GSDAT),a
	WD
	inc hl
	djnz .uploaddataloop
	dec c
	ld a,c
	and BYTESBETWEENUIPOLLS/256-1
	jr z,returntouiwithoutyield
	rrca
	jr nc,.uploaddataloop ;poll GS once per 512 bytes
.checkifcanupload
	SC CMDGETFREEBUFFERSPACE
	WC
	WN
	GD
	cp MP3MINFREEBUFFERPAGES
	jr nc,.uploaddataloop
	ld (bufferreadptr),hl
	ld (bufferdataleft),bc
endplayframe
	call checkstreaminfo
	jp c,endsongandresetgs
	YIELD
	or 1
	ret
returntouiwithoutyield
;a slow computer may never fill the buffer of NeoGS, but GP has to read the keyboard
	ld (bufferreadptr),hl
	ld (bufferdataleft),bc
	call checkstreaminfo
	jp c,endsongandresetgs
	or 1
	ret

checkstreaminfo
;out: cf=1 if NeoGS doesn't answer
	ld a,CMDGETSTREAMINFO
	call querygs
	ret c
streaminfobyte=$+1
	ld b,255
	cp b
	call nz,updatestreaminfo
	or a
	ret

ispaddingsent
;out: zf=1 if yes
	ld hl,(paddingframecount)
	ld de,150
	sub hl,de
	sbc a
	ret

playmp3dma
;called right after a timer interrupt, the bursts keep the interrupts off and have to end before the next one
.burstsleft=$+1
	ld a,0
	or a
	jr nz,.senddata
	call ispaddingsent
	ret z
	call fillmp3buffer
	ld hl,BUFADDR
	ld (dmaburst.source),hl
	ld a,BUFSIZE/DMABURSTSIZE
	ld (.burstsleft),a
	jr endplayframe ;the next interrupt can come any time now
.senddata
	ld b,DMABURSTSPERFRAME
.burstloop
	push bc
	ld a,CMDGETFREEBUFFERSPACE
	call querygs
	jr c,.failed
	cp MP3MINFREEBUFFERPAGES
	jr c,.bufferfull
	call dmaburst
	jr c,.failed
	pop bc
	ld hl,.burstsleft
	dec (hl)
	jr z,endplayframe
	djnz .burstloop
	jr endplayframe
.bufferfull
	pop bc
	jr endplayframe
.failed
	pop bc
	jp endsongandresetgs

updatestreaminfo
	ld (streaminfobyte),a
	cp 255
	jr z,.decoderidle
	ld c,a
	and 31
	add a,a
	add a,a
	add a,a
	add a,mp3bitratearraystr%256
	ld l,a
	adc a,mp3bitratearraystr/256
	sub l
	ld h,a
	ld (mp3bitratetext+CUSTOMUIPRINTTEXT.straddr),hl
	ld a,b
	inc b
	jr z,.forcefullupdate
	xor c
	and %11100000
	ld ix,bitrateonlyui
	jp z,drawcustomui
.forcefullupdate
	bit 7,c	
	jr z,.notmpeg
	ld hl,decodermpegstr
	ld (mp3codectext+CUSTOMUIPRINTTEXT.straddr),hl
	ld a,c
	rlca
	rlca
	rlca
	and 3
	ld b,a
	add a,a
	add a,a
	ld c,a
	add a,a
	add a,b
	add a,c ;a*13
	add a,mp3modes%256
	ld l,a
	adc a,mp3modes/256
	sub l
	ld h,a
	ld (mp3modetext+CUSTOMUIPRINTTEXT.straddr),hl
	ld ix,allstreamstatsui
	jp drawcustomui
.decoderidle
	call setdefaultstreaminfoui
	ld ix,allstreamstatsui
	jp drawcustomui
.notmpeg
	bit 6,c
	ld hl,decoderaacstr
	jr z,$+5
	ld hl,decoderoggstr
	ld (mp3codectext+CUSTOMUIPRINTTEXT.straddr),hl
	ld hl,emptyfieldstr
	ld (mp3modetext+CUSTOMUIPRINTTEXT.straddr),hl
	ld ix,allstreamstatsui
	jp drawcustomui

setdefaultstreaminfoui
	ld hl,emptyfieldstr
	ld (mp3codectext+CUSTOMUIPRINTTEXT.straddr),hl
	ld (mp3modetext+CUSTOMUIPRINTTEXT.straddr),hl
	ld (mp3bitratetext+CUSTOMUIPRINTTEXT.straddr),hl
	ret

mp3bitratearraystr
	db "8Kbps  ",0
	db "16Kbps ",0
	db "24Kbps ",0
	db "32Kbps ",0
	db "40Kbps ",0
	db "48Kbps ",0
	db "56Kbps ",0
	db "64Kbps ",0
	db "80Kbps ",0
	db "96Kbps ",0
	db "112Kbps",0
	db "128Kbps",0
	db "144Kbps",0
	db "160Kbps",0
	db "176Kbps",0
	db "192Kbps",0
	db "224Kbps",0
	db "256Kbps",0
	db "288Kbps",0
	db "320Kbps",0
	db "352Kbps",0
	db "384Kbps",0
	db "416Kbps",0
	db "448Kbps",0
	; emptyfieldstr

emptyfieldstr  db "-              ",0
decoderaacstr  db "AAC (ADTS/ADIF)",0
decoderoggstr  db "Ogg Vorbis     ",0
decodermpegstr db "MPEG Audio     ",0

mp3modes
	db "Stereo      ",0
	db "Joint Stereo",0
	db "Dual Channel",0
	db "Mono        ",0

fillmp3buffer
	ld hl,(paddingframecount)
	ld a,l
	or h
	ld hl,BUFSIZE
	ld de,BUFADDR
	jr nz,writepadding
	call readstream_file
	ld bc,hl
	ld hl,BUFADDR
	add hl,bc
	ex de,hl
	ld hl,BUFSIZE
	sub hl,bc
	jr nz,writepadding
	ld hl,(filechunkcounter)
	ld de,BUFSIZE>>8
	add hl,de
	ld (filechunkcounter),hl
	ld a,h
	jp updateprogress

writepadding
;hl = number of bytes, not 0
;de = address
	push hl
	ld hl,paddingframedata_end
paddingframedataptr=$+1
	ld bc,0
	sub hl,bc
	ld bc,hl ;rest of the current frame
	pop hl
	sub hl,bc
	jr nc,.hasspace
	add hl,bc
	ld bc,hl
	ld hl,0
.hasspace
	push hl
	ld hl,(paddingframedataptr)
	ldir
	ld (paddingframedataptr),hl
	ld bc,paddingframedata_end
	sub hl,bc
	jr nz,.framecontinues ;the buffer is full
	ld hl,paddingframedata
	ld (paddingframedataptr),hl
	ld hl,(paddingframecount)
	inc hl
	ld (paddingframecount),hl
.framecontinues
	pop hl
	ld a,h
	or l
	jr nz,writepadding
	ret

startmp3program
;the page of the file buffer is at 0xc000 afterwards
	ld a,(cardtablespage)
	SETPGC000
	ld hl,mp3program
	ld de,mp3program_end-mp3program
	call uploadandstartprogram
	ld a,(pageC000)
	SETPGC000
	ret

exitmp3program
	SC CMDRESET
	ld b,GSRESETFRAMES
	jp waitgscommandframes

buildpaddingframes
;keeps ix
	ld hl,paddingframestart
	ld de,firstpaddingframedata
	ld bc,PADDINGFRAMESTARTSIZE
	ldir
	ld hl,de
	dec hl
	ld bc,MP3PADDINGFRAMESIZE-PADDINGFRAMESTARTSIZE
	ldir
	ld hl,firstpaddingframedata
	ld bc,MP3PADDINGFRAMESIZE
	ldir
	ld hl,MP3PADDINGFRAMESIDEINFO
	ld (paddingframedata+4),hl
	ret

paddingframestart
	db 0xFF,0xFB,0x90,0x64,0x00,0x0F,0xF0,0x00,0x00
	db 0x69,0x00,0x00,0x00,0x08,0x00,0x00,0x0D,0x20
	db 0x00,0x00,0x01,0x00,0x00,0x01,0xA4,0x00,0x00
	db 0x00,0x20,0x00,0x00,0x34,0x80,0x00,0x00,0x04
	db 0x55 ;fills the rest of the frame
PADDINGFRAMESTARTSIZE = $-paddingframestart

codectextstr db "Codec:",0
bitratetextstr db "Bitrate:",0
modetextstr db "Mode:",0
uploadtextstr db "Upload:",0

mp3playerwindowui
	INFOWINDOWTEMPLATE titlestr,musicprogress+1
	CUSTOMUIPRINTTEXT ,11,14,codectextstr
	CUSTOMUIPRINTTEXT ,45,14,modetextstr
	CUSTOMUIPRINTTEXT ,9,15,bitratetextstr
	CUSTOMUIPRINTTEXT ,43,15,uploadtextstr
mp3dmastatustext
	CUSTOMUIPRINTTEXT ,51,15,nodmastr
allstreamstatsui
	CUSTOMUISETCOLOR ,COLOR_PANEL_FILE
mp3codectext
	CUSTOMUIPRINTTEXT ,18,14,emptyfieldstr
mp3modetext
	CUSTOMUIPRINTTEXT ,51,14,emptyfieldstr
bitrateonlyui
	CUSTOMUISETCOLOR ,COLOR_PANEL_FILE
mp3bitratetext
	CUSTOMUIPRINTTEXT ,18,15,emptyfieldstr
	CUSTOMUIDRAWEND
