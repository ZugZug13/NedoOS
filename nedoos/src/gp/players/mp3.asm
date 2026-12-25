; Player for NeoGS decoder chip (also GS/NeoGS .mod player)
; Supports a range of VLSI decoders: VS1001, VS1011, VS1003, VS1033, VS1053
; Also SMF and Recomposer (RCP) player for the real-time MIDI mode of VS1003, VS1033 and VS1053
; Also WAV player for the DAC of General Sound and NeoGS
; LLM-generated code: the DMA mode (*dma*), the MIDI part (*mid*) and the WAV part (*wav*) were written by Claude Opus (Anthropic) in Claude Code

	DEVICE ZXSPECTRUM128
	include "../_sdk/sys_h.asm"
	include "ngsdec/gscodedefs.asm"
	include "ngsdec/gsports.asm"
	include "ngsdec/vs10xx.asm"
	include "playerdefs.asm"

BUFADDR = 0x8000
BUFSIZE = 0x8000

DMABURSTSPERFRAME = 6 ;11 ms on ATM2, the slowest computer: has to end before the next timer interrupt, which would get lost
	assert BUFSIZE%DMABURSTSIZE == 0
UIPOLLSIZE = 4096 ;when the ports are used, GP gets control at least once per this many bytes. Has to be a power of 2
	assert BUFSIZE%UIPOLLSIZE == 0

TITLELENGTH = 64
MEMORYSTREAMMAXPAGES = 210
MEMORYSTREAMERRORMASK = 255
SMFMAXTRACKS = 64
smftitlebuffer equ titlestr
smftitlelength equ TITLELENGTH
MIDVISUALIZERLIMIT = 8 ;events and bars per frame, as in pt3.asm: midsongplay never catches up, so drawing must not make a frame late
	assert MIDVISUALIZERLIMIT <= 127 ;isvisualizertimeup.left is signed

WAVBUFFER = BUFADDR+512 ;the rest of the last chunk is in front of it
WAVREADSIZE = 8192 ;more would leave the card without data for too long
WAVDMAREADSIZE = 15*1024 ;after every read the bursts have to wait for the next timer interrupt
WAVHEADERREADSIZE = 1024
WAVMAXCHUNKS = 64 ;a broken file could have a million of them
WAVPAGESPERCALL = 16 ;4 KB on the card, then GP gets control
WAVMAXRATE = 48000
	assert WAVBUFFER+WAVDMAREADSIZE+512 <= BUFADDR+0x4000 ;the other page has the card tables

	macro WAITGSCOMMAND failaddr
;waits until NeoGS has taken the command. No writes to memory, so it works while DMA is on
;spoils a, de
	ld de,0
.waitloop
	in a,(GSCOM)
	rrca
	jr nc,.taken
	dec de
	ld a,d
	or e
	jr nz,.waitloop
	jp failaddr
.taken
	endm

	org PLAYERSTART

begin   PLAYERHEADER 0

FILETYPE_MP3 = 1
FILETYPE_MOD = 2
FILETYPE_MID = 3
FILETYPE_WAV = 4

isfilesupported
;cde = file extension
;out: zf=1 if this player can handle the file and the sound hardware is available, zf=0 otherwise
	call ismidfile
.disablemid=$+1
	jr z,.checkmid
	call iswavfile
	jr z,.initwavvars
	ld a,c
	cp 'o'
	jp nz,.checkaac
	ld hl,'gg'
	sbc hl,de
	jp nz,.checkaac
	ld a,(vsversion)
	cp SS_VER_VS1053
	jr z,.initmp3vars
	cp SS_VER_VS1063
	jr z,.initmp3vars
	ret
.checkaac
	cp 'a'
	jp nz,.checkmp3mod
	ld hl,'ac'
	sbc hl,de
	jp nz,.checkmp3mod
	ld a,(vsversion)
	cp SS_VER_VS1053
	jr z,.initmp3vars
	cp SS_VER_VS1033
	jr z,.initmp3vars
	cp SS_VER_VS1063
	jr z,.initmp3vars
	ret
.checkmp3mod
	cp 'm'
	ret nz
	ld hl,'od'
	sbc hl,de
.disablemod=$+1
	jr z,.initmodvars
	ld hl,'p3'
	sub hl,de
	ret nz
.initmp3vars
	ld hl,0
	ld (CUSTOMUIADDR),hl
	ld a,FILETYPE_MP3
	ld (filetype),a
	ret
.initmodvars
	ld hl,modplayerwindowloading
	ld (CUSTOMUIADDR),hl
	ld a,FILETYPE_MOD
	ld (filetype),a
	ret
.checkmid
	ld a,(vsversion)
	cp SS_VER_VS1053
	jr z,.initmidvars
	cp SS_VER_VS1003
	jr z,.initmidvars
	cp SS_VER_VS1033
	ret nz
.initmidvars
	ld hl,midiplayerwindowloading
	ld (CUSTOMUIADDR),hl
	ld a,FILETYPE_MID
	ld (filetype),a
	ret
.initwavvars
	ld hl,wavplayerwindowloading
	ld (CUSTOMUIADDR),hl
	ld a,FILETYPE_WAV
	ld (filetype),a
	ret

iswavfile
;cde = file extension
;out: zf=1 if it is wav
	ld a,c
	cp 'w'
	ret nz
	ld hl,'av'
	sbc hl,de
	ret

cleanupvars
;out: zf=0 so this function can be used as error handler
	call visualizerstop
	xor a
	ld (titlestr),a
	ld (filechunkcounter+0),a
	ld (filechunkcounter+1),a
	ld (filetype),a
	dec a
	ld (streaminfobyte),a
	jp initprogress

isfilesupportedgsonly
;specialized function for GeneralSound
	call iswavfile
	jr z,isfilesupported.initwavvars
	ld a,c
	cp 'm'
	ret nz
	ld hl,'od'
	sbc hl,de
	ret nz
	ld a,(isfilesupported.disablemod)
	sub 1
	sbc a,a
	ret nz ;disabled
	jr isfilesupported.initmodvars

ismodenabled
;output: zf=1 if .mod is enabled on this device, zf=0 otherwise
	ld de,(ix+GPSETTINGS.moddevice)
	ld a,d
	or e
	ret z
	ld a,(de)
	cp '0'
	ret z
	cp '2'
	ret

checkmididevicesettings
;output: zf=1 if this player is enabled, zf=0 otherwise
	ld de,(ix+GPSETTINGS.mididevice)
	ld a,d
	or e
	ret z
	ld a,(de)
	cp '0'
	ret z
	cp '2'
	ret z
	ld a,0
	ld (isfilesupported.disablemid),a
	ret

playerinit
;ix = GPSETTINGS
;a = player page
;out: zf=1 if init is successful, hl=init message
;the variables overlay the card tables, so nothing may write to them before initcardtables has copied the tables
	ld (.settingsaddr),ix
	ld a,(ix+GPSETTINGS.sharedpages)
	ld (page8000),a
	ld a,(ix+GPSETTINGS.sharedpages+1)
	ld (pageC000),a
	ld hl,(ix+GPSETTINGS.drawprogresscallback)
	ld (drawloadingprogress.callback),hl
	ld hl,(ix+GPSETTINGS.drawcustomui)
	ld (drawcustomui.callback),hl
	call visualizerinit
;detect the device only once, later inits use the result stored in GPSETTINGS
	ld a,(ix+GPSETTINGS.gsstatus)
	or a
	jr nz,.detected
;	call gssoftreset
;b==0 if no reply from GS
;	dec b
;	inc b
;	call z,gshardreset
	call gshardreset
;b==0 if no reply from GS
	ld a,b
	cp 1
	ld a,1
	jr c,.storestatus
;get chip id
	ld hl,cardtables+(gscode-0xc000) ;in the player file as loaded
	ld de,gscode_end-gscode
	call gsstartcode
	SC CMDGETCHIPID
	WC
	WN
	GD
	ld (vsversion),a
	call gscodereset
	ld a,2
.storestatus
	ld ix,(.settingsaddr)
	ld (ix+GPSETTINGS.gsstatus),a
	ld a,(vsversion)
	ld (ix+GPSETTINGS.vsversion),a
.detected
	ld a,(ix+GPSETTINGS.gsstatus)
	cp 2
	ld hl,nodevicestr
	ret nz
	ld a,(ix+GPSETTINGS.vsversion)
	ld (vsversion),a
.settingsaddr=$+2
	ld ix,0
	call ismodenabled
	jr z,$+6
	xor a
	ld (isfilesupported.disablemod),a
	ld a,(vsversion)
	cp SS_VER_VS1103+1
	jr nc,.initgsonly
	rrca
	rrca
	add a,idtostr%256
	ld l,a
	adc a,idtostr/256
	sub l
	ld h,a
	ld de,chipidstr
	ld bc,4
	ldir
	call checkmididevicesettings
	ld hl,ngsinitokstr
	jr initcardtables
.initgsonly
	ld hl,isfilesupportedgsonly
	ld (ISFILESUPPORTEDPROCADDR),hl
	ld hl,gsinitokstr
initcardtables
;the last part of playerinit: moves the card tables to their own page, then sets up the variables
;ix = GPSETTINGS
;hl = init message
;out: zf=1 if successful, hl = init message
	push hl
	push ix
	OS_NEWPAGE
	pop ix
	pop hl
	or a
	jr z,.haspage
	ld hl,outofmemorystr
	ret
.haspage
	push hl
	ld a,e
	push af
	SETPGC000
	ld hl,cardtables
	ld de,0xc000
	ld bc,cardtablesend-cardtables
	ldir
	pop af
	ld (cardtablespage),a
	call initdma
	call cleanupvars
	pop hl
	xor a
	ret

playerdeinit
cardtablespage=$+1
	ld e,0
	OS_DELPAGE
	ret

musicload
;cde = file extension
;hl = input file name
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
gsanswers=$+1
	ld a,1
	or a
	jp z,gsfailederror
	push hl
	ld a,(filetype)
	cp FILETYPE_MOD
	jr z,.canread
	call isonneogsdrive
	jp z,neogsdriveerror
.canread
	ld a,(filetype)
	cp FILETYPE_MP3
	jr nz,.skipmp3setup
	ld hl,mp3playerwindowui
	ld (CUSTOMUIADDR),hl
	call setdefaultstreaminfoui
.skipmp3setup
	pop de
	ld a,(filetype)
	cp FILETYPE_MID
	jp z,loadmid
	call openstream_file
	or a
	jp nz,cleanupvars
page8000=$+1
	ld a,0
	SETPG8000
pageC000=$+1
	ld a,0
	SETPGC000
	ld a,(filetype)
	cp FILETYPE_MOD
	jp z,loadmod
	cp FILETYPE_WAV
	jp z,loadwav
	ld a,(filehandle)
	ld b,a
	OS_GETFILESIZE
	ld a,e
	call setprogressdelta
	call startstreamcode
	call selecttransfermode
	jp nz,gsfailederror.closefile
	ld hl,firstpaddingframedata
	ld (paddingframedataptr),hl
	ld hl,0
	ld (paddingframecount),hl
	ld (bufferdataleft),hl
	ld hl,DEVICE_NEOGS_MASK
	xor a
	ret

neogsdriveerror
	pop hl
	ld hl,neogsdriveerrorui | 0x8000
	ld (ERRORSTRINGADDR),hl
	jp cleanupvars

isonneogsdrive
;the OS reads drive N: with its own code on the NeoGS card, streaming would overwrite this code
;hl = file name, with the drive if it comes from a playlist
;out: zf=1 if the file is on drive N:
	inc hl
	ld a,(hl)
	dec hl
	cp ':'
	jr z,.hasdrive
	ld de,currentpath
	OS_GETPATH
	ld hl,currentpath
.hasdrive
	ld a,(hl)
	or 0x20
	cp 'n'
	ret

loadmid
;de = file name
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
	call memorystreamloadfile
	ld hl,loadingerrorstr
	jr nz,.error
	ld a,(cardtablespage) ;rcpplayer is there
	SETPGC000
	call midsongload
	jr nz,.error
	call startmidicode
	jr z,.nocard
	call midprintinfo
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
	jp gsfailederror

startmidicode
;starts midicode on the card and switches the codec to its MIDI mode
;out: zf=0 if successful, zf=1 if NeoGS doesn't answer
	ld (gsnotanswering.stack),sp
	xor a
	ld (isdmaon),a
	ld a,(cardtablespage)
	SETPGC000
	ld hl,midicode
	ld de,midicode_end-midicode
	call gsstartcode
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
;the time that the codec needs to start isn't documented, 100 milliseconds were enough in tests
	ld b,5
.waitloop
	push bc
	YIELD
	pop bc
	djnz .waitloop
	or 1
	ret

midplay
;one frame
;out: zf=0 if still playing, zf=1 otherwise
	ld (gsnotanswering.stack),sp
	YIELD
	ld a,(cardtablespage) ;rcpplayer is there
	SETPGC000
	ld a,MIDVISUALIZERLIMIT
	ld (isvisualizertimeup.left),a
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
.left=$+1 ;bars left, smfchannelevent counts it down too
	ld a,0
	dec a
	ld (.left),a
	rla
	ret c
	dec hl
	ld (hl),0
	inc hl
	ret

smfchannelevent
;b = status, c = data 1, d = data 2 (3-byte events), e = channel
	ld hl,isvisualizertimeup.left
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
gssendbyte
;a = byte
;keeps bc, de, hl
;if the card doesn't answer, the function that has set gsnotanswering.stack ends with zf=1
	out (GSDAT),a
	push de
	ld de,0
.waitloop
	in a,(GSCOM)
	rlca
	jr nc,.taken
	dec de
	ld a,d
	or e
	jr nz,.waitloop
	jr gsnotanswering
.taken
	pop de
	ret

gssendblock
;hl = data
;de = size
;spoils a
	ld a,(hl)
	inc hl
	call gssendbyte
	dec de
	ld a,d
	or e
	jr nz,gssendblock
	ret

gssendcommand
;a = command
;the same as gssendbyte
	out (GSCOM),a
waitgscommand
;waits until the card has taken the last command
	push de
	ld de,0
.waitloop
	in a,(GSCOM)
	rrca
	jr nc,.taken
	dec de
	ld a,d
	or e
	jr nz,.waitloop
	jr gsnotanswering
.taken
	pop de
	ret

gsnotanswering
;ends the function that has set .stack
;out: zf=1
.stack=$+1
	ld sp,0
	jp gsfailed

smfdrumchannel
;d = 0 for a melodic channel, otherwise a drum channel, e = channel
	ld a,d
	or a
	ld d,0x79 ;the melodic bank of the codec
	jr z,$+3
	dec d ;the drum bank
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

loadmod
;setup loading progress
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
;start loading
	ld hl,BUFSIZE
	ld de,BUFADDR
	call readstream_file
	push hl
;get pattern count
	call getmodtype
	ld a,(BUFADDR+950)
	jr z,$+5
	ld a,(BUFADDR+470)
	ld (.pattnum),a
;set title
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
;load module
	SC 0x30
	WC
;open stream
	SC 0xD1
	WC
;upload file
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
;close stream
	SC 0xD2
	WC
;play module
	ld a,1
	out (GSDAT),a
	SC 0x31
	WC
;finalize
	call initprogress
.pattnum=$+1
	ld a,0
	call setprogressdelta
	ld hl,modplayerwindowui
	ld (CUSTOMUIADDR),hl
	xor a
	ld (currentposition),a
	ld hl,DEVICE_GS_MASK
	ret
.cancelloading
.savedsp=$+1
	ld sp,0
	call closestream_file
;cold reset because warm reset hangs randomly if stream is not closed
	SC 0xf4
	WC
	jp cleanupvars

drawloadingprogress
.callback=$+1
	jp 0

musicunload
	ld hl,cleanupvars
	push hl
	ld a,(filetype)
	cp FILETYPE_MOD
	jr z,.unloadmod
	cp FILETYPE_MID
	jr z,.unloadmid
	cp FILETYPE_WAV
	jr z,.unloadwav
	call closestream_file
	call gscodereset
;the starting firmware clears the command bit once more, the next command could get lost: wait until it takes one that does nothing
;(not 0x1e, the kernel's driver for drive N: replaces it)
	SC 0x1f
	ld b,50
	call wcloop
	ld a,b
	or a
	ret nz
	jp restartgs ;no reply
.unloadmid
	call memorystreamfree
	jp restartgs ;resets the codec too, this ends all notes and the MIDI mode
.unloadwav
	call closestream_file
	call gssoftreset ;ends wavcode, without the memory test of a hard reset
	ld a,b
	or a
	ret nz
	jp restartgs
.unloadmod
;warm reset
	SC 0xf3
	WC
	ret

musicplay
;out: zf=0 if still playing, zf=1 otherwise
filetype=$+1
	ld a,0
	cp FILETYPE_MOD
	jp z,playmod
	cp FILETYPE_MID
	jp z,midplay
	cp FILETYPE_WAV
	jp z,playwav
isdmaon=$+1
	ld a,0
	or a
	jp nz,playdma
bufferreadptr=$+1
	ld hl,0
bufferdataleft=$+1
	ld bc,0
	ld a,c
	or b
	jr nz,.checkifcanupload
.readfilechunk
	call issongover
	ret z
	call readdata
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
	and UIPOLLSIZE/256-1
	jr z,returntoui
	rrca
	jr nc,.uploaddataloop        ;poll GS once per 512 bytes
.checkifcanupload
	SC CMDGETFREEBUFFERSPACE
	WC
	WN
	GD
	cp 6
	jr nc,.uploaddataloop       ;keep uploading until we have less than 1024 free buffer space
	ld (bufferreadptr),hl
	ld (bufferdataleft),bc
endframe
	call checkstreaminfo
	jp c,gsfailed
	YIELD
	or 1
	ret
returntoui
;a slow computer may never fill the buffer of NeoGS, but GP has to read the keyboard. No YIELD, there is no time to spare
	ld (bufferreadptr),hl
	ld (bufferdataleft),bc
	call checkstreaminfo
	jp c,gsfailed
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

issongover
;out: zf=1 if the padding after the end of the file has been sent
	ld hl,(paddingframecount)
	ld de,150
	sub hl,de
	sbc a
	ret

playdma
;sends at most DMABURSTSPERFRAME bursts per call. It is called right after a timer interrupt, so the bursts, which have the
;interrupts off, are over before the next one
.burstsleft=$+1
	ld a,0
	or a
	jr nz,.senddata
	call issongover
	ret z
	call readdata
	ld hl,BUFADDR
	ld (dmaburst.source),hl
	ld a,BUFSIZE/DMABURSTSIZE
	ld (.burstsleft),a
	jr endframe ;the next interrupt can come any time now
.senddata
	ld b,DMABURSTSPERFRAME
.burstloop
	push bc
	ld a,CMDGETFREEBUFFERSPACE
	call querygs
	jr c,.failed
	cp 6
	jr c,.bufferfull
	call dmaburst
	jr c,.failed
	pop bc
	ld hl,.burstsleft
	dec (hl)
	jr z,endframe
	djnz .burstloop
	jr endframe
.bufferfull
	pop bc
	jr endframe
.failed
	pop bc
gsfailed
;NeoGS doesn't answer: the song is over, the next one uses the ports
;out: zf=1
	ld a,(isdmaon)
	or a
	ld a,'3'
	call nz,disabledma
	call restartgs
	xor a
	ret

disabledma
;a = reason: '1' no answer during the test, '2' wrong data during the test, '3' no answer during a song
	add a,NEOGSDMA_FAILED
	ld hl,(selecttransfermode.setting)
	ld (hl),a
	ret

restartgs
;the hard reset switches DMA off, too
;out: zf=0 if there is a reply from GS, zf=1 otherwise
	call gshardreset
	ld a,b
	ld (gsanswers),a
	or a
	ret

gsfailederror
	ld hl,gsfailedstr
	ld (ERRORSTRINGADDR),hl
	jp cleanupvars
.closefile
	call closestream_file
	jr gsfailederror

querygs
;a = command
;out: a = answer, cf=1 if NeoGS doesn't answer
;spoils bc
	out (GSCOM),a
	ld bc,0
.waitcommand
	in a,(GSCOM)
	rrca
	jr nc,readgsbyte
	dec bc
	ld a,b
	or c
	jr nz,.waitcommand
	scf
	ret
readgsbyte
;out: a = byte from NeoGS, cf=1 if NeoGS doesn't answer
;spoils bc
	ld bc,0
.waitdata
	in a,(GSCOM)
	rlca
	jr c,.ready
	dec bc
	ld a,b
	or c
	jr nz,.waitdata
	scf
	ret
.ready
	GD
	or a
	ret

initdma
;ix = GPSETTINGS
;the main CPU must be slower than NeoGS during DMA (20 MHz)
	ld a,(ix+GPSETTINGS.cpuspeed)
	cp MIN_CPU_SPEED_FPGA
	ret nc
;a burst takes 2 ms at 3.5 MHz, so this many bursts take 12 ms on every computer
	ld b,a
	srl a
	srl a
	neg
	add a,b
	ld (playwav.burstspercall),a
	ld hl,(ix+GPSETTINGS.neogsdma)
	ld (selecttransfermode.setting),hl
;create the code that sends 256 bytes, it writes to a fixed address in gp.com
	ld de,ix
	ld hl,GPSETTINGS.dmatarget
	add hl,de
	ex de,hl
	ld hl,sendpage
	ld b,256/2
.wordloop
	ld (hl),0xe1 ;pop hl
	inc hl
	ld (hl),0x22 ;ld (dmatarget),hl
	inc hl
	ld (hl),e
	inc hl
	ld (hl),d
	inc hl
	djnz .wordloop
	ld (hl),0xc3 ;jp dmaburst.pagesent
	inc hl
	ld (hl),dmaburst.pagesent%256
	inc hl
	ld (hl),dmaburst.pagesent/256
	ret

selecttransfermode
;sets isdmaon. DMA is tested before the first song that uses it, GP keeps using the ports if the data arrives wrong
;out: zf=1 if NeoGS is ready, zf=0 if it doesn't answer anymore
	xor a
	ld (isdmaon),a
	ld (playdma.burstsleft),a
	ld hl,nodmastr
	ld (dmastatustext+CUSTOMUIPRINTTEXT.straddr),hl
.setting=$+1
	ld hl,0
	ld a,h
	or l
	ret z
	ld a,(hl)
	cp NEOGSDMA_OFF
	ret z
	cp NEOGSDMA_FAILED+'0'
	jr nc,.showfailure
	cp NEOGSDMA_TESTED
	jr z,.usedma
	call testdma
	jr nz,.testfailed
	ld hl,(.setting)
	ld (hl),NEOGSDMA_TESTED
.usedma
	ld a,1
	ld (isdmaon),a
	ld hl,dmaonstr
	jr .setstatus
.testfailed
	call disabledma
	call restartgs
	jr z,.dead
	call startstreamcode
.showfailure
	ld hl,(.setting)
	ld a,(hl)
	sub NEOGSDMA_FAILED
	ld (dmafailedstr.reason),a
	ld hl,dmafailedstr
.setstatus
	ld (dmastatustext+CUSTOMUIPRINTTEXT.straddr),hl
	xor a
	ret
.dead
	inc a
	ret

testdma
;sends the beginning of this player and compares the hash
;out: zf=1 if the data has arrived, otherwise a = reason for disabledma
	ld hl,PLAYERSTART
	ld de,BUFADDR
	ld bc,DMATESTSIZE
	ldir
	ld hl,BUFADDR
	ld (dmaburst.source),hl
	ld b,DMATESTSIZE/DMABURSTSIZE
.burstloop
	push bc
	YIELD ;the bursts mustn't delay the timer interrupts
	call dmaburst
	pop bc
	jr c,.failed
	djnz .burstloop
	ld a,CMDGETDMAHASH
	call querygs
	jr c,.failed
	ld (.hash),a
	call readgsbyte
	jr c,.failed
	ld (.hash+1),a
	ld de,BUFADDR
	DATAHASH DMATESTSIZE
.hash=$+1
	ld de,0
	sub hl,de
	ld a,'2'
	ret
.failed
	ld a,'1'
	or a
	ret

dmaburst
;sends DMABURSTSIZE bytes from .source
;out: cf=1 if NeoGS doesn't answer
;while DMA is on every write to 0x0000..0x3fff ends up in the music, also the ones to the stack: no push, call, rst or interrupt
	ld (.stack),sp
	di
	ld a,CMDDMAON
	out (GSCOM),a
	WAITGSCOMMAND .failed
.source=$+1
	ld sp,0
	ld b,DMABURSTSIZE/256
	jp sendpage
.pagesent
	djnz .nextpage
	ld a,CMDDMAOFF
	out (GSCOM),a
	WAITGSCOMMAND .failed
	ld (.source),sp
	ld sp,(.stack)
	ei
	or a
	ret
.nextpage
	jp sendpage
.failed
	ld a,C_GRST
	out (GSCTR),a ;DMA has to be off before the stack is used again
	ld b,0
	djnz $
.stack=$+1
	ld sp,0
	ei
	scf
	ret

updatestreaminfo
	ld (streaminfobyte),a
	cp 255
	jr z,.decoderidle
	ld c,a
;update bitrate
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
	ld hl,codectextstr
	ld (mp3codeclabel+CUSTOMUIPRINTTEXT.straddr),hl
	ld hl,bitratetextstr
	ld (mp3bitratelabel+CUSTOMUIPRINTTEXT.straddr),hl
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

playmod
	YIELD
;update progress
	SC 0x60
	WC
	WN
	GD
	push af
	call updateprogress
	pop af
;check if the position is increasing monotonically
	ld hl,currentposition
	cp (hl)
	ld (hl),a
	ccf
	sbc a
	ret

readdata
;fills the whole buffer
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
;update progress
	ld hl,(filechunkcounter)
	ld de,BUFSIZE>>8 ;256 bytes chunks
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

gshardreset
;out: b!=0 if got reply from GS, b==0 otherwise
	ld a,C_GRST
	out (GSCTR),a               ;hw reset
	YIELD
	YIELD
	YIELD
gssoftreset
	SC 0xf3                     ;GS reset
	ld b,50                     ;max spins
wcloop
	push bc
	YIELD
	pop bc
	dec b
	ret z
	in a,(GSCOM)
	rrca
	jr c,wcloop
	ret

startstreamcode
;starts gscode on the card. The page of the file buffer is at 0xc000 afterwards
	ld a,(cardtablespage)
	SETPGC000
	ld hl,gscode
	ld de,gscode_end-gscode
	call gsstartcode
	ld a,(pageC000)
	SETPGC000
	ret

gsstartcode
;hl = program for the card
;de = its size
	push hl
	ld bc,GSDAT
	ld hl,GSPROGSTART
	out (c),e
	SC 0x14
	WC
	out (c),d
	WD
	out (c),l
	WD
	out (c),h
	WD
;start upload
	pop hl
.uploadloop
	outi
	WD
	dec de
	ld a,d
	or e
	jr nz,.uploadloop
;launch the code
	ld hl,GSPROGSTART
	out (c),l
	SC 0x13
	WC
	out (c),h
	WD
;the code is starting
	YIELD
	YIELD
	YIELD
	ret

getmodtype
;https://github.com/psbhlw/gs-firmware/blob/6c783a56147511b43d197e4079e993c2b94b4f12/firmware/src/PLAY.a80#L27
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

gscodereset
	SC CMDRESET
	ld b,50
	jp wcloop

firstpaddingframedata
	db 0xFF,0xFB,0x90,0x64,0x00,0x0F,0xF0,0x00,0x00
	db 0x69,0x00,0x00,0x00,0x08,0x00,0x00,0x0D,0x20
	db 0x00,0x00,0x01,0x00,0x00,0x01,0xA4,0x00,0x00
	db 0x00,0x20,0x00,0x00,0x34,0x80,0x00,0x00,0x04
	ds 381,0x55
firstpaddingframedata_end

paddingframedata
	db 0xFF,0xFB,0x90,0x64,0x40,0x8F,0xF0,0x00,0x00
	db 0x69,0x00,0x00,0x00,0x08,0x00,0x00,0x0D,0x20
	db 0x00,0x00,0x01,0x00,0x00,0x01,0xA4,0x00,0x00
	db 0x00,0x20,0x00,0x00,0x34,0x80,0x00,0x00,0x04
	ds 381,0x55
paddingframedata_end

	include "../_sdk/file.asm"
	include "common/memorystream.asm"
	include "common/muldiv.asm"
	include "common/decimal.asm"
	include "common/barvisualizer.asm"
	include "progress.asm"
	include "common/smf.asm"
	include "common/rcp.asm"
	include "moonmid/ui.asm"
	include "ngsdec/wavplayer.asm"

SS_VER_VS1001 = 0x00
SS_VER_VS1011 = 0x10
SS_VER_VS1002 = 0x20
SS_VER_VS1003 = 0x30
SS_VER_VS1053 = 0x40
SS_VER_VS8053 = 0x40
SS_VER_VS1033 = 0x50
SS_VER_VS1063 = 0x60
SS_VER_VS1103 = 0x70

vsversion
	db 255
idtostr
	db "1001"
	db "1011"
	db "1002"
	db "1003"
	db "1053"
	db "1033"
	db "1063"
ngsinitokstr
	db "NeoGS with VS"
chipidstr
	db "????\r\n",0
gsinitokstr
	db "GS\r\n",0
nodevicestr
	db "no device!\r\n",0
playernamestr
	db "GS/NeoGS",0
gsfailedstr
	db "GS/NeoGS doesn't answer!",0
outofmemorystr
	db "Out of memory!",0
loadingerrorstr
	db "Unable to load the file!",0
visualizerlabelstr
	db "Note Velocity",0
dmaonstr
	db "DMA",0
dmafailedstr
	db "Ports (DMA failed "
.reason
	db "?)",0
nodmastr
	db "Ports",0
loadingtitlestr
	db "Loading tracker module...",0
modplayerwindowloading
	PROGRESSIVELOADINGWINDOWTEMPLATE loadingtitlestr,musicprogress+1
modplayerwindowui
	PROGRESSIVEPLAYERWINDOWTEMPLATE titlestr,musicprogress+1

errorwindowheaderstr db "Error",0
neogsdriveerror1str db "Can't play this file from drive N:",0
neogsdriveerror2str db "Copy the file to another drive!",0

neogsdriveerrorui
	CUSTOMUIDRAWWINDOW ,21,8,36,4
	CUSTOMUIPRINTTEXT ,23,8,errorwindowheaderstr
	CUSTOMUIPRINTTEXT ,23,10,neogsdriveerror1str
	CUSTOMUIPRINTTEXT ,23,11,neogsdriveerror2str
	CUSTOMUIDRAWEND

codectextstr db " Codec:",0
bitratetextstr db "Bitrate:",0
modetextstr db "Mode:",0
uploadtextstr db "Upload:",0

mp3playerwindowui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,6,8,66,7
	CUSTOMUISETCOLOR ,15
	CUSTOMUISEPARATOR ,7,13,64,196,196,196
	CUSTOMUIPLAYERWINDOWTITLE ,8,8
	CUSTOMUISONGTITLE ,8,10,titlestr
	CUSTOMUIPLAYPROGRESS ,8,11,musicprogress+1
	CUSTOMUIPLAYTIME ,67,8
	CUSTOMUISETCOLOR ,COLOR_PANEL_FILE
mp3codeclabel
	CUSTOMUIPRINTTEXT ,10,14,codectextstr
	CUSTOMUIPRINTTEXT ,45,14,modetextstr
mp3bitratelabel
	CUSTOMUIPRINTTEXT ,9,15,bitratetextstr
	CUSTOMUIPRINTTEXT ,43,15,uploadtextstr
dmastatustext
	CUSTOMUIPRINTTEXT ,51,15,nodmastr
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,7,17,66,196,196,196
	CUSTOMUIVERTICALLINE ,74,9,8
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

cardtables ;what is only sent to the card
	DISP 0xc000
gscode
	incbin "gscode.bin"
gscode_end
midicode
	incbin "midicode.bin"
midicode_end
wavcode
	incbin "wavcode.bin"
wavcode_end
	include "ngsdec/rtmidi.asm"
cardtablesfree = $
	ENT
cardtablesend
end

	savebin "mp3.bin",begin,end-begin

	org cardtables
currentposition
	ds 1
filechunkcounter
	ds 2
paddingframecount
	ds 2
titlestr
	ds TITLELENGTH+1
currentpath
	ds MAXPATH_sz
sendpage ;created by initdma
	ds 256/2*4+3
wavvars WAVVARS
smfinfo SMFINFO
smfplayer SMFPLAYER
	align 256 ;see moonmid/ui.asm
midui MIDUI
	assert $ <= PLAYEREND

	org cardtablesfree ;in the page of the card tables, behind them
rcpplayer RCPPLAYER
	assert $ <= 0x10000
