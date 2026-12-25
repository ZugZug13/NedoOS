; Player for NeoGS decoder chip (also GS/NeoGS .mod player)
; Supports a range of VLSI decoders: VS1001, VS1011, VS1003, VS1033, VS1053
; Also SMF and Recomposer (RCP) player for the real-time MIDI mode of VS1003, VS1033 and VS1053
; Also WAV player for the DAC of GS/NeoGS
;
; 2025-09-28: original player
; 2026-12-24: LLM-generated code: DMA, MIDI/RCP and WAV written, the rest refactored in GP style by Claude Opus (Anthropic) in Claude Code

	DEVICE ZXSPECTRUM128
	include "../_sdk/sys_h.asm"
	include "ngsdec/gscodedefs.asm"
	include "ngsdec/gsports.asm"
	include "ngsdec/vs10xx.asm"
	include "playerdefs.asm"

BUFADDR = 0x8000
BUFSIZE = 0x8000

TITLELENGTH = 64
MEMORYSTREAMMAXPAGES = 210
MEMORYSTREAMERRORMASK = 255

	org PLAYERSTART

begin   PLAYERHEADER 0

	struct FILEFORMAT
loadingwindow dw 0
load dw 0
play dw 0
unload dw 0
	ends
	assert FILEFORMAT.loadingwindow == 0 ;selectformat

isfilesupported
;cde = file extension
;out: zf=1 if this player can handle the file and the sound hardware is available, zf=0 otherwise
	call ismidfile
.disablemid=$+1
	jr z,selectmidifcodecplaysit
	call iswavfile
	jr z,selectwav
	ld a,c
	cp 'o'
	jp nz,.checkaac
	ld hl,'gg'
	sbc hl,de
	jp nz,.checkaac
	ld a,(vsversion)
	cp SS_VER_VS1053
	jr z,selectmp3
	cp SS_VER_VS1063
	jr z,selectmp3
	ret
.checkaac
	cp 'a'
	jp nz,.checkmp3mod
	ld hl,'ac'
	sbc hl,de
	jp nz,.checkmp3mod
	ld a,(vsversion)
	cp SS_VER_VS1053
	jr z,selectmp3
	cp SS_VER_VS1033
	jr z,selectmp3
	cp SS_VER_VS1063
	jr z,selectmp3
	ret
.checkmp3mod
	cp 'm'
	ret nz
	ld hl,'od'
	sbc hl,de
.disablemod=$+1
	jr z,selectmod
	ld hl,'p3'
	sub hl,de
	ret nz
selectmp3
	ld hl,mp3format
	jr selectformat
selectmod
	ld hl,modformat
	jr selectformat
selectmidifcodecplaysit
	ld a,(vsversion)
	cp SS_VER_VS1053
	jr z,selectmid
	cp SS_VER_VS1003
	jr z,selectmid
	cp SS_VER_VS1033
	ret nz
selectmid
	ld hl,midformat
	jr selectformat
selectwav
	ld hl,wavformat
selectformat
;hl = FILEFORMAT
;keeps the flags
	ld (fileformat),hl
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	ld (CUSTOMUIADDR),hl
	ret

mp3format FILEFORMAT 0,loadmp3,playmp3,unloadmp3
modformat FILEFORMAT modplayerwindowloading,loadmod,playmod,unloadmod
midformat FILEFORMAT midiplayerwindowloading,loadmid,playmid,unloadmid
wavformat FILEFORMAT wavplayerwindowloading,loadwav,playwav,unloadwav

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
	dec a
	ld (streaminfobyte),a
	jp initprogress

isfilesupportedgsonly
	call iswavfile
	jr z,selectwav
	ld a,c
	cp 'm'
	ret nz
	ld hl,'od'
	sbc hl,de
	ret nz
	ld a,(isfilesupported.disablemod)
	sub 1
	sbc a,a
	ret nz
	jr selectmod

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
;the variables overlay the card tables, finishplayerinit has to copy the tables before any variable is written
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
	ld a,(ix+GPSETTINGS.gsstatus)
	or a
	jr nz,.detected
	call hardresetgs
	ld a,b
	cp 1
	ld a,1
	jr c,.storestatus
	ld hl,cardtables+(mp3program-0xc000) ;in the player file as loaded
	ld de,mp3program_end-mp3program
	call uploadandstartprogram
	SC CMDGETCHIPID
	WC
	WN
	GD
	ld (vsversion),a
	call exitmp3program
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
	jr finishplayerinit
.initgsonly
	ld hl,isfilesupportedgsonly
	ld (ISFILESUPPORTEDPROCADDR),hl
	ld hl,gsinitokstr
finishplayerinit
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
	call buildpaddingframes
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
isgsanswering=$+1
	ld a,1
	or a
	jp z,setgserror
	ex de,hl
	ld bc,FILEFORMAT.load
	jr runformatfunction

musicunload
	ld hl,cleanupvars
	push hl
	ld bc,FILEFORMAT.unload
	jr runformatfunction

musicplay
;out: zf=0 if still playing, zf=1 otherwise
	ld bc,FILEFORMAT.play
runformatfunction
;bc = offset of the address in FILEFORMAT
;keeps de
fileformat=$+1
	ld hl,mp3format
	add hl,bc
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	jp (hl)

opensongfile
;de = file name
;out: zf=1 if successful, the file buffer is mapped then
	call openstream_file
	or a
	ret nz
page8000=$+1
	ld a,0
	SETPG8000
pageC000=$+1
	ld a,0
	SETPGC000
	xor a
	ret

setneogsdriveerror
	ld hl,neogsdriveerrorui | 0x8000
	ld (ERRORSTRINGADDR),hl
	jp cleanupvars

isonneogsdrive
;the OS reads drive N: with its own program on the card, streaming would overwrite it
;de = file name, with the drive if it comes from a playlist
;out: zf=1 if the file is on drive N:
;keeps de
	push de
	ex de,hl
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
	pop de
	ret

drawloadingprogress
.callback=$+1
	jp 0

setvisualizerlabel
;hl = string
	ld de,visualizerlabelstr
	ld bc,VISUALIZERLABELSIZE
	ldir
	ret

setgserror
	ld hl,gsfailedstr
	ld (ERRORSTRINGADDR),hl
	jp cleanupvars

closefileandsetgserror
	call closestream_file
	jr setgserror

	include "../_sdk/file.asm"
	include "common/memorystream.asm"
	include "common/muldiv.asm"
	include "common/decimal.asm"
	include "common/barvisualizer.asm"
	include "progress.asm"
	include "common/smf.asm"
	include "common/rcp.asm"
	include "moonmid/ui.asm"
	include "ngsdec/gsfirmware.asm"
	include "ngsdec/dmahost.asm"
	include "ngsdec/streamer.asm"
	include "ngsdec/mod.asm"
	include "ngsdec/rtmidi.asm"
	include "ngsdec/wav.asm"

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

errorwindowheaderstr db "Error",0
neogsdriveerror1str db "Can't play this file from drive N:",0
neogsdriveerror2str db "Copy the file to another drive!",0

neogsdriveerrorui
	CUSTOMUIDRAWWINDOW ,21,8,36,4
	CUSTOMUIPRINTTEXT ,23,8,errorwindowheaderstr
	CUSTOMUIPRINTTEXT ,23,10,neogsdriveerror1str
	CUSTOMUIPRINTTEXT ,23,11,neogsdriveerror2str
	CUSTOMUIDRAWEND

cardtables
	DISP 0xc000
mp3program
	incbin "ngsstreamer.bin"
mp3program_end
midiprogram
	incbin "ngsrtmidi.bin"
midiprogram_end
wavprogram
	incbin "gswav.bin"
wavprogram_end
	include "ngsdec/patches.asm"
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
sendpage ;code, created by initdma
	ds 256/2*4+3
wavvars WAVVARS
modnotes
	ds MODCHANNELS
modvolumes ;right behind the notes for updatemodbars
	ds MODCHANNELS
visualizerlabelstr
	ds VISUALIZERLABELSIZE
smfinfo SMFINFO
smfplayer SMFPLAYER
	align 256 ;see moonmid/ui.asm
midui MIDUI
firstpaddingframedata
	ds MP3PADDINGFRAMESIZE
paddingframedata ;right behind the first one for writepadding
	ds MP3PADDINGFRAMESIZE
paddingframedata_end
	assert $ <= PLAYEREND

	org cardtablesfree ;in the page of the card tables, behind them
rcpplayer RCPPLAYER
	assert $ <= 0x10000
