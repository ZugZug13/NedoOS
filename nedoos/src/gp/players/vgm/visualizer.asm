; Visualizer for the VGM player: volume bars for the channels of the YMF278B, the YMF262 and the older OPL chips
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

OPL3WINDOW_X = 14
VISUALIZERWINDOW_Y = 16 ;covers the bottom line of the player window
OPL3BARS_X = OPL3WINDOW_X+2
	assert OPL3BARS_X%2 == 0 ;drawverticalbar needs even columns
OPL3DRUMBARS_X = OPL3BARS_X+38
OPL3COLUMNS = 47
VISUALIZERROWS = 4
VISUALIZERBARS_Y = VISUALIZERWINDOW_Y+VISUALIZERROWS ;lowest row of the bars
WAVEWINDOW_Y = 3 ;above the player window, the columns are those of the OPL3 window
WAVEBARS_Y = WAVEWINDOW_Y+VISUALIZERROWS
WAVECHANNELS = 24
OPLWINDOW_X = 22 ;smaller window for a single YM3526, Y8950 or YM3812
OPLBARS_X = OPLWINDOW_X+2
	assert OPLBARS_X%2 == 0 ;drawverticalbar needs even columns
OPLDRUMBARS_X = OPLBARS_X+20
OPLCOLUMNS = 29
Y8950ADPCMBAR_X = OPLBARS_X+20
Y8950DRUMBARS_X = Y8950ADPCMBAR_X+4
Y8950COLUMNS = OPLCOLUMNS+4
VISUALIZERLEVELMASK = 0x3f
VISUALIZERNOTEBIT = 7
VISUALIZERSTEP = 44100/VSYNC_FREQ ;samples between two steps of the bars
VISUALIZERBARSPERSTEP = 20 ;a bar that has to wait is drawn in the next steps

	struct VISUALIZERBAR
level db 0 ;level on the screen, VISUALIZERNOTEBIT if a note has started since
posx db 0
posy db 0
volumeaddr dw 0 ;in visualizerregisters
	ends
	assert VISUALIZERBAR == 5 ;marknote multiplies by it

visualizerregisters = PLAYEREND-3*256 ;what the song has written to both FM register banks and to the wave registers

visualizerinit
;ix = GPSETTINGS
	ld hl,(ix+GPSETTINGS.drawcustomui)
	ld (playerredraw.drawcustomui),hl
	ld hl,(ix+GPSETTINGS.drawverticalbar)
	ld (visualizerupdate.drawverticalbar),hl
	ld hl,(ix+GPSETTINGS.enablevisualizers)
	ld a,h
	or l
	ret z
	ld a,(hl)
	sub '0'
	ld (visualizerstart.isenabled),a
	ret z
	jp enablevisualizercommands

visualizerstart
	xor a
	a_or_dw HEADER_CLOCK_YM3526
	a_or_dw HEADER_CLOCK_Y8950
	a_or_dw HEADER_CLOCK_YM3812
	a_or_dw HEADER_CLOCK_YMF262
	a_or_dw HEADER_CLOCK_YMF278B
	ret z
.isenabled=$+1
	ld a,0
	ld (playerredraw.isactive),a
	call initvisualizerlayout
	ld hl,visualizerregisters
	ld de,visualizerregisters+1
	ld bc,PLAYEREND-visualizerregisters-1
	ld (hl),0
	ldir
	ld c,0
	jp resetlevels

initvisualizerlayout
	xor a
	a_or_dw HEADER_CLOCK_YMF278B
	ld a,VISUALIZERBARCOUNT
	ld (visualizerupdate.barcount),a
	ld hl,opl4visualizerui
	ld bc,OPL3DRUMBARS_X*256+OPL3BARS_X
	jr nz,.haslayout
	ld a,VISUALIZERBARCOUNT-WAVECHANNELS
	ld (visualizerupdate.barcount),a
	ld a,(HEADER_CLOCK_YM3526+3)
	ld hl,HEADER_CLOCK_Y8950+3
	or (hl)
	ld hl,HEADER_CLOCK_YM3812+3
	or (hl)
	and 0x40 ;two chips
	a_or_dw HEADER_CLOCK_YMF262
	ld hl,opl3visualizerui
	ld bc,OPL3DRUMBARS_X*256+OPL3BARS_X
	jr nz,.haslayout
	a_or_dw HEADER_CLOCK_Y8950
	ld hl,y8950visualizerui
	ld bc,Y8950DRUMBARS_X*256+OPLBARS_X
	jr nz,.haslayout
	ld hl,oplvisualizerui
	ld b,OPLDRUMBARS_X
.haslayout
	ld (playerredraw.windowui),hl
	ld de,VISUALIZERBAR
	ld ix,visualizerbars
	ld a,c
	ld c,b
	ld b,9
	call .setcolumns
	ld ix,visualizerdrumbars
	ld a,c
	ld b,5
.setcolumns
	ld (ix+VISUALIZERBAR.posx),a
	add a,2
	add ix,de
	djnz .setcolumns
	ret

visualizerstop
	xor a
	ld (playerredraw.isactive),a
	ret

resetlevels
;c = mask of the bits to keep
	ld hl,visualizerbars
	ld de,VISUALIZERBAR
	ld b,VISUALIZERBARCOUNT
.loop	ld a,(hl)
	and c
	ld (hl),a
	add hl,de
	djnz .loop
	ret

cmdYMF278B_visualizer
	memory_stream_read_3 c,e,d
	dec c
	jp m,writefm1_visualizer
	jr z,writefm2_visualizer
	call watchwaveregister
	jp opl4writewavemusiconly

cmdYMF262p0_visualizer
	memory_stream_read_2 e,d
writefm1_visualizer
	ld h,visualizerregisters/256
	ld b,0
	call watchoplregister
	jp opl4writemusiconlyfm1

cmdYMF262p1_visualizer
	memory_stream_read_2 e,d
writefm2_visualizer
	ld h,visualizerregisters/256+1
	ld b,9
	call watchoplregister
	jp opl4writemusiconlyfm2

cmdY8950_opna_visualizer
	memory_stream_read_2 e,d
	ld h,visualizerregisters/256
	ld b,0
	call watchoplregister
	call watchadpcmregister
	jp y8950write_opna

watchwaveregister
;d = new register value
;e = register
;keeps de
	ld h,visualizerregisters/256+2
	ld l,e
	ld a,e
	sub 0x68
	jr c,.volume
	cp WAVECHANNELS
	ret nc
	ld b,a
	ld a,(hl)
	cpl
	and d
	ld (hl),d
	ret p ;bit 7 = key on
	ld a,b
	add a,(visualizerwavebars-visualizerbars)/VISUALIZERBAR
	jr marknote
.volume
	ld a,d
	rrca
	rrca
	ld (hl),a ;the same format as the total level of the FM channels
	ret

watchadpcmregister
;d = new register value
;e = register
;keeps de
	ld a,e
	cp 0x12
	jr z,.volume
	cp 0x07
	ret nz
	bit 7,d ;start
	ret z
	ld hl,(playerredraw.windowui)
	ld bc,y8950visualizerui
	or a
	sbc hl,bc
	ret nz ;the other windows have no ADPCM bar
	ld hl,visualizeradpcmbar
	set VISUALIZERNOTEBIT,(hl)
	ret
.volume
	ld a,d
	cpl
	rrca
	rrca
	ld (visualizerregisters+0x12),a ;the same format as the total level
	ret

watchoplregister
;b = first bar of the bank
;d = new register value
;e = register
;h = high byte of the bank's address in visualizerregisters
;keeps de
	ld l,e
	ld a,e
	sub 0xb0
	cp 0x0e
	call c,checkkeyon
	ld (hl),d
	ret

checkkeyon
;a = register-0xb0
;b = first bar of the bank
;d = new register value
;hl = address of the old value
;keeps de, hl
	cp 0x0d
	jr z,checkdrums
	cp 9
	ret nc
	add a,b
	ld b,a
	ld a,(hl)
	cpl
	and d
	and 0x20
	ret z
	ld a,b
marknote
;a = index of the bar
;keeps de, hl
	push hl
	ld b,a
	add a,a
	add a,a
	add a,b
	add a,visualizerbars%256
	ld l,a
	adc a,visualizerbars/256
	sub l
	ld h,a
	set VISUALIZERNOTEBIT,(hl)
	pop hl
	ret

checkdrums
;same parameters as checkkeyon
	inc b
	dec b
	ret nz ;only the first bank has drums
	bit 5,d ;rhythm mode
	ret z
	ld a,(hl)
	cpl
	and d
	push hl
	push de
	ld hl,visualizerdrumbars
	ld de,VISUALIZERBAR
	ld b,5
	add a,a
	add a,a
	add a,a
.loop	add a,a
	jr nc,.nonote
	set VISUALIZERNOTEBIT,(hl)
.nonote	add hl,de
	djnz .loop
	pop de
	pop hl
	ret

playerredraw
;draws the empty window, the bars come back with the next notes
.isactive=$+1
	ld a,0
	or a
	ret z
	ld c,1<<VISUALIZERNOTEBIT
	call resetlevels
.windowui=$+2
	ld ix,0
.drawcustomui=$+1
	jp 0

visualizerupdate
;lowers the bars and draws those that change
	ld a,(playerredraw.isactive)
	or a
	ret z
.samples=$+1
	ld hl,0
	ld bc,(waittimerstep)
	add hl,bc
	ld bc,VISUALIZERSTEP
	or a
	sbc hl,bc
	jr nc,$+3
	add hl,bc
	ld (.samples),hl
	ret c
	ld hl,.falllevels
	ld a,(hl)
	xor 1^2 ;bars fall by 1 and 2 levels in turn
	ld (hl),a
	ld a,VISUALIZERBARSPERSTEP
	ld (.drawsleft),a
.current=$+2
	ld ix,visualizerbars
.barsleft=$+1
	ld b,VISUALIZERBARCOUNT-WAVECHANNELS
.barloop
	ld a,(ix+VISUALIZERBAR.level)
	or a
	jr z,.nextbar
	ld c,a
	and VISUALIZERLEVELMASK
	ld e,a ;level on the screen
.falllevels=$+1
	sub 1
	jr nc,$+3
	xor a
	ld d,a ;new level
	bit VISUALIZERNOTEBIT,c
	jr z,.haslevel
	ld hl,(ix+VISUALIZERBAR.volumeaddr)
	ld a,(hl)
	cpl
	and 0x3f
	srl a
	inc a
	cp d
	jr c,.haslevel
	ld d,a
.haslevel
	ld a,e
	call .gethalfblocks
	ld c,a
	ld a,d
	call .gethalfblocks
	cp c
	jr z,.drawn
	ld hl,.drawsleft
	dec (hl)
	jp m,.stop
	push bc
	push de
	push ix
	ld e,(ix+VISUALIZERBAR.posx)
	ld d,(ix+VISUALIZERBAR.posy)
	ld b,1
.drawverticalbar=$+1
	call 0
	pop ix
	pop de
	pop bc
.drawn
	ld (ix+VISUALIZERBAR.level),d
.nextbar
	ld de,VISUALIZERBAR
	add ix,de
	djnz .barloop
	ld ix,visualizerbars
.barcount=$+1
	ld b,0
.stop
	ld (.current),ix
	ld a,b
	ld (.barsleft),a
	ret
.gethalfblocks
;height = level/4, rounded up
	add a,3
	rrca
	rrca
	and 15
	ret
.drawsleft db 0

	macro OPL3BARS column,bank,register
	VISUALIZERBAR 0,OPL3BARS_X+column+0,VISUALIZERBARS_Y,visualizerregisters+bank*256+register+0
	VISUALIZERBAR 0,OPL3BARS_X+column+2,VISUALIZERBARS_Y,visualizerregisters+bank*256+register+1
	VISUALIZERBAR 0,OPL3BARS_X+column+4,VISUALIZERBARS_Y,visualizerregisters+bank*256+register+2
	endm

visualizerbars
;the volume of a channel is the total level of its carrier
;initvisualizerlayout sets the columns of the first 9 bars and the drums
	OPL3BARS 0,0,0x43
	OPL3BARS 6,0,0x4b
	OPL3BARS 12,0,0x53
	OPL3BARS 18,1,0x43
	OPL3BARS 24,1,0x4b
	OPL3BARS 30,1,0x53
visualizerdrumbars ;in the order of the bits in register 0xbd: bass drum, snare, tom, cymbal, hi-hat
	VISUALIZERBAR 0,OPL3DRUMBARS_X+0,VISUALIZERBARS_Y,visualizerregisters+0x53
	VISUALIZERBAR 0,OPL3DRUMBARS_X+2,VISUALIZERBARS_Y,visualizerregisters+0x54
	VISUALIZERBAR 0,OPL3DRUMBARS_X+4,VISUALIZERBARS_Y,visualizerregisters+0x52
	VISUALIZERBAR 0,OPL3DRUMBARS_X+6,VISUALIZERBARS_Y,visualizerregisters+0x55
	VISUALIZERBAR 0,OPL3DRUMBARS_X+8,VISUALIZERBARS_Y,visualizerregisters+0x51
visualizeradpcmbar
	VISUALIZERBAR 0,Y8950ADPCMBAR_X,VISUALIZERBARS_Y,visualizerregisters+0x12
visualizerwavebars ;only the YMF278B has them, so they are the last ones
.channel=0
	dup WAVECHANNELS
	VISUALIZERBAR 0,OPL3BARS_X+.channel*2,WAVEBARS_Y,visualizerregisters+2*256+0x50+.channel
.channel=.channel+1
	edup
VISUALIZERBARCOUNT = ($-visualizerbars)/VISUALIZERBAR

fmgroupstr db "FM",0
rhythmgroupstr db "RHYTHM",0
adpcmgroupstr db "ADP",0
wavegroupstr db "OPL4 WAVE",0

	macro BARCOLORS posx,posy,columns
	CUSTOMUISETCOLOR ,0x4a ;red on blue
	CUSTOMUISEPARATOR ,posx,posy+1,columns,' ',' ',' '
	CUSTOMUISETCOLOR ,0x4e ;yellow
	CUSTOMUISEPARATOR ,posx,posy+2,columns,' ',' ',' '
	CUSTOMUISETCOLOR ,0x4c ;green
	CUSTOMUISEPARATOR ,posx,posy+3,columns,' ',' ',' '
	CUSTOMUISEPARATOR ,posx,posy+4,columns,' ',' ',' '
	endm

opl4visualizerui ;both windows look as if the player window covered a part of them
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUISEPARATOR ,OPL3WINDOW_X,WAVEWINDOW_Y,OPL3COLUMNS+2,205,201,187
	CUSTOMUIVERTICALLINE ,OPL3WINDOW_X,WAVEWINDOW_Y+1,VISUALIZERROWS,186
	CUSTOMUIVERTICALLINE ,OPL3WINDOW_X+OPL3COLUMNS+3,WAVEWINDOW_Y+1,VISUALIZERROWS,186
	CUSTOMUIPRINTTEXT ,OPL3BARS_X+19,WAVEWINDOW_Y,wavegroupstr
	BARCOLORS OPL3WINDOW_X+1,WAVEWINDOW_Y,OPL3COLUMNS
	CUSTOMUISETCOLOR
	CUSTOMUIVERTICALLINE ,OPL3WINDOW_X+OPL3COLUMNS+4,WAVEWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIVERTICALLINE ,OPL3WINDOW_X,VISUALIZERWINDOW_Y+1,VISUALIZERROWS,186
	CUSTOMUIVERTICALLINE ,OPL3WINDOW_X+OPL3COLUMNS+3,VISUALIZERWINDOW_Y+1,VISUALIZERROWS,186
	CUSTOMUISEPARATOR ,OPL3WINDOW_X,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,OPL3COLUMNS+2,205,200,188
	CUSTOMUIPRINTTEXT ,OPL3BARS_X+16,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fmgroupstr
	CUSTOMUIPRINTTEXT ,OPL3DRUMBARS_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,rhythmgroupstr
	BARCOLORS OPL3WINDOW_X+1,VISUALIZERWINDOW_Y,OPL3COLUMNS
	CUSTOMUISETCOLOR ,15
	CUSTOMUIVERTICALLINE ,OPL3DRUMBARS_X-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,OPL3WINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,OPL3COLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,OPL3WINDOW_X+OPL3COLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND

opl3visualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,OPL3WINDOW_X,VISUALIZERWINDOW_Y,OPL3COLUMNS+2,VISUALIZERROWS
	CUSTOMUIPRINTTEXT ,OPL3BARS_X+16,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fmgroupstr
	CUSTOMUIPRINTTEXT ,OPL3DRUMBARS_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,rhythmgroupstr
	BARCOLORS OPL3WINDOW_X+1,VISUALIZERWINDOW_Y,OPL3COLUMNS
	CUSTOMUISETCOLOR ,15
	CUSTOMUIVERTICALLINE ,OPL3DRUMBARS_X-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,OPL3WINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,OPL3COLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,OPL3WINDOW_X+OPL3COLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND

oplvisualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,OPLWINDOW_X,VISUALIZERWINDOW_Y,OPLCOLUMNS+2,VISUALIZERROWS
	CUSTOMUIPRINTTEXT ,OPLBARS_X+7,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fmgroupstr
	CUSTOMUIPRINTTEXT ,OPLDRUMBARS_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,rhythmgroupstr
	BARCOLORS OPLWINDOW_X+1,VISUALIZERWINDOW_Y,OPLCOLUMNS
	CUSTOMUISETCOLOR ,15
	CUSTOMUIVERTICALLINE ,OPLDRUMBARS_X-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,OPLWINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,OPLCOLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,OPLWINDOW_X+OPLCOLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND

y8950visualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,OPLWINDOW_X,VISUALIZERWINDOW_Y,Y8950COLUMNS+2,VISUALIZERROWS
	CUSTOMUIPRINTTEXT ,OPLBARS_X+7,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fmgroupstr
	CUSTOMUIPRINTTEXT ,Y8950ADPCMBAR_X-1,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,adpcmgroupstr
	CUSTOMUIPRINTTEXT ,Y8950DRUMBARS_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,rhythmgroupstr
	BARCOLORS OPLWINDOW_X+1,VISUALIZERWINDOW_Y,Y8950COLUMNS
	CUSTOMUISETCOLOR ,15
	CUSTOMUIVERTICALLINE ,Y8950ADPCMBAR_X-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUIVERTICALLINE ,Y8950DRUMBARS_X-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,OPLWINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,Y8950COLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,OPLWINDOW_X+Y8950COLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND
