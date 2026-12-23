; SPDX-License-Identifier: GPL-2.0-or-later
; SMF and Recomposer (RCP) player for ZXM-MoonSound (OPL4)
; Ported to NedoOS by Zorba (2025-10-13); the headers in moonmid/ name the origins
; 2026-12-21: fixed and refactored in GP style by Claude Opus (Anthropic) in Claude Code
; License texts: LICENSES/ in the repository root

	DEVICE ZXSPECTRUM128
	include "../_sdk/sys_h.asm"
	include "playerdefs.asm"

SMFMAXTRACKS = 64
smftitlebuffer equ titlestr
smftitlelength equ TITLELENGTH
MMIDCHANNELCOUNT = 16
MMIDDRUMCHANNEL = 9
MMIDVOLUMEBOOST = 16 ;subtracted from every attenuation
TITLELENGTH = 64
MEMORYSTREAMMAXPAGES = 210
MEMORYSTREAMERRORMASK = 255
VISUALIZERTIMEuS = 17000 ;no bar is started later in a frame, the rest of its 20480 uS is for the last bar, GP and the kernel
VISUALIZERTIMER1 = 256-VISUALIZERTIMEuS*10/808 ;OPL4 timer 1 counts 80.8 uS steps

	org PLAYERSTART

begin   PLAYERHEADER midiplayerwindowloading

isfilesupported
;cde = file extension
;out: zf=1 if this player can handle the file and the sound hardware is available, zf=0 otherwise
	jp ismidfile

cleanupvars
;out: zf=0 so this function can be used as error handler
	ld hl,midiplayerwindowloading
	ld (CUSTOMUIADDR),hl
	call visualizerstop
	xor a
	ld (titlestr),a
	or 255
	jp initprogress

playerinit
;ix = GPSETTINGS
;a = player page
;out: zf=1 if init is successful, hl=init message
	ld a,(ix+GPSETTINGS.moonsoundstatus)
	cp 2
	ld hl,nodevicestr
	ret nz
	ld hl,(ix+GPSETTINGS.drawcustomui)
	ld (drawcustomui.callback),hl
	call visualizerinit
;check settings before allocating the tables page so that a disabled player doesn't leak it
	call ismidienabled
	ld hl,playerdisabledstr
	ret nz
	OS_NEWPAGE
	or a
	ld hl,outofmemorystr
	ret nz
	ld a,e
	push af
	SETPGC000
;move the instrument tables to their own page
	ld hl,opl4tables
	ld de,0xc000
	ld bc,opl4tablesend-opl4tables
	ldir
;start initing vars after the tables were copied, they overlay the copy in the player page
	pop af
	ld (opl4tablespage),a
	call cleanupvars
	xor a
	ld hl,initokstr
	ret

ismidienabled
;out: zf=1 if this player is enabled, zf=0 otherwise
	ld de,(ix+GPSETTINGS.mididevice)
	ld a,d
	or e
	ret z
	ld a,(de)
	cp '0'
	ret z
	cp '1'
	ret

playerdeinit
opl4tablespage=$+1
	ld e,0
	OS_DELPAGE
	ret

musicload
;cde = file extension
;hl = input file name
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
	call mmidload
	jp nz,cleanupvars ;sets zf=0
	call midprintinfo
	call midstartvisualizer
	ld de,VISUALIZERTIMER1*256+0x02
	call opl4writefm1
	ld hl,DEVICE_MOONSOUND_MASK
	xor a
	ret

musicunload
	call cleanupvars
	jp mmidunload

musicplay
;out: zf=0 if still playing, zf=1 otherwise
	YIELD
	ld a,(visualizerdraw.isactive)
	or a
	call nz,startvisualizertimer
	ld a,(opl4tablespage)
	SETPGC000
	call midsongplay
	ret z
	call midupdateui
	call visualizerdraw
	or 1
	ret

startvisualizertimer
;midsongplay plays one frame per call and never catches up, so drawing must not make a frame late: the OPL4 measures the time from
;the start of the frame, however long the notes take and whatever the CPU speed is
	call opl4stoptimers ;clears the flag too
	ld de,0x2104 ;start timer 1, its flag stays set when the time is up
	jp opl4writefm1

isvisualizertimeup
;hl = address of the level of the bar to draw
;out: cf=1 if the timer has fired, otherwise the limit of the bar is cleared for the next notes
;keeps bc, de, hl
	in a,(MOON_STAT)
	rla
	ret c
	dec hl
	ld (hl),0
	inc hl
	ret

	include "../_sdk/file.asm"
	include "common/opl4.asm"
	include "moonmid/midi_def.asm"
	include "moonmid/moonsound.asm"
	include "common/memorystream.asm"
	include "common/muldiv.asm"
	include "moonmid/muldiv.asm"
	include "moonmid/mnmid.asm"
	include "progress.asm"
	include "common/smf.asm"
	include "common/rcp.asm"
	include "common/decimal.asm"
	include "common/barvisualizer.asm"

mmidload
;hl = input file name
;out: zf=1 if loaded, zf=0 and ERRORSTRINGADDR set otherwise
	ex de,hl
	call memorystreamloadfile
	ld hl,loadingerrorstr
	jr nz,.error
	ld a,(opl4tablespage) ;rcpplayer is there
	SETPGC000
	call midsongload
	jr nz,.error
	call mmidinitchannels
	call mmidinitvoices
	call opl4init
	jp mmidinitchanneltable
.error
	ld (ERRORSTRINGADDR),hl
	ld a,(memorystreamerrorcode)
	or a
	ret nz ;a failed memorystreamloadfile has freed its pages already
	jp memorystreamfree ;sets zf=0

mmidunload
	call opl4mute
	jp memorystreamfree

	define MIDUIVOICES ;moonmid/ui.asm shows mmidvoicecount
	include "moonmid/ui.asm"

	include "moonmid/pitch_table.asm"

playernamestr
	db "MoonSound MIDI",0
visualizerlabelstr
	db "Note Velocity",0
outofmemorystr
	db "Out of memory!",0
loadingerrorstr
	db "Unable to load the file!",0
initokstr
	db "OK\r\n",0
nodevicestr
	db "no device!\r\n",0
playerdisabledstr
	db "disabled!\r\n",0

tempmemorystart = $
opl4tables
	DISP 0xc000
	include "moonmid/yrw801imap_robo.asm"
opl4tablespagefree = $
	ENT
opl4tablesend
end

	savebin "moonmid.bin",begin,end-begin

	org tempmemorystart
smfplayer SMFPLAYER
mmidchannels ds MMIDCHANNELSIZE*MMIDCHANNELCOUNT
	align 256
mmidvoices ds MMIDVOICE*OPL4MAXWAVECHANNELS ;mmid_voice_pointer needs the page start
mmidvoiceorder ds OPL4MAXWAVECHANNELS ;numbers of the voices that started before mmidordertick, by start tick, then by number
mmidstarted ds OPL4MAXWAVECHANNELS ;by voice number: 1 if the voice started at mmidordertick, mmidvoiceorder has a hole for each
	assert mmidvoiceorder/256 == (mmidstarted+OPL4MAXWAVECHANNELS)/256 ;mmidgetvoice walks both with the low byte
mmidstartedcount ds 1
mmidorderfree ds 2 ;place in mmidvoiceorder with no free voice before it
mmidorderoldest ds 2 ;place in mmidvoiceorder with only holes before it
mmidordertick ds 4 ;tick of the last voice start
smfinfo SMFINFO
	align 256
mmidchanneltable ds MMIDCHANNELCOUNT*2 ;mmid_channel_pointer reads it with h = its high byte
mmidvoicecount ds 1 ;voices with MMIDVOICE.active set, kept by mmidnoteon and mmidnoteoff
midui MIDUI
titlestr ds TITLELENGTH+1
tempmemoryend
	assert $ <= PLAYEREND ;ensure everything is within the player page

	org opl4tablespagefree ;in the page of the instrument tables, behind them
rcpplayer RCPPLAYER
	assert $ <= 0x10000
