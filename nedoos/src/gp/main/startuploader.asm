; One-time player loading at the end of startup, not retained after startup is complete.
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
;the last step of the startup: draws the UI and shows the found devices in a window on top of it for a few seconds
;doesn't return, continues in the main loop
	ld hl,COMMANDLINE
	call skipword_hl
	call skipspaces_hl
	ld a,(hl)
	or a
	jr z,.nofile
	ld hl,playloop
	push hl
	jp processcommandline ;returns to playloop, a song that is started overwrites this code
.nofile
	call processcommandline
;strings must be below 0xc000 for printing
	ld hl,devicewindowimage
	ld de,devicewindowui
	ld bc,devicewindowsize
	ldir
	ld a,(gpsettings.cpuspeed)
	ld hl,computerfpgastr
	cp MIN_CPU_SPEED_FPGA
	jr nc,.hascomputer
	ld hl,computerevostr
	cp MIN_CPU_SPEED_ZXEVO
	jr nc,.hascomputer
	ld hl,computeratmstr
.hascomputer
	ld ix,devicerows
	call setdevicerow
	ld hl,devicestatuslist
	ld b,DEVICE_STATUS_COUNT
.statusloop
	ld de,DEVICEROW
	add ix,de
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
	push hl
	ld a,(de)
	sub 1
	jr c,.notfound
	add a,a
	ld e,a
	ld d,0
	add hl,de
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	call setdevicerow
.notfound
	pop hl
	ld de,4
	add hl,de
	djnz .statusloop
;General Sound is detected by its player, the status is 0 if the player is switched off
	ld de,DEVICEROW
	add ix,de
	ld hl,deviceoffstr
	ld a,(gpsettings.gsstatus)
	cp 1
	jr z,.show
	jr nc,.hasgs
	ld (ix+DEVICEROW.result.straddr),hl
	jr .show
.hasgs
	ld hl,devicefoundstr
	ld a,(gpsettings.vsversion) ;255 if the card has no codec
	rrca
	rrca
	cp vschipnames_end-vschipnames
	jr nc,.setgs
	ld e,a
	ld d,0
	ld hl,vschipnames
	add hl,de
	ld de,deviceneogsstr.chip
	ld bc,4
	ldir
	ld hl,deviceneogsstr
.setgs
	call setdevicerow
.show
	ld hl,devicewindowui
	ld (drawdialog.uiaddr),hl
	call drawdialog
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

setdevicerow
;ix = row
;hl = text
	ld (ix+DEVICEROW.color.color),COLOR_DEVICE_FOUND
	ld (ix+DEVICEROW.result.straddr),hl
	ret

devicestatuslist
;address of the status, texts for the status 1 and 2. The order is the same as in devicerows
	dw gpsettings.moonsoundstatus,deviceopl3str,devicefoundstr
	dw gpsettings.tfmstatus,devicefoundstr,deviceslowstr
	dw gpsettings.opmstatus,devicefoundstr,devicedualstr
	dw gpsettings.opnastatus,devicefoundstr,devicefoundstr
DEVICE_STATUS_COUNT=($-devicestatuslist)/6

vschipnames ;by the version from the codec's status register
	db "1001"
	db "1011"
	db "1002"
	db "1003"
	db "1053"
	db "1033"
	db "1063"
	db "1103"
vschipnames_end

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
	call print_hl
	pop af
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
COLOR_DEVICE_WINDOW = 0x47
COLOR_DEVICE_FOUND = 0x44
COLOR_DEVICE_NOT_FOUND = 0x07

	macro DEVICEROWTEMPLATE row,namestr
	CUSTOMUISETCOLOR ,COLOR_DEVICE_NOT_FOUND
	CUSTOMUIPRINTTEXT ,DEVICE_WINDOW_X+2,DEVICE_WINDOW_Y+1+row,namestr
	CUSTOMUIPRINTTEXT ,DEVICE_WINDOW_X+19,DEVICE_WINDOW_Y+1+row,devicenotfoundstr
	endm

;showfirstscreen copies the rest to the shared page at 0x8000, the players and the first folder don't need it anymore
devicewindowimage
	ent
	disp STARTUP_CODE_ADDR
devicewindowui
	CUSTOMUISETCOLOR ,COLOR_DEVICE_WINDOW
	CUSTOMUIDRAWWINDOW ,DEVICE_WINDOW_X,DEVICE_WINDOW_Y,DEVICE_WINDOW_WIDTH,DEVICE_WINDOW_HEIGHT
	CUSTOMUIPRINTTEXT ,DEVICE_WINDOW_X+2,DEVICE_WINDOW_Y,devicewindowtitlestr
devicerows
	DEVICEROWTEMPLATE 0,computernamestr
	DEVICEROWTEMPLATE 1,moonsoundnamestr
	DEVICEROWTEMPLATE 2,tfmnamestr
	DEVICEROWTEMPLATE 3,opmnamestr
	DEVICEROWTEMPLATE 4,opnanamestr
	DEVICEROWTEMPLATE 5,gsnamestr
	assert $-devicerows == DEVICEROW*DEVICE_WINDOW_HEIGHT
	CUSTOMUIDRAWEND
devicewindowtitlestr db "Hardware",0
computernamestr db "Computer",0
moonsoundnamestr db "MoonSound",0
tfmnamestr db "TurboSound FM",0
opmnamestr db "YM2151",0
opnanamestr db "YM2608",0
gsnamestr db "General Sound",0
computerfpgastr db "FPGA",0
computerevostr db "ZX Evolution",0
computeratmstr db "ATM",0
devicenotfoundstr db "not found",0
devicefoundstr db "found",0
deviceopl3str db "OPL3 only",0
deviceslowstr db "found, slow",0
devicedualstr db "two chips",0
deviceoffstr db "off",0
deviceneogsstr db "NeoGS VS"
.chip db "????",0
devicewindowsize=$-devicewindowui
