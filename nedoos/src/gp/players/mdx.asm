; Sharp X68000 music player (MDX files of the MXDRV driver) for YM2151 and YM2608 (samples and timer)
; Can use MoonSound for the samples of PCM8 songs.
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

	DEVICE ZXSPECTRUM128
	include "../_sdk/sys_h.asm"
	include "playerdefs.asm"

TITLELENGTH = 64
TIMEUNITSPERMINUTE = 60*1000000/256
TIMEUNITSPERSECOND = TIMEUNITSPERMINUTE/60+1 ;rounded up, so that 59 is the highest number of seconds
MEMORYSTREAMMAXPAGES = 4 ;the file has 16-bit offsets
MEMORYSTREAMERRORMASK = 0 ;nothing can point behind the last page

waittimercallback = 0 ;vgm/opna.asm and vgm/opl4.asm need these three, only for functions that aren't used here
checktimercallback = 0
waittimerstep = 0

	org PLAYERSTART

begin	PLAYERHEADER playerwindowloading

isfilesupported
;cde = file extension
;out: zf=1 if this player can handle the file and the sound hardware is available, zf=0 otherwise
	ld a,c
	cp 'm'
	ret nz
	ld hl,'dx'
	sbc hl,de
	ret

cleanupvars
;out: zf=0 so this function can be used as error handler
	call visualizerstop
	ld hl,playerwindowloading
	ld (CUSTOMUIADDR),hl
	xor a
	ld (titlestr),a
	inc a
	jp initprogress

playerinit
;ix = GPSETTINGS
;a = player page
;out: zf=1 if init is successful, hl=init message
	ld hl,nodevicestr
	ld a,(ix+GPSETTINGS.opmstatus)
	dec a
	ret m
	call z,opmdisablechip1
	ld a,(ix+GPSETTINGS.opnastatus)
	dec a
	ret nz
	ld hl,(ix+GPSETTINGS.sharedpages)
	ld (mdxloader.codectablespage),hl
	ld hl,(ix+GPSETTINGS.drawprogresscallback)
	ld (mdxupdatesampleprogress.callback),hl
	ld a,(ix+GPSETTINGS.moonsoundstatus)
	ld (mdxloadsongsamples.moonsoundstatus),a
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
	ld (mdxsongnameaddr),de
	call memorystreamloadfile
	ld hl,loadingerrorstr
	jr nz,.error
	call mdxcheckheader
	jr c,.invalidfile
	call mdxsettitle
	call mdxsetpdxname
	call mdxinitchannels
	call mdxinitvoices
	call mdxsecurefileend
	ld hl,DEVICE_OPM_MASK
	ld (mdxdevicemask),hl
	call mdxloadsongsamples
	jr nz,.cancelled
	call mdxstartvisualizer
	ld a,MDXBASECHANNELS ;the song switches PCM8 on once more while playing
	ld (mdxplayer.channelcount),a
	call initprogress
	ld hl,(mdxplayer.songlength)
	ld a,(mdxplayer.songlength+2)
	ld c,a
	call mdxsetprogresssize
	call opminit
	call opnastoptimers
	ld a,MDXDEFAULTTEMPO
	call mdxsettempo
	ld hl,playerwindowui
	ld (CUSTOMUIADDR),hl
	ld hl,(mdxdevicemask)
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
	call opmmute
	call mdxstopsamples
	call opnastoptimers
	call cleanupvars
	jp memorystreamfree

musicplay
;out: zf=0 if still playing, zf=1 otherwise
	call visualizerdraw ;uses the time that would be spent waiting for the timer
	call opnawaittimer
	call mdxcounttick
	call mdxupdatefade
	ld a,(mdxplayer.passesleft)
	or a
	ret z
	ld ix,mdxplayer.channels
.channelloop
	call mdxupdateeffects
	call mdxupdatechannel
	call mdxwritechannel
	ld a,(ix+MDXCHANNEL.index)
	inc a
	ld de,MDXCHANNEL
	add ix,de
	ld hl,mdxplayer.channelcount ;each channel can switch PCM8 on
	cp (hl)
	jr c,.channelloop
	call mdxopnastartsample
	ld a,(mdxplayer.passesleft)
	or a
	ret

	include "../_sdk/file.asm"
	include "common/memorystream.asm"
	include "common/muldiv.asm"
	include "common/timestring.asm"
	include "common/opl4.asm"
	include "common/opm.asm"
	include "common/opna.asm"
	include "common/turbo.asm"
	define customvisualizerwindow
	include "common/barvisualizer.asm"
	include "vgm/opl4.asm"
	include "vgm/opna.asm"
	include "progress.asm"
	include "mdx/samples.asm"
	include "mdx/mxdrv.asm"
	include "mdx/samplesopna.asm"
	include "mdx/samplesopl4.asm"
	include "mdx/visualizer.asm"
	include "mdx/romanize.asm"

initokstr
	db "OK\r\n",0
nodevicestr
	db "no device!\r\n",0
playernamestr
	db "X68000 MDX",0
loadingerrorstr
	db "Unable to load the file!",0
moduleerrorstr
	db "Not an MDX file or a damaged one!",0
loadingtitlestr
	db "Loading X68000 song...",0
samplestextstr
	db "Samples:",0
songlengthtextstr
	db "Length: "
songlengthstr
	db "mm:ss + mm:ss",0
pcmchannelstextstr
	db "PCM Channels: "
pcmchannelsstr
	db "N",0
nonestr
	db "None",0
samplesokstr
	db 0
pdxmissingstr
	db "PDX file not found",0
pdxpackedstr
	db "PDX file is packed (LZX)",0
samplesdontfitstr
	db "Not enough sample memory",0
playerwindowloading
	PROGRESSIVELOADINGWINDOWTEMPLATE loadingtitlestr,musicprogress+1
playerwindowui
	INFOWINDOWTEMPLATE titlestr,musicprogress+1
	CUSTOMUIPRINTTEXT ,8,14,samplestextstr
	CUSTOMUIPRINTTEXT ,17,14,mdxloader.pdxname
	CUSTOMUIPRINTTEXT ,9,15,songlengthtextstr
	CUSTOMUIPRINTTEXT ,45,14,pcmchannelstextstr
.samplestatus
	CUSTOMUIPRINTTEXT ,45,15,samplesokstr
	CUSTOMUIDRAWEND
end

mdxbaseaddr ds 2 ;in the first page of the file, all offsets start there
mdxpdxnameaddr ds 2 ;in the first page of the file
mdxsongnameaddr ds 2
mdxdevicemask ds 2 ;the chips that make sound in this song
mdxloader MDXLOADER
titlestr ds TITLELENGTH+1
mdxplayer MDXPLAYER

	assert $ <= PLAYEREND ;ensure everything is within the player page

	savebin "mdx.bin",begin,end-begin
