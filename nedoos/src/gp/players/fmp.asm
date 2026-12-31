; PC-98 music player (OPI, OVI and OZI files of the FMP driver) for YM2608
; Uses MoonSound for the samples of PPZ8.
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

	DEVICE ZXSPECTRUM128
	include "../_sdk/sys_h.asm"
	include "playerdefs.asm"

TITLELENGTH = 64
MEMORYSTREAMMAXPAGES = 4 ;the file has 16-bit offsets
MEMORYSTREAMERRORMASK = 0 ;nothing can point behind the last page
TIMEUNITSPERMINUTE = 60*1000000/288
TIMEUNITSPERSECOND = TIMEUNITSPERMINUTE/60+1 ;rounded up, so that 59 is the highest number of seconds

	org PLAYERSTART

begin	PLAYERHEADER playerwindowloading

isfilesupported
;cde = file extension
;out: zf=1 if this player can handle the file and the sound hardware is available, zf=0 otherwise
	ld a,c
	cp 'o'
	ret nz
	ld a,e
	cp 'i'
	ret nz
	ld a,d
	cp 'p'
	ret z
	cp 'v'
	ret z
	cp 'z'
	ret

cleanupvars
;out: zf=0 so this function can be used as error handler
	call visualizerstop
	ld hl,playerwindowloading
	ld (CUSTOMUIADDR),hl
	ld hl,nonestr
	ld (playerwindowui.pviname+CUSTOMUIPRINTTEXT.straddr),hl
	ld a,'0'
	ld (pcmchannelsstr),a
	xor a
	ld (titlestr),a
	ld (songlengthstr),a
	inc a
	jp initprogress

playerinit
;ix = GPSETTINGS
;a = player page
;out: zf=1 if init is successful, hl=init message
	ld hl,nodevicestr
	ld a,(ix+GPSETTINGS.opnastatus)
	dec a
	ret nz
	ld a,(ix+GPSETTINGS.sharedpages+1)
	ld (fmppvi.bufferpage),a
	ld a,(ix+GPSETTINGS.sharedpages+0)
	ld (fmpppz8.tablespage),a
	ld a,(ix+GPSETTINGS.moonsoundstatus)
	ld (fmploadppz8samples.moonsoundstatus),a
	ld hl,(ix+GPSETTINGS.drawprogresscallback)
	ld (fmpupdateloading.progresscallback),hl
	ld hl,(ix+GPSETTINGS.checkesccallback)
	ld (fmpscansong.esccallback),hl
	call visualizerinit
	call cleanupvars
	ld hl,initokstr
	xor a
playerdeinit
	ret

musicload
;cde = file extension
;hl = input file name
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
	ex de,hl
	ld (fmppvi.songnameaddr),de
	call memorystreamloadfile
	ld hl,loadingerrorstr
	jr nz,.error
	call fmpcheckheader
	jr c,.invalidfile
	call fmpsettitle
	xor a
	ld (pvinamesstr),a ;the end of a long title can be there
	call fmpsetboardname
	call fmpsecurefileend
	call fmpgetsonglength
	jr nz,.cancelled
	call fmpinitchannels
	call fmploadppz8samples
	jr nz,.cancelled ;or the file is missing
	call fmploadsamples
	jr nz,.cancelled
	call initprogress
	call fmpstartvisualizer
	call fmpshowlength
	call opnainit
	call fmpinitchip
	ld hl,playerwindowui
	ld (CUSTOMUIADDR),hl
	ld hl,DEVICE_OPNA_MASK
	ld a,(fmpppz8.devicemask)
	or l
	ld l,a
	xor a
	ret
.invalidfile
	call memorystreamfree
	ld hl,moduleerrorstr
.error	ld (ERRORSTRINGADDR),hl
	jp cleanupvars
.cancelled
	call memorystreamfree
	jp cleanupvars

musicunload
	call opnamute
	ld a,(fmpppz8.devicemask)
	or a
	call nz,opl4mute
	call cleanupvars
	jp memorystreamfree

musicplay
;out: zf=0 if still playing, zf=1 otherwise
	call visualizerdraw ;uses the time that would be spent waiting for the timer
	call fmpwaittimer
	call fmpwritetempo
	call fmpcounttick
	call fmpupdatechannels
	ld a,(fmpplayer.passesleft)
	or a
	ret

	include "../_sdk/file.asm"
	include "common/memorystream.asm"
	include "common/timestring.asm"
	include "common/opl4.asm"
	include "common/opna.asm"
	include "common/turbo.asm"
	define customvisualizerwindow
	include "common/barvisualizer.asm"
	include "progress.asm"
	include "fmp/visualizer.asm"
	include "fmp/driver.asm"
	include "fmp/samples.asm"
	include "fmp/samplesopl4.asm"
	include "fmp/length.asm"
	include "mdx/romanize.asm"

initokstr
	db "OK\r\n",0
nodevicestr
	db "no device!\r\n",0
playernamestr
	db "PC-98 FMP",0
loadingerrorstr
	db "Unable to load the file!",0
moduleerrorstr
	db "Not an FMP song or a damaged one!",0
loadingtitlestr
	db "Loading PC-98 song...",0
pvierrorstr
	db "PVI file is missing or damaged: "
pvinamestr
	db "filename.PVI",0
samplestextstr
	db "Samples:",0
nonestr
	db "None",0
songlengthtextstr
	db "Length: "
songlengthstr
	db "mm:ss + mm:ss",0
pcmchannelstextstr
	db "PCM Channels: "
pcmchannelsstr
	db "N",0
boardtextstr
	db "Sound Board:",0
board26kstr
	db "PC-9801-26K",0
board86str
	db "PC-9801-86",0
speakboardstr
	db "Speak Board",0
playerwindowloading
	PROGRESSIVELOADINGWINDOWTEMPLATE loadingtitlestr,musicprogress+1
playerwindowui
	INFOWINDOWTEMPLATE titlestr,musicprogress+1
	CUSTOMUIPRINTTEXT ,8,14,samplestextstr
.pviname
	CUSTOMUIPRINTTEXT ,17,14,nonestr
	CUSTOMUIPRINTTEXT ,9,15,songlengthtextstr
	CUSTOMUIPRINTTEXT ,45,14,pcmchannelstextstr
	CUSTOMUIPRINTTEXT ,46,15,boardtextstr
.board
	CUSTOMUIPRINTTEXT ,59,15,board86str
	CUSTOMUIDRAWEND
end

fmppvi FMPPVI
fmpppz8 FMPPPZ8
fmploader FMPLOADER
fmplength FMPLENGTH
fmpplayer FMPPLAYER
titlestr ds TITLELENGTH+1
pvinamesstr ds FMPPVINAMESLENGTH+1

	assert $ <= PLAYEREND ;ensure everything is within the player page

	savebin "fmp.bin",begin,end-begin
