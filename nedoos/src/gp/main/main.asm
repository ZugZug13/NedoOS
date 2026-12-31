	DEVICE ZXSPECTRUM128
	include "../_sdk/sys_h.asm"
	include "players/playerdefs.asm"

NUM_PLAYERS = 9
SFN_SIZE = 13
FILE_DATA_SIZE = 52 ;keep in sync with getfiledataoffset
FILE_DISPLAY_INFO_OFFSET = 0
FILE_DISPLAY_INFO_SIZE = 38
FILE_NAME_OFFSET = FILE_DISPLAY_INFO_OFFSET+FILE_DISPLAY_INFO_SIZE
FILE_NAME_SIZE = SFN_SIZE
FILE_ATTRIB_OFFSET = FILE_NAME_OFFSET+FILE_NAME_SIZE
FILE_ATTRIB_SIZE = 1
BROWSER_PANEL_FILE_COUNT = 119 ;the panel is a window into the paged file list if the folder has more files
BROWSER_WINDOW_STEP = 64 ;the window moves by about half of the panel
BROWSER_PAGE_FILE_COUNT = 0x4000/FILE_DATA_SIZE
BROWSER_MAX_FILE_COUNT = 2048
BROWSER_MAX_PAGES = (BROWSER_MAX_FILE_COUNT+BROWSER_PAGE_FILE_COUNT-1)/BROWSER_PAGE_FILE_COUNT
	;to free up main memory reduce BROWSER_PANEL_FILE_COUNT, each file less frees FILE_DATA_SIZE bytes
	assert BROWSER_WINDOW_STEP == 64 ;getbrowserwindowstart multiplies by 64, for step 32 add one more 'srl d : rr e' there and update this assert
	assert BROWSER_PANEL_FILE_COUNT >= BROWSER_WINDOW_STEP+FILE_LINE_COUNT ;a full screen must fit after the window moves, use a smaller step otherwise
	assert BROWSER_PAGE_FILE_COUNT*FILE_DATA_SIZE == 0x3ffc ;full pages are detected by address+4, the merge needs a byte after the last file
	assert BROWSER_MAX_FILE_COUNT%256 == 0 ;createfileslist checks the high byte
PLAYLIST_FILE_COUNT = 40
FILE_LINE_COUNT = 22
FILES_WINDOW_X = 0
FILE_ATTRIB_PLAYER_ID_MASK = 0x0f
FILE_ATTRIB_INVALID_PLAYER_ID = FILE_ATTRIB_PLAYER_ID_MASK ;no player handles the file
FILE_ATTRIB_UNKNOWN_MUSIC = 0x80|FILE_ATTRIB_INVALID_PLAYER_ID
FILE_ATTRIB_PARENT_DIR = 0
FILE_ATTRIB_DRIVE = 1
FILE_ATTRIB_FOLDER = 2
PLAYLIST_VERSION = 1
STARTUP_CODE_ADDR = 0x8000
STARTUP_LOADER_ADDR = 0xfc00 ;the startup loader runs in the shared page at 0xc000, players spill into it when read to 0x4000
	assert STARTUP_CODE_ADDR+startupcodesize <= STARTUP_LOADER_ADDR ;startup copies the loader while running at 0x8000
	assert PLAYERSTART+modplrsize <= STARTUP_LOADER_ADDR
	assert PLAYERSTART+mwmplrsize <= STARTUP_LOADER_ADDR
	assert PLAYERSTART+mp3plrsize <= STARTUP_LOADER_ADDR
	assert PLAYERSTART+moonmidsize <= STARTUP_LOADER_ADDR
	assert PLAYERSTART+pt3plrsize <= STARTUP_LOADER_ADDR
	assert PLAYERSTART+vgmplrsize <= STARTUP_LOADER_ADDR
	assert PLAYERSTART+moonxmsize <= STARTUP_LOADER_ADDR
	assert PLAYERSTART+mdxplrsize <= STARTUP_LOADER_ADDR
	assert PLAYERSTART+fmpplrsize <= STARTUP_LOADER_ADDR
	assert STARTUP_LOADER_ADDR+loadercodesize <= 0x10000
	assert RADIXSORT_WORKBUFFER+BROWSER_PAGE_FILE_COUNT*4 <= STARTUP_LOADER_ADDR ;showfirstscreen still runs there after the first folder was sorted
BACKDROP_OFF = 0 ;GP draws its panels
BACKDROP_SHOWN = 1 ;GP draws the commander's screen instead. When nothing plays anymore, the screen goes back to the commander
BACKDROP_ARMED = 2 ;the commander's screen is drawn, GP draws no panels until it knows whether the command line starts a song
BACKDROP_ROWS_OFFSET = 0x01c0 ;a screen page has two halves, one for the even and one for the odd columns, see textscreen.asm
BACKDROP_ROW_COUNT = 25
BACKDROP_ROW_STEP = 64
BACKDROP_HALF_SCREEN_SIZE = BACKDROP_ROW_COUNT*BACKDROP_ROW_STEP
BACKDROP_COLORS_OFFSET = 0x0800 ;the text page of the picture has a copy of its colors, too
BACKDROP_PAGE_SIZE = 0x2000+BACKDROP_ROWS_OFFSET+BACKDROP_COLORS_OFFSET+BACKDROP_HALF_SCREEN_SIZE
	assert BACKDROP_HALF_SCREEN_SIZE <= BACKDROP_COLORS_OFFSET
COMMANDLINE_PICTURE = COMMANDLINE+COMMANDLINE_sz-1 ;not 0: a starting gp.com has put the commander's screen into the kernel's second screen
STACK_ADDR = 0x4000

	org PROGSTART

mainbegin
	ld sp,STACK_ADDR
	jp startplayer

;must not use anything above SYSTEM_MEMORY_END, vgm.asm unpacks there while the progress is drawn
drawprogress
	ld a,(.pos)
	inc a
	ret z
.color=$+1
	ld de,COLOR_PANEL_DIR
	OS_SETCOLOR
.pos=$+1
	ld de,0x0b08
	OS_SETXY
.counteraddr=$+1
	ld hl,0
	ld a,(hl)
	ld (musicprogress),a
	ld c,a
	or a
	jr z,.drawremaining
	ld b,a
.donecharloop
	push bc
	ld a,178
	PRCHAR
	pop bc
	djnz .donecharloop
.drawremaining
	ld a,64
	sub c
	ret z
	ld b,a
.remainingcharloop
	push bc
	ld a,176
	PRCHAR
	pop bc
	djnz .remainingcharloop
	ret

drawprogressincremental
;out: a = number of ticks until the next draw
	ld a,(drawprogress.pos)
	inc a
	ret z
	ld hl,(drawprogress.counteraddr)
	ld d,(hl)
	ld hl,musicprogress
	ld e,(hl)
	ld a,d
	sub e
	ret z
	ld (hl),d
	push af
	ld a,e
	ld de,(drawprogress.pos)
	add e
	ld e,a
	OS_SETXY
	ld de,(drawprogress.color)
	OS_SETCOLOR
	pop bc
.charloop
	push bc
	ld a,178
	PRCHAR
	pop bc
	djnz .charloop
	ld a,30
	ret

drawprogresscallback
;out: zf=0 if ESC was pressed, zf=1 otherwise
.func=$+1
	call drawprogress
	ld hl,drawprogressincremental
	ld (.func),hl
checkesccallback
;for loading without progress, "LOADING..." stays on the screen
;out: zf=0 if ESC was pressed, zf=1 otherwise
	OS_GETKEY
	ld (.loadingkey),a
	sub key_esc
	cp 1
	sbc a,a
	ret
.loadingkey db 0

idlemusichook
;called by the interrupt handler with this page at 0x4000, the kernel's page is at 0
	ret

jumptopage4000
;a = page
;hl = address in this page mapped at 0x4000
	SETPG4000
	jp (hl)

startplayer
	ld hl,startupcode
	ld de,STARTUP_CODE_ADDR
	ld bc,startupcodesize
	ldir
	call startup ;ends by loading the players
	jp nz,printerrorandexit
;	YIELDGETKEYLOOP
	call unloadplayers ;only the extension map is needed until a song is played
;init panels	
	xor a
	ld (browserpagecount),a
	ld ix,browserpanel
	call clearpanel
	ld ix,playlistpanel
	call clearpanel
	or 255 ;set zf=0
	call setcurrentpanel
	ld de,defaultplaylistfilename
	call loadplaylist
	ld hl,mainmsgtable
	ld (currentmsgtable),hl
	jp showfirstscreen ;continues at playloop
playloop
isplaying=$+1
	ld a,0
	or a
	jr z,notplaying
	call musicplay
	call z,playnextfile
checkmsgs
	OS_GETKEY
processkey
;a = key
	call tolower
	ld hl,playloop
	push hl
currentmsgtable=$+1
	ld hl,mainmsgtable
	ld de,3
	ld b,(hl)
	inc hl
checkmsgloop
	cp (hl)
	jr z,processmsg
	add hl,de
	djnz checkmsgloop
	ret

processmsg
	inc hl
	ld e,(hl)
	inc hl
	ld d,(hl)
	ex de,hl
	jp (hl)

notplaying
	ld a,(backdropstate)
	cp BACKDROP_SHOWN
	call z,returnscreen
	jr checkmsgs

printerrorandexit
	call print_hl
	ld hl,pressanykeystr
	call print_hl
	YIELDGETKEYLOOP
	QUIT

processcommandline
	call opencommandlinefile
startcommandlinefile
;cf=1 if the selected file has to be started
;cf=0, zf=0 if no player handles the file
	call nc,drawunsupportedfile
	call c,startplaying
	ld hl,COMMANDLINE
	ld (hl),'g'
	inc hl
	ld (hl),'p'
	inc hl
	ld (hl),0
	ld a,(backdropstate)
	cp BACKDROP_ARMED
	ret nz
	call leavebackdrop
	jp drawui

opencommandlinefile
;out: cf=1 if the file was found and selected
;     cf=0, zf=0 if it isn't in the list, zf=1 if there is no file name
	ld hl,COMMANDLINE
	call skipword_hl
	call skipspaces_hl
	ld a,(hl)
	or a
	call nz,setcurrentfolder
	push hl
	call changetocurrentfolder
	call createfileslist
	pop de
	ld a,(de)
	ld (.filenamestart),a
	or a
	call nz,findfile
	push af
	call selectbrowserfile
	call drawui
	pop af
	ret c
.filenamestart=$+1
	ld a,0
	or a
	ret

drawunsupportedfile
;zf=1 if there is nothing to report
;out: cf=0
	ret z
	ld a,(backdropstate)
	cp BACKDROP_ARMED
	call z,drawbackdrop ;playloop returns to the commander after the window
	ld hl,unsupportedfileui | 0x8000
	call showerrorwindow
	or a
	ret

unsupportedfile1str db "No player for this file type.",0
unsupportedfile2str db "Its sound device may be missing or off.",0

unsupportedfileui
	CUSTOMUIDRAWWINDOW ,18,8,42,4
	CUSTOMUIPRINTTEXT ,20,8,errorwindowheaderstr
	CUSTOMUIPRINTTEXT ,20,10,unsupportedfile1str
	CUSTOMUIPRINTTEXT ,20,11,unsupportedfile2str
	CUSTOMUIDRAWEND

mainmsgtable
	db (mainmsghandlers_end-mainmsghandlers_start)/3
mainmsghandlers_start
	db 0             : dw mainidle
	db key_redraw    : dw redraw
	db key_up        : dw goprevfile
	db key_down      : dw gonextfile
	db key_enter     : dw startplaying
	db key_esc       : dw confirmplayerexit
	db ' '	         : dw onhotkeyspace
	db key_tab       : dw switchpanels
	db key_backspace : dw clearplaylist
	db key_home      : dw gotop
	db key_end       : dw golastfile
	db key_left      : dw gopageup
	db key_right     : dw gopagedown
	db key_pgup      : dw gopageup
	db key_pgdown    : dw gopagedown
	db 's'           : dw onhotkeyS
	db 'o'           : dw onhotkeyO
mainmsghandlers_end

playmsgtable
	db (playmsghandlers_end-playmsghandlers_start)/3
playmsghandlers_start
	db 0             : dw playnokeypressed
	db key_redraw    : dw redraw
	db ' '	         : dw playnextfile
	db key_esc       : dw stopplaying
	db key_tab       : dw showplayerui
playmsghandlers_end

mainidle
	YIELD
	YIELD
mainidle2frames
	YIELD
	YIELD
	ld a,(COMMANDLINE+2)
	or a
	ret z
gotcommandline
	or 255 ;set zf=0
	call setcurrentpanel
	call takescreen
	jp processcommandline

playnokeypressed
.progressupdatecounter=$+1
	ld a,0
	dec a
	call z,drawprogressincremental
	ld (.progressupdatecounter),a
.playtimeupdatecounter=$+1
	ld a,1
	dec a
	call z,drawplaytimeincremental
	ld (.playtimeupdatecounter),a
	ld a,(COMMANDLINE+2)
	or a
	ret z
	call stopplaying
	jr gotcommandline

gotop	ld ix,(currentpaneladdr)
	call setfirstfileindex
	jp drawcurrentpanelfilelist

markplaylistdirty
	ld a,255
	ld (playlistchanged),a
	ret

clearplaylist
	call markplaylistdirty
	ld ix,playlistpanel
	call clearpanel
	jp drawplaylistwindow

setnextfileindexandwrap
	ld ix,(currentpaneladdr)
	call setnextfileindex
	ret c
	call setfirstfileindex
	ld a,ixl
	cp browserpanel%256
	ret nz
;skip drives and folders, they are sorted before all files
	ld bc,(browserfoldercount)
.skiploop
	ld a,b
	or c
	ret z
	call setnextfileindex
	dec bc
	jr .skiploop

playnextfile
	call setnextfileindexandwrap
	jp startplaying

switchpanels
	ld a,(browserpanel.isinactive)
	or a
setcurrentpanel
	ld a,255
	ld (browserpanel.isinactive),a
	ld (playlistpanel.isinactive),a
	call nz,getbrowserpanelparams
	call z,getplaylistpanelparams
	ld (currentpaneladdr),ix
	ld (currentpanelpos),de
	ld (ix+PANEL.isinactive),0
	call getbrowserpanelparams
	call drawcursorline
	call getplaylistpanelparams
	jp drawcursorline

onhotkeyspace
	call addtoplaylist
	jp mainidle ;keeps the key repeat slow

addtoplaylist
	call markplaylistdirty
	ld a,(browserpanel.isinactive)
	or a
	jr nz,removefromplaylist
	ld hl,currentfolder
	ld de,fullpathbuffer
	call strcopy_hltode
	ld a,'/'
	ld (de),a
	inc de
	push de
	ld a,(browserpanel.currentfileindex)
	call getfiledataoffset
	ld de,browserpanel.fileslist+FILE_ATTRIB_OFFSET
	add hl,de
	ld a,(hl)
	ld de,FILE_NAME_OFFSET-FILE_ATTRIB_OFFSET
	add hl,de
	pop de
	or a
	ret p
	ld (.addtoplaylistattrib),a
	call strcopy_hltode
	ld hl,fullpathbuffer+FILE_DATA_SIZE-2
	sub hl,de
	ret c
	jr z,.skippadding
	ld bc,hl
	ld hl,de
	inc de
	ldir
	dec de
.skippadding
	inc de
.addtoplaylistattrib=$+1
	ld a,FILE_ATTRIB_UNKNOWN_MUSIC
	ld (de),a
	ld hl,playlistpanel.filecount
	ld a,(hl)
	cp PLAYLIST_FILE_COUNT
	ret nc
	inc (hl)
	call getfiledataoffset
	ld de,playlistpanel.fileslist
	add hl,de
	ex de,hl
	ld hl,fullpathbuffer
	ld bc,FILE_DATA_SIZE
	ldir
	jp drawplaylistfileslist

removefromplaylist
	ld a,(playlistpanel.filecount)
	or a
	ret z
	dec a
	jp z,clearplaylist
	ld (playlistpanel.filecount),a
	ld b,a
	ld a,(playlistpanel.currentfileindex)
	cp b
	jr nz,.movetail
	dec a
	ld (playlistpanel.currentfileindex),a
	jp drawplaylistwindow
.movetail
	call getfiledataoffset
	ld de,playlistpanel.fileslist
	add hl,de
	ex de,hl
	ld hl,playlistpanel.fileslist+FILE_DATA_SIZE*(PLAYLIST_FILE_COUNT-1)
	sub hl,de
	ld bc,hl
	ld hl,FILE_DATA_SIZE
	add hl,de
	ldir
	jp drawplaylistwindow

exitplayer
	call unloadplayers
	call closeplayersfile
	QUIT

confirmplayerexit
	OS_SETSYSDRV
	call savedefaultplaylist
	call changetocurrentfolder
	ld hl,confirmexitmsgtable
	ld (currentmsgtable),hl
	ld hl,confirmexitui
	ld (drawdialog.uiaddr),hl
	jp drawdialog

cancelplayerexit
	ld hl,mainmsgtable
	ld (currentmsgtable),hl
	ld hl,0
	ld (drawdialog.uiaddr),hl
	jp drawui

confirmexitmsgtable
	db (confirmexitmsghandlers_end-confirmexitmsghandlers_start)/3
confirmexitmsghandlers_start
	db 0             : dw mainidle
	db key_redraw    : dw redraw
	db 'y'	         : dw exitplayer
	db 'n'	         : dw cancelplayerexit
	db key_esc       : dw cancelplayerexit
confirmexitmsghandlers_end

CONFIRM_EXIT_WINDOW_X = 17
CONFIRM_EXIT_WINDOW_Y = 8

confirmexittext1str db "Нажмите RSHIFT+ENTER, чтобы свернуть плеер",0
confirmexittext2str db "и вернуться к нему без долгого перезапуска.",0
confirmexittext3str db "Exit the player instead? (Y/N)",0

confirmexitui
	CUSTOMUISETCOLOR ,40
	CUSTOMUIDRAWWINDOW ,CONFIRM_EXIT_WINDOW_X,CONFIRM_EXIT_WINDOW_Y,45,6
	CUSTOMUIPRINTTEXT ,CONFIRM_EXIT_WINDOW_X+2,CONFIRM_EXIT_WINDOW_Y+2,confirmexittext1str
	CUSTOMUIPRINTTEXT ,CONFIRM_EXIT_WINDOW_X+2,CONFIRM_EXIT_WINDOW_Y+3,confirmexittext2str
	CUSTOMUIPRINTTEXT ,CONFIRM_EXIT_WINDOW_X+8,CONFIRM_EXIT_WINDOW_Y+5,confirmexittext3str
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,CONFIRM_EXIT_WINDOW_X+1,CONFIRM_EXIT_WINDOW_Y+8,45,196,196,196
	CUSTOMUIVERTICALLINE ,CONFIRM_EXIT_WINDOW_X+47,CONFIRM_EXIT_WINDOW_Y+1,7
	CUSTOMUIDRAWEND

hotkeystartstr db 205,205,205,205,205,0
spacing7str db 205,205,205,205,205,205,205,0
hotkeyendstr db 205,205,205,205,188,0
optionshotkey1str db "O" ,0
optionshotkey2str db "ptions",0
playhotkey1str db " Enter ",0
playhotkey2str db "Play",0
addremovehotkey1str db " Space ",0
addremovehotkey2str db "Add/Remove",0
saveplaylisthotkey1str db "S",0
saveplaylisthotkey2str db "ave Playlist",0

hotkeybarui
	CUSTOMUISETCOLOR ,COLOR_DEFAULT
	CUSTOMUIPRINTTEXT ,0,24,hotkeystartstr
	CUSTOMUISETCOLOR ,COLOR_CURSOR
	CUSTOMUIPRINTTEXT ,255,255,optionshotkey1str
	CUSTOMUISETCOLOR ,COLOR_PANEL_DIR
	CUSTOMUIPRINTTEXT ,255,255,optionshotkey2str
	CUSTOMUISETCOLOR ,COLOR_DEFAULT
	CUSTOMUIPRINTTEXT ,255,255,spacing7str
	CUSTOMUISETCOLOR ,COLOR_CURSOR
	CUSTOMUIPRINTTEXT ,255,255,playhotkey1str
	CUSTOMUISETCOLOR ,COLOR_PANEL_DIR
	CUSTOMUIPRINTTEXT ,255,255,playhotkey2str
	CUSTOMUISETCOLOR ,COLOR_DEFAULT
	CUSTOMUIPRINTTEXT ,255,255,spacing7str
	CUSTOMUISETCOLOR ,COLOR_CURSOR
	CUSTOMUIPRINTTEXT ,255,255,addremovehotkey1str
	CUSTOMUISETCOLOR ,COLOR_PANEL_DIR
	CUSTOMUIPRINTTEXT ,255,255,addremovehotkey2str
	CUSTOMUISETCOLOR ,COLOR_DEFAULT
	CUSTOMUIPRINTTEXT ,255,255,spacing7str
	CUSTOMUISETCOLOR ,COLOR_CURSOR
	CUSTOMUIPRINTTEXT ,255,255,saveplaylisthotkey1str
	CUSTOMUISETCOLOR ,COLOR_PANEL_DIR
	CUSTOMUIPRINTTEXT ,255,255,saveplaylisthotkey2str
	CUSTOMUISETCOLOR ,COLOR_DEFAULT
	CUSTOMUIPRINTTEXT ,255,255,hotkeyendstr
	CUSTOMUIDRAWEND

drawdialog
.uiaddr=$+2
	ld ix,0
	ld a,ixh
	or ixl
	ret z
	jp drawcustomui

unloadplayers
	ld a,255
	ld (activeplayerid),a
	xor a
.unloadloop
	push af
	call unloadplayerbyid
	pop af
	inc a
	cp NUM_PLAYERS
	jr c,.unloadloop
	ret

savedefaultplaylist
playlistchanged=$+1
	ld a,0
	or a
	ret z
	xor a
	ld (playlistchanged),a
	ld de,defaultplaylistfilename
saveplaylist
;de = filename
	push de
	call openstream_file
	pop de
	or a
	jr z,.openedfile
	OS_CREATEHANDLE
	or a
	ret nz
	ld a,b
	ld (filehandle),a
.openedfile
	ld a,(filehandle)
	ld b,a
	ld de,playlistdatastart
	ld hl,playlistdatasize
	OS_WRITEHANDLE
	call closestream_file
	xor a
	ret

onhotkeyS
	ld de,playlistfilename
	call saveplaylist
	ld de,playlistfilename
	jp createfilelistandchangesel

onhotkeyO
	call setsharedpages
	ld hl,runoptionsode
	ld de,STARTUP_CODE_ADDR
	ld bc,runoptionsodesize
	ldir
	jp runoptions

startplaying
	call stopplaying
	xor a
	ld (checkesccallback.loadingkey),a
	ld ix,(currentpaneladdr)
	ld a,(ix+PANEL.filecount)
	or a
	ret z
	ld a,(ix+PANEL.currentfileindex)
	call getfiledataoffset
	ld a,ixl
	add PANEL.fileslist+FILE_ATTRIB_OFFSET
	ld e,a
	adc a,ixh
	sub e
	ld d,a
	add hl,de
	ld a,(hl)
	cp FILE_ATTRIB_PARENT_DIR
	jp z,changetoparentdir
	cp FILE_ATTRIB_FOLDER
	jp z,changetofolder
	cp FILE_ATTRIB_DRIVE
	jp z,changedrive
	or a
	ret p
	ld (.fileattrib),a
	ld a,(browserpanel.isinactive)
	or a
	ld de,FILE_NAME_OFFSET-FILE_ATTRIB_OFFSET
	jr z,$+5
	ld de,FILE_DISPLAY_INFO_OFFSET-FILE_ATTRIB_OFFSET
	add hl,de
	ld (.filename),hl
	call getfileextension
	ld (.filext2),de
	ld (.filext1),bc
	call isfileplaylist
	jp z,.loadplaylist
	ld a,(backdropstate)
	cp BACKDROP_ARMED
	call z,drawbackdrop
;the file attribute holds the player id from the extension map of this session
.fileattrib=$+1
	ld a,0
	and FILE_ATTRIB_PLAYER_ID_MASK
	cp FILE_ATTRIB_INVALID_PLAYER_ID
	ld hl,0
	jp z,drawerrorwindowhl ;no player handles this file
	call setactiveplayer
	jp nz,.playerloaderror
	ld bc,(.filext1)
	ld de,(.filext2)
	call isfilesupported ;prepares the player for this file type
	ld hl,0
	ld (devicemask),hl
	ld (ERRORSTRINGADDR),hl
	call drawplayer
	ld hl,drawprogress
	ld (drawprogresscallback.func),hl
.filext1=$+1
	ld bc,0
.filext2=$+1
	ld de,0
.filename=$+1
	ld hl,0
	call musicload
	jp nz,drawerrorwindow
	ld (devicemask),hl
	ld hl,playmsgtable
	ld (currentmsgtable),hl
;init timer
	OS_GETTIMER
	ld (getplaytimestring.starttime),hl
	ld hl,playtimestr
	ld b,6
	ld (hl),0
	inc hl
	djnz $-3
;skip drawplayerwindow and redraw the rest of player UI
	ld a,1
	ld (isplaying),a
	ld a,0xc9 ;ret opcode
	ld (drawplayerwindow),a
	call drawplayer
	xor a
	ld (drawplayerwindow),a
	ret
.loadplaylist
	ld de,(.filename)
	call loadplaylist
	call drawplaylistwindow
	xor a
	call setcurrentpanel
	jp startplaying
.playerloaderror
;show the error in playlist mode too, skipping to the next file would retry loading players for every file
	ld hl,playerloaderrorstr
	jp showerrorwindow

changedrive
	ld de,FILE_NAME_OFFSET-FILE_ATTRIB_OFFSET
	add hl,de
	push hl
	ld de,(currentfolder)
	push de
	ld de,currentfolder
	ldi
	ldi
	call changetocurrentfolder
	pop hl
	pop de
	jp z,createfilelistandchangesel
	ld (currentfolder),hl
	ret

changetoparentdir
	ld hl,currentfolder
	ld c,'/'
	call findlastchar ;out: de = after last slash or start
	push de
	dec de
	xor a
	ld (de),a
	call changetocurrentfolder
	pop de
	jp createfilelistandchangesel

createfilelistandchangesel
;de = selection filename
	push de
	call createfileslist
	pop de
	call findfile
	call selectbrowserfile
	jp drawbrowserwindow

selectbrowserfile
;a = file index in the panel
;the list must be at the top of the panel, as createfileslist and findfile leave it
	ld (browserpanel.currentfileindex),a
	sub FILE_LINE_COUNT-1
	ret c
	ld (browserpanel.firstfiletoshow),a
	ret

changetofolder
	ld de,FILE_NAME_OFFSET-FILE_ATTRIB_OFFSET
	add hl,de
	ld de,currentfolder-1
.findzeroloop
	inc de
	ld a,(de)
	or a
	jr nz,.findzeroloop
	ld a,'/'
	ld (de),a
	inc de
	call strcopy_hltode
	call changetocurrentfolder
	call createfileslist
	xor a
	ld (browserpanel.currentfileindex),a
	jp drawbrowserwindow

stopplaying
	ld a,(isplaying)
	or a
	ret z
	call musicunload
	ld hl,mainmsgtable
	ld (currentmsgtable),hl
	xor a
	ld (isplaying),a
	jp drawui

setnextfileindex
;ix = current panel
;out: cf=0 if at the end of file list, cf=1 otherwise
;keeps bc
	ld a,(ix+PANEL.currentfileindex)
	inc a
	cp (ix+PANEL.filecount)
	call nc,movebrowserwindowdown
	ret nc
	ld (ix+PANEL.currentfileindex),a
	sub FILE_LINE_COUNT-1
	ret c
	cp (ix+PANEL.firstfiletoshow)
	ret c
	ld (ix+PANEL.firstfiletoshow),a
	scf
	ret

golastfile
	ld ix,(currentpaneladdr)
	call setnextfileindex
	jr c,$-3
	jp drawcurrentpanelfilelist

gopagedown	
	ld ix,(currentpaneladdr)
	ld b,FILE_LINE_COUNT
	call setnextfileindex
	djnz $-3
drawmovedpage
	call drawcurrentpanelfilelist
	jp mainidle

gonextfile
	call getcurrentpanelcursor
	call setnextfileindex
	ret nc
	jr drawmovedcursor

setprevfileindex
;ix = current panel
;keeps bc
	ld a,(ix+PANEL.currentfileindex)
	or a
	call z,movebrowserwindowup
	ret z
	dec a
	ld (ix+PANEL.currentfileindex),a
	cp (ix+PANEL.firstfiletoshow)
	ret nc
	ld (ix+PANEL.firstfiletoshow),a
	ret

setfirstfileindex
;ix = current panel
	xor a
	ld (ix+PANEL.currentfileindex),a
	ld (ix+PANEL.firstfiletoshow),a
	ld a,ixl
	cp browserpanel%256
	ret nz
	ld a,(browserwindow)
	or a
	ret z
	xor a
	jp setbrowserwindow

goprevfile
	call getcurrentpanelcursor
	call setprevfileindex
drawmovedcursor
;redraws the old and the new cursor lines after the cursor moved by one file
;ix = current panel
;c = old PANEL.currentfileindex
;b = old PANEL.firstfiletoshow
	ld a,(browserwindowmoved)
	or a
	jr nz,.drawall ;file indices have changed
	ld a,(ix+PANEL.firstfiletoshow)
	cp b
	jr nz,.drawall
	ld a,c
	call .drawline
	ld ix,(currentpaneladdr)
	ld a,(ix+PANEL.currentfileindex)
	call .drawline
	jr .wait
.drawall
	call drawcurrentpanelfilelist
.wait
	jp mainidle2frames ;the same cursor speed on fast and slow computers while a key is held
.drawline
	ld ix,(currentpaneladdr)
	ld de,(currentpanelpos)
	jr drawfileline

drawcursorline
;ix = panel
;de = panel position
	ld a,(ix+PANEL.currentfileindex)
drawfileline
;a = file index
	ld c,a
	sub (ix+PANEL.firstfiletoshow)
	ret c ;above the first line, happens after removing files from the end of a long playlist
	add a,d
	ld d,a
	ld b,1
	jp printfilesinfos

getcurrentpanelcursor
	ld ix,(currentpaneladdr)
	ld c,(ix+PANEL.currentfileindex)
	ld b,(ix+PANEL.firstfiletoshow)
	ret

gopageup
	ld ix,(currentpaneladdr)
	ld b,FILE_LINE_COUNT
	call setprevfileindex
	djnz $-3
	jp drawmovedpage

loadplaylist
;de = filename
	call markplaylistdirty
	call openstream_file
	or a
	jr nz,initemptyplaylist
	ld de,playlistdatastart
	ld hl,playlistdatasize
	call readstream_file
	call closestream_file
;the file has the state of the panel at the time of saving
	ld a,255
	ld (playlistpanel.isinactive),a
	ld de,PLAYLIST_VERSION
	ld hl,(playlistpanelversion)
	sub hl,de
	jr nz,initemptyplaylist
;player ids depend on hardware and settings of the current session
	ld ix,playlistpanel
	ld de,FILE_DISPLAY_INFO_OFFSET-FILE_ATTRIB_OFFSET
	jp setplayerids
initemptyplaylist
	ld hl,PLAYLIST_VERSION
	ld (playlistpanelversion),hl
	ld ix,playlistpanel
	jr clearpanel

clearpanel
;ix = panel
	xor a
	ld (ix+PANEL.filecount),a
	ld (ix+PANEL.currentfileindex),a
	ld (ix+PANEL.firstfiletoshow),a
	ret

changetocurrentfolder
;out: zf=1 if succeeded, zf=0 otherwise
	ld hl,(currentfolder+2)
	push hl
	ld a,l
	or a
	jr nz,$+8
	ld hl,'/'
	ld (currentfolder+2),hl
	ld de,currentfolder
	OS_CHDIR
	pop hl
	ld (currentfolder+2),hl
	or a
	ret

setcurrentfolder
;out: hl = file name only
	push hl
	ld c,'/'
	call findlastchar ;out: de = after last slash or start
	pop bc
	ld hl,de
	sub hl,bc
	ex hl,de
	ret z
;copy file path
	ld hl,bc
	ld bc,de
	ld de,currentfolder
	ldir
	dec de
	xor a
	ld (de),a
	ret

findfile
;de = file name, must not be in a panel entry that is refilled before the name is found
;out: a = file index in the panel, cf=1 if file was found
	ld a,(browserpanel.filecount)
	or a
	ret z
	ld b,a
	ld c,0
	ld hl,browserpanel.fileslist+FILE_NAME_OFFSET
.searchloop
	push bc
	push de
	push hl
	call stricmp
	pop hl
	ld de,FILE_DATA_SIZE
	add hl,de
	pop de
	pop bc
	scf
	ld a,c
	ret z
	inc c
	djnz .searchloop
;continue in the next window if there is one
	push de
	call hasfilesafterwindow
	jr nc,.notfound
	inc a
	call showbrowserwindow
	pop de
	jr findfile
.notfound
	or a
	jr z,.firstwindow
	xor a
	call showbrowserwindow
.firstwindow
	pop de
	xor a
	ret

stricmp
;hl = string1 addr
;de = string2 addr
;out: zf=1 if equal
	ld a,(hl)
	call tolower
	ld c,a
	ld a,(de)
	call tolower
	ld b,a
	or c
	ret z
	ld a,b
	cp c
	ret nz
	cp 1
	ret c
	inc hl
	inc de
	jr stricmp

drawerrorwindow
	ld hl,(ERRORSTRINGADDR)
drawerrorwindowhl
;hl = error string, 0 if there is nothing to print
;stop if loading was cancelled, checkesccallback has already taken esc from the keyboard
	ld a,(checkesccallback.loadingkey)
	cp key_esc
	jr z,showerrorwindow
;show the error if esc was pressed to avoid infinitely looping through unplayable files
	push hl
	OS_GETKEY
	pop hl
	cp key_esc
	jr z,showerrorwindow
;don't display errors in playlist mode and just skip to the next file silently
	ld a,(browserpanel.isinactive)
	or a
	jr z,showerrorwindow
	call setnextfileindexandwrap
	call drawui
	jp startplaying

showerrorwindow
;hl = error string, 0 if there is nothing to print
	ld (.errorstr),hl
	ld de,COLOR_ERROR_WINDOW
	call settextcolor
.errorstr=$+1
	ld hl,0
	ld a,l
	or h
	jp z,drawui; got no text to print!
	bit 7,h
	jr nz,errorcustomui
	ld b,1
.strlenloop
	ld a,(hl)
	inc hl
	inc b
	or a
	jr nz,.strlenloop
	ld c,3
	ld de,10*256+16
	call drawwindow
	ld de,10*256+18
	call settextpos
	ld hl,errorwindowheaderstr
	call printtext_hl
	ld de,12*256+18
	call settextpos
	ld hl,(.errorstr)
	call printtext_hl
	YIELDGETKEYLOOP
	jp drawui
errorcustomui
	res 7,h
	push hl
	pop ix
	call drawcustomui
	YIELDGETKEYLOOP
	jp drawui

drawplayerwindow
	nop
	ld a,(.pos)
	inc a
	ret z
	ld de,COLOR_PANEL
	call settextcolor
.pos=$+1
	ld de,0x0806
.size=$+1
	ld bc,0x4204
	jp drawwindow

getplaytimestring
;de = string buffer
	push de
	OS_GETTIMER
.starttime=$+1
	ld de,0
	sub hl,de
	pop de
	ld bc,-VSYNC_FREQ*60
	call .writefield ;minutes
	ld a,':'
	ld (de),a
	inc de
	ld bc,-VSYNC_FREQ
	call .writefield ;seconds
	xor a
	ld (de),a
	ret
.writefield
	ld a,255
	inc a
	add hl,bc
	jr c,$-2
	sbc hl,bc
	ld bc,0x2ff6 ;b='0'-1, c=-10
	inc b
	add a,c
	jr c,$-2
	ex de,hl
	ld (hl),b
	ex de,hl
	inc de
	add a,'0'+10
	ld (de),a
	inc de
	ret

drawplaytime
	ld a,(.pos)
	inc a
	ret z
	ld de,playtimestr
	call getplaytimestring
.pos=$+1
	ld de,0x0d43
	call settextpos
.color=$+1
	ld de,COLOR_CURSOR
	call settextcolor
	ld hl,playtimestr
	jp printtext_hl

drawplaytimeincremental
;out: a = number of ticks until the next draw
	ld a,(drawplaytime.pos)
	inc a
	ret z
	ld de,currentplaytimestr
	call getplaytimestring
	ld hl,playtimestr
	ld de,currentplaytimestr
	ld bc,0x0500
.diffsearchloop
	ld a,(de)
	cp (hl)
	jr nz,.difffound
	inc de
	inc hl
	inc c
	djnz .diffsearchloop
	ld a,VSYNC_FREQ/2
	ret
.difffound
	push hl
	ex de,hl
	call strcopy_hltode
	ld de,(drawplaytime.pos)
	ld a,e
	add a,c
	ld e,a
	call settextpos
	ld de,(drawplaytime.color)
	call settextcolor
	pop hl
	call printtext_hl
	ld a,VSYNC_FREQ/2
	ret

drawsongtitle
	ld a,(.pos)
	inc a
	ret z
	ld de,COLOR_PANEL_DIR
	call settextcolor
.pos=$+1
	ld de,0x0a08
	call settextpos
.straddr=$+1
	ld hl,0
	ld a,l
	or h
	jr z,.usefilename
	ld a,(hl)
	or a
	jp nz,printtext_hl
.usefilename
	ld ix,(currentpaneladdr)
	ld a,(ix+PANEL.currentfileindex)
	call getfiledataoffset
	ld a,ixl
	add PANEL.fileslist+FILE_DISPLAY_INFO_OFFSET
	ld e,a
	adc a,ixh
	sub e
	ld d,a
	add hl,de
	jp printtext_hl

drawplayerwindowtitle
	ld a,(.pos)
	inc a
	ret z
	ld de,COLOR_CURSOR
	call settextcolor
.pos=$+1
	ld de,0x0808
	call settextpos
devicemask=$+1
	ld bc,0
	ld a,b
	or c
	ld hl,(PLAYERNAMESTRADDR)
	jp z,printtext_hl
	ld hl,playingstr
	ld de,filinfo
	call strcopy_hltode
	ld hl,devicelist
	ld ixl,15
.loop	bit 0,c
	jr z,.skip
	bit 7,b
	jr z,.noseparator
	push hl
	ld hl,deviceseparatorstr
	call strcopy_hltode
	pop hl
.noseparator
	push hl
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	call strcopy_hltode
	pop hl
	set 7,b
.skip	inc hl
	inc hl
	sra bc
	dec ixl
	jr nz,.loop
	ld hl,playing1str
	call strcopy_hltode
	ld hl,filinfo
	jp printtext_hl

drawwindowline
;d = left char
;e = right char
;c = middle char
;b = middle char count
	ld hl,linebuffer
	ld (hl),d
	inc hl
	ld a,b
	ld (hl),c
	inc hl
	djnz $-2
	ld (hl),e
	add a,2
	ld b,a
	ld de,linebuffer
	jp printtext_de

drawwindow
;e = left coord
;d = top coord
;b = client area width
;c = client area height
;top line
	push de
	push bc
	call settextpos
	pop bc
	push bc
	ld de,0xc9bb
	ld c,0xcd
	call drawwindowline
	pop bc
	pop de
;client area
.drawloop
	inc d
	push de
	push bc
	call settextpos
	pop bc
	push bc
	ld de,0xbaba
	ld c,0x20
	call drawwindowline
	pop bc
	pop de
	dec c
	jr nz,.drawloop
;bottom line
	inc d
	push bc
	call settextpos
	pop bc
	ld de,0xc8bc
	ld c,0xcd
	jr drawwindowline

getfiledataoffset
;a = index
;out: hl = index * FILE_DATA_SIZE
	ld l,a
	ld h,0
getfiledataoffsethl
;hl = index
;out: hl = index * FILE_DATA_SIZE
	ld de,hl
	add hl,hl
	add hl,hl
	ex de,hl
	add hl,de
	ex de,hl
	add hl,hl
	add hl,de
	add hl,hl
	add hl,hl
	ret

getfileinfocolor
;c = file index
;hl = file data address
currentfileindex=$+1
	ld a,0
	cp c
	ld de,COLOR_CURSOR
	ret z
	ld a,(ix+FILE_ATTRIB_OFFSET-FILE_DISPLAY_INFO_OFFSET)
	or a
	ld de,COLOR_PANEL_FILE
	ret m
	cp FILE_ATTRIB_DRIVE
	ld de,COLOR_PANEL_DRIVE
	ret z
;FILE_ATTRIB_PARENT_DIR or FILE_ATTRIB_FOLDER
	ld de,COLOR_PANEL_DIR
	ret

printfilesinfos
;ix = struct PANEL
;e = left coord
;d = top coord
;b = line count
;c = first file index
browserwindowmoved=$+1
	ld a,0
	or a
	call nz,refreshbrowserpanel
	ld a,(ix+PANEL.currentfileindex)
	or (ix+PANEL.isinactive)
	ld (currentfileindex),a
	ld a,(ix+PANEL.filecount)
	ld (.currentfilecount),a
	push de
	ld a,c
	call getfiledataoffset
	ld de,ix
	add hl,de
	ld de,FILE_DISPLAY_INFO_OFFSET+PANEL.fileslist
	add hl,de
	pop de
.filesloop
	ld a,c
.currentfilecount=$+1
	cp 0
	ret nc
	push de
	push bc
	push hl
	call settextpos
	pop ix
	pop bc
	push bc
	push ix
	call getfileinfocolor
	call settextcolor
	pop de
	push de
	ld b,FILE_DISPLAY_INFO_SIZE
	call printtext_de ;zeros after the string look like spaces
	pop hl
	ld de,FILE_DATA_SIZE
	add hl,de
	pop bc
	pop de
	inc c
	inc d
	djnz .filesloop
	ret

getbrowserpanelparams
	ld ix,browserpanel
	ld de,256+1+FILES_WINDOW_X
	ret

drawbrowserfileslist
	call getbrowserpanelparams
	ld b,FILE_LINE_COUNT
	ld c,(ix+PANEL.firstfiletoshow)
	jp printfilesinfos

getplaylistpanelparams
	ld ix,playlistpanel
	ld de,256+FILE_DISPLAY_INFO_SIZE+3+FILES_WINDOW_X
	ret

drawplaylistfileslist
	call getplaylistpanelparams
	ld b,FILE_LINE_COUNT
	ld c,(ix+PANEL.firstfiletoshow)
	jp printfilesinfos

drawcurrentpanelfilelist
currentpaneladdr=$+2
	ld ix,0
currentpanelpos=$+1
	ld de,0
	ld b,FILE_LINE_COUNT
	ld c,(ix+PANEL.firstfiletoshow)
	jp printfilesinfos

drawbrowserwindow
	ld de,COLOR_PANEL
	call settextcolor
	ld de,FILES_WINDOW_X
	ld bc,FILE_DISPLAY_INFO_SIZE*256+FILE_LINE_COUNT
	call drawwindow
	ld de,COLOR_CURSOR
	call settextcolor
	ld de,FILES_WINDOW_X+2
	call settextpos
	ld hl,currentfolder
	call printtext_hl
	jp drawbrowserfileslist

drawplaylistwindow
	ld de,COLOR_PANEL
	call settextcolor
	ld de,FILES_WINDOW_X+FILE_DISPLAY_INFO_SIZE+2
	ld bc,FILE_DISPLAY_INFO_SIZE*256+FILE_LINE_COUNT
	call drawwindow
	ld de,COLOR_CURSOR
	call settextcolor
	ld de,FILES_WINDOW_X+FILE_DISPLAY_INFO_SIZE+4
	call settextpos
	ld hl,playliststr
	call printtext_hl
	jr drawplaylistfileslist

showplayerui
;the song goes on
	call leavebackdrop
redraw	ld e,7
	OS_CLS
drawui
backdropstate=$+1
	ld a,BACKDROP_OFF
	or a
	jr nz,drawbackdropui
	call drawbrowserwindow
	call drawplaylistwindow
	call drawdialog
	ld ix,hotkeybarui
	call drawcustomui
drawplayerifplaying
	ld a,(isplaying)
	or a
	ret z
	jp drawplayer

drawbackdropui
	cp BACKDROP_ARMED
	ret z
	call drawbackdrop
	jr drawplayerifplaying

takescreen
;if a starting gp.com has left the commander's screen, GP keeps it in a page of its own and arms the backdrop
	ifdef DIRECT_PRINTING ;the backdrop relies on the same kernel internals
	ld a,(COMMANDLINE_PICTURE)
	or a
	jp z,turnturboon
	ld a,(backdroppage)
	or a
	jr nz,.haspage
	OS_NEWPAGE
	or a
	jr nz,.nopage
	ld a,e
	ld (backdroppage),a
.haspage
	call turnturboon
	ld a,BACKDROP_ARMED
	ld (backdropstate),a
	YIELD ;the kernel changes the palette at the frame interrupt
	ld e,1
	OS_SETSCREEN
	call savebackdrop
	ld e,0
	OS_SETSCREEN
.done
	xor a
	ld (COMMANDLINE_PICTURE),a ;the starting gp.com waits for it
	ret
.nopage
	call turnturboon
	jr .done
	else
	jp turnturboon
	endif

returnscreen
	ld e,-1 ;the kernel gives the screen to the program that had it before GP
	OS_SETGFX
leavebackdrop
	xor a
	ld (backdropstate),a
	ld a,(backdroppage)
	or a
	ret z
	ld e,a
	xor a
	ld (backdroppage),a
	OS_DELPAGE
	ret

savebackdrop
;copies the picture from the second screen to the backdrop page and draws it
	ld a,(curpg8000)
	push af
	ld a,(curpgc000)
	push af
	ld a,(backdroppage)
	SETPGC000
	ld a,(user_scr1_high)
	SETPG8000
	ld hl,0x8000
	ld de,0xc000
	ld bc,BACKDROP_PAGE_SIZE
	ldir
	jr drawbackdroppage8000
drawbackdrop
	ld a,BACKDROP_SHOWN
	ld (backdropstate),a
	ld a,(curpg8000)
	push af
	ld a,(curpgc000)
	push af
backdroppage=$+1
	ld a,0 ;0 = none
	SETPG8000
drawbackdroppage8000
;0x8000 = page with the picture, the pages to restore at 0xc000 and 0x8000 are on the stack
	ld a,(user_scr0_high) ;text, read right before mapping, see textscreen.asm
	SETPGC000
	ld hl,0x8000+BACKDROP_ROWS_OFFSET
	call .copyhalves
	ld a,(user_scr0_low) ;colors
	SETPGC000
	ld hl,0x8000+BACKDROP_ROWS_OFFSET+BACKDROP_COLORS_OFFSET
	call .copyhalves
	pop af
	SETPGC000
	pop af
	SETPG8000
	ret
.copyhalves
	ld de,0xc000+BACKDROP_ROWS_OFFSET
	call .copyhalf
	ld bc,0x2000-BACKDROP_HALF_SCREEN_SIZE
	add hl,bc
	ld de,0xe000+BACKDROP_ROWS_OFFSET
.copyhalf
	ld bc,BACKDROP_HALF_SCREEN_SIZE
	ldir
	ret

drawplayer
	ld ix,(CUSTOMUIADDR)
	ld a,ixh
	or ixl
	ret z
	call drawcustomui
	jp playerredraw

drawcustomui
;ix = commands
.drawloop
	ld a,(ix)
	cp CUSTOM_UI_CMD_COUNT
	ret nc
	ld (.commandsizeoffset),a
	ld b,a
	add a,a
	add a,b
	ld (.commandtable),a
	push ix
	ld hl,.finalizecmd
	push hl
.commandtable=$+1
	jr $
	jp .drawwindow
	jp .printtext
	jp .setcolor
	jp .playerwindow
	jp .playerwindowtitle
	jp .playtime
	jp .playprogress
	jp .songtitle
	jp .separator
	jp .verticalline
.finalizecmd
	pop ix
.commandsizeoffset=$+1
	ld de,0
	ld hl,.commandsize
	add hl,de
	ld e,(hl)
	add ix,de
	jp .drawloop
.commandsize
	db CUSTOMUIDRAWWINDOW
	db CUSTOMUIPRINTTEXT
	db CUSTOMUISETCOLOR
	db CUSTOMUIPLAYERWINDOW
	db CUSTOMUIPLAYERWINDOWTITLE
	db CUSTOMUIPLAYTIME
	db CUSTOMUIPLAYPROGRESS
	db CUSTOMUISONGTITLE
	db CUSTOMUISEPARATOR
	db CUSTOMUIVERTICALLINE
.drawwindow
	ld e,(ix+CUSTOMUIDRAWWINDOW.topleftx)
	ld d,(ix+CUSTOMUIDRAWWINDOW.toplefty)
	ld b,(ix+CUSTOMUIDRAWWINDOW.clientwidth)
	ld c,(ix+CUSTOMUIDRAWWINDOW.clientheight)
	jp drawwindow
.printtext
	ld e,(ix+CUSTOMUIPRINTTEXT.posx)
	ld d,(ix+CUSTOMUIPRINTTEXT.posy)
	ld hl,1
	add hl,de
	ld hl,(ix+CUSTOMUIPRINTTEXT.straddr)
	jp c,printtext_hl
	push hl
	call settextpos
	pop hl
	jp printtext_hl
.setcolor
	ld e,(ix+CUSTOMUISETCOLOR.color)
	ld d,0
	jp settextcolor
.playerwindow
	ld l,(ix+CUSTOMUIPLAYERWINDOW.topleftx)
	ld h,(ix+CUSTOMUIPLAYERWINDOW.toplefty)
	ld (drawplayerwindow.pos),hl
	ld h,(ix+CUSTOMUIPLAYERWINDOW.clientwidth)
	ld l,(ix+CUSTOMUIPLAYERWINDOW.clientheight)
	ld (drawplayerwindow.size),hl
	jp drawplayerwindow
.playerwindowtitle
	ld l,(ix+CUSTOMUIPLAYERWINDOWTITLE.posx)
	ld h,(ix+CUSTOMUIPLAYERWINDOWTITLE.posy)
	ld (drawplayerwindowtitle.pos),hl
	jp drawplayerwindowtitle
.playtime
	ld l,(ix+CUSTOMUIPLAYTIME.posx)
	ld h,(ix+CUSTOMUIPLAYTIME.posy)
	ld (drawplaytime.pos),hl
	ld hl,(ix+CUSTOMUIPLAYTIME.color)
	ld (drawplaytime.color),hl
	ld a,1
	ld (playnokeypressed.playtimeupdatecounter),a
	ld a,(isplaying)
	or a
	ret z
	jp drawplaytime
.playprogress
	ld e,(ix+CUSTOMUIPLAYPROGRESS.posx)
	ld d,(ix+CUSTOMUIPLAYPROGRESS.posy)
	ld (drawprogress.pos),de
	ld hl,(ix+CUSTOMUIPLAYPROGRESS.counteraddr)
	ld (drawprogress.counteraddr),hl
	ld hl,(ix+CUSTOMUIPLAYPROGRESS.color)
	ld (drawprogress.color),hl
	ld a,1
	ld (playnokeypressed.progressupdatecounter),a
	inc e
	ret z
	ld a,(isplaying)
	or a
	jp nz,drawprogress
	ld a,e
	add a,27
	ld e,a
	call settextpos
	ld de,COLOR_PANEL_DIR
	call settextcolor
	ld hl,loadingstr
	jp printtext_hl
.songtitle
	ld l,(ix+CUSTOMUISONGTITLE.posx)
	ld h,(ix+CUSTOMUISONGTITLE.posy)
	ld (drawsongtitle.pos),hl
	ld hl,(ix+CUSTOMUISONGTITLE.straddr)
	ld (drawsongtitle.straddr),hl
	jp drawsongtitle
.separator
	ld l,(ix+CUSTOMUISEPARATOR.rightchar)
	ld h,(ix+CUSTOMUISEPARATOR.leftchar)
	ld e,(ix+CUSTOMUISEPARATOR.posx)
	ld d,(ix+CUSTOMUISEPARATOR.posy)
	ld b,(ix+CUSTOMUISEPARATOR.middlecharcount)
	ld c,(ix+CUSTOMUISEPARATOR.middlechar)
	push bc
	push hl
	call settextpos
	pop de
	pop bc
	jp drawwindowline
.verticalline
	ld e,(ix+CUSTOMUIVERTICALLINE.posx)
	ld d,(ix+CUSTOMUIVERTICALLINE.posy)
	ld b,(ix+CUSTOMUIVERTICALLINE.height)
	ld a,(ix+CUSTOMUIVERTICALLINE.linechar)
	ld (linebuffer),a
.linedrawloop
	push bc
	push de
	call settextpos
	ld de,linebuffer
	ld b,1
	call printtext_de
	pop de
	pop bc
	inc d
	djnz .linedrawloop
	ret

skipword_hl
	ld a,(hl)
	or a
	ret z
	cp ' '
	ret z
	inc hl
	jr skipword_hl

skipspaces_hl
	ld a,(hl)
	cp ' '
	ret nz
	inc hl
	jr skipspaces_hl

print_hl
	ld a,(hl)
	or a
	ret z
	push hl
	PRCHAR
	pop hl
	inc hl
	jp print_hl

	include "textscreen.asm"

strcopy_hltode
	ld a,(hl)
	ld (de),a
	or a
	ret z
	inc hl
	inc de
	jr strcopy_hltode

;c = character
;hl = poi to filename in string
;out: de = after last char or start
findlastchar
	ld d,h
	ld e,l ;de = after last char
findlastchar0
	ld a,(hl)
	inc hl
	or a
	ret z
	cp c
	jr nz,findlastchar0
	jr findlastchar

tolower
	cp 'A'
	ret c
	cp 'Z'+1
	ret nc
	add 32
	ret

pressanykeystr
	db "\r\nPress any key to continue...\r\n",0
mainfilename
	db "gp.com",0
defaultplaylistfilename
	db "gp/"
playlistfilename
	db "playlist.gpl",0
playerloaderrorstr
	db "Unable to load the player!",0
toomanyfilesstr
	db "Too many files in the folder!",0
chdirfailedstr
	db "Unable to change directory!",0
playliststr
	db "Playlist",0
playingstr
	db "Playing on ",0
playing1str
	db "...",0
deviceseparatorstr
	db " and ",0
emptystr
	db 0
loadingstr
	db "LOADING...",0
errorwindowheaderstr
	db "Error",0
drivedata
	db "E: - IDE Master p.1                   E:",0,0,0,0,0,0,0,0,0,0,0,FILE_ATTRIB_DRIVE
	db "F: - IDE Master p.2                   F:",0,0,0,0,0,0,0,0,0,0,0,FILE_ATTRIB_DRIVE
	db "M: - SD Z-controller                  M:",0,0,0,0,0,0,0,0,0,0,0,FILE_ATTRIB_DRIVE
	db "O: - USB ZX-NetUsb                    O:",0,0,0,0,0,0,0,0,0,0,0,FILE_ATTRIB_DRIVE
drivedataend

deviceay
	db "AY8910",0
deviceturbosound
	db "TurboSound",0
devicetfm
	db "TurboSound-FM",0
devicemoonsound
	db "MoonSound",0
devicebomgemoon
	db "BomgeMoon",0
devicegs
	db "GeneralSound",0
deviceneogs
	db "NeoGS",0
devicemidiuart
	db "MIDI UART",0
deviceopm
	db "YM2151",0
devicedualopm
	db "Dual-YM2151",0
deviceopna
	db "YM2608",0
devicelist
	dw deviceay
	dw deviceturbosound
	dw devicetfm
.moonsoundstraddr
	dw devicemoonsound
	dw devicegs
	dw deviceneogs
	dw devicemidiuart
	dw deviceopm
	dw devicedualopm
	dw deviceopna

	struct PLAYERINFO
offset ds 3
size ds 2
settings ds 2
	ends

getplayerinfo
;a = player id
;out: ix = player info
	ld ix,playerinfotable
	or a
	ret z
	ld de,PLAYERINFO
	add ix,de
	dec a
	jr nz,$-3
	ret

getplayerbit
;a = player id
;hl = player mask word address
;out: hl = address of the mask byte with the player bit, a = bit mask in that byte
	cp 8
	jr c,$+3
	inc l
	rlca
	rlca
	rlca
	or 0xc7 ;set (id&7),a opcode, bits 6 and 7 of the id*8 are forced to 1
	ld (.setbit),a
	xor a
.setbit=$+1
	set 0,a
	ret

getplayerpageaddr
;a = player id
;out: hl = player page variable address
	ld hl,playerpages
	add a,l
	ld l,a
	adc a,h
	sub l
	ld h,a
	ret

closeplayersfile
	ld a,(plrfilehandle)
	ld b,a
	OS_CLOSEHANDLE
	ret

loadplayerfromfile
;a = player id
;out: zf=1 if the player is loaded and initialized, zf=0 otherwise
	ld (.playerid),a
;allocate before seeking so that a failure leaves the file position matching plrfilepos
	OS_NEWPAGE
	or a
	ret nz
	ld a,e
	ld (.playerpage),a
	SETPG4000
	call setsharedpages
	ld a,(.playerid)
	call getplayerinfo
;seek only if the player doesn't immediately follow the previously read one
	ld hl,(ix+PLAYERINFO.offset)
	ld de,(plrfilepos)
	or a
	sbc hl,de
	jr nz,.seek
	ld a,(plrfilepos+2)
	cp (ix+PLAYERINFO.offset+2)
	jr z,.read
.seek	ld e,(ix+PLAYERINFO.offset+2)
	ld d,0
	ld hl,(ix+PLAYERINFO.offset)
	ld a,(plrfilehandle)
	ld b,a
	OS_SEEKHANDLE
	or a
	jr nz,.ioerror
	ld a,(.playerid)
	call getplayerinfo
.read	ld hl,(ix+PLAYERINFO.offset)
	ld de,(ix+PLAYERINFO.size)
	add hl,de
	ld (plrfilepos),hl
	ld a,(ix+PLAYERINFO.offset+2)
	adc a,0
	ld (plrfilepos+2),a
	ld hl,(ix+PLAYERINFO.size)
	ld de,0x4000
	ld a,(plrfilehandle)
	ld b,a
	OS_READHANDLE
	or a
	jr nz,.ioerror
	ld a,(.playerpage)
.playerinitproc=$+1
	call playerinit_print
	jr nz,.cleanup
.playerid=$+1
	ld a,0
	ld hl,loadedplayermask
	call getplayerbit
	or (hl)
	ld (hl),a
	ld a,(.playerid)
	call getplayerpageaddr
	ld a,(.playerpage)
	ld (hl),a
	xor a
	ret
.ioerror
;the file position is unknown, make the next load seek
	ld a,255
	ld (plrfilepos+2),a
.cleanup
.playerpage=$+1
	ld e,0
	OS_DELPAGE
	or 255 ;set zf=0
	ret

playerinit_noprint
;a = player page
;out: zf=1 if init is successful, hl = init message
	ld ix,gpsettings
	call playerinit
;some players leave their own page at 0xc000
	push af
	call setsharedpages
	pop af
	ret

unloadplayerbyid
;a = player id
;the player must not be playing music
	ld (.playerid),a
	ld hl,loadedplayermask
	call getplayerbit
	and (hl)
	ret z
	xor (hl)
	ld (hl),a
.playerid=$+1
	ld a,0
	call getplayerpageaddr
	ld a,(hl)
	ld (.playerpage),a
	SETPG4000
	call playerdeinit
.playerpage=$+1
	ld e,0
	OS_DELPAGE
	ret

setactiveplayer
;a = player id
;unloads all other players and loads this one if needed, does nothing if it is already the only loaded player
;out: zf=1 if the player is loaded and mapped at 0x4000, zf=0 otherwise
	ld hl,activeplayerid
	cp (hl)
	jr z,.mapplayer
	ld (.playerid),a
	ld (hl),255
	xor a
.unloadloop
	ld hl,.playerid
	cp (hl)
	push af
	call nz,unloadplayerbyid
	pop af
	inc a
	cp NUM_PLAYERS
	jr c,.unloadloop
	ld a,(.playerid)
	ld hl,loadedplayermask
	call getplayerbit
	and (hl)
	jr nz,.loaded
	ld a,(.playerid)
	call loadplayerfromfile
	ret nz
.loaded
.playerid=$+1
	ld a,0
	ld (activeplayerid),a
.mapplayer
	call getplayerpageaddr
	ld a,(hl)
	SETPG4000
	xor a
	ret

gpsettings GPSETTINGS drawprogresscallback,checkesccallback,drawcustomui,idlemusichook+0x4000,drawverticalbar,jumptopage4000
bomgemoonsettings dw 0
runplayersetup db 0

playerinfotable
	dw (plrpart1size+modstart)%65536 : db (plrpart1size+modstart)/65536 : dw modplrsize : dw gpsettings.usemoonmod
	dw mwmstart%65536 : db mwmstart/65536 : dw mwmplrsize : dw gpsettings.usemwm
mp3playerinfo
	dw mp3start%65536 : db mp3start/65536 : dw mp3plrsize : dw gpsettings.usemp3
	dw moonmidstart%65536 : db moonmidstart/65536 : dw moonmidsize : dw gpsettings.usemoonmid
	dw (plrpart1size+pt3start)%65536 : db (plrpart1size+pt3start)/65536 : dw pt3plrsize : dw gpsettings.usept3
	dw (plrpart1size+vgmstart)%65536 : db (plrpart1size+vgmstart)/65536 : dw vgmplrsize : dw gpsettings.usevgm
	dw (plrpart1size+plrpart2size+moonxmstart)%65536 : db (plrpart1size+plrpart2size+moonxmstart)/65536 : dw moonxmsize : dw gpsettings.usemoonxm
	dw (plrpart1size+plrpart2size+mdxstart)%65536 : db (plrpart1size+plrpart2size+mdxstart)/65536 : dw mdxplrsize : dw gpsettings.usemdx
	dw (plrpart1size+plrpart2size+plrpart3size+fmpstart)%65536 : db (plrpart1size+plrpart2size+plrpart3size+fmpstart)/65536 : dw fmpplrsize : dw gpsettings.usefmp
	assert $-playerinfotable == NUM_PLAYERS*PLAYERINFO
MP3_PLAYER_ID = (mp3playerinfo-playerinfotable)/PLAYERINFO
	assert NUM_PLAYERS < FILE_ATTRIB_INVALID_PLAYER_ID ;id 15 means unknown player

extensionmap
;3-byte lowercase file extensions with the id of the player that handles them, 0-terminated
;the startup loader gives each one to the first player in id order whose isfilesupported accepts it
	db "mod",FILE_ATTRIB_INVALID_PLAYER_ID
	db "s3m",FILE_ATTRIB_INVALID_PLAYER_ID
	db "mwm",FILE_ATTRIB_INVALID_PLAYER_ID
	db "mp3",FILE_ATTRIB_INVALID_PLAYER_ID
	db "ogg",FILE_ATTRIB_INVALID_PLAYER_ID
	db "aac",FILE_ATTRIB_INVALID_PLAYER_ID
	db "wav",FILE_ATTRIB_INVALID_PLAYER_ID
	db "mid",FILE_ATTRIB_INVALID_PLAYER_ID
	db "rcp",FILE_ATTRIB_INVALID_PLAYER_ID
	db "r36",FILE_ATTRIB_INVALID_PLAYER_ID
	db "sc5",FILE_ATTRIB_INVALID_PLAYER_ID
	db "pt3",FILE_ATTRIB_INVALID_PLAYER_ID
	db "pt2",FILE_ATTRIB_INVALID_PLAYER_ID
	db "stc",FILE_ATTRIB_INVALID_PLAYER_ID
	db "stp",FILE_ATTRIB_INVALID_PLAYER_ID
	db "asc",FILE_ATTRIB_INVALID_PLAYER_ID
	db "ts",0,FILE_ATTRIB_INVALID_PLAYER_ID
	db "vgm",FILE_ATTRIB_INVALID_PLAYER_ID
	db "vgz",FILE_ATTRIB_INVALID_PLAYER_ID
	db "xm",0,FILE_ATTRIB_INVALID_PLAYER_ID
	db "mdx",FILE_ATTRIB_INVALID_PLAYER_ID
	db "opi",FILE_ATTRIB_INVALID_PLAYER_ID
	db "ovi",FILE_ATTRIB_INVALID_PLAYER_ID
	db "ozi",FILE_ATTRIB_INVALID_PLAYER_ID
	db 0

getfileextension
;hl = file name
;out: cde = file extension
	ld c,'.'
	call findlastchar ;out: de = after last dot or start
	ex de,hl
	ld a,(hl)
	call tolower
	ld c,a
	inc hl
	ld a,(hl)
	call tolower
	ld d,a
	inc hl
	ld a,(hl)
	call tolower
	ld e,a
	ret

isfileplaylist
;cde = file extension
;out: zf=1 if playlist, zf=0 otherwise
	ld a,c
	cp 'g'
	ret nz
	ld a,d
	cp 'p'
	ret nz
	ld a,e
	cp 'l'
	ret

findplayerforextension
;cde = file extension
;out: zf=1 and a = player id if a player handles the extension, zf=0 otherwise
	ld hl,extensionmap
.loop
	ld a,(hl)
	or a
	jr z,.notfound
	inc hl
	cp c
	jr nz,.skip2
	ld a,(hl)
	inc hl
	cp d
	jr nz,.skip1
	ld a,(hl)
	inc hl
	cp e
	jr nz,.skip0
	ld a,(hl)
	cp FILE_ATTRIB_INVALID_PLAYER_ID
	jr z,.notfound ;no player handles it in this session
	cp a ;set zf=1
	ret
.skip2
	inc hl
.skip1
	inc hl
.skip0
	inc hl
	jr .loop
.notfound
	or 255 ;set zf=0
	ret

setsharedpages
	ld a,(gpsettings.sharedpages+1)
	SETPG8000
	ld a,(gpsettings.sharedpages)
	SETPGC000
	ret

restoreplayerpages
;maps the active player and the shared pages after the paged file list was used
	ld a,(activeplayerid)
	inc a
	jr z,setsharedpages
	dec a
	call getplayerpageaddr
	ld a,(hl)
	SETPG4000
	jr setsharedpages

getbrowserwindowstart
;a = window number
;out: de = its first file, cf=0
;keeps a, bc, hl
	ld d,a
	ld e,0
	srl d
	rr e
	srl d
	rr e
	ret

hasfilesafterwindow
;out: cf=1 if there are more files after the end of the panel, a = browserwindow
;keeps bc
	ld a,(browserwindow)
	call getbrowserwindowstart
	ld hl,(browserfilecount)
	sbc hl,de
	ld de,-(BROWSER_PANEL_FILE_COUNT+1)
	add hl,de
	ret

movebrowserwindowdown
;ix = current panel, its last file is selected
;out: cf=1 and a = index of the next file if the window was moved, cf=0 if there are no more files
;keeps bc
	ld a,ixl
	xor browserpanel%256
	ret nz
	call hasfilesafterwindow
	ret nc
	inc a
	call setbrowserwindow
	ld a,(ix+PANEL.firstfiletoshow)
	sub BROWSER_WINDOW_STEP
	ld (ix+PANEL.firstfiletoshow),a
	ld a,BROWSER_PANEL_FILE_COUNT-BROWSER_WINDOW_STEP
	scf
	ret

movebrowserwindowup
;ix = current panel, its first file is selected
;out: zf=0 and a = index of the same file if the window was moved, zf=1 if there are no more files
;keeps bc
	ld a,ixl
	xor browserpanel%256
	jr nz,.nofiles
	ld a,(browserwindow)
	or a
	ret z
	dec a
	call setbrowserwindow
	ld a,BROWSER_WINDOW_STEP
	ld (ix+PANEL.firstfiletoshow),a
	or a
	ret
.nofiles
	xor a
	ret

setbrowserwindow
;a = window number
;the panel is refilled before it is drawn, so this can be called while the player is still active
;keeps bc
	ld (browserwindow),a
	call getbrowserwindowstart
	ld hl,(browserfilecount)
	sbc hl,de
	ld de,-BROWSER_PANEL_FILE_COUNT
	add hl,de
	ld a,BROWSER_PANEL_FILE_COUNT
	jr c,.setcount
	add a,l
.setcount
	ld (browserpanel.filecount),a
	ld a,255
	ld (browserwindowmoved),a
	ret

showbrowserwindow
;a = window number
	call setbrowserwindow
refreshbrowserpanel
;keeps bc, de, ix
	push ix
	push de
	push bc
	call fillbrowserpanel
	call restoreplayerpages
	pop bc
	pop de
	pop ix
	ret

fillbrowserpanel
;copies the files of the current window from the list to the panel
	xor a
	ld (browserwindowmoved),a
	ld a,(browserwindow)
	call getbrowserwindowstart
	ex de,hl
	ld ix,browserpages-1
	ld de,-BROWSER_PAGE_FILE_COUNT
.findpageloop
	inc ix
	add hl,de
	jr c,.findpageloop
	sbc hl,de
	call getfiledataoffsethl
	set 6,h ;+0x4000
	ld de,browserpanel.fileslist
	ld a,(browserpanel.filecount)
	ld b,a
.pageloop
	push bc
	ld a,(ix)
	inc ix
	SETPG4000
	pop bc
.copyloop
	push bc
	ld bc,FILE_DATA_SIZE
	ldir
	pop bc
	dec b
	jr z,finishbrowserpanel
	ld a,l
	add a,4
	ld a,h
	adc a,0
	jp p,.copyloop
	ld hl,0x4000
	jr .pageloop

finishbrowserpanel
;remove '*' padding restoring SFN to original null-terminated string form
	ld a,(browserpanel.filecount)
	ld b,a
	ld hl,browserpanel.fileslist+FILE_NAME_OFFSET
.removepaddingnextfile
	ld de,hl
	push hl
.removepaddingloop
	ld a,(hl)
	inc hl
	cp '*'
	jr z,.removepaddingloop
	ld (de),a
	inc de
	or a
	jr nz,.removepaddingloop
	pop hl
	ld de,FILE_DATA_SIZE
	add hl,de
	djnz .removepaddingnextfile
;store player ids after sorting so that they don't affect the sort order
	ld ix,browserpanel
	ld de,FILE_NAME_OFFSET-FILE_ATTRIB_OFFSET
	jp setplayerids

newbrowserpage
;adds a page to the file list
;out: zf=1 and a = page if succeeded, zf=0 otherwise
	OS_NEWPAGE
	or a
	ret nz
	ld hl,browserpagecount
	ld c,(hl)
	inc (hl)
	inc hl
	ld b,a
	add hl,bc
	ld (hl),e
	xor a
	ld a,e
	ret

freelastbrowserpage
	ld hl,browserpagecount
	ld e,(hl)
	dec (hl)
	ld d,0
	add hl,de
	ld e,(hl)
	OS_DELPAGE
	ret

freebrowserpages
	ld a,(browserpagecount)
	or a
	ret z
	call freelastbrowserpage
	jr freebrowserpages

limitbrowserlist
;ends the list at its last full page
	ld a,(browserpagecount)
	ld b,a
	ld hl,0
	ld de,BROWSER_PAGE_FILE_COUNT
.pageloop
	add hl,de
	djnz .pageloop
	ld (browserfilecount),hl
	ld a,1
	ld (createfileslist.listcut),a
	ret

sortbrowserpage
;sorts the files at 0x8000 into a new page
;out: zf=1 if succeeded, zf=0 if there is no memory
	call newbrowserpage
	ret nz
	SETPG4000
.filecount=$+1
	ld bc,0
	ld iy,0x4000
	call sortfiles
	ld hl,0
	ld (.filecount),hl
	xor a
	ld (de),a ;end marker for the merge
	ret

sortfiles
;bc = number of files at 0x8000
;iy = output
;out: de = end of output
	ld a,12
	ld ix,fileextsortkeyoffsets
	ld hl,0x8000
	ld de,FILE_DATA_SIZE
	jp radixsort

	struct MERGESOURCE
key ds 12 ;in the order of significance
page ds 1 ;makes the comparison of two keys always end
recordaddr ds 2
padding ds 1
	ends
	assert MERGESOURCE == 16 ;addmergesource masks the low byte of the address

MERGE_SOURCES = 0xc000
MERGE_ORDER_END = MERGE_SOURCES+256 ;low address bytes of the sources sorted by key, the first one is at .order

mergebrowserpages
;merges sorted pages into new ones, one source and one output page are mapped at 0x4000 and 0x8000
	ld a,(browserpagecount)
	ld (.sourcecount),a
	call newbrowserpage
	jr z,.hasmemory
;no memory for the output, only the first page is left
.freepagesloop
	call freelastbrowserpage
	ld a,(browserpagecount)
	dec a
	jr nz,.freepagesloop
	jp limitbrowserlist
.hasmemory
	ld (.outputpage),a
	SETPG8000
	xor a
	ld (.ordercount),a
	ld hl,MERGE_ORDER_END
	ld (.order),hl
	ld hl,browserpages
	ld de,MERGE_SOURCES+MERGESOURCE.page
.sourcecount=$+1
	ld b,0
.addsourceloop
	push bc
	push de
	ld a,(hl)
	inc hl
	push hl
	ld (de),a
	SETPG4000
	inc e
	xor a
	ld (de),a
	inc e
	ld a,0x40
	ld (de),a
	ld hl,.ordercount
	inc (hl)
	ld hl,(.order)
	dec hl
	ld (.order),hl
	ld a,e
	and 0xf0
	ld (hl),a
	ld e,a
	ld hl,0x4000
	call .updateorder
	pop hl
	pop de
	ld a,e
	add a,MERGESOURCE
	ld e,a
	pop bc
	djnz .addsourceloop
;the list now consists of the output pages
.outputpage=$+1
	ld a,0
	ld (browserpages),a
	ld a,1
	ld (browserpagecount),a
	ld hl,0x8000
	ld (.outputaddr),hl
.mergeloop
	ld hl,(.order)
	ld a,(hl)
	add a,MERGESOURCE.page
	ld l,a
	ld a,(hl)
	SETPG4000
	inc l
	ld e,(hl)
	inc l
	ld d,(hl)
	push hl
	ex de,hl
.outputaddr=$+1
	ld de,0
;start a new output page if this one is full
	ld a,e
	add a,4
	ld a,d
	adc a,0
	cp 0xc0
	jr c,.copyfile
	push hl
	call newbrowserpage
	pop hl
	jr nz,.nomemory
	SETPG8000
	ld de,0x8000
.copyfile
	ld bc,FILE_DATA_SIZE
	ldir
	ld (.outputaddr),de
	ld a,(hl)
	ex de,hl
	pop hl
	or a
	jr z,.sourceended
	ld (hl),d
	dec l
	ld (hl),e
	ld a,l
	and 0xf0
	ex de,hl
	ld d,MERGE_SOURCES/256
	ld e,a
	call .updateorder
	jr .mergeloop
.sourceended
	call .freesource
	jr nz,.mergeloop
	ret
.nomemory
	pop hl
.freesourcesloop
	call .freesource
	jr nz,.freesourcesloop
	jp limitbrowserlist

.freesource
;frees the page of the first source and removes it from the order
;out: zf=1 if it was the last one
	ld hl,(.order)
	ld a,(hl)
	inc l
	ld (.order),hl
	add a,MERGESOURCE.page
	ld l,a
	ld h,MERGE_SOURCES/256
	ld e,(hl)
	OS_DELPAGE
	ld hl,.ordercount
	dec (hl)
	ret

.updateorder
;hl = current file of the first source, its page is mapped
;de = the source
;loads the key and moves the source to its place in the order
	ld bc,FILE_ATTRIB_OFFSET
	add hl,bc
	ldi
	ld bc,FILE_NAME_OFFSET+9-FILE_ATTRIB_OFFSET-1
	add hl,bc
	ldi
	ldi
	ldi
	ld bc,-12
	add hl,bc
	ld bc,8
	ldir
.order=$+1
	ld hl,0
.ordercount=$+1
	ld b,0
	jr .nextsource
.orderloop
	ld e,(hl)
	inc l
	ld c,(hl)
	push hl
	ld l,c
	ld d,h
.compareloop
	ld a,(de)
	cp (hl)
	jr nz,.compared
	inc e
	inc l
	jr .compareloop
.compared
	pop hl
	ret c
	ld a,e
	and 0xf0
	ld (hl),a
	dec l
	ld (hl),c
	inc l
.nextsource
	djnz .orderloop
	ret

SCANNING_WINDOW_X = FILES_WINDOW_X+9 ;inside the browser panel, some callers redraw only this panel
SCANNING_WINDOW_Y = 10
SCANNING_WINDOW_ITEM_COUNT = 200 ;items read before the window appears, 255 at most

scanningfolderstr db "Scanning folder...",0

scanningfolderui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,SCANNING_WINDOW_X,SCANNING_WINDOW_Y,20,3
	CUSTOMUIPRINTTEXT ,SCANNING_WINDOW_X+2,SCANNING_WINDOW_Y+2,scanningfolderstr
	CUSTOMUIDRAWEND

createfileslist
	ld a,SCANNING_WINDOW_ITEM_COUNT
	ld (itemsuntilscanningwindow),a
	call freebrowserpages
	ld de,emptystr
	OS_OPENDIR
	call setsharedpages
	ld ix,browserpanel
	call clearpanel ;out: a = 0
	ld (browserwindow),a
	ld (browserwindowmoved),a
	ld (.listcut),a
	ld bc,0
	ld hl,currentfolder+2
	cp (hl)
	ld hl,0x8000
	jr nz,.startloop
	ex de,hl
	ld hl,drivedata
	ld bc,drivedataend-drivedata
	ldir
	ex de,hl
	ld bc,(drivedataend-drivedata)/FILE_DATA_SIZE
.startloop
	ld (.filedataaddr),hl
	ld (browserfilecount),bc
	ld (browserfoldercount),bc
	ld (sortbrowserpage.filecount),bc
.skiptonextfile
	ld de,filinfo
	OS_READDIR
	or a
	jp nz,.sortfiles
	ld hl,itemsuntilscanningwindow
	dec (hl)
	ld ix,scanningfolderui
	call z,drawcustomui
;skip '.' folder
	ld hl,(filinfo+FILINFO_FNAME)
	ld a,l
	xor '.'
	or h
	jr z,.skiptonextfile
;skip the extension lookup for folders
	ld a,(filinfo+FILINFO_FATTRIB)
	and FATTRIB_DIR
	jr nz,.foundfileordir
	ld hl,filinfo+FILINFO_FNAME
	call getfileextension
	call isfileplaylist
	jr z,.foundfileordir
	call findplayerforextension
	jr nz,.skiptonextfile
;we've got either a playable file or a folder
.foundfileordir
	ld a,(browserfilecount+1)
	cp BROWSER_MAX_FILE_COUNT/256
	jp nc,.cutlist
;sort the files into a page if there is no space for another one
	ld hl,(.filedataaddr)
	ld de,-(0x8000+BROWSER_PAGE_FILE_COUNT*FILE_DATA_SIZE)
	add hl,de
	jr nc,.hasspace
	call sortbrowserpage
	jp nz,.cutlist
	ld hl,0x8000
	ld (.filedataaddr),hl
.hasspace
.filedataaddr=$+1
	ld de,0
	ld hl,FILE_NAME_OFFSET
	add hl,de
	ex de,hl
	ld hl,filinfo+FILINFO_FNAME
	ld bc,9*256+SFN_SIZE
.copysfnloop
	ld a,(hl)
	cp '.'
	jr z,.foundsfnext
	or a
	jr z,.sfntailloop
	call tolower
	ld (de),a
	inc hl
	inc de
	dec c
	dec b
	jr .copysfnloop
;this is a folder, pad it to SFN_SIZE with zeros
.sfntailloop
	ld (de),a
	inc de
	dec c
	jr nz,.sfntailloop
	jr .donesfncopy
;format SFN as 8.3 fixed-position array padding with '*' if necessary
;this is needed for sorting
.foundsfnext
	ld a,'*'
.sfntailloop1
	ld (de),a
	inc de
	djnz .sfntailloop1
	dec de
;copy dot, extension, zero terminator
	ld b,5
.sfntailloop2
	ld a,(hl)
	call tolower
	ld (de),a
	inc hl
	inc de
	djnz .sfntailloop2
.donesfncopy
;fill display name
	ld hl,FILE_DISPLAY_INFO_OFFSET-FILE_NAME_OFFSET-SFN_SIZE
	add hl,de
	ex de,hl
	ld hl,filinfo+FILINFO_LNAME
	ld a,(hl)
	or a
	jr nz,$+5
	ld hl,filinfo+FILINFO_FNAME
	ld bc,(FILE_DISPLAY_INFO_SIZE-1)*256+255
.copylfnloop
	ldi
	dec b
	jr z,.lfncopydone
	ld a,(hl)
	or a
	jr nz,.copylfnloop
.filltailloop
	ld (de),a
	inc de
	djnz .filltailloop
.lfncopydone
	xor a
	ld (de),a
;set atrribute data
	call getfileattrib
	ld hl,FILE_ATTRIB_OFFSET-FILE_DISPLAY_INFO_OFFSET-FILE_DISPLAY_INFO_SIZE+1
	add hl,de
	ld (hl),a
	ld de,FILE_DATA_SIZE-FILE_ATTRIB_OFFSET
	add hl,de
	ld (.filedataaddr),hl
	add a,a
	jr c,.countfile
	ld hl,(browserfoldercount)
	inc hl
	ld (browserfoldercount),hl
.countfile
	ld hl,(browserfilecount)
	inc hl
	ld (browserfilecount),hl
	ld hl,sortbrowserpage.filecount
	inc (hl)
	jp nz,.skiptonextfile
	inc hl
	inc (hl)
	jp .skiptonextfile
.cutlist
	ld a,1
	ld (.listcut),a
.sortfiles
	ld a,(browserpagecount)
	or a
	jr nz,.sortlastpage
	ld hl,(browserfilecount)
	ld de,-(BROWSER_PANEL_FILE_COUNT+1)
	add hl,de
	jr nc,.sorttopanel
.sortlastpage
	call sortbrowserpage
	jr z,.mergepages
	ld a,(browserpagecount)
	or a
	jr z,.nopages
	call limitbrowserlist ;without the files that didn't get a page
.mergepages
	ld a,(browserpagecount)
	dec a
	call nz,mergebrowserpages
	xor a
	call setbrowserwindow
	call fillbrowserpanel
	jr .done
.nopages
	ld hl,BROWSER_PANEL_FILE_COUNT
	ld (browserfilecount),hl
	ld a,l
	ld (.listcut),a
.sorttopanel
	ld bc,(browserfilecount)
	ld a,c
	ld (browserpanel.filecount),a
	or a
	jr z,.done
	ld iy,browserpanel.fileslist
	call sortfiles
	call finishbrowserpanel
.done
	call restoreplayerpages
.listcut=$+1
	ld a,0
	or a
	ret z
	call drawui
	ld hl,toomanyfilesstr
	jp showerrorwindow

setplayerids
;ix = panel
;de = offset from the file attribute to the file name
	ld (.nameoffset),de
	ld a,(ix+PANEL.filecount)
	or a
	ret z
	ld b,a
	push ix
	pop hl
	ld de,PANEL.fileslist+FILE_ATTRIB_OFFSET
	add hl,de
.setplayeridloop
	push bc
	push hl
	ld (.attribaddr),hl
	ld a,(hl)
	or a
	jp p,.nextfile
.nameoffset=$+1
	ld de,0
	add hl,de
	call getfileextension
	call isfileplaylist
	jr z,.nextfile
	call findplayerforextension
	jr z,$+4
	ld a,FILE_ATTRIB_INVALID_PLAYER_ID
	or 128
.attribaddr=$+1
	ld (0),a
.nextfile
	pop hl
	ld de,FILE_DATA_SIZE
	add hl,de
	pop bc
	djnz .setplayeridloop
	ret

getfileattrib
;out: a = attribute value
	ld a,(filinfo+FILINFO_FATTRIB)
	and FATTRIB_DIR
	ld a,FILE_ATTRIB_UNKNOWN_MUSIC
	ret z
	ld hl,(filinfo+FILINFO_FNAME)
	ld bc,'..'
	sub hl,bc
	ld a,FILE_ATTRIB_PARENT_DIR
	ret z
	ld a,FILE_ATTRIB_FOLDER
	ret

fileextsortkeyoffsets
	dw FILE_NAME_OFFSET+7, FILE_NAME_OFFSET+6, FILE_NAME_OFFSET+5
	dw FILE_NAME_OFFSET+4, FILE_NAME_OFFSET+3, FILE_NAME_OFFSET+2
	dw FILE_NAME_OFFSET+1, FILE_NAME_OFFSET+0
	dw FILE_NAME_OFFSET+11, FILE_NAME_OFFSET+10, FILE_NAME_OFFSET+9
	dw FILE_ATTRIB_OFFSET

playerinit      = PLAYERINITPROCADDR - 1
playerdeinit    = PLAYERDEINITPROCADDR - 1
musicload       = MUSICLOADPROCADDR - 1
musicunload     = MUSICUNLOADPROCADDR - 1
musicplay       = MUSICPLAYPROCADDR - 1
isfilesupported = ISFILESUPPORTEDPROCADDR - 1
playerredraw    = PLAYERREDRAWPROCADDR - 1

	include "../_sdk/file.asm"
	include "common/radixsort.asm"
	include "common/turbo.asm"
	include "midiuart.asm"

runoptionsode
	disp STARTUP_CODE_ADDR
runoptions
	OS_SETSYSDRV
	ld de,mainfilename
	OS_OPENHANDLE
	or a
	jp nz,changetocurrentfolder
	push bc
	push bc
	call unloadplayers
	call freebrowserpages
	call closeplayersfile
	call savedefaultplaylist
	ld a,(gpsettings.sharedpages+2)
	SETPG4000
	ld de,currentfolder
	OS_CHDIR
	ld de,mainbegin
	ld hl,mainsize
	pop bc
	OS_READHANDLE
	pop bc
	OS_CLOSEHANDLE
	ld a,1
	ld (runplayersetup),a
	ld sp,STACK_ADDR
	jp startplayer
	ent
runoptionsodesize=$-runoptionsode

tempmemorystart = $
startupcode
	disp STARTUP_CODE_ADDR
	include "startup.asm"
	ent
startupcodesize=$-startupcode
loadercode
	disp STARTUP_LOADER_ADDR
	include "startuploader.asm"
	ent
loadercodesize=$-loadercode
mainend
mainsize=mainend-mainbegin

;	display "gpsys = ",/d,startupcodesize," bytes"
	savebin "gp.com",mainbegin,mainsize

	org tempmemorystart
playerpages
	ds NUM_PLAYERS
activeplayerid ds 1
	align 2 ;for masks
loadedplayermask ds 2
plrfilepos ds 3
plrfilehandle ds 1
settingsbuffer ds settingsbuffersize
filinfo
	ds FILINFO_sz
currentfolder
	ds MAXPATH_sz
fullpathbuffer
linebuffer ;for printing repeated characters
	ds MAXPATH_sz

	struct PANEL
filecount ds 1
currentfileindex ds 1
firstfiletoshow ds 1
isinactive ds 1
fileslist ds FILE_DATA_SIZE
	ends

browserpanel PANEL
	ds FILE_DATA_SIZE*(BROWSER_PANEL_FILE_COUNT-1)
inifilebuffer equ browserpanel

;the sorted list of all files in the folder if they don't fit in browserpanel
browserfilecount ds 2
browserfoldercount ds 2 ;drives and folders
browserwindow ds 1 ;the panel starts at the file browserwindow*BROWSER_WINDOW_STEP
itemsuntilscanningwindow ds 1
browserpagecount ds 1 ;0 if the panel holds all files
browserpages ds BROWSER_MAX_PAGES+1 ;BROWSER_PAGE_FILE_COUNT files per page, +1 for the first page of the merge
	assert browserpages == browserpagecount+1 ;newbrowserpage and freelastbrowserpage

playlistdatastart=$
playlistpanelversion ds 2
playlistpanel PANEL
	assert playlistpanel%256 != browserpanel%256 ;the panels are told apart by ixl
	ds FILE_DATA_SIZE*(PLAYLIST_FILE_COUNT-1)
playlistdatasize=$-playlistdatastart

musicprogress ds 1
playtimestr ds 6
currentplaytimestr ds 6

	assert $ <= 0x3e00 ;reserve 512 bytes for stack
	assert startplayer <= SYSTEM_MEMORY_END

	org 0
mwmstart
	incbin "mwm.bin"
mwmplrsize=$-mwmstart
mp3start
	incbin "mp3.bin"
mp3plrsize=$-mp3start
moonmidstart
	incbin "moonmid.bin"
moonmidsize=$-moonmidstart
plrpart1size=$
	savebin "gp1.plr",0,plrpart1size

	org 0
pt3start
	incbin "pt3.bin"
pt3plrsize=$-pt3start
vgmstart
	incbin "vgm.bin"
vgmplrsize=$-vgmstart
modstart
	incbin "moonmod.bin"
modplrsize=$-modstart
plrpart2size=$

	savebin "gp2.plr",0,plrpart2size

	org 0
moonxmstart
	incbin "moonxm.bin"
moonxmsize=$-moonxmstart
mdxstart
	incbin "mdx.bin"
mdxplrsize=$-mdxstart
plrpart3size=$

	savebin "gp3.plr",0,plrpart3size

	org 0
fmpstart
	incbin "fmp.bin"
fmpplrsize=$-fmpstart
plrpart4size=$

	savebin "gp4.plr",0,plrpart4size

plrfilesize=plrpart1size+plrpart2size+plrpart3size+plrpart4size
