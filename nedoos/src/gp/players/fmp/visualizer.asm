; Volume bars for FMP songs: the three windows and what common/barvisualizer.asm needs to know about the notes
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

FMPYM2203WINDOW_X = 14 ;3 FM and 3 SSG channels, 8 columns per bar
FMPYM2203BARS_X = FMPYM2203WINDOW_X+2
FMPYM2203SSGBARS_X = FMPYM2203BARS_X+3*8+2
FMPYM2203COLUMNS = 49
FMPYM2203SSGBAR = 3
FMPYM2203BARS = 6
FMPYM2608WINDOW_X = 20 ;2 columns per bar, between the groups is one that is never used
FMPPPZ8WINDOW_X = 16 ;the same with 3 more bars for songs that play samples on the MoonSound
FMPSSGBAR = 7
FMPADPCMBAR = 11
FMPDRUMBAR = 13
FMPDRUMS = 6
FMPYM2608BARS = FMPDRUMBAR+FMPDRUMS
FMPPPZ8BAR = FMPYM2608BARS+1
FMPBARS = FMPPPZ8BAR+3
FMPSILENTLEVEL = 64 ;in steps of the total level

	assert FMPYM2203BARS_X%2 == 0 && FMPYM2608WINDOW_X%2 == 0 && FMPPPZ8WINDOW_X%2 == 0 ;drawverticalbar needs even columns
	assert FMPYM2203BARS <= 48/8 && FMPYM2608BARS > 48/4 && FMPBARS <= VISUALIZERMAXCHANNELS ;visualizerstart takes the columns per bar from the number of bars

	struct FMPBAR
level ds 1 ;level of the bar and its events, see barvisualizer.asm
limit ds 1 ;level of the note
	ends

fmpstartvisualizer
	ld a,(fmploader.version)
	cp FMPYM2608VERSION
	ld a,FMPYM2203SSGBAR
	ld (fmpreportssgnote.firstbar),a
	ld a,FMPYM2203BARS
	ld ix,fmpym2203visualizerui
	ld bc,(FMPYM2203BARS-FMPYM2203SSGBAR)*256+FMPYM2203SSGBARS_X+3*8
	jr c,.haslayout
	ld a,FMPSSGBAR
	ld (fmpreportssgnote.firstbar),a
	ld a,(fmpppz8.devicemask)
	or a
	ld a,FMPYM2608BARS
	ld ix,fmpym2608visualizerui
	ld bc,FMPYM2608BARS*256+FMPYM2608WINDOW_X+2+FMPYM2608BARS*2
	jr z,.haslayout
	ld a,FMPBARS
	ld ix,fmpppz8visualizerui
	ld bc,FMPBARS*256+FMPPPZ8WINDOW_X+2+FMPBARS*2
.haslayout
	ld hl,fmpplayer.bars+FMPBAR.level
	ld de,FMPBAR
	jp visualizerstart

fmpreportfmnote
;ix = FMPCHANNEL
	ld a,(ix+FMPCHANNEL.operatormask)
	cpl
	and (ix+FMPCHANNEL.carriers)
	ret z
	ld c,a
	ld hl,ix
	ld de,FMPCHANNEL.voicelevels
	add hl,de
	ld de,FMPOPERATORS*256+0x7f
.loop	srl c
	jr nc,.next
	ld a,(hl)
	cp e
	jr nc,.next
	ld e,a ;the loudest carrier
.next	inc hl
	dec d
	jr nz,.loop
	ld a,(fmpplayer.voicelevelsmask)
	and e
	ld e,a
	ld a,(ix+FMPCHANNEL.playedvolume)
	sub FMPLEVELBOOST
	jp p,$+4
	xor a
	add a,e
	ld c,a
	ld a,(ix+FMPCHANNEL.keyoffvalue)
	cp 4
	ccf
	sbc a,0 ;channels 4-6 have the bars 3-5
fmpreportnote
;a = bar
;c = volume in steps of the total level
;keeps b
	ld e,a
	ld d,0
	ld hl,fmpplayer.bars
	add hl,de
	add hl,de
	ld a,c
	cp FMPSILENTLEVEL
	ret nc
	xor FMPSILENTLEVEL-1
	srl a
	inc a
	bit VISUALIZERNOTEBIT,(hl)
	set VISUALIZERNOTEBIT,(hl)
	set VISUALIZEREVENTBIT,(hl)
	inc hl
	jr z,.setlimit
	cp (hl) ;the channels that share FM3 can start notes at the same time
	ret c
.setlimit
	ld (hl),a
	ret

fmpreportppz8note
;ix = FMPCHANNEL
;keeps b
	ld d,FMPPPZ8BAR
	jr fmpreportssgvolume

fmpreportssgnote
;ix = FMPCHANNEL
;keeps b
.firstbar=$+1
	ld d,0
fmpreportssgvolume
;ix = FMPCHANNEL
;d = first bar of the group
;keeps b
	ld a,FMPMAXSSGVOLUME
	sub (ix+FMPCHANNEL.volume)
	jr nc,$+3
	xor a
	cp FMPMAXSSGVOLUME-1
	ret z
	add a,a
	add a,a ;3 dB
	ld c,a
	ld a,(ix+FMPCHANNEL.registeroffset)
	and 3
	add a,d
	jr fmpreportnote

fmpreportadpcmnote
;ix = FMPCHANNEL
	ld a,(ix+FMPCHANNEL.volume)
	or a
	ret z
;the volume is linear, half of it is 8 steps of the total level
	ld b,0
.loop	inc b
	add a,a
	jr nc,.loop
	rlca
	rlca
	rlca
	and 7
	ld c,a
	ld a,b
	add a,a
	add a,a
	add a,a
	dec a
	sub c
	ld c,a
	ld a,FMPADPCMBAR
	jr fmpreportnote

fmpreportdrums
;d = register 0x10
	ld hl,fmpplayer.rhythmsounds
	ld b,FMPDRUMS
.loop	srl d
	jr nc,.next
	ld a,(hl)
	cpl
	and FMPRHYTHMVOLUMES-1
	ld c,a
	ld a,(fmpplayer.rhythmlevel)
	xor 0x3f
	add a,c
	ld c,a
	ld a,FMPDRUMBAR+FMPDRUMS
	sub b
	push hl
	push de
	call fmpreportnote
	pop de
	pop hl
.next	inc hl
	djnz .loop
	ret

visualizergetlimit
;hl = FMPBAR.level
;out: c = level for its volume
;keeps b, de, hl
	inc hl
	ld c,(hl)
	dec hl
	ret

isvisualizertimeup
;out: cf=1 if timer B has fired
;keeps bc, de, hl
	ld a,OPNA1_REG/256
	in a,(OPNA1_REG&255)
	rra
	rra
	ret

fmgroupstr db "FM",0
ssggroupstr db "SSG",0
adpcmgroupstr db "ADP",0
rhythmgroupstr db "RHYTHM",0
pcmgroupstr db "PCM",0

	macro FMPFRAMEJOINTS posx
	CUSTOMUIVERTICALLINE ,posx,VISUALIZER_WINDOW_Y,1,209
	CUSTOMUIVERTICALLINE ,posx,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,1,207
	endm

	macro FMPBARCOLORS posx,columns
	CUSTOMUISETCOLOR ,0x4a ;red
	CUSTOMUISEPARATOR ,posx,VISUALIZER_WINDOW_Y+1,columns,' ',' ',' '
	CUSTOMUISETCOLOR ,0x4e ;yellow
	CUSTOMUISEPARATOR ,posx,VISUALIZER_WINDOW_Y+2,columns,' ',' ',' '
	CUSTOMUISETCOLOR ,0x4c ;green
	CUSTOMUISEPARATOR ,posx,VISUALIZER_WINDOW_Y+3,columns,' ',' ',' '
	CUSTOMUISEPARATOR ,posx,VISUALIZER_WINDOW_Y+4,columns,' ',' ',' '
	CUSTOMUISETCOLOR ,15 ;for the lines between the groups
	endm

	macro FMPWINDOWSHADOW windowx,columns
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,windowx+1,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+2,columns+2,196,196,196
	CUSTOMUIVERTICALLINE ,windowx+columns+4,VISUALIZER_WINDOW_Y+1,VISUALIZER_ROWS+1
	CUSTOMUIDRAWEND
	endm

fmpym2203visualizerui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,FMPYM2203WINDOW_X,VISUALIZER_WINDOW_Y,FMPYM2203COLUMNS+2,VISUALIZER_ROWS
	FMPFRAMEJOINTS FMPYM2203SSGBARS_X-2
	CUSTOMUIPRINTTEXT ,FMPYM2203BARS_X+10,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,fmgroupstr
	CUSTOMUIPRINTTEXT ,FMPYM2203SSGBARS_X+10,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,ssggroupstr
	FMPBARCOLORS FMPYM2203WINDOW_X+1,FMPYM2203COLUMNS
	CUSTOMUIVERTICALLINE ,FMPYM2203SSGBARS_X-2,VISUALIZER_WINDOW_Y+1,VISUALIZER_ROWS
	FMPWINDOWSHADOW FMPYM2203WINDOW_X,FMPYM2203COLUMNS

	macro FMPYM2608WINDOW windowx,bars
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,windowx,VISUALIZER_WINDOW_Y,bars*2+1,VISUALIZER_ROWS
	FMPFRAMEJOINTS windowx+FMPSSGBAR*2
	FMPFRAMEJOINTS windowx+FMPADPCMBAR*2
	FMPFRAMEJOINTS windowx+FMPDRUMBAR*2
	CUSTOMUIPRINTTEXT ,windowx+6,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,fmgroupstr
	CUSTOMUIPRINTTEXT ,windowx+FMPSSGBAR*2+3,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,ssggroupstr
	CUSTOMUIPRINTTEXT ,windowx+FMPADPCMBAR*2+1,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,adpcmgroupstr
	CUSTOMUIPRINTTEXT ,windowx+FMPDRUMBAR*2+4,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,rhythmgroupstr
	if bars > FMPPPZ8BAR
	FMPFRAMEJOINTS windowx+FMPPPZ8BAR*2
	CUSTOMUIPRINTTEXT ,windowx+FMPPPZ8BAR*2+3,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,pcmgroupstr
	endif
	FMPBARCOLORS windowx+1,bars*2-1
	CUSTOMUIVERTICALLINE ,windowx+FMPSSGBAR*2,VISUALIZER_WINDOW_Y+1,VISUALIZER_ROWS
	CUSTOMUIVERTICALLINE ,windowx+FMPADPCMBAR*2,VISUALIZER_WINDOW_Y+1,VISUALIZER_ROWS
	CUSTOMUIVERTICALLINE ,windowx+FMPDRUMBAR*2,VISUALIZER_WINDOW_Y+1,VISUALIZER_ROWS
	if bars > FMPPPZ8BAR
	CUSTOMUIVERTICALLINE ,windowx+FMPPPZ8BAR*2,VISUALIZER_WINDOW_Y+1,VISUALIZER_ROWS
	endif
	FMPWINDOWSHADOW windowx,bars*2-1
	endm

fmpym2608visualizerui
	FMPYM2608WINDOW FMPYM2608WINDOW_X,FMPYM2608BARS

fmpppz8visualizerui
	FMPYM2608WINDOW FMPPPZ8WINDOW_X,FMPBARS
