; ProTracker modules player for AY8910/TurboSound
; Player for MIDI UART connected to AY/YM2608 IOA port bit 2 (e.g. ZX MultiSound)

	DEVICE ZXSPECTRUM128
	include "../_sdk/sys_h.asm"
	include "playerdefs.asm"

MDLADDR = 0x8000
TITLELENGTH = 64
MEMORYSTREAMMAXPAGES = 210
MEMORYSTREAMERRORMASK = 255
SMFMAXTRACKS = 64
smftitlebuffer equ titlestr
smftitlelength equ TITLELENGTH
MIDCHANNELS = 16

	org PLAYERSTART

begin   PLAYERHEADER 0

isfilesupported
;cde = file extension
;out: zf=1 if this player can handle the file and the sound hardware is available, zf=0 otherwise
	call ismidfile
	jr nz,.checkts
	ld hl,midiplayerwindowloading
	ld (CUSTOMUIADDR),hl
	ret
.checkts
	ld a,c
	cp 't'
	jr nz,.checkpt
	ld hl,'s'*256
	sbc hl,de
	jr z,.tsmodule
.checkpt
	cp 'p'
	ret nz
	ld a,d
	cp 't'
	ret nz
	ld a,e
	cp '2'
	jr nz,.checkpt3
;prepare local variables
	ld hl,pt2playerwindowui
	ld (CUSTOMUIADDR),hl
	ret
.checkpt3
	cp '3'
	ret nz
;prepare local variables
.tsmodule
	ld hl,pt3playerwindowui
	ld (CUSTOMUIADDR),hl
	ret

cleanupvars
;out: zf=0 so this function can be used as error handler
	xor a
	ld (titlestr),a
	inc a
	jp initprogress

ismidfile
;cde = file extension
;out: zf=1 if .mod, zf=0 otherwise
	ld a,'m'
	cp c
	ret nz
	ld a,'i'
	cp d
	ret nz
	ld a,'d'
	cp e
	ret

playerinit
;ix = GPSETTINGS
;a = player page
;out: zf=1 if init is successful, hl=init message
	ld (playerpage),a
	ld a,(ix+GPSETTINGS.sharedpages)
	ld (page8000),a
	ld a,(ix+GPSETTINGS.sharedpages+1)
	ld (pageC000),a
	ld hl,(ix+GPSETTINGS.idlemusichook)
	ld (musicunload.idlemusichook),hl
	ld hl,(ix+GPSETTINGS.drawcustomui)
	ld (drawcustomui.callback),hl
	call initmidi
	call cleanupvars
	ld hl,initokstr
	xor a
	ret

initmidi
;ix = GPSETTINGS
;startup has set up the UART code in gp.com, so only take its entry points and decide on .mid
	ld hl,(ix+GPSETTINGS.midinitport)
	ld (midinitport.systemcode),hl
	ld hl,(ix+GPSETTINGS.midsendbyte)
	ld (midsendbyte.systemcode),hl
	ld de,(ix+GPSETTINGS.mididevice)
	ld a,d
	or e
	ret z
	ld a,(de)
	cp '0'
	ret z
	cp '4'
	ret z
	cp '3'
	ret z
	cp '5'
	ret z
	ld hl,isfilesupported.checkts
	ld (ISFILESUPPORTEDPROCADDR),hl
	ret

playerdeinit
	ret

playerredraw
	ret

musicload
;cde = file extension
;hl = input file name
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
	call ismidfile
	jr nz,.ptfile
	call resetandloadmidifile
	jp nz,cleanupvars
	call midprintinfo
	ld a,255
	ld (isplayingmidfile),a
	ld hl,DEVICE_MIDI_UART_MASK
	xor a
	ret
.ptfile	ex de,hl
	call openstream_file
	or a
	jp nz,cleanupvars
page8000=$+1
	ld a,0
	SETPG8000
pageC000=$+1
	ld a,0
	SETPGC000
	ld de,MDLADDR
	ld hl,de
	call readstream_file
	push hl
	call closestream_file
	pop ix
	call getconfig
	ld (SETUP),a
	ld de,MDLADDR
	add hl,de
	ex hl,de
	call INIT
playerpage=$+1
	ld a,0
	ld hl,PLAY
	OS_SETMUSIC
	xor a
	ld (isplayingmidfile),a
	ld a,(is_ts)
	or a
	ld hl,DEVICE_AY_MASK
	jr z,$+5
	ld hl,DEVICE_TURBOSOUND_MASK
	xor a
	ret

musicunload
	call cleanupvars
	ld a,(isplayingmidfile)
	or a
	jp nz,midunload
	OS_GETMAINPAGES
;the player page can be freed after unloading, so switch to the empty hook in gp.com
	ld a,d ;the page of gp.com
.idlemusichook=$+1
	ld hl,0
	OS_SETMUSIC
	jp MUTE

musicplay
;out: zf=0 if still playing, zf=1 otherwise
	ld a,(isplayingmidfile)
	or a
	jp nz,midplay
	YIELD
	ld a,(SETUP)
	and 2
	ld a,(VARS1+VRS.CurPos)
	call z,updateprogress
	ld a,(SETUP)
	cpl
	and 128
	ret

findts
;ix = file size
;out: zf = 1 if TS data is found, hl = offset to the second module if available
	ld de,MDLADDR
	add ix,de ;past-the-end address of the data buffer
	ld a,'0'
	cp (ix-4)
	ret nz
	ld a,'2'
	cp (ix-3)
	ret nz
	ld a,'T'
	cp (ix-2)
	ret nz
	ld a,'S'
	cp (ix-1)
	ret nz
	ld hl,(ix-12)
	ret

getconfig
;ix = file size
;out: a = player config bits, hl = offset to the second module if available
	ld a,(MDLADDR)
	cp 'V'
	jr z,.ispt3
	cp 'P'
	jr z,.ispt3
	ld a,%00000011 ;PT2
	ret
.ispt3
	ld a,(MDLADDR+101)
	call setprogressdelta
;set title
	ld hl,titlestr
	ld de,titlestr+1
	ld bc,TITLELENGTH-1
	ld (hl),' '
	ldir
	xor a
	ld (de),a
	ld hl,titlestr-1
	ld de,MDLADDR+30
	ld bc,68*256+TITLELENGTH
.copytitleloop
	ld a,(de)
	inc de
	cp ' '
	jr nz,$+5
	cp (hl)
	jr z,$+7
	inc hl
	ld (hl),a
	dec c
	jr z,$+4
	djnz .copytitleloop
	ld a,c
	cp 60
	jr c,.validtitle
	xor a
	ld (titlestr),a
.validtitle
	call findts
	ld a,%00010001 ;2xPT3
	ret z
	ld a,%00100001 ;PT3
	ret

	include "../_sdk/file.asm"
	include "ptsplay/ptsplay.asm"
	include "common/memorystream.asm"
	include "common/muldiv.asm"
	include "common/turbo.asm"
	include "progress.asm"
	include "common/smf.asm"
	include "common/decimal.asm"

midinitport
.systemcode=$+1
	jp 0 ;the copy in gp.com (midiuart.asm), set up by startup

smfchannelevent
;b = status, c = data 1, d = data 2 (3-byte events)
	ld h,b
	ld l,c
	ld a,b
	and 0x60
	cp 0x40
	jr z,midsend2 ;program change and channel pressure have one data byte
	ld h,c
	ld l,d
	ld d,b
midsend3
;dhl = data
	call midsendbyte
midsend2
;hl = data
	ld d,h
	call midsendbyte
	ld d,l
smfsysexbyte
midsendbyte
;d = data
.systemcode=$+1
	jp 0 ;the cycle-counted copy in gp.com (midiuart.asm), its bit timing breaks in contended memory

loadingerrorstr
	db "Unable to load the file!",0

resetandloadmidifile
;hl = input file name
;out: zf=1 if loaded, zf=0 otherwise
	push hl
	call midinitport
;reset the reciever
	ld d,255
	call midsendbyte
	pop de
	call memorystreamloadfile
	ld hl,loadingerrorstr
	call z,smfload
	ret z
	ld (ERRORSTRINGADDR),hl
	call turnturboon
	ld a,(memorystreamerrorcode)
	or a
	ret nz
	jp memorystreamfree ;sets zf=0

midmute
	ld e,0xb0
	ld b,MIDCHANNELS
.loop	push bc
	ld d,e
	ld hl,123*256
	call midsend3 ;notes off
	ld d,e
	ld hl,120*256
	call midsend3 ;sounds off
	ld d,e
	ld hl,121*256
	call midsend3 ;controllers off
	pop bc
	inc e
	djnz .loop
	ret

midunload
	call midmute
	call turnturboon
	jp memorystreamfree

midplay
	YIELD
	call smfplay
	ret z
	call midupdateui
	or 1
	ret

	include "moonmid/ui.asm"

initokstr
	db "OK\r\n",0
playernamestr
	db "ProTracker/MIDI UART",0
pt3playerwindowui
	PROGRESSIVEPLAYERWINDOWTEMPLATE titlestr,musicprogress+1
pt2playerwindowui
	PLAYERWINDOWTEMPLATE 0
end

titlestr ds TITLELENGTH+1
isplayingmidfile ds 1
smfinfo SMFINFO
smfplayer SMFPLAYER
midui MIDUI

	assert $ <= PLAYEREND ;ensure everything is within the player page

	savebin "pt3.bin",begin,end-begin
