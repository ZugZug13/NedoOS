; One-time player loading at the end of startup, not retained after startup is complete.
; 2026-12-28: LLM-generated code: showfirstscreen.startinbackground written by Claude Opus (Anthropic) in Claude Code
; It runs at STARTUP_LOADER_ADDR in the shared page at 0xc000, because the players are read to 0x4000
; and the biggest ones overwrite the startup code at 0x8000.

loadplayers
;out: zf=1 if success, zf=0 and hl=error message if failed
	ld hl,0
	ld (loadedplayermask),hl
	ld a,255
	ld (activeplayerid),a
	ld de,playersfilename
	call openstream_file
	or a
	ld hl,playersloaderrorstr
	ret nz
	ld a,(filehandle)
	ld (plrfilehandle),a
	ld hl,0
	ld (plrfilepos),hl
	xor a
	ld (plrfilepos+2),a
;check if the file matches this build
	ld a,(filehandle)
	ld b,a
	OS_GETFILESIZE
	ld bc,plrfilesize%65536
	sub hl,bc
	ld hl,invalidplayerfilestr
	jr nz,.fail
	ld hl,plrfilesize/65536
	sbc hl,de
	ld hl,invalidplayerfilestr
	jr nz,.fail
;load enabled players from file
	xor a
.loadloop
	ld (.playerid),a
	call getplayerinfo
	ld hl,(ix+PLAYERINFO.settings)
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
;default for Use<Player> variable is 1
	ld a,h
	or l
	jr z,.loadplayer
	ld a,(hl)
	cp '0'
	jr z,.nextplayer
.loadplayer
	ld a,(.playerid)
	call loadplayerfromfile ;returns with the player at 0x4000 and the shared pages mapped
	jr nz,.nextplayer
	ld a,(.playerid)
	call addplayerextensions
.nextplayer
.playerid=$+1
	ld a,0
	inc a
	cp NUM_PLAYERS
	jr c,.loadloop
;players are loaded silently from now on
	ld hl,playerinit_noprint
	ld (loadplayerfromfile.playerinitproc),hl
	ld hl,(loadedplayermask)
	ld a,h
	or l
	ld hl,noplayersloadedstr
	jr z,.fail
	xor a
	ret
.fail
	push hl
	call closeplayersfile
	pop hl
	or 255 ;set zf=0
	ret

	struct DEVICEROW
color CUSTOMUISETCOLOR
name CUSTOMUIPRINTTEXT
result CUSTOMUIPRINTTEXT
	ends

showfirstscreen
;the last step of the startup: draws the UI and shows the found devices in a window on top of it
;the window stays for a few seconds, or until the next redraw if a song is started
;doesn't return, continues in the main loop
.startedbyautoexec=$+1
	ld a,0
	or a
	jr nz,.startinbackground
	call opencommandlinefile
	jr nc,.nosong
	ld a,(browserpanel.currentfileindex)
	call getfiledataoffset
	ld de,browserpanel.fileslist+FILE_ATTRIB_OFFSET
	add hl,de
	ld a,(hl)
	or a
	scf
	jp p,.nosong ;a folder
	call drawdevicewindow
	ld hl,playloop
	push hl
	scf
	jp startcommandlinefile ;returns to playloop, the player overwrites this code
.nosong
	call startcommandlinefile
	ld hl,devicewindowui
	ld (drawdialog.uiaddr),hl
	call drawdevicewindow
	ld b,DEVICE_WINDOW_FRAMES
.waitloop
	push bc
	YIELD
	OS_GETKEY
	pop bc
	cp key_redraw
	jr z,.redraw
	or a
	jr nz,.close
.nextframe
	djnz .waitloop
.close
	cp key_esc
	jr nz,.haskey
	xor a ;ESC only closes the window, it would open the exit dialog otherwise
.haskey
	push af
	ld hl,0
	ld (drawdialog.uiaddr),hl
	call drawui
	pop af
	jp processkey
.redraw
	push bc
	call redraw
	pop bc
	xor a
	jr .nextframe
.startinbackground
;draws no panels, the terminal's palette would show them in red until it redraws
	ld a,BACKDROP_ARMED
	ld (backdropstate),a
	call opencommandlinefile
	call returnscreen ;sets BACKDROP_OFF
	or a ;no file to start
	call startcommandlinefile
	OS_HIDEFROMPARENT
	jp playloop

drawdevicewindow
;strings must be below 0xc000 for printing
	ld hl,devicewindowimage
	ld de,devicewindowui
	ld bc,devicewindowsize
	ldir
	ld ix,devicewindowui
	jp drawcustomui

setdevicefound
;ix = DEVICEROW
;hl = text of the device window or in main memory
	ld de,DEVICE_WINDOW_IMAGE_OFFSET
	add ix,de
	ld (ix+DEVICEROW.color.color),COLOR_DEVICE_FOUND
	ld (ix+DEVICEROW.result.straddr),hl
	ret

playerinit_print
;a = player page
;out: zf=1 if init is successful
	ld (.playerpage),a
	ld hl,initializing1str
	call print_hl
	ld hl,(PLAYERNAMESTRADDR)
	call print_hl
	ld hl,initializing2str
	call print_hl
.playerpage=$+1
	ld a,0
	call playerinit_noprint
	push af
	push hl
	ld a,(loadplayerfromfile.playerid)
	cp MP3_PLAYER_ID
	call z,storegsresult
	pop hl
	call print_hl
	pop af
	ret

storegsresult
;hl = init message
;shows it without the line end in the device window
	ld a,(gpsettings.gsstatus)
	dec a
	jr nz,.hascard
	ld hl,devicenotfoundstr
	ld (gsrow+DEVICEROW.result.straddr+DEVICE_WINDOW_IMAGE_OFFSET),hl
	ret
.hascard
	push hl
	ld ix,gsrow
	ld hl,gsresultstr
	call setdevicefound
	pop hl
	ld de,gsresultstr+DEVICE_WINDOW_IMAGE_OFFSET
	ld b,GS_RESULT_LENGTH
.loop
	ld a,(hl)
	cp ' '
	ret c
	ld (de),a
	inc hl
	inc de
	djnz .loop
	ret

addplayerextensions
;a = player id, the player is initialized and mapped at 0x4000
;assigns the player to the extensions that no earlier player handles and that pass its isfilesupported
	ld (.playerid),a
	ld hl,extensionmap
.extensionloop
	ld a,(hl)
	or a
	ret z
	ld c,a
	inc hl
	ld d,(hl)
	inc hl
	ld e,(hl)
	inc hl
	ld a,(hl)
	cp FILE_ATTRIB_INVALID_PLAYER_ID
	jr nz,.nextextension ;an earlier player handles this extension
	push hl
	call isfilesupported
	pop hl
	jr nz,.nextextension
.playerid=$+1
	ld (hl),0
.nextextension
	inc hl
	jr .extensionloop

playersfilename
	db "gp/gp.plr",0
invalidplayerfilestr
	db "Corrupted gp/gp.plr file!",0
noplayersloadedstr
	db "Unable to load any players!",0
playersloaderrorstr
	db "Failed to load gp/gp.plr from OS folder!",0
initializing1str
	db "Initializing ",0
initializing2str
	db "...",0

DEVICE_WINDOW_X = 42 ;upper right corner of the playlist, 1 free cell on the right
DEVICE_WINDOW_Y = 1
DEVICE_WINDOW_WIDTH = 34
DEVICE_WINDOW_HEIGHT = 6
DEVICE_WINDOW_FRAMES = VSYNC_FREQ*4
	assert DEVICE_WINDOW_FRAMES < 256 ;the counter is a byte
GS_RESULT_LENGTH = 15 ;free cells in the window
COLOR_DEVICE_WINDOW = COLOR_PANEL
COLOR_DEVICE_FOUND = 0x4c
COLOR_DEVICE_NOT_FOUND = COLOR_PANEL_FILE

	macro DEVICEROWTEMPLATE row,namestr,resultstr
	CUSTOMUISETCOLOR ,COLOR_DEVICE_NOT_FOUND
	CUSTOMUIPRINTTEXT ,DEVICE_WINDOW_X+2,DEVICE_WINDOW_Y+1+row,namestr
	CUSTOMUIPRINTTEXT ,DEVICE_WINDOW_X+19,DEVICE_WINDOW_Y+1+row,resultstr
	endm

;showfirstscreen copies the rest to the shared page at 0x8000, the players and the first folder don't need it anymore
;before that it is at DEVICE_WINDOW_IMAGE_OFFSET from its labels, the functions that change or print it add the offset
devicewindowimage
	ent
	disp STARTUP_CODE_ADDR
devicewindowui
DEVICE_WINDOW_IMAGE_OFFSET = devicewindowimage-devicewindowui
	CUSTOMUISETCOLOR ,COLOR_DEVICE_WINDOW
	CUSTOMUIDRAWWINDOW ,DEVICE_WINDOW_X,DEVICE_WINDOW_Y,DEVICE_WINDOW_WIDTH,DEVICE_WINDOW_HEIGHT
	CUSTOMUIPRINTTEXT ,DEVICE_WINDOW_X+2,DEVICE_WINDOW_Y,devicewindowtitlestr
devicerows
computerrow
	DEVICEROWTEMPLATE 0,computernamestr,devicenotfoundstr
moonsoundrow
	DEVICEROWTEMPLATE 1,devicemoonsound,devicenotfoundstr
tfmrow
	DEVICEROWTEMPLATE 2,devicetfm,devicenotfoundstr
opmrow
	DEVICEROWTEMPLATE 3,deviceopm,devicenotfoundstr
opnarow
	DEVICEROWTEMPLATE 4,deviceopna,devicenotfoundstr
gsrow
	DEVICEROWTEMPLATE 5,devicegs,deviceoffstr ;stays if the player is switched off
	assert $-devicerows == DEVICEROW*DEVICE_WINDOW_HEIGHT
	CUSTOMUIDRAWEND
devicewindowtitlestr db "Hardware",0
computernamestr db "Computer",0
computerpentagonstr db "Pentagon 2.666",0
computerevostr db "ZX Evolution",0
computeratmstr db "ATM",0
devicenotfoundstr db "not found",0
devicefoundstr db "found",0
deviceopl3str db "OPL3 only",0
deviceslowstr db "found, slow",0
devicedualstr db "two chips",0
deviceoffstr db "off",0
gsresultstr ds GS_RESULT_LENGTH+1
devicewindowsize=$-devicewindowui
