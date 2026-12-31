; One-time initialization code, not retained after startup is complete.

	include "common/opl4.asm"
	include "common/opn.asm"
	include "common/opm.asm"
	include "common/opna.asm"
	include "common/muldiv.asm"

startup
;copy the loader while its image in gp.com is intact, temp variables overwrite it later
;0xc000 holds the shared page here, both at OS start and after onhotkeyO before a restart
	ld hl,loadercode
	ld de,STARTUP_LOADER_ADDR
	ld bc,loadercodesize
	ldir
	OS_GETMAINPAGES ;out: d,e,h,l=pages in 0000,4000,8000,c000, c=flags, b=id
	ld (gpsettings.sharedpages),hl
	ld a,e
	ld (gpsettings.sharedpages+2),a
	ld d,b
	push de
	call cuttrailingspaces
	call cutautoexecswitch
	call savescreenandhide
	pop de
	call quitifanotherinstanceisrunning
	call setsharedpages ;quitifanotherinstanceisrunning leaves another app's page at 0xc000, where the loader runs
	call hidefromparent
	call turnturboon
	ld e,7
	OS_CLS
	ld de,COLOR_DEFAULT
	OS_SETCOLOR
	ifdef DIRECT_PRINTING
;printtext_de restores the page from curpgc000, other kernels may keep the page numbers at other addresses
;the error can't be shown before turnturboon, an app without a screen has no focus: no text, no keys
	OS_GETMAINPAGES
	ld a,(curpgc000)
	xor l
	ld l,a
	ld a,(curpg8000)
	xor h
	or l
	ld l,a
	ld a,(curpg4000)
	xor e
	or l
	ld hl,kernelmismatchstr
	ret nz
	endif
	ld de,currentfolder
	OS_GETPATH
	ld hl,(currentfolder+2)
	ld a,l
	xor '/'
	or h
	jr nz,$+5
	ld (currentfolder+2),a
	OS_SETSYSDRV
	call loadandparsesettings
	call checkinifile
	call checkneogsdma
	call runsetup
	call copysettings
	call detectcpuspeed
	call setupmidiuart
	call detectmoonsound
	call detecttfm
	call detectopm
	call detectopna
	jp loadplayers

runsetup
	ld a,(runplayersetup)
	or a
	ret z
;player setup
	ld hl,(gpsettings.mididevice)
	ld de,midioptions
	ld b,midioptioncount
	ld a,(hl)
	and 15
	call updateradiobuttons
	ld hl,(gpsettings.moddevice)
	ld de,modoptions
	ld b,modoptioncount
	ld a,(hl)
	and 15
	call updateradiobuttons
	ld hl,(bomgemoonsettings)
	ld de,bomgemoonoption
	ld a,(hl)
	and 1
	call updatecheckbox
	ld hl,(gpsettings.slowtfm)
	ld de,slowtfmoption
	ld a,(hl)
	and 1
	call updatecheckbox
	ld hl,(gpsettings.slowmidiuart)
	ld de,slowmidiuartoption
	ld a,(hl)
	and 1
	call updatecheckbox
	ld hl,(gpsettings.enablevisualizers)
	ld de,enablevisualizersoption
	ld a,(hl)
	and 1
	call updatecheckbox
	ld hl,(gpsettings.neogsdma)
	ld a,(hl)
	call setneogsdma
	call readautoexec
	call redrawplayersetupui
	ld hl,playersetupmsgtable
	ld (currentmsgtable),hl
	call playloop
	ld de,COLOR_DEFAULT
	OS_SETCOLOR
	ld e,7
	OS_CLS
	ret

checkinifile
	ld hl,(inifileversionsettings)
	ld a,l
	or h
	jr z,.isoutdated
	ld a,(hl)
	cp '6'
	ret z
.isoutdated
	ld hl,builtininifile
	ld de,inifilebuffer
	ld bc,builtininifilesize
	ld (inifilesize),bc
	ldir
	xor a
	ld (de),a
	call parsesettings
	ld a,1
	ld (runplayersetup),a
	ld a,'X'
	ld (residentplayeroptionstr+3),a
	ret

checkneogsdma
;The value is the type of the computer where the user has confirmed DMA. On another type it is off until confirmed again,
;because DMA may damage some boards. Software can't tell the boards of the same type apart
	OS_GETCONFIG
	ld a,l
	add a,'0'
	ld (computertype),a
	ld c,a
	ld hl,(gpsettings.neogsdma)
	ld a,h
	or l
	ret z
	ld a,(hl)
	cp c
	ret z
	ld (hl),NEOGSDMA_OFF
	ret

playersetupmsgtable
	db (playersetupmsghandlers_end-playersetupmsghandlers_start)/3
playersetupmsghandlers_start
	db 0             : dw setupidle
	db key_redraw    : dw redrawplayersetupui
	db key_esc       : dw exitplayersetup
	db key_up        : dw goprevoption
	db key_down      : dw gonextoption
	db key_enter     : dw setoption
	db ' '	         : dw setoption
	db key_tab       : dw gonextfast
playersetupmsghandlers_end

dmawarningmsgtable
	db (dmawarningmsghandlers_end-dmawarningmsghandlers_start)/3
dmawarningmsghandlers_start
	db 0             : dw setupidle
	db key_redraw    : dw drawdmadialog
	db 'y'           : dw confirmdmawarning
	db 'n'           : dw closedmadialog
	db key_esc       : dw closedmadialog
dmawarningmsghandlers_end

dmaatm2msgtable
	db (dmaatm2msghandlers_end-dmaatm2msghandlers_start)/3
dmaatm2msghandlers_start
	db 0             : dw setupidle
	db key_redraw    : dw drawdmadialog
	db 'f'           : dw enableneogsdma
	db 'n'           : dw closedmadialog
	db key_esc       : dw closedmadialog
dmaatm2msghandlers_end

setupidle
	YIELD
	ret

playersetupoptions
midioptions
	dw midioption1str : dw midioptionhandler : dw defaultdevicedescstr
	dw midioption2str : dw midioptionhandler : dw moonsounddescstr
	dw midioption3str : dw midioptionhandler : dw midioption3descstr
	dw midioption4str : dw midioptionhandler : dw midioption4descstr
	dw midioption5str : dw midioptionhandler : dw midioption5descstr
	dw midioption6str : dw midioptionhandler : dw midioption6descstr
midioptioncount=($-midioptions)/6
modoptions
	dw modoption1str : dw modoptionhandler : dw defaultdevicedescstr
	dw modoption2str : dw modoptionhandler : dw moonsounddescstr
	dw modoption3str : dw modoptionhandler : dw modoption3descstr
modoptioncount=($-modoptions)/6
bomgemoonoption
	dw bomgemoonoptionstr : dw bomgemoonhandler : dw bomgemoonoptiondescstr
slowtfmoption
	dw slowtfmoptionstr : dw slowtfmhandler : dw slowtfmoptiondescstr
slowmidiuartoption
	dw slowmidiuartoptionstr : dw slowmidiuarthandler : dw slowmidiuartoptiondescstr
neogsdmaoption
	dw neogsdmaoptionstr : dw neogsdmahandler : dw neogsdmaoptiondescstr
enablevisualizersoption
	dw enablevisualizersoptionstr : dw enablevisualizershandler : dw enablevisualizersoptiondescstr
residentplayeroption
	dw residentplayeroptionstr : dw residentplayerhandler : dw residentplayeroptiondescstr
playersetupoptioncount=($-playersetupoptions)/6

MIDI_DEVICE_WINDOW_X = 4
MIDI_DEVICE_WINDOW_Y = 3
MOD_DEVICE_WINDOW_X = 46
MOD_DEVICE_WINDOW_Y = 4
MISC_OPTION_WINDOW_X = 20
MISC_OPTION_WINDOW_Y = 13

playersetupui
	CUSTOMUISETCOLOR ,COLOR_DEFAULT
	CUSTOMUIPRINTTEXT ,30,0,settingsheaderstr
	CUSTOMUIPRINTTEXT ,15,24,setuphotkeysstr
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,MIDI_DEVICE_WINDOW_X,MIDI_DEVICE_WINDOW_Y,30,6
	CUSTOMUIPRINTTEXT ,MIDI_DEVICE_WINDOW_X+2,MIDI_DEVICE_WINDOW_Y,mididevicestr
	CUSTOMUIDRAWWINDOW ,MOD_DEVICE_WINDOW_X,MOD_DEVICE_WINDOW_Y,24,3
	CUSTOMUIPRINTTEXT ,MOD_DEVICE_WINDOW_X+2,MOD_DEVICE_WINDOW_Y,moddevicestr
	CUSTOMUIDRAWWINDOW ,MOD_DEVICE_WINDOW_X,MOD_DEVICE_WINDOW_Y,24,3
	CUSTOMUIPRINTTEXT ,MOD_DEVICE_WINDOW_X+2,MOD_DEVICE_WINDOW_Y,moddevicestr
	CUSTOMUIDRAWWINDOW ,MISC_OPTION_WINDOW_X,MISC_OPTION_WINDOW_Y,34,6
	CUSTOMUIPRINTTEXT ,MISC_OPTION_WINDOW_X+2,MISC_OPTION_WINDOW_Y,miscoptionstr
	CUSTOMUIDRAWEND

DMA_WINDOW_X = 5
DMA_WINDOW_Y = 5

dmawarningui
	CUSTOMUISETCOLOR ,COLOR_ERROR_WINDOW
	CUSTOMUIDRAWWINDOW ,DMA_WINDOW_X,DMA_WINDOW_Y,67,11
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y,dmawarningheaderstr
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+2,dmawarning1str
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+4,dmawarning2str
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+5,dmawarning3str
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+6,dmawarning4str
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+7,dmawarning5str
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+9,dmawarning6str
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+10,dmawarning7str
	CUSTOMUIDRAWEND

dmaatm2ui
	CUSTOMUISETCOLOR ,COLOR_ERROR_WINDOW
	CUSTOMUIDRAWWINDOW ,DMA_WINDOW_X,DMA_WINDOW_Y,67,8
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y,dmawarningheaderstr
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+2,dmaatm21str
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+3,dmaatm22str
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+4,dmaatm23str
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+6,dmaatm24str
	CUSTOMUIPRINTTEXT ,DMA_WINDOW_X+2,DMA_WINDOW_Y+7,dmaatm25str
	CUSTOMUIDRAWEND

dmawarningheaderstr db "NeoGS DMA",0
dmawarning1str db "DMA быстрее передаёт данные в NeoGS, но подходит не всем платам.",0
dmawarning2str db "ATM 8.1 и ZX Evolution работают правильно. На ATM 7.x и более",0
dmawarning3str db "ранних с переходником от Zorel во время DMA плата и NeoGS",0
dmawarning4str db "одновременно управляют некоторыми сигналами шины. Выходы двух",0
dmawarning5str db "микросхем замыкаются друг на друга, и железо МОЖЕТ СГОРЕТЬ.",0
dmawarning6str db "DMA may DAMAGE ATM 7.x and older with an adapter from Zorel!",0
dmawarning7str db "Enable it? (Y/N)",0
dmaatm21str db "Это ATM2. Программа не может определить, исправлена ли плата.",0
dmaatm22str db "Нажмите F, только если это ATM 8.1 или если конфликт сигналов",0
dmaatm23str db "шины на вашей плате уже устранён доработкой.",0
dmaatm24str db "Is this an ATM 8.1, or is the bus conflict of your board FIXED?",0
dmaatm25str db "(F=Fixed / N=No)",0

midioption1str db MIDI_DEVICE_WINDOW_Y+1,MIDI_DEVICE_WINDOW_X+1,"[X] Auto Select Device        ",0
midioption2str db MIDI_DEVICE_WINDOW_Y+2,MIDI_DEVICE_WINDOW_X+1,"[ ] MoonSound (OPL4)          ",0
midioption3str db MIDI_DEVICE_WINDOW_Y+3,MIDI_DEVICE_WINDOW_X+1,"[ ] NeoGS (VS10x3 Synth)      ",0
midioption4str db MIDI_DEVICE_WINDOW_Y+4,MIDI_DEVICE_WINDOW_X+1,"[ ] UART AY1 (Multisound Old) ",0
midioption5str db MIDI_DEVICE_WINDOW_Y+5,MIDI_DEVICE_WINDOW_X+1,"[ ] UART AY2 (Multisound New) ",0
midioption6str db MIDI_DEVICE_WINDOW_Y+6,MIDI_DEVICE_WINDOW_X+1,"[ ] UART YM2608               ",0
modoption1str db MOD_DEVICE_WINDOW_Y+1,MOD_DEVICE_WINDOW_X+1,"[X] Auto Select Device  ",0
modoption2str db MOD_DEVICE_WINDOW_Y+2,MOD_DEVICE_WINDOW_X+1,"[ ] MoonSound (OPL4)    ",0
modoption3str db MOD_DEVICE_WINDOW_Y+3,MOD_DEVICE_WINDOW_X+1,"[ ] GeneralSound        ",0
bomgemoonoptionstr    db MISC_OPTION_WINDOW_Y+1,MISC_OPTION_WINDOW_X+1,"[ ] OPL3-only Device (BomgeMoon)  ",0
slowtfmoptionstr      db MISC_OPTION_WINDOW_Y+2,MISC_OPTION_WINDOW_X+1,"[ ] Slow TurboSound-FM            ",0
slowmidiuartoptionstr db MISC_OPTION_WINDOW_Y+3,MISC_OPTION_WINDOW_X+1,"[ ] MIDI UART at 3.5Mhz CPU       ",0
neogsdmaoptionstr     db MISC_OPTION_WINDOW_Y+4,MISC_OPTION_WINDOW_X+1,"[ ] NeoGS DMA                     ",0
enablevisualizersoptionstr db MISC_OPTION_WINDOW_Y+5,MISC_OPTION_WINDOW_X+1,"[ ] Enable Visualizers            ",0
residentplayeroptionstr db MISC_OPTION_WINDOW_Y+6,MISC_OPTION_WINDOW_X+1,"[ ] Resident player               ",0

	ifdef DIRECT_PRINTING
kernelmismatchstr db "GP was built for a different NedoOS kernel!",0
	endif
autoexecswitchstr db "--autoexec",0
autoexecfilename db "autoexec.bat",0
batcommentstr db "rem ",0
playercommandstr db "gp",0
settingsheaderstr db "GP v0.9.0 Settings",0
setuphotkeysstr db "ESC=Save&Continue  Space=Select  Up/Down=Nagivate",0
mididevicestr db "MIDI Device...",0
moddevicestr db "MOD Device...",0
miscoptionstr db "Misc...",0

moonsounddescstr db "Проигрывать через MoonSound.",0
defaultdevicedescstr db "Разрешает плееру использовать любое доступное устройство.",0
midioption3descstr db "Используйте если у вас обновлённая версия NeoGS c декодером VLSI VS10x3.",0
midioption4descstr db "Используйте если у вас MultiSound с прошивкой первой версии.",0
midioption5descstr db "Используйте если у вас MultiSound с последней ревизией прошивки.",0
midioption6descstr db "MIDI UART подключен через IOA YM2608.",0
modoption3descstr db "Проигрывать через прошивку GeneralSound/NeoGS.",0
bomgemoonoptiondescstr db "Включите, если у вас нет MoonSound, но есть карта с OPL3 чипом.",0
slowtfmoptiondescstr db "Включите, если ваш TurboSound-FM работает плохо или не работает.",0
slowmidiuartoptiondescstr db "Включите, если MIDI в MultiSound не работает или слышны обрывки нот.",0
enablevisualizersoptiondescstr db "Разрешает плееру показывать визуализацию во время проигрывания.",0
neogsdmaoptiondescstr db "Быстрая передача в NeoGS. ОПАСНО для ATM 7.x и ранее с переходником от Zorel!",0
residentplayeroptiondescstr db "Запуск плеера при старте системы, интерфейс плеера интегрирован в nv.com.",0

activeoption db 0
computertype db 0 ;COMPUTER_* + '0'
inifileversionsettings dw 0
inifilesize dw 0
autoexecend dw 0 ;end of the text in autoexecbuffer

exitplayersetup
	pop hl
	ld de,settingsfilename
	call openstream_file
	or a
	jr z,.openedfile
	ld de,settingsfilename
	OS_CREATEHANDLE
	or a
	ret nz
	ld a,b
	ld (filehandle),a
.openedfile
	ld a,(filehandle)
	ld b,a
	ld de,inifilebuffer
	ld hl,(inifilesize)
	OS_WRITEHANDLE
	call closestream_file
	jp updateautoexec

readautoexec
;ticks the option if autoexec.bat starts the player
	ld de,autoexecfilename
	call openstream_file
	ld hl,0
	or a
	jr nz,.nofile
	ld de,autoexecbuffer
	ld hl,AUTOEXEC_BUFFER_SIZE-1
	call readstream_file
	push hl
	call closestream_file
	pop hl
.nofile
	ld de,autoexecbuffer
	add hl,de
	ld (autoexecend),hl
	ld (hl),0
	call findautoexecline
	ld a,'X'
	jr z,.setoption
	call isautoexectoolong
	ret nc
	ld a,' '
.setoption
	ld (residentplayeroptionstr+3),a
	ld (updateautoexec.oldoption),a
	ret

isautoexectoolong
;out: cf=1 if the file fills the buffer: it may be longer, so it can't be written back
	ld hl,(autoexecend)
	ld de,-(autoexecbuffer+AUTOEXEC_BUFFER_SIZE-1)
	add hl,de
	ret

updateautoexec
;adds the line that starts the player or removes all such lines if the option was changed
	ld a,(residentplayeroptionstr+3)
.oldoption=$+1
	cp ' '
	ret z
.removeloop
	call findautoexecline
	jr nz,.write
	ld de,hl
.findlineend
	ld a,(hl)
	inc hl
	cp ' '
	jr nc,.findlineend
	or a
	jr nz,$+3
	dec hl ;the last line has no line end
	cp "\r"
	jr nz,.remove
	ld a,(hl)
	cp "\n"
	jr nz,$+3
	inc hl
.remove
	push hl
	ld bc,hl
	ld hl,(autoexecend)
	sub hl,bc
	ld bc,hl
	inc bc ;the terminator
	pop hl
	ldir
	dec de
	ld (autoexecend),de
	jr .removeloop
.write
	ld de,autoexecfilename
	OS_CREATEHANDLE
	or a
	ret nz
	ld a,b
	ld (filehandle),a
	ld de,autoexecbuffer
	ld a,(residentplayeroptionstr+3)
	cp 'X'
	jr nz,$+5
	ld de,autoexecline
	ld hl,(autoexecend)
	sub hl,de
	ld a,(filehandle)
	ld b,a
	OS_WRITEHANDLE
	jp closestream_file

findautoexecline
;out: zf=1 and hl = line if autoexecbuffer has a line with "gp" and "--autoexec" behind it that isn't a comment
	ld hl,autoexecbuffer
.lineloop
	ld (.line),hl
	call skipspaces_hl
	ld de,batcommentstr
	call startswith_hl
	jr z,.skipline
	ld de,playercommandstr
	call findinline_hl
	jr nz,.skipline
	ld de,autoexecswitchstr
	call findinline_hl
	jr z,.found
.skipline
	ld a,(hl)
	inc hl
	cp ' '
	jr nc,.skipline
	or a
	jr nz,.lineloop
	inc a
	ret
.found
.line=$+1
	ld hl,0
	ret

findinline_hl
;hl = text, de = lower case string to find
;out: zf=1 and hl behind the string if found, zf=0 and hl at the end of the line if not
	push de
	call startswith_hl
	pop de
	ret z
	ld a,(hl)
	cp ' '
	ret c
	inc hl
	jr findinline_hl

startswith_hl
;hl = text, de = lower case string
;out: zf=1 and hl behind the string if the text starts with it, zf=0 and hl unchanged if not
	push hl
.loop
	ld a,(de)
	or a
	jr z,.found
	ld a,(hl)
	call tolower
	ex de,hl
	cp (hl)
	ex de,hl
	inc hl
	inc de
	jr z,.loop
	pop hl
	ret
.found
	pop de
	ret

updatecheckbox
;hl = ini address
;de = option struct
;a = 0-1 value
	dec a
	ld c,a
	ld b,1
	ld a,'X'
	ld (updateoptionmarks.selectionsymbol),a
	ld a,'1'
	jr updateoptionmarks

updateradiobuttons
;hl = ini address
;de = option structs
;b = option count
;a = active option
	ld c,a
	ld a,254
	ld (updateoptionmarks.selectionsymbol),a
	ld a,'0'
updateoptionmarks
;hl = ini address
;de = option structs
;b = option count
;c = active option
;a = ini digit of the first option
;.selectionsymbol = mark of the active option
	ld (.basedigit),a
	ld a,h
	or l
	ret z
	ld a,c
.basedigit=$+1
	add a,'0'
	ld (hl),a
	ex de,hl
	inc c
.loop	ld e,(hl)
	inc hl
	ld d,(hl)
	inc de
	inc de
	inc de
	dec c
.selectionsymbol=$+1
	ld a,254
	jr z,$+4
	ld a,' '
	ld (de),a
	ld de,5
	add hl,de
	djnz .loop
	ret

midioptionhandler
	ld hl,(gpsettings.mididevice)
	ld de,midioptions
	ld b,midioptioncount
	ld a,(activeoption)
	sub (midioptions - playersetupoptions)/6
	call updateradiobuttons
	jp drawsetupoptions

modoptionhandler
	ld hl,(gpsettings.moddevice)
	ld de,modoptions
	ld b,modoptioncount
	ld a,(activeoption)
	sub (modoptions - playersetupoptions)/6
	call updateradiobuttons
	jp drawsetupoptions

bomgemoonhandler
	ld hl,(bomgemoonsettings)
	ld de,bomgemoonoption
	ld a,(hl)
	cpl
	and 1
	call updatecheckbox
	jp drawsetupoptions

slowtfmhandler
	ld hl,(gpsettings.slowtfm)
	ld de,slowtfmoption
	ld a,(hl)
	cpl
	and 1
	call updatecheckbox
	jp drawsetupoptions

slowmidiuarthandler
	ld hl,(gpsettings.slowmidiuart)
	ld de,slowmidiuartoption
	ld a,(hl)
	cpl
	and 1
	call updatecheckbox
	jp drawsetupoptions

enablevisualizershandler
	ld hl,(gpsettings.enablevisualizers)
	ld de,enablevisualizersoption
	ld a,(hl)
	cpl
	and 1
	call updatecheckbox
	jp drawsetupoptions

neogsdmahandler
;switching DMA on needs a confirmation, on ATM2 a second one
	ld hl,(gpsettings.neogsdma)
	ld a,h
	or l
	ret z
	ld a,(hl)
	cp NEOGSDMA_OFF
	jr nz,disableneogsdma
	ld hl,dmawarningui
	ld de,dmawarningmsgtable
opendmadialog
	ld (drawdmadialog.uiaddr),hl
	ld (currentmsgtable),de
drawdmadialog
	call redrawplayersetupui
.uiaddr=$+2
	ld ix,0
	jp drawcustomui

confirmdmawarning
	ld a,(computertype)
	cp COMPUTER_ATM2+'0'
	jr nz,enableneogsdma
	ld hl,dmaatm2ui
	ld de,dmaatm2msgtable
	jr opendmadialog

enableneogsdma
	ld a,(computertype)
	jr changeneogsdma
disableneogsdma
	ld a,NEOGSDMA_OFF
changeneogsdma
	call setneogsdma
closedmadialog
	ld hl,playersetupmsgtable
	ld (currentmsgtable),hl
	jp redrawplayersetupui

setneogsdma
;a = new value
	ld c,a
	ld hl,(gpsettings.neogsdma)
	ld a,h
	or l
	ret z
	ld (hl),c
	ld a,c
	cp NEOGSDMA_OFF
	ld a,' '
	jr z,$+4
	ld a,'X'
	ld (neogsdmaoptionstr+3),a
	ret

residentplayerhandler
	call isautoexectoolong
	ret c
	ld hl,residentplayeroptionstr+3
	ld a,(hl)
	xor 'X'^' '
	ld (hl),a
	jp drawsetupoptions

getactiveoptionaddr
;hl=base addr
;output: hl=active option addr
	ld a,(activeoption)
	add a,a
	ld e,a
	add a,a
	add a,e
	ld e,a
	ld d,0
	add hl,de
	ret

setoption
	ld hl,playersetupoptions+2
	call getactiveoptionaddr
	ld e,(hl)
	inc hl
	ld d,(hl)
	ex de,hl
	jp (hl)

goprevoption
	ld a,(activeoption)
	dec a
	jp p,$+5
	ld a,playersetupoptioncount-1
	ld (activeoption),a
	jp drawsetupoptions

gonextoption
	ld a,(activeoption)
	inc a
	cp playersetupoptioncount
	jr c,$+3
	xor a
	ld (activeoption),a
	jp drawsetupoptions

gonextfast
	ld a,(activeoption)
	add a,3
	cp playersetupoptioncount
	jr c,$+3
	xor a
	ld (activeoption),a
	jp drawsetupoptions

optiondescbuffer equ playlistpanel

redrawplayersetupui
	ld e,7
	OS_CLS
	ld ix,playersetupui
	call drawcustomui
drawsetupoptions
	ld hl,playersetupoptions
	ld b,playersetupoptioncount
	ld c,0
.optionsloop
	push bc
	ld a,(activeoption)
	cp c
	ld de,COLOR_CURSOR
	jr z,$+5
	ld de,COLOR_PANEL_FILE
	push hl
	call settextcolor
	pop hl
	ld e,(hl)
	inc hl
	ld d,(hl)
	push hl
	ex de,hl
	ld d,(hl)
	inc hl
	ld e,(hl)
	inc hl
	push hl
	call settextpos
	pop hl
	call printtext_hl
	pop hl
	ld de,5
	add hl,de
	pop bc
	inc c
	djnz .optionsloop
;print desc
	ld de,COLOR_DEFAULT
	call settextcolor
	ld de,0x1600
	call settextpos
	ld hl,playersetupoptions+4
	call getactiveoptionaddr
	ld e,(hl)
	inc hl
	ld d,(hl)
	push de
	ex de,hl
	ld c,0
	call findlastchar
	ld a,l
	sub e
	dec a
	ld c,a
	ld a,80
	sub c
	rra
	ld b,a
	ld de,optiondescbuffer
	ld a,' '
.fillloop1
	ld (de),a
	inc de
	djnz .fillloop1
	pop hl
	ldir
	ld a,(optiondescbuffer+80)%256
	sub e
	ld b,a
	ld a,' '
.fillloop2
	ld (de),a
	inc de
	djnz .fillloop2
	xor a
	ld (de),a
	ld hl,optiondescbuffer
	jp printtext_hl

loadandparsesettings
	ld de,settingsfilename
	call openstream_file
	or a
	ret nz
	ld de,inifilebuffer
	ld hl,0x4000
	call readstream_file
	ld (inifilesize),hl
	ld de,inifilebuffer
	add hl,de
	ld (hl),0
	call closestream_file
parsesettings
	ld de,inifilebuffer
.parseloop
	ld bc,'='*256
	call findnextchar
	or a
	ret z
	cp b
	jr nz,.parseloop
	push de
	ld de,SETTINGSVAR
	ld b,settingsvarcount
	ld ix,settingsvars
.varsearchloop
	ld a,c
	cp (ix+SETTINGSVAR.namelrc)
	jr z,.foundvar
	add ix,de
	djnz .varsearchloop
	pop de
	jr .nextvar
.foundvar
	pop de
	ld hl,(ix+SETTINGSVAR.gpsettingsvar)
	ld (hl),e
	inc hl
	ld (hl),d
.nextvar
	ld b,0
	call findnextchar
	or a
	jr nz,.parseloop
	ret

settingsfilename
	db "gp/gp.ini",0

	struct SETTINGSVAR
namelrc db 0
gpsettingsvar dw 0
copysize db 0 ;value bytes kept for player inits after startup
	ends

	macro SETTINGSVARDEF lrc,var,copysize
	SETTINGSVAR lrc,var,copysize
settingsbuffersize = settingsbuffersize+copysize
	endm

settingsbuffersize = 0
settingsvars
	SETTINGSVARDEF 0x19,gpsettings.usemp3,0
	SETTINGSVARDEF 0x14,gpsettings.usemwm,0
	SETTINGSVARDEF 0x74,gpsettings.usept3,0
	SETTINGSVARDEF 0x1F,gpsettings.usevgm,0
	SETTINGSVARDEF 0x26,gpsettings.usemoonmod,0
	SETTINGSVARDEF 0x7F,gpsettings.moonmoddefaultpanning,4
	SETTINGSVARDEF 0x7A,gpsettings.midiuartdelayoverride,0
	SETTINGSVARDEF 0x61,bomgemoonsettings,0
	SETTINGSVARDEF 0x20,gpsettings.usemoonmid,0
	SETTINGSVARDEF 0x75,gpsettings.usemoonxm,0
	SETTINGSVARDEF 0x12,gpsettings.usemdx,0
	SETTINGSVARDEF 0x18,gpsettings.usefmp,0
	SETTINGSVARDEF 0x11,gpsettings.mididevice,1
	SETTINGSVARDEF 0x7E,gpsettings.moddevice,1
	SETTINGSVARDEF 0x32,inifileversionsettings,0
	SETTINGSVARDEF 0x78,gpsettings.slowtfm,0
	SETTINGSVARDEF 0x3C,gpsettings.slowmidiuart,0
	SETTINGSVARDEF 0x38,gpsettings.neogsdma,1
	ifdef ENABLE_VISUALIZER ;a setting that isn't set is off and can't be ticked
	SETTINGSVARDEF 0x62,gpsettings.enablevisualizers,1
	endif
settingsvarcount=($-settingsvars)/SETTINGSVAR

copysettings
	ld ix,settingsvars
	ld de,settingsbuffer
	ld b,settingsvarcount
.copyloop
	ld a,(ix+SETTINGSVAR.copysize)
	or a
	jr z,.nextvar
	ld (.copysize),a
	push bc
	ld hl,(ix+SETTINGSVAR.gpsettingsvar)
	ld c,(hl)
	inc hl
	ld b,(hl)
	ld a,b
	or c
	jr z,.novalue
	ld (hl),d
	dec hl
	ld (hl),e
	ld hl,bc
.copysize=$+1
	ld bc,0
	ldir
.novalue
	pop bc
.nextvar
	push de
	ld de,SETTINGSVAR
	add ix,de
	pop de
	djnz .copyloop
	ret

findnextchar
;de = ptr
;b = character to search
;c = LRC
;output: de = ptr past character, c = updated LRC
	ld a,(de)
	inc de
	or a
	ret z
	cp "\n"
	ret z
	cp b
	ret z
	xor c
	ld c,a
	jr findnextchar

detectcpuspeed
;cpuspeed = round(8*waits/waits35): how much faster than at 3.5 MHz midsendbyte's bit wait runs, in eighths
;a bit is SPINCOUNT_3_5MHZ = 8 counts at 3.5 MHz, so this is also the automatic MIDI UART delay
;both runs last the same number of frames, so the raster doesn't matter
;the wait loop itself is timed: at 14 MHz ZX Evolution's DRAM waits slow loops down by different amounts (see midiuart.asm)
;cpuspeed = (16*waits+waits35)/(2*waits35)
	ld hl,detectingcpustr
	call print_hl
	call measurewaitloop
	push hl
	call turnturbooff
	call measurewaitloop
	push hl
	call turnturboon
	pop bc ;waits35
	pop hl
	ld de,0
	add hl,hl : rl e
	add hl,hl : rl e
	add hl,hl : rl e
	add hl,hl : rl e
	add hl,bc
	jr nc,$+3
	inc e
	push bc
	exx
	pop hl
	add hl,hl
	ld de,0
	exx
	call uintdiv32
	ld (gpsettings.cpuspeed),hl
	ld ix,computerrow
	ld a,l
	cp MIN_CPU_SPEED_FPGA
	ld hl,computerpentagonstr
	jr nc,printdevicefound
	cp MIN_CPU_SPEED_ZXEVO
	ld hl,computerevostr
	jr nc,printdevicefound
	ld hl,computeratmstr
printdevicefound
;ix = DEVICEROW
;hl = text of the device window or in main memory
	call setdevicefound
printdeviceresult
;hl = text of the device window or in main memory
	ld de,DEVICE_WINDOW_IMAGE_OFFSET
	bit 7,h
	jr z,$+3
	add hl,de
	call print_hl
	ld hl,lineendstr
	jp print_hl

printdevicenotfound
	ld hl,devicenotfoundstr
	jr printdeviceresult

printdetecting
;ix = DEVICEROW
	ld de,DEVICE_WINDOW_IMAGE_OFFSET
	add ix,de
	ld hl,(ix+DEVICEROW.name.straddr)
	push hl
	ld hl,detectingstr
	call print_hl
	pop hl
	call print_hl
	ld hl,initializing2str
	jp print_hl

measurewaitloop
;out: hl = passes in 16 frames, with waitspincount 0 each pass is about 256 wait counts (the full wraparound)
;waitspincount is still 0 here, setupmidiuart runs after detectcpuspeed
	call swapinterrupthandler ;avoid OS while benchmarking
	halt
	xor a
	ld (framecounter),a
	ld hl,0
	halt
	align 2,0 ;nop fill, runs once
.block	inc hl
.bitwait
	wait_32us 39 ;this loop's own overhead: inc hl, ld a,(nn), cp n, jr c
	ld a,(framecounter)
	cp 17
	jr c,.block
	push hl
	call swapinterrupthandler ;restore OS handler
	pop hl
	ret

	assert ((measurewaitloop.bitwait ^ midsendbyte.bitwait) & 1) == 0 ;keep address parity in sync

framecounter
	db 0

setupmidiuart
;sets the MIDI UART code in midiuart.asm to the chosen device and delay, pt3 calls it through GPSETTINGS
;the settings are read from the ini buffer, copysettings keeps no copy of the delay and slow UART values
	ld hl,midinitport
	ld (gpsettings.midinitport),hl
	ld hl,midsendbyte
	ld (gpsettings.midsendbyte),hl
	ld hl,(gpsettings.mididevice)
	ld a,h
	or l
	jr z,.setdelay
	ld a,(hl)
	cp '0'
	jr z,.setdelay
	cp '4'
	jr z,.setdelay
	cp '3'
	jr z,.changeay
	cp '5'
	ret nz ;pt3 plays no .mid with the other devices
	ld hl,OPNA1_REG
	ld (midsendbyte.regaddr),hl
	ld hl,OPNA1_DAT
	ld (midsendbyte.dataddr),hl
	jr .setdelay
.changeay
	ld a,%11111111
	ld (midinitport.ymselector),a
.setdelay
	call setuartdelay
	call checkmiditurbosettings
	ld a,(waitspincount)
	or a
	ret nz
	ld a,(gpsettings.cpuspeed) ;the automatic delay, detectcpuspeed timed the same wait
	ld (waitspincount),a
	ret

setuartdelay
	ld de,(gpsettings.midiuartdelayoverride)
	ld a,d
	or e
	ret z
	ld bc,3*256
.loop	ld a,(de)
	sub '0'
	jr c,.done
	cp 10
	jr nc,.done
	ld h,a
	ld a,c
	add a,a
	ld c,a
	add a,a
	add a,a
	add a,c
	add a,h
	ld c,a
	inc de
	djnz .loop
.done	ld a,c
	ld (waitspincount),a
	ret

checkmiditurbosettings
	ld hl,(gpsettings.slowmidiuart)
	ld a,h
	or l
	ret z
	ld a,(hl)
	cp '0'
	ret z
	ld a,0xcd ;call opcode
	ld (midinitport.callturnturbooff),a
	ld a,SPINCOUNT_3_5MHZ
	ld (waitspincount),a
	ret

swapinterrupthandler
	di
	ld hl,.store
	ld de,0x38
	ld b,3
.loop	ld a,(de)
	ld c,(hl)
	ld (hl),a
	ld a,c
	ld (de),a
	inc hl
	inc de
	djnz .loop
	ei
	ret
.store	jp lightweightinterrupthandler

lightweightinterrupthandler
	push af
	ld a,(framecounter)
	inc a
	ld (framecounter),a
	pop af
	ei
	ret

isbomgemoon
;output: zf=0 is BomgeMoon flag is set
	ld hl,(bomgemoonsettings)
	ld a,l
	or h
	ret z
	ld a,(hl)
	cp '0'
	ret

detectmoonsound
	ld ix,moonsoundrow
	call printdetecting
	call ismoonsoundpresent
	jp nz,printdevicenotfound
	call opl4init
	call isbomgemoon
	jr z,.detectwaveports
	ld hl,devicebomgemoon
	ld (devicelist.moonsoundstraddr),hl
	ld a,1
	ld (gpsettings.moonsoundstatus),a
	ld hl,devicebomgemoon
.found
	ld ix,moonsoundrow
	jp printdevicefound
.detectwaveports
	ld bc,9
	ld d,0
	ld hl,0x1200
	ld ix,playlistpanel
	call opl4readmemory
	ld b,9
	ld de,rom001200
	ld hl,gpsettings.moonsoundstatus
.cmploop
	ld a,(de)
	cp (ix)
	jr nz,.waveportsfailed
	inc de
	inc ix
	djnz .cmploop
	ld (hl),2
	ld hl,devicefoundstr
	jr .found
.waveportsfailed
	ld (hl),1
	ld ix,moonsoundrow
	ld hl,deviceopl3str
	call setdevicefound
	ld hl,firmwareerrorstr
	call print_hl
	ld hl,pressanykeystr
	call print_hl
	YIELDGETKEYLOOP
	ret

isslowtfm
;out: zf=0 if slow tfm, zf=1 otherwise
	ld hl,(gpsettings.slowtfm)
	ld a,h
	or l
	ret z
	ld a,(hl)
	cp '0'
	ret

detecttfm
	ld ix,tfmrow
	call printdetecting
	call isslowtfm
	jr z,.fasttfm
	call turnturbooff
;TODO: why is enabling FM output needed for NedoPC's TFM?
	ld a,%11111000
	ld (istfmpresent.ymselector),a
	call istfmpresent
	push af
	call turnturboon
	pop af
	jp nz,printdevicenotfound
	ld a,2
	ld hl,deviceslowstr
	jr .found
.fasttfm
	call istfmpresent
	jp nz,printdevicenotfound
	ld a,1
	ld hl,devicefoundstr
.found
	ld (gpsettings.tfmstatus),a
	ld ix,tfmrow
	jp printdevicefound

trywritingopm
	dec a
	jr nz,$-1
	ld bc,OPM0_REG
	out (c),e
	ld bc,OPM1_REG
	out (c),e
	dec a
	jr nz,$-1
	ld bc,OPM0_DAT
	out (c),d
	ld bc,OPM1_DAT
	out (c),d
	ret

detectopm
	ld ix,opmrow
	call printdetecting
;check for non-zero as an early exit condition
	ld bc,OPM0_DAT
	in a,(c)
	or a
	jp nz,printdevicenotfound
;start timer
	ld de,0xff12
	call trywritingopm
	ld de,0x2a14
	call trywritingopm
;wait for the timer to finish
	YIELD
	YIELD
;check the timer flags
	ld bc,OPM0_DAT
	in a,(c)
	cp 2
	jp nz,printdevicenotfound
	ld bc,OPM1_DAT
	in a,(c)
	cp 2
	ld hl,devicedualstr
	jr z,.hasdualopm
	call opmdisablechip1
	ld hl,devicefoundstr
	ld a,1
.hasdualopm
	ld (gpsettings.opmstatus),a
	ld ix,opmrow
	call printdevicefound
	jp opmstoptimers

trystoppingopnatimers
	ld de,0x3027
	call trywritingopna1
	ld de,0x0027
trywritingopna1
;doesn't wait for the busy flag, a port without a card can read as anything
	dec a
	jr nz,$-1
	ld bc,OPNA1_REG
	out (c),e
	dec a
	jr nz,$-1
	ld bc,OPNA1_DAT
	out (c),d
	ret

detectopna
	ld ix,opnarow
	call printdetecting
;check for 255 as an early exit condition
	ld bc,OPNA1_REG
	in a,(c)
	inc a
	jp z,printdevicenotfound
;whatever ran before can leave timer flags set or masked
	ld bc,OPNA2_REG
	ld a,0x10
	out (c),a
	dec a
	jr nz,$-1
	ld bc,OPNA2_DAT
	ld a,0x1c ;only the flags of the ADPCM are masked
	out (c),a
	call trystoppingopnatimers
	dec a
	jr nz,$-1
	ld bc,OPNA1_REG
	in a,(c)
	and 0xdf ;bit 5 is undefined, the chip sets it at times
	jp nz,printdevicenotfound
	ld de,0xff26
	call trywritingopna1
	ld de,0x2a27
	call trywritingopna1
;wait for the timer to finish
	YIELD
	YIELD
;check the timer flags
	ld bc,OPNA1_REG
	in a,(c)
	and 0xdf
	cp 2
	push af
	call trystoppingopnatimers
	pop af
	jp nz,printdevicenotfound
	ld a,1
	ld (gpsettings.opnastatus),a
	ld ix,opnarow
	ld hl,devicefoundstr
	jp printdevicefound

trywritingmoonsoundfm1
	djnz $
	ld a,e
	out (MOON_REG1),a
	djnz $
	ld a,d
	out (MOON_DAT1),a
	ret

ismoonsoundpresent
;out: zf=1 if Moonsound is present, zf=0 if not
	switch_to_pcm_ports_c2_c3
;check for 255 as an early exit condition
	in a,(MOON_STAT)
	add a,1
	sbc a,a
	ret nz
;read the status second time, now expect all bits clear
	in a,(MOON_STAT)
	or a
	ret nz
;start timer
	ld de,0xff03
	call trywritingmoonsoundfm1
	ld de,0x4204
	call trywritingmoonsoundfm1
	ld d,0x80
	call trywritingmoonsoundfm1
;wait for the timer to finish
	YIELD
	YIELD
;check the timer flags
	in a,(MOON_STAT)
	cp 0xa0
	ret nz
;there must be MoonSound in this system
	call opl4stoptimers
	xor a
	ret

trywritingtfm1
	dec a
	jr nz,$-1
	ld bc,OPN_REG
	out (c),e
	dec a
	jr nz,$-1
	ld bc,OPN_DAT
	out (c),d
	ret

istfmpresent
;out: zf=1 if tfm is present, zf=0 otherwise
	ld bc,OPN_REG
.ymselector=$+1
	ld a,%11111100
	out (c),a
	ld de,0xff00
	call trywritingtfm1
	YIELD
	YIELD
	ld bc,OPN_REG
	in a,(c)
	bit 7,a
	ret z
	cp 254
	ret

cuttrailingspaces
;nv pads the extension of the song to three characters
	ld hl,COMMANDLINE
	ld bc,COMMANDLINE_sz
	xor a
	cpir
	dec hl
.loop
	dec hl
	ld a,(hl)
	cp ' '
	ret nz
	ld (hl),0
	jr .loop

cutautoexecswitch
;only as the whole argument. showfirstscreen gives the screen back then, a .bat goes on when GP has started
	ld hl,COMMANDLINE
	call skipword_hl
	call skipspaces_hl
	push hl
	ld de,autoexecswitchstr
.compareloop
	ld a,(de)
	cp (hl)
	jr nz,.end
	inc hl
	inc de
	or a
	jr nz,.compareloop
.end
	pop hl
	ret nz
	ld (hl),a
	inc a
	ld (showfirstscreen.startedbyautoexec),a
	ret

SCREEN_TEXT_PAGE_FROM_DUMMY = -1 ;kernel/main.asm: pgscr0_1 = pgkillable-1
SCREEN_COLOR_PAGE_FROM_DUMMY = 3 ;kernel/main.asm: pgscr0_0 = pgkillable+3
SECOND_SCREEN_TEXT_PAGE_FROM_DUMMY = -3 ;kernel/main.asm: pgscr1_1 = pgkillable-3
SECOND_SCREEN_COLOR_PAGE_FROM_DUMMY = 1 ;kernel/main.asm: pgscr1_0 = pgkillable+1
STARTERSCREEN_ROW_SIZE = 40
STARTERSCREEN_COLUMN_COUNT = 2*STARTERSCREEN_ROW_SIZE
STARTERSCREEN_HALF_SIZE = BACKDROP_ROW_COUNT*STARTERSCREEN_ROW_SIZE
STARTERSCREEN_BOTTOM_ROW = (BACKDROP_ROW_COUNT-1)*STARTERSCREEN_ROW_SIZE ;in a half
STARTERSCREEN_PAGE_SIZE = 2*STARTERSCREEN_HALF_SIZE ;both halves of a screen page
STARTERSCREEN_SIZE = 2*STARTERSCREEN_PAGE_SIZE ;the text page, then the color page
SCREEN_TEXT_ROWS = 0xc000+BACKDROP_ROWS_OFFSET
SCREEN_COLOR_ROWS = 0xc000+BACKDROP_ROWS_OFFSET+1 ;the color of an odd column is one byte after its character

savescreenandhide
;does nothing after hotkey O. Hides after the copy: a commander in the terminal clears the screen when its child hides
;with --autoexec showfirstscreen hides
	ld a,(user_scr0_low)
	ld hl,user_scr0_high
	cp (hl) ;an app that the OS has just started has no screen: both hold the kernel's dummy page
	ret nz
	ifdef DIRECT_PRINTING
	YIELD ;nvfast draws its cursor again right after it has started this program, the picture must not catch it halfway
	ld a,(user_scr0_high)
	add a,SCREEN_TEXT_PAGE_FROM_DUMMY
	ld hl,SCREEN_TEXT_ROWS
	ld de,starterscreen
	call copyscreenpage
	ld a,(user_scr0_low)
	add a,SCREEN_COLOR_PAGE_FROM_DUMMY
	ld hl,SCREEN_COLOR_ROWS
	call copyscreenpage
	ld a,(gpsettings.sharedpages)
	SETPGC000
	ld de,fullpathbuffer
	OS_GETPAL ;the palette of the app that has the screen: the commander's
	ld hl,fullpathbuffer
	ld de,standardpalette
	ld b,2*PALETTE_COLOR_COUNT
.comparepaletteloop
	ld a,(de)
	cp (hl)
	ret nz ;the commander sleeps on: its redrawing would delay the running GP when the palette changes, see .foundplayer
	inc hl
	inc de
	djnz .comparepaletteloop
	endif
hidefromparent
;a second call does nothing in the kernel
	ld a,(showfirstscreen.startedbyautoexec)
	or a
	ret nz
	OS_HIDEFROMPARENT
	ret

quitifanotherinstanceisrunning
;d = current pid
	ld e,1
.searchloop
	ld a,e
	cp d
	jr z,.nextprocess
	push de
	OS_GETAPPMAINPAGES ;d,e,h,l=pages in 0000,4000,8000,c000
	or a
	ld a,d
	pop de
	jr nz,.nextprocess
	push de
	SETPGC000
	ld hl,0xc000+COMMANDLINE
	ld de,fullpathbuffer
	ld bc,COMMANDLINE_sz
	ldir
	ld hl,fullpathbuffer
	call skipword_hl
	ld (hl),0
	ld hl,fullpathbuffer
	ld c,'/'
	call findlastchar ;out: de = after last slash or start
	call isplayer
	pop de
	jr z,.foundplayer
.nextprocess
	inc e
	ld a,e
	inc a
	jr nz,.searchloop
	ret
.foundplayer
	ifdef DIRECT_PRINTING
	call sendstarterscreen
	endif
	ld hl,COMMANDLINE+3
	ld de,0xc000+COMMANDLINE+3
	ld bc,COMMANDLINE_sz-3
	ldir
	ld hl,(COMMANDLINE)
	ld (0xc000+COMMANDLINE),hl
	ld a,(COMMANDLINE+2)
	ld (0xc000+COMMANDLINE+2),a ;the running GP polls this byte, the rest is complete by now
	ifdef DIRECT_PRINTING
	ld b,PICTURE_WAIT_FRAMES
.waitforpictureloop
	ld a,(0xc000+COMMANDLINE_PICTURE)
	or a
	jr z,.quit
	push bc
	YIELD
	pop bc
	djnz .waitforpictureloop
.quit
	endif
	QUIT

	ifdef DIRECT_PRINTING
sendstarterscreen
;0xc000 = main page of the running GP
;puts the screen that savescreenandhide saved into the kernel's second screen, in the colors of GP's palette. Not if GP won't
;notice the command line (zero in the byte it polls) or has the screen itself
	xor a
	ld (COMMANDLINE_PICTURE),a
	ld a,(COMMANDLINE+2)
	or a
	ret z
	ld a,(0xc000+user_scr0_low)
	ld hl,0xc000+user_scr0_high
	cp (hl)
	ret nz
	ld de,fullpathbuffer
	OS_GETPAL ;the palette of the app that has the screen: the starter's
	ld hl,fullpathbuffer
	ld de,fullpathbuffer
	ld b,PALETTE_COLOR_COUNT
.gpcolorloop
;the palette shrinks in place into the table of gpcolor
	push bc
	ld a,(hl)
	inc hl
	inc hl
	push hl
	push de
	call closeststandardcolor
	pop de
	pop hl
	ld (de),a
	inc de
	pop bc
	djnz .gpcolorloop
	ld hl,starterscreen+STARTERSCREEN_PAGE_SIZE
	ld bc,STARTERSCREEN_PAGE_SIZE
.colorloop
	push bc
	ld c,(hl)
	push hl
	ld a,c
	and %01000111 ;ink: color in bits 0-2, bright in bit 6
	cp %01000000
	jr c,$+4
	sub %00111000
	call gpcolor
	cp 8
	jr c,$+4
	add a,%00111000
	ld b,a
	ld a,c
	and %10111000 ;paper: color in bits 3-5, bright in bit 7
	rrca
	rrca
	rrca
	cp %00010000
	jr c,$+4
	sub 8
	call gpcolor
	cp 8
	jr c,$+4
	add a,8
	rlca
	rlca
	rlca
	or b
	pop hl
	ld (hl),a
	inc hl
	pop bc
	dec bc
	ld a,b
	or c
	jr nz,.colorloop
	ld hl,backdrophelpstr
	ld de,fullpathbuffer ;the row as columns, then as colors
	ld ix,fullpathbuffer+STARTERSCREEN_COLUMN_COUNT
	ld b,STARTERSCREEN_COLUMN_COUNT
.helploop
	ld a,(hl)
	inc hl
	cp BACKDROP_HELP_COLOR
	jr nz,.helpchar
	ld c,(hl)
	inc hl
	jr .helploop
.helpchar
	ld (de),a
	ld (ix),c
	inc de
	inc ix
	djnz .helploop
	ld hl,fullpathbuffer
	ld de,starterscreen+STARTERSCREEN_BOTTOM_ROW
	ld ix,starterscreen+STARTERSCREEN_HALF_SIZE+STARTERSCREEN_BOTTOM_ROW
	ld b,STARTERSCREEN_ROW_SIZE
.helptextloop
;text page: the even columns are in the first half, the odd columns in the second
	ld a,(hl)
	ld (de),a
	inc hl
	inc de
	ld a,(hl)
	ld (ix),a
	inc hl
	inc ix
	djnz .helptextloop
	ld de,starterscreen+STARTERSCREEN_PAGE_SIZE+STARTERSCREEN_HALF_SIZE+STARTERSCREEN_BOTTOM_ROW
	ld ix,starterscreen+STARTERSCREEN_PAGE_SIZE+STARTERSCREEN_BOTTOM_ROW
	ld b,STARTERSCREEN_ROW_SIZE
.helpcolorloop
;color page: the even columns are in the second half, the odd columns in the first
	ld a,(hl)
	ld (de),a
	inc hl
	inc de
	ld a,(hl)
	ld (ix),a
	inc hl
	inc ix
	djnz .helpcolorloop
	ld a,(curpgc000)
	push af
	ld a,1
	ld (copyscreenpage.draw),a
	ld a,(user_scr0_high)
	add a,SECOND_SCREEN_TEXT_PAGE_FROM_DUMMY
	ld hl,SCREEN_TEXT_ROWS
	ld de,starterscreen
	call copyscreenpage
	push de
	ld a,(user_scr0_high)
	add a,SECOND_SCREEN_TEXT_PAGE_FROM_DUMMY
	ld hl,SCREEN_COLOR_ROWS+BACKDROP_COLORS_OFFSET
	call copyscreenpage
	pop de
	ld a,(user_scr0_low)
	add a,SECOND_SCREEN_COLOR_PAGE_FROM_DUMMY
	ld hl,SCREEN_COLOR_ROWS
	call copyscreenpage
	pop af
	SETPGC000
	ld a,1
	ld (COMMANDLINE_PICTURE),a
	ret

copyscreenpage
;a = screen page
;hl = first row of its lower half
;de = its part of starterscreen
;out: de = the next part
	SETPGC000
	push hl
	call .copyhalf
	pop hl
	set 5,h
	res 0,l
.copyhalf
	ld a,BACKDROP_ROW_COUNT
.rowloop
	push af
	push hl
	ld bc,STARTERSCREEN_ROW_SIZE
.draw=$+1
	ld a,0
	or a
	jr z,.save
	ex de,hl
	ldir
	ex de,hl
	jr .nextrow
.save
	ldir
.nextrow
	pop hl
	ld bc,BACKDROP_ROW_STEP
	add hl,bc
	pop af
	dec a
	jr nz,.rowloop
	ret

gpcolor
;a = number of a color in the starter's palette
;out: a = number of the closest color in GP's palette
	ld hl,fullpathbuffer
	add a,l
	ld l,a
	jr nc,$+3
	inc h
	ld a,(hl)
	ret

PALETTE_COLOR_COUNT = 16
PICTURE_WAIT_FRAMES = 50 ;the running GP polls its command line once a frame, a second is the limit if it hangs
	assert PALETTE_COLOR_COUNT == 16 ;closeststandardcolor stops at bit 4 of the number
BACKDROP_HELP_COLOR = 1 ;in backdrophelpstr: the next byte is the color from here on
BACKDROP_HELP_COLOR_COUNT = 7
COLOR_BACKDROP_HELP_KEY = 0xb0 ;black on bright yellow
COLOR_BACKDROP_HELP_LABEL = 0x28 ;black on cyan: the labels of nv's bottom line, nv/nv.asm _HINTCOLOR0
backdrophelpstr
	db BACKDROP_HELP_COLOR,COLOR_BACKDROP_HELP_LABEL,"           "
	db BACKDROP_HELP_COLOR,COLOR_BACKDROP_HELP_KEY," Space "
	db BACKDROP_HELP_COLOR,COLOR_BACKDROP_HELP_LABEL," Next song   "
	db BACKDROP_HELP_COLOR,COLOR_BACKDROP_HELP_KEY," Esc "
	db BACKDROP_HELP_COLOR,COLOR_BACKDROP_HELP_LABEL," Return   "
	db BACKDROP_HELP_COLOR,COLOR_BACKDROP_HELP_KEY," Tab "
	db BACKDROP_HELP_COLOR,COLOR_BACKDROP_HELP_LABEL," Open full player            "
	assert $-backdrophelpstr == STARTERSCREEN_COLUMN_COUNT+2*BACKDROP_HELP_COLOR_COUNT ;the bottom row of the picture, nv in the terminal leaves it empty

standardpalette ;GP sets no palette of its own
	STANDARDPAL

closeststandardcolor
;a = first byte of a palette color, %grbG11RB inverted
;out: a = number of the closest color in standardpalette
	ld (.color),a
	ld hl,standardpalette
	ld bc,255 ;b = number, c = smallest difference so far
.colorloop
.color=$+1
	ld a,0
	xor (hl)
	inc hl
	inc hl
	and %11110011
	ld de,%00010011 ;d = difference; e = G, R and B count double, they are 2/3 of the brightness
	push bc
	ld b,8
.bitloop
	rrca
	jr nc,.samebit
	inc d
	bit 0,e
	jr z,.samebit
	inc d
.samebit
	rrc e
	djnz .bitloop
	pop bc
	ld a,d
	cp c
	jr nc,.notcloser
	ld c,a
	ld a,b
	ld (.closest),a
.notcloser
	inc b
	bit 4,b
	jr z,.colorloop
.closest=$+1
	ld a,0
	ret
	endif

isplayer
;de = command line file name
;out: zf=1 if gp, zf=0 otherwise
	ld a,(de)
	call tolower
	cp 'g'
	ret nz
	inc de
	ld a,(de)
	call tolower
	cp 'p'
	ret nz
	inc de
	ld a,(de)
	or a
	ret z
	cp '.'
	ret

detectingstr
	db "Detecting ",0
lineendstr
	db "\r\n",0
detectingcpustr
	db "Running on...",0
rom001200
	db "Copyright"
firmwareerrorstr
	db "порты OPL4 не отвечают!\r\nMoonSound: обновите прошивку ZXM-MoonSound до версии 1.01\r\n"
	db "https://www.dropbox.com/s/1e0b2197emrhzos/zxm_moonsound01_frm0101.zip\r\n"
	db "OPL3 карта, например BomgeMoon: включите OPL3-only Device в настройках плеера.",0

builtininifile
	incbin "gp.ini"
builtininifilesize=$-builtininifile

autoexecline db "gp.com --autoexec\r\n" ;updateautoexec writes it together with autoexecbuffer
	assert $ == autoexecbuffer
starterscreen
	assert starterscreen+STARTERSCREEN_SIZE <= 0xc000 ;savescreenandhide fills it with the screen pages mapped at 0xc000
autoexecbuffer equ starterscreen ;free in the settings screen
AUTOEXEC_BUFFER_SIZE equ STARTERSCREEN_SIZE
