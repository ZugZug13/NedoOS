; Visualizer for the VGM player: volume bars for the channels of the YMF278B, the YMF262, the older OPL chips, the YM2151, the YM2203, the YM2608, the YM2612 and the AY8910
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
OPNAWINDOW_X = 20
OPNABARS_X = OPNAWINDOW_X+2
	assert OPNABARS_X%2 == 0 ;drawverticalbar needs even columns
OPNASSGBARS_X = OPNABARS_X+14
OPNAADPCMBAR_X = OPNASSGBARS_X+8
OPNADRUMBARS_X = OPNAADPCMBAR_X+4
OPNACOLUMNS = 37
OPNWINDOW_X = 14 ;a single YM2203
OPNBARS_X = OPNWINDOW_X+2
	assert OPNBARS_X%2 == 0 ;drawverticalbar needs even columns
OPNSSGBARS_X = OPNBARS_X+26
OPNCOLUMNS = 49
DUALOPNWINDOW_X = 12
DUALOPNBARS_X = DUALOPNWINDOW_X+2
	assert DUALOPNBARS_X%2 == 0 ;drawverticalbar needs even columns
DUALOPNSSGBARS_X = DUALOPNBARS_X+14
DUALOPNCHIPCOLUMNS = 28 ;from the first chip to the second
DUALOPNCOLUMNS = 53
OPN2WINDOW_X = 14
OPN2BARS_X = OPN2WINDOW_X+2
	assert OPN2BARS_X%2 == 0 ;drawverticalbar needs even columns
OPN2COLUMNS = 47
AYWINDOW_X = 26
AYBARS_X = AYWINDOW_X+2
	assert AYBARS_X%2 == 0 ;drawverticalbar needs even columns
AYCOLUMNS = 23
DUALAYWINDOW_X = 14
DUALAYBARS_X = DUALAYWINDOW_X+2
	assert DUALAYBARS_X%2 == 0 ;drawverticalbar needs even columns
DUALAYCHIPCOLUMNS = 26
DUALAYCOLUMNS = 49
OPMWINDOW_X = 22
OPMBARS_X = OPMWINDOW_X+2
	assert OPMBARS_X%2 == 0 ;drawverticalbar needs even columns
OPMCOLUMNS = 31
DUALOPMWINDOW_X = 22
DUALOPMBARS_X = DUALOPMWINDOW_X+2
	assert DUALOPMBARS_X%2 == 0 ;drawverticalbar needs even columns
DUALOPMCHIPCOLUMNS = 18
DUALOPMCOLUMNS = 33
VISUALIZERLEVELMASK = 0x3f
VISUALIZERNOTEBIT = 7
VISUALIZERSTEP = 44100/VSYNC_FREQ ;samples between two steps of the bars

	struct VISUALIZERBAR
level db 0 ;level on the screen, VISUALIZERNOTEBIT if a note has started since
posx db 0
posy db 0
volumeaddr dw 0 ;volume in the format of the total level
	ends
	assert VISUALIZERBAR == 5 ;marknote multiplies by it

visualizerregisters = PLAYEREND-6*256 ;what the song has written to both FM register banks and to the wave registers of the OPL chips
opnalevels = visualizerregisters+2*256 ;volumes for the bars of the YM2203, the YM2608, the YM2612 and the AY8910, shares the page with the wave registers because the OPL4 window has none of these bars
opnakeystates = opnalevels+0x10 ;last value of register 0x28 for each channel
opnregisters = visualizerregisters+4*256 ;both register banks of the YM2203, the YM2608, the YM2612 and the AY8910, songs use them together with OPL chips
opmregisters = visualizerregisters+3*256 ;0x20-0x27 and 0x60-0x7f of the YM2151, those of the second chip from 0x80 on
opmlevels = opmregisters ;volumes for the bars of both chips
opmkeystates = opmregisters+0x10 ;last value of register 0x08 for each channel
	assert opmlevels%256 == 0 ;watchopmregister takes the bar as the low byte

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
	a_or_dw HEADER_CLOCK_YM2203
	a_or_dw HEADER_CLOCK_YM2608
	a_or_dw HEADER_CLOCK_YM2612
	a_or_dw HEADER_CLOCK_YM2151
	a_or_dw HEADER_CLOCK_AY8910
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
	a_or_dw HEADER_CLOCK_YM2151
	jp nz,.hasym2151
	a_or_dw HEADER_CLOCK_YMF278B
	ld a,VISUALIZERBARCOUNT
	ld (visualizerupdate.barcount),a
	ld hl,opl4visualizerui
	ld bc,OPL3DRUMBARS_X*256+OPL3BARS_X
	jp nz,.haslayout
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
	jp nz,.haslayout
	a_or_dw HEADER_CLOCK_Y8950
	ld hl,y8950visualizerui
	ld bc,Y8950DRUMBARS_X*256+OPLBARS_X
	jp nz,.haslayout
	a_or_dw HEADER_CLOCK_YM3526
	a_or_dw HEADER_CLOCK_YM3812
	ld hl,oplvisualizerui
	ld b,OPLDRUMBARS_X
	jp nz,.haslayout
	a_or_dw HEADER_CLOCK_YM2608
	ld a,OPNABARCOUNT
	ld hl,opnavisualizerui
	ld bc,OPNASSGBARS_X*256+OPNABARS_X
	ld de,6*256+2
	jr nz,.hasopnlayout
	xor a
	a_or_dw HEADER_CLOCK_YM2612
	ld a,6
	ld hl,opn2visualizerui
	ld c,OPN2BARS_X
	ld de,24*256+8
	jr nz,.hasopnlayout
	xor a
	a_or_dw HEADER_CLOCK_YM2203
	jr nz,.hasym2203
	ld a,(HEADER_CLOCK_AY8910+3)
	and 0x40 ;two chips
	ld a,OPNBARCOUNT
	ld hl,dualayvisualizerui
	ld b,DUALAYBARS_X
	ld de,DUALAYCHIPCOLUMNS*256+8
	jr nz,.hasopnlayout
	ld hl,ayvisualizerui
	ld b,AYBARS_X
	jr .hasopnlayout
.hasym2203
	ld a,(HEADER_CLOCK_YM2203+3)
	and 0x40 ;two chips
	ld a,OPNBARCOUNT
	ld hl,dualopnvisualizerui
	ld bc,DUALOPNSSGBARS_X*256+DUALOPNBARS_X
	ld de,DUALOPNCHIPCOLUMNS*256+4
	jr nz,.hasopnlayout
	ld hl,opnvisualizerui
	ld bc,OPNSSGBARS_X*256+OPNBARS_X
	ld e,8
.hasopnlayout
;b = column of the SSG bars
;c = column of the FM bars
;d = columns from the first chip to the second, or to the FM channels 4-6
;e = columns per bar
	ld (visualizerupdate.barcount),a
	ld (playerredraw.windowui),hl
	ex de,hl
	ld de,VISUALIZERBAR
	ld ix,opnavisualizerbars
	push bc
	ld a,c
	ld b,3
	call .setcolumns
	ld a,c
	add a,h
	ld b,3
	call .setcolumns
	pop bc
	ld a,b
	ld c,b
	ld b,3
	call .setcolumns
	ld ix,opnssg2bars
	ld a,c
	add a,h
	ld b,3
	call .setcolumns
	ld a,l
	dec a
	ld hl,opnavisualizerbars
	jr .setfirstbar
.hasym2151
	ld a,(HEADER_CLOCK_YM2151+3)
	and 0x40 ;two chips
	ld hl,dualopmvisualizerui
	ld c,DUALOPMBARS_X
	ld de,DUALOPMCHIPCOLUMNS*256+2
	jr nz,.hasopmlayout
	ld hl,opmvisualizerui
	ld c,OPMBARS_X
	ld e,4
.hasopmlayout
	ld (playerredraw.windowui),hl
	ex de,hl
	ld a,OPMBARCOUNT
	ld (visualizerupdate.barcount),a
	ld de,VISUALIZERBAR
	ld ix,opmvisualizerbars
	ld a,c
	ld b,8
	call .setcolumns
	ld a,c
	add a,h
	ld b,8
	call .setcolumns
	ld a,l
	dec a
	ld hl,opmvisualizerbars
	jr .setfirstbar
.haslayout
	ld (playerredraw.windowui),hl
	ld l,2
	ld de,VISUALIZERBAR
	ld ix,visualizerbars
	ld a,c
	ld c,b
	ld b,9
	call .setcolumns
	ld ix,visualizerdrumbars
	ld a,c
	ld b,5
	call .setcolumns
	ld a,1
	ld hl,visualizerbars
.setfirstbar
	ld (visualizerupdate.barwidth),a
	ld (visualizerupdate.firstbar),hl
	ld (visualizerupdate.current),hl
	ld a,(visualizerupdate.barcount)
	ld (visualizerupdate.barsleft),a
	ret
.setcolumns
;l = columns per bar, the last one is a gap
	ld (ix+VISUALIZERBAR.posx),a
	add a,l
	add ix,de
	djnz .setcolumns
	ret

visualizerstop
	xor a
	ld (playerredraw.isactive),a
	ret

resetlevels
;c = mask of the bits to keep
	ld hl,(visualizerupdate.firstbar)
	ld de,VISUALIZERBAR
	ld a,(visualizerupdate.barcount)
	ld b,a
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

cmdAY8910_visualizer
	memory_stream_read_2 e,d
	ld h,opnregisters/256
	bit 7,e
	jr z,.firstchip
	res 7,e
	inc h
	call watchopnregister
	jp ssgwritemusiconlychip1
.firstchip
	call watchopnregister
	jp ssgwritemusiconlychip0

cmdYM2151_visualizer
	memory_stream_read_2 e,d
	ld b,0
	call watchopmregister
	jp opmwritemusiconlychip0

cmdYM2151dp_visualizer
	memory_stream_read_2 e,d
	ld b,8
	call watchopmregister
	jp opmwritemusiconlychip1

cmdYM2203_tfm_visualizer
	memory_stream_read_2 e,d
	ld h,opnregisters/256
	call watchopnregister
	jp opnwritemusiconlyfm1

cmdYM2203dp_tfm_visualizer
	memory_stream_read_2 e,d
	ld h,opnregisters/256+1
	call watchopnregister
	jp opnwritemusiconlyfm2

cmdYM2203_opna_visualizer
	memory_stream_read_2 e,d
	ld h,opnregisters/256
	call watchopnregister
	jp ym2203write_opna

cmdYM2203dp_opna_visualizer
	memory_stream_read_2 e,d
	ld a,e
	cp 0x28 ;the YM2608 can't play the second SSG
	ld h,opnregisters/256+1
	call nc,watchopnregister
	jp ym2203dpwrite_opna

cmdYM2612p0_tfm_visualizer
cmdYM2608p0_tfm_visualizer
	memory_stream_read_2 e,d
	ld h,opnregisters/256
	call watchopnregister
	jp ym2608writep0_tfm

cmdYM2612p1_tfm_visualizer
cmdYM2608p1_tfm_visualizer
	memory_stream_read_2 e,d
	ld h,opnregisters/256+1
	ld l,e
	ld (hl),d
	call watchopnvolume
	jp ym2608writep1_tfm

cmdYM2612p0_opna_visualizer
cmdYM2608p0_opna_visualizer
	memory_stream_read_2 e,d
	ld h,opnregisters/256
	call watchopnregister
	call watchopnadrums
	jp opnawritemusiconlyfm1

cmdYM2612p1_opna_visualizer
cmdYM2608p1_opna_visualizer
	memory_stream_read_2 e,d
	ld h,opnregisters/256+1
	ld l,e
	ld (hl),d
	call watchopnvolume
	call watchopnaadpcm
	jp opnawritemusiconlyfm2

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
	call c,checkoplkeyon
	ld (hl),d
	ret

checkoplkeyon
;a = register-0xb0
;b = first bar of the bank
;d = new register value
;hl = address of the old value
;keeps de, hl
	cp 0x0d
	jr z,checkopldrums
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

checkopldrums
;same parameters as checkoplkeyon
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

watchopnregister
;d = new register value
;e = register of the first bank or of a second YM2203 or AY8910
;h = high byte of the bank's address in opnregisters
;keeps de
	ld a,e
	cp 0x28
	jr z,watchopnkeyon
	ld l,e
	cp 0x0d
	jr z,.newenvelope
	sub 0x08
	cp 3
	jr c,.ssgvolume
	ld (hl),d
	jr watchopnvolume
.ssgvolume
;the SSG has no key on, a note starts when the volume rises
	ld a,(hl)
	ld (hl),d
	and 31
	ld b,a
	ld a,d
	and 31 ;16 and above = envelope
	cp b
	ret c
	ret z
	cp 16
	jr c,$+4
	ld a,15
	add a,a
	add a,a
	cpl
	jr strikessgbar
.newenvelope
	ld l,0x08
	ld b,3
.loop	bit 4,(hl)
	jr z,.nextchannel
	push hl
	xor a
	call strikessgbar
	pop hl
.nextchannel
	inc l
	djnz .loop
	ret

strikessgbar
;a = volume in the format of the total level
;hl = address of the channel's volume register in opnregisters
;keeps b, de
	ld c,a
	ld a,h
	cp opnregisters/256
	ld a,l
	jr z,.firstchip
	set 2,l
	add a,opnssg2bar-opnassgbar
.firstchip
	ld h,opnalevels/256
	ld (hl),c
	sub 0x08-opnassgbar
	jr markopnanote

watchopnkeyon
;d = new value of register 0x28
;h = high byte of the bank's address in opnregisters
;keeps de
	ld a,d
	and 3
	cp 3
	ret z
	ld a,d
	and 7
	ld c,a
	ld a,h
	cp opnregisters/256
	jr z,$+4
	set 2,c
	ld a,c
	add a,opnakeystates%256
	ld l,a
	ld h,opnakeystates/256
	ld a,(hl)
	ld (hl),d
	cpl
	and d
	and 0xf0
	ret z
	call updateopnvolume
	ld a,c
	cp 4
	ccf
	sbc a,0 ;channels 4-6 have the bars 3-5
markopnanote
;a = index of the bar
;keeps b, de
	ld c,a
	add a,a
	add a,a
	add a,c
	add a,opnavisualizerbars%256
	ld l,a
	adc a,opnavisualizerbars/256
	sub l
	ld h,a
	set VISUALIZERNOTEBIT,(hl)
	ret

watchopnvolume
;e = register
;h = high byte of the bank's address in opnregisters
;keeps de
	ld a,e
	and 0xf0
	cp 0x40
	ret nz
	ld a,e
	and 3
	cp 3
	ret z
	ld c,a
	ld a,h
	cp opnregisters/256
	jr z,updateopnvolume
	set 2,c
updateopnvolume
;c = channel as in register 0x28
;keeps c, de
	ld h,opnregisters/256
	ld a,c
	bit 2,c
	jr z,$+5
	inc h
	sub 4
	add a,0xb0
	ld l,a
	ld b,(hl)
	sub 0xb0-0x4c
	ld l,a
	ld a,b
	ld b,4
	call getloudestcarrier
	ld h,opnalevels/256
	ld l,c
	ld (hl),a
	ret

getloudestcarrier
;a = register with the algorithm in the bits 0-2
;b = registers from one operator to the next
;hl = address of the total level of the last operator
;out: a = lowest total level of the carriers, 63 at most
;keeps c, de
	push de
	ld e,b
	and 7
;1 carrier in the algorithms 0-3, 2 in 4, 3 in 5 and 6, 4 in 7
	cp 6
	jr c,$+3
	dec a
	sub 3
	jr nc,$+3
	xor a
	inc a
	ld b,a
	ld d,63
.loop	ld a,(hl)
	cp d
	jr nc,$+3
	ld d,a
	ld a,l
	sub e
	ld l,a
	djnz .loop
	ld a,d
	pop de
	ret

watchopmregister
;b = first bar of the chip
;d = new register value
;e = register
;keeps de
	ld a,e
	cp 0x08
	jr z,watchopmkeyon
	and 0xf8
	cp 0x20 ;algorithm
	jr z,.updatevolume
	and 0xe0
	cp 0x60 ;total level
	ret nz
.updatevolume
	ld a,e
	and 7
	or b
	ld c,a
	ld a,b
	add a,a
	add a,a
	add a,a
	add a,a
	or e
	ld l,a
	ld h,opmregisters/256
	ld (hl),d
	and 0x87
	or 0x20
	ld l,a
	ld b,(hl)
	or 0x78
	ld l,a
	ld a,b
	ld b,8
	call getloudestcarrier
	ld l,c
	ld (hl),a
	ret

watchopmkeyon
;b = first bar of the chip
;d = new value of register 0x08
;keeps de
	ld a,d
	and 7
	or b
	ld c,a
	add a,opmkeystates%256
	ld l,a
	ld h,opmkeystates/256
	ld a,(hl)
	ld (hl),d
	cpl
	and d
	and 0x78
	ret z
	ld a,c
	add a,opmbar
	jp markopnanote

watchopnadrums
;d = new register value
;e = register of the first bank
;keeps de
	ld a,e
	cp 0x10
	ret nz
	bit 7,d ;stops drums
	ret nz
	push de
	ld a,(opnregisters+0x11)
	cpl
	and 0x3f
	ld e,a
	ld hl,opnregisters+0x18
	ld b,6
.loop	srl d
	jr nc,.nonote
	ld a,(hl)
	cpl
	and 0x1f
	add a,e
	cp 63
	jr c,$+4
	ld a,63
	push hl
	ld h,opnalevels/256
	ld (hl),a
	ld a,opnadrumbar+6
	sub b
	call markopnanote
	pop hl
.nonote	inc l
	djnz .loop
	pop de
	ret

watchopnaadpcm
;d = new register value
;e = register of the second bank
;keeps de
	ld a,e
	or a
	jr z,.control
	cp 0x0b
	ret nz
;the volume is linear, half of it is 8 steps of the total level
	ld a,d
	or a
	jr nz,$+3
	inc a
	ld b,8
.loop	add a,a
	jr c,.normalized
	djnz .loop
.normalized
	rlca
	rlca
	rlca
	and 7
	ld c,a
	ld a,b
	add a,a
	add a,a
	add a,a
	or c
	cpl
	add a,72
	ld (opnalevels+0x0b),a
	ret
.control
	bit 7,d ;start
	ret z
	ld a,opnaadpcmbar
	jp markopnanote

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
;lowers the bars and draws those that change, a bar that has to wait is drawn in the next steps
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
.current=$+2
	ld ix,0
.barsleft=$+1
	ld b,0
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
	ld h,a
	push bc
	call checktimer
	pop bc
	ld a,h
	jr c,.stop
	push bc
	push de
	push ix
	ld e,(ix+VISUALIZERBAR.posx)
	ld d,(ix+VISUALIZERBAR.posy)
.barwidth=$+1
	ld b,0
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
.firstbar=$+2
	ld ix,0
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

opnavisualizerbars
.channel=0
	dup 6
	VISUALIZERBAR 0,OPNABARS_X+.channel*2,VISUALIZERBARS_Y,opnalevels+.channel+.channel/3
.channel=.channel+1
	edup
opnassgbar = ($-opnavisualizerbars)/VISUALIZERBAR
	VISUALIZERBAR 0,OPNASSGBARS_X+0,VISUALIZERBARS_Y,opnalevels+0x08
	VISUALIZERBAR 0,OPNASSGBARS_X+2,VISUALIZERBARS_Y,opnalevels+0x09
	VISUALIZERBAR 0,OPNASSGBARS_X+4,VISUALIZERBARS_Y,opnalevels+0x0a
opnaadpcmbar = ($-opnavisualizerbars)/VISUALIZERBAR
	VISUALIZERBAR 0,OPNAADPCMBAR_X,VISUALIZERBARS_Y,opnalevels+0x0b
opnadrumbar = ($-opnavisualizerbars)/VISUALIZERBAR ;in the order of the bits in register 0x10: bass drum, snare, cymbal, hi-hat, tom, rim shot
.drum=0
	dup 6
	VISUALIZERBAR 0,OPNADRUMBARS_X+.drum*2,VISUALIZERBARS_Y,opnalevels+0x18+.drum
.drum=.drum+1
	edup
OPNABARCOUNT = ($-opnavisualizerbars)/VISUALIZERBAR
opnssg2bar = OPNABARCOUNT
opnssg2bars ;only a second YM2203 or AY8910 has them, initvisualizerlayout sets the columns
	VISUALIZERBAR 0,0,VISUALIZERBARS_Y,opnalevels+0x0c
	VISUALIZERBAR 0,0,VISUALIZERBARS_Y,opnalevels+0x0d
	VISUALIZERBAR 0,0,VISUALIZERBARS_Y,opnalevels+0x0e
OPNBARCOUNT = ($-opnavisualizerbars)/VISUALIZERBAR
opmbar = OPNBARCOUNT
opmvisualizerbars ;initvisualizerlayout sets the columns
.channel=0
	dup 16
	VISUALIZERBAR 0,0,VISUALIZERBARS_Y,opmlevels+.channel
.channel=.channel+1
	edup
OPMBARCOUNT = ($-opmvisualizerbars)/VISUALIZERBAR
	assert ($-opnavisualizerbars) <= 256 ;markopnanote multiplies in 8 bits

fmgroupstr db "FM",0
ssggroupstr db "SSG",0
aygroupstr db "AY",0
fm1groupstr db "FM1",0
fm2groupstr db "FM2",0
ssg1groupstr db "SSG1",0
ssg2groupstr db "SSG2",0
ay1groupstr db "AY1",0
ay2groupstr db "AY2",0
rhythmgroupstr db "RHYTHM",0
adpcmgroupstr db "ADP",0
wavegroupstr db "OPL4 WAVE",0

	macro FRAMEJOINTS posx
	CUSTOMUIVERTICALLINE ,posx,VISUALIZERWINDOW_Y,1,209
	CUSTOMUIVERTICALLINE ,posx,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,1,207
	endm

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
	FRAMEJOINTS OPL3DRUMBARS_X-2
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
	FRAMEJOINTS OPLDRUMBARS_X-2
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
	FRAMEJOINTS Y8950ADPCMBAR_X-2
	FRAMEJOINTS Y8950DRUMBARS_X-2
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

opnavisualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,OPNAWINDOW_X,VISUALIZERWINDOW_Y,OPNACOLUMNS+2,VISUALIZERROWS
	FRAMEJOINTS OPNASSGBARS_X-2
	FRAMEJOINTS OPNAADPCMBAR_X-2
	FRAMEJOINTS OPNADRUMBARS_X-2
	CUSTOMUIPRINTTEXT ,OPNABARS_X+4,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fmgroupstr
	CUSTOMUIPRINTTEXT ,OPNASSGBARS_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,ssggroupstr
	CUSTOMUIPRINTTEXT ,OPNAADPCMBAR_X-1,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,adpcmgroupstr
	CUSTOMUIPRINTTEXT ,OPNADRUMBARS_X+2,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,rhythmgroupstr
	BARCOLORS OPNAWINDOW_X+1,VISUALIZERWINDOW_Y,OPNACOLUMNS
	CUSTOMUISETCOLOR ,15
	CUSTOMUIVERTICALLINE ,OPNASSGBARS_X-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUIVERTICALLINE ,OPNAADPCMBAR_X-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUIVERTICALLINE ,OPNADRUMBARS_X-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,OPNAWINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,OPNACOLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,OPNAWINDOW_X+OPNACOLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND

opnvisualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,OPNWINDOW_X,VISUALIZERWINDOW_Y,OPNCOLUMNS+2,VISUALIZERROWS
	FRAMEJOINTS OPNSSGBARS_X-2
	CUSTOMUIPRINTTEXT ,OPNBARS_X+10,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fmgroupstr
	CUSTOMUIPRINTTEXT ,OPNSSGBARS_X+10,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,ssggroupstr
	BARCOLORS OPNWINDOW_X+1,VISUALIZERWINDOW_Y,OPNCOLUMNS
	CUSTOMUISETCOLOR ,15
	CUSTOMUIVERTICALLINE ,OPNSSGBARS_X-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,OPNWINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,OPNCOLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,OPNWINDOW_X+OPNCOLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND

opn2visualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,OPN2WINDOW_X,VISUALIZERWINDOW_Y,OPN2COLUMNS+2,VISUALIZERROWS
	CUSTOMUIPRINTTEXT ,OPN2BARS_X+22,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fmgroupstr
	BARCOLORS OPN2WINDOW_X+1,VISUALIZERWINDOW_Y,OPN2COLUMNS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,OPN2WINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,OPN2COLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,OPN2WINDOW_X+OPN2COLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND

dualopnvisualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,DUALOPNWINDOW_X,VISUALIZERWINDOW_Y,DUALOPNCOLUMNS+2,VISUALIZERROWS
	FRAMEJOINTS DUALOPNSSGBARS_X-2
	FRAMEJOINTS DUALOPNBARS_X+DUALOPNCHIPCOLUMNS-2
	FRAMEJOINTS DUALOPNSSGBARS_X+DUALOPNCHIPCOLUMNS-2
	CUSTOMUIPRINTTEXT ,DUALOPNBARS_X+4,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fm1groupstr
	CUSTOMUIPRINTTEXT ,DUALOPNSSGBARS_X+4,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,ssg1groupstr
	CUSTOMUIPRINTTEXT ,DUALOPNBARS_X+DUALOPNCHIPCOLUMNS+4,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fm2groupstr
	CUSTOMUIPRINTTEXT ,DUALOPNSSGBARS_X+DUALOPNCHIPCOLUMNS+4,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,ssg2groupstr
	BARCOLORS DUALOPNWINDOW_X+1,VISUALIZERWINDOW_Y,DUALOPNCOLUMNS
	CUSTOMUISETCOLOR ,15
	CUSTOMUIVERTICALLINE ,DUALOPNSSGBARS_X-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUIVERTICALLINE ,DUALOPNBARS_X+DUALOPNCHIPCOLUMNS-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUIVERTICALLINE ,DUALOPNSSGBARS_X+DUALOPNCHIPCOLUMNS-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,DUALOPNWINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,DUALOPNCOLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,DUALOPNWINDOW_X+DUALOPNCOLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND

ayvisualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,AYWINDOW_X,VISUALIZERWINDOW_Y,AYCOLUMNS+2,VISUALIZERROWS
	CUSTOMUIPRINTTEXT ,AYBARS_X+10,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,aygroupstr
	BARCOLORS AYWINDOW_X+1,VISUALIZERWINDOW_Y,AYCOLUMNS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,AYWINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,AYCOLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,AYWINDOW_X+AYCOLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND

dualayvisualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,DUALAYWINDOW_X,VISUALIZERWINDOW_Y,DUALAYCOLUMNS+2,VISUALIZERROWS
	FRAMEJOINTS DUALAYBARS_X+DUALAYCHIPCOLUMNS-2
	CUSTOMUIPRINTTEXT ,DUALAYBARS_X+10,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,ay1groupstr
	CUSTOMUIPRINTTEXT ,DUALAYBARS_X+DUALAYCHIPCOLUMNS+10,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,ay2groupstr
	BARCOLORS DUALAYWINDOW_X+1,VISUALIZERWINDOW_Y,DUALAYCOLUMNS
	CUSTOMUISETCOLOR ,15
	CUSTOMUIVERTICALLINE ,DUALAYBARS_X+DUALAYCHIPCOLUMNS-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,DUALAYWINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,DUALAYCOLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,DUALAYWINDOW_X+DUALAYCOLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND

opmvisualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,OPMWINDOW_X,VISUALIZERWINDOW_Y,OPMCOLUMNS+2,VISUALIZERROWS
	CUSTOMUIPRINTTEXT ,OPMBARS_X+14,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fmgroupstr
	BARCOLORS OPMWINDOW_X+1,VISUALIZERWINDOW_Y,OPMCOLUMNS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,OPMWINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,OPMCOLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,OPMWINDOW_X+OPMCOLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND

dualopmvisualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,DUALOPMWINDOW_X,VISUALIZERWINDOW_Y,DUALOPMCOLUMNS+2,VISUALIZERROWS
	FRAMEJOINTS DUALOPMBARS_X+DUALOPMCHIPCOLUMNS-2
	CUSTOMUIPRINTTEXT ,DUALOPMBARS_X+6,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fm1groupstr
	CUSTOMUIPRINTTEXT ,DUALOPMBARS_X+DUALOPMCHIPCOLUMNS+6,VISUALIZERWINDOW_Y+VISUALIZERROWS+1,fm2groupstr
	BARCOLORS DUALOPMWINDOW_X+1,VISUALIZERWINDOW_Y,DUALOPMCOLUMNS
	CUSTOMUISETCOLOR ,15
	CUSTOMUIVERTICALLINE ,DUALOPMBARS_X+DUALOPMCHIPCOLUMNS-2,VISUALIZERWINDOW_Y+1,VISUALIZERROWS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,DUALOPMWINDOW_X+1,VISUALIZERWINDOW_Y+VISUALIZERROWS+2,DUALOPMCOLUMNS+2,196,196,196
	CUSTOMUIVERTICALLINE ,DUALOPMWINDOW_X+DUALOPMCOLUMNS+4,VISUALIZERWINDOW_Y+1,VISUALIZERROWS+1
	CUSTOMUIDRAWEND
