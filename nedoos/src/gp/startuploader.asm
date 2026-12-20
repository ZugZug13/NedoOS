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
