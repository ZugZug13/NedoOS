; Bar visualizer in a window at the bottom of the player window. A bar shows the volume of a channel (moonmod, moonxm),
; how loud the notes of a MIDI channel start (moonmid, pt3) or a band of the spectrum (pt3), "channel" means any of them here
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; The including player has to
; - keep one byte per channel for the level of its bar, cleared when a song is loaded. The bytes can be in an array or in the
;   channel structs, visualizerstart gets the address of the first one and the distance between them
; - report events by setting bits in that byte: VISUALIZEREVENTBIT when the volume of the channel has changed, both
;   VISUALIZEREVENTBIT and VISUALIZERNOTEBIT when a note starts. A note that stops is a volume change to 0
; - define visualizergetlimit, it returns the level for the current volume of a channel. It is called only after events
; - define isvisualizertimeup, it tells when there is no time left for drawing
; - define visualizerlabelstr, the text in the lower right corner of the window
; - define customvisualizerwindow if it has a window of its own with a second group of bars 2 columns behind the first one, see
;   visualizerstart. visualizerlabelstr isn't needed then
; - call visualizerinit at init, visualizerstart when a song is ready, visualizerstop when it is unloaded, and visualizerdraw
;   on every tick, before waiting for the next one
; GP calls playerredraw every time after it draws the player window, also when a song is ready and when the focus returns.
;
; visualizerdraw.isactive is 0 if there is nothing to draw: no song, or the visualizers are off.
; visualizerdraw.isvisible is 0 while GP is in background. visualizerdraw notices that when it has to change a bar, playerredraw
; sets it again. Players that calculate their levels, see ayspectrumupdate in pt3.asm, don't have to do it while it is 0.
;
; GP draws the window with drawcustomui and the bars with drawverticalbar. The colors belong to the rows and are set
; once, by the static UI.

VISUALIZERMAXCHANNELS = 24
VISUALIZERMAXLEVEL = 32 ;4 per half block
VISUALIZEREVENTBIT = 7
VISUALIZERNOTEBIT = 6
VISUALIZERLEVELMASK = 0x3f

VISUALIZER_WINDOW_X = 8 ;for a window with 64 columns of bars, narrower ones are centered in it; 2 columns off center, to the right
VISUALIZER_WINDOW_Y = 16 ;covers the bottom line of the player window
VISUALIZER_ROWS = 4
VISUALIZER_BARS_X = VISUALIZER_WINDOW_X+2 ;the bars are centered in 64 columns
	assert VISUALIZER_BARS_X%2 == 0 ;drawverticalbar needs even columns
	assert VISUALIZERMAXLEVEL == VISUALIZER_ROWS*2*4 && VISUALIZERMAXLEVEL+3 <= VISUALIZERLEVELMASK ;visualizerdraw takes the height from bits 2-5

	ifdef ENABLE_VISUALIZER

visualizerinit
;ix = GPSETTINGS
	ld hl,(ix+GPSETTINGS.drawcustomui)
	ld (playerredraw.drawcustomui),hl
	ld hl,(ix+GPSETTINGS.drawverticalbar)
	ld (visualizerdraw.drawverticalbar),hl
	ld hl,(ix+GPSETTINGS.enablevisualizers)
	ld a,h
	or l
	ret z
	ld a,(hl)
	sub '0'
	ld (visualizerstart.isenabled),a
	ret

visualizerstart
;a = channel count, 1..VISUALIZERMAXCHANNELS
;hl = address of the level of the first channel
;de = distance to the next one
;only with customvisualizerwindow:
;ix = window for drawcustomui
;b = channels in the second group
;c = column behind the last bar and its gap
	ifdef customvisualizerwindow
	ld (playerredraw.window),ix
	ld ix,bc
	endif
	ld (visualizerdraw.firstaddress),hl
	ld (visualizerdraw.address),hl
	ld (visualizerdraw.stride),de
	ld (visualizerdraw.channelcount),a
	ld (visualizerdraw.channelsleft),a
	ld c,a
;8, 4 or 2 columns per channel, the last one is a gap; 48 columns at most, so the window stays narrower than the player window
	ld b,4
	ld d,0
	cp 48/8+1
	jr c,.haswidth
	ld b,2
	inc d
	cp 48/4+1
	jr c,.haswidth
	dec b
	inc d
.haswidth
	ld a,d
	ld (visualizerdraw.skippeddoublings),a
	ld a,b
	add a,a
	dec a
	ld (visualizerdraw.barwidth),a
	ifdef customvisualizerwindow
	ld a,ixh
	ld (visualizerdraw.secondgroupsize),a
	ld a,ixl
	ld (visualizerdraw.endposition),a
	else
	ld a,32
	sub c
	djnz $-1
	ld e,a ;32 - half of the columns of all bars
	inc a
	and 0xfe
	add a,VISUALIZER_BARS_X
;fit the window to the bars
	dec a
	dec a
	ld (visualizerui.window+CUSTOMUIDRAWWINDOW.topleftx),a
	inc a
	ld (visualizerui.row1+CUSTOMUISEPARATOR.posx),a
	ld (visualizerui.row2+CUSTOMUISEPARATOR.posx),a
	ld (visualizerui.row3+CUSTOMUISEPARATOR.posx),a
	ld (visualizerui.row4+CUSTOMUISEPARATOR.posx),a
	ld (visualizerui.shadow+CUSTOMUISEPARATOR.posx),a
	ld d,a
	ld a,32
	sub e
	add a,a
	inc a ;the gap of the last bar is the right margin
	ld (visualizerui.window+CUSTOMUIDRAWWINDOW.clientwidth),a
	ld (visualizerui.shadow+CUSTOMUISEPARATOR.middlecharcount),a
	dec a
	dec a
	ld (visualizerui.row1+CUSTOMUISEPARATOR.middlecharcount),a
	ld (visualizerui.row2+CUSTOMUISEPARATOR.middlecharcount),a
	ld (visualizerui.row3+CUSTOMUISEPARATOR.middlecharcount),a
	ld (visualizerui.row4+CUSTOMUISEPARATOR.middlecharcount),a
	add a,3
	add a,d
	ld (visualizerui.sideshadow+CUSTOMUIVERTICALLINE.posx),a
	dec a
	ld (visualizerdraw.endposition),a
	ld hl,visualizerlabelstr
.labelloop ;right-aligned, one column before the corner
	dec a
	inc (hl) ;zf=1 at the end of the text
	dec (hl)
	inc hl
	jr nz,.labelloop
	ld (visualizerui.label+CUSTOMUIPRINTTEXT.posx),a
	endif
.isenabled=$+1
	ld a,0
	ld (visualizerdraw.isactive),a
	ret

visualizerstop
	xor a
	ld (visualizerdraw.isactive),a
	ret

playerredraw
;draws the empty window, the bars come back with the next notes
	ld a,(visualizerdraw.isactive)
	or a
	ret z
	ld (visualizerdraw.isvisible),a
	ifdef customvisualizerwindow
.window=$+2
	ld ix,0
	else
	ld ix,visualizerui
	endif
.drawcustomui=$+1
	call 0
;the levels have to match the empty window, the events of the coming tick stay
	ld hl,(visualizerdraw.firstaddress)
	ld de,(visualizerdraw.stride)
	ld a,(visualizerdraw.channelcount)
	ld b,a
.channelloop
	ld a,(hl)
	and 0xff-VISUALIZERLEVELMASK
	ld (hl),a
	add hl,de
	djnz .channelloop
	ret

visualizerdraw
;lowers the bars by 1 and 2 levels in turn, handles the events and draws the bars that changed
;stops when isvisualizertimeup returns cf=1, the next call goes on from there
.isactive=$+1
	ld a,0
	or a
	ret z
	ld a,(.falllevels)
	xor 1^2
	ld (.falllevels),a
	ld (.heightlevels),a
.address=$+1
	ld hl,0
.channelsleft=$+1
	ld b,0
.stride=$+1
	ld de,0
.channelloop
	ld a,(hl)
	or a
	jr z,.nextchannel
	jp m,.event
.falllevels=$+1
	sub 1
	jr nc,$+3
	xor a
	ld c,a
	ld a,(hl)
	dec a
	and 3 ;height in half blocks = level/4, rounded up
.heightlevels=$+1
	cp 1
	jr c,.changed
	ld (hl),c
.nextchannel
	add hl,de
	djnz .channelloop
.firstaddress=$+1
	ld hl,0
.channelcount=$+1
	ld b,0
.stop
	ld (.address),hl
	ld a,b
	ld (.channelsleft),a
	ret
.event
	and 0x7f
	jr z,.silent
	call visualizergetlimit ;hl = address of the level, out: c = 0..VISUALIZERMAXLEVEL, keeps b, de, hl
	ld a,(hl)
	bit VISUALIZERNOTEBIT,a
	jr nz,.changed
	and VISUALIZERLEVELMASK
	dec a
	cp c
	jr nc,.changed
	ld c,a
.changed
;c = new level, the byte has the level on the screen and the events until the bar is drawn
	call isvisualizertimeup ;out: cf=1 to stop, keeps bc, de, hl
	jr c,.stop
	push bc
	push de
	push hl
	ld a,(hl)
	ld (hl),c
	and VISUALIZERLEVELMASK
	add a,3
	rrca
	rrca
	and 15
	ld l,a
	ld a,c
	add a,3
	rrca
	rrca
	and 15
	ld c,l ;height on the screen
	ld l,a ;new height
	cp c
	jr z,.drawn
	ld a,b
.skippeddoublings=$+1
	jr $+2
	add a,a
	add a,a
	add a,a
	neg
.endposition=$+1
	add a,0
	ld e,a
	ifdef customvisualizerwindow
.secondgroupsize=$+1
	ld a,0
	cp b
	jr nc,$+4
	dec e
	dec e
	endif
	ld d,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS
.barwidth=$+1
	ld b,0
	ld a,l
.drawverticalbar=$+1
	call 0 ;out: zf=1 if GP is in background
	jr z,.background
.drawn
	pop hl
	pop de
	pop bc
	jr .nextchannel
.background
	xor a
	ld (.isvisible),a
	jr .drawn
.silent
	ld (hl),a
	jr .nextchannel
.isvisible db 0

	ifndef customvisualizerwindow

visualizerui
;visualizerstart sets the columns and widths
	CUSTOMUISETCOLOR ,COLOR_PANEL
.window
	CUSTOMUIDRAWWINDOW ,0,VISUALIZER_WINDOW_Y,0,VISUALIZER_ROWS
.label
	CUSTOMUIPRINTTEXT ,0,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,visualizerlabelstr
	CUSTOMUISETCOLOR ,0x4a ;red
.row1
	CUSTOMUISEPARATOR ,0,VISUALIZER_WINDOW_Y+1,0,' ',' ',' '
	CUSTOMUISETCOLOR ,0x4e ;yellow
.row2
	CUSTOMUISEPARATOR ,0,VISUALIZER_WINDOW_Y+2,0,' ',' ',' '
	CUSTOMUISETCOLOR ,0x4c ;green
.row3
	CUSTOMUISEPARATOR ,0,VISUALIZER_WINDOW_Y+3,0,' ',' ',' '
.row4
	CUSTOMUISEPARATOR ,0,VISUALIZER_WINDOW_Y+4,0,' ',' ',' '
	CUSTOMUISETCOLOR
.shadow
	CUSTOMUISEPARATOR ,0,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+2,0,196,196,196
.sideshadow
	CUSTOMUIVERTICALLINE ,0,VISUALIZER_WINDOW_Y+1,VISUALIZER_ROWS+1
	CUSTOMUIDRAWEND

	endif

	else

visualizerinit
visualizerstart
visualizerstop
playerredraw
visualizerdraw
	ret
.isactive
.isvisible db 0

	endif
