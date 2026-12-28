; The screen of the program that started a song in a running GP, kept as the backdrop of the player window
; 2026-12-27: LLM-generated code: written by Claude Fable (Anthropic) in Claude Code
;
; Runs in a page of its own at BACKDROP_CODE_ADDR, startup.asm allocates it. main.asm calls the three
; routines through callbackdroppage: e = page to map at BACKDROP_CODE_ADDR on return.
; The rest of the page is the saved screen.
;
; GP gets a song as a command line from a second gp.com, started by a commander while GP is in
; background. That gp.com saves the commander's screen first (savescreenandhide in startup.asm), puts the picture into
; this page and passes its command line on (quitifanotherinstanceisrunning in startup.asm).
; GP draws the picture when it takes the screen: first into the kernel's second screen, which is
; hidden. The kernel changes the palette at the next frame interrupt, GP shows the second screen
; right after it (OS_SETSCREEN), draws the first one and goes back to it.
; backdropstate in main.asm:
; BACKDROP_OFF - GP draws its panels
; BACKDROP_ARMED - the picture is on the screen, GP draws no panels until it knows
;                  whether the command line starts a song
; BACKDROP_SHOWN - the saved picture is drawn instead of the panels. When nothing plays anymore,
;                  the screen goes back to the other program
;
; Relies on kernel internals like textscreen.asm: the layout of the screen pages, user_scr0_low/high,
; curpg4000 and curpgc000. main.asm arms the backdrop only with DIRECT_PRINTING.

;a screen page has two halves, one for the even and one for the odd columns, see textscreen.asm
BACKDROP_ROWS_OFFSET = 0x01c0
BACKDROP_ROW_COUNT = 25
BACKDROP_ROW_SIZE = 40
BACKDROP_COLUMN_COUNT = 2*BACKDROP_ROW_SIZE
BACKDROP_ROW_STEP = 64
BACKDROP_HALF_IMAGE_SIZE = BACKDROP_ROW_COUNT*BACKDROP_ROW_SIZE
BACKDROP_BOTTOM_ROW = (BACKDROP_ROW_COUNT-1)*BACKDROP_ROW_SIZE ;in a half
BACKDROP_PAGE_IMAGE_SIZE = 2*BACKDROP_ROW_COUNT*BACKDROP_ROW_SIZE ;both halves of a screen page
BACKDROP_IMAGE_SIZE = 2*BACKDROP_PAGE_IMAGE_SIZE ;the text page, then the color page
BACKDROP_TEXT_ROWS = 0xc000+BACKDROP_ROWS_OFFSET
BACKDROP_COLOR_ROWS = 0xc000+BACKDROP_ROWS_OFFSET+1 ;the color of an odd column is one byte after its character

backdroptakescreen
;takes the screen for GP. If a starting gp.com has left a picture, draws it and arms the backdrop
	push de
backdropimageisnew=$+1
	ld a,0
	or a
	jr z,backdroptakewithoutpicture
	ld a,BACKDROP_ARMED
	ld (backdropstate),a
	ld (backdropcopyhalf.draw),a
	ld a,(user_scr0_low)
	ld hl,user_scr0_high
	cp (hl) ;without the screen both hold the kernel's dummy page
	jr nz,backdroptakeanddraw
	call backdropdrawhiddenscreen
	call turnturboon
	YIELD ;the kernel changes the palette at the frame interrupt
	ld e,1
	OS_SETSCREEN
	call backdropdrawscreen
	ld e,0
	OS_SETSCREEN
	jr backdroppicturetaken
backdroptakeanddraw
	call turnturboon
	call backdropdrawscreen
backdroppicturetaken
	xor a
	ld (backdropimageisnew),a ;the starting gp.com waits for it
	jr backdropreturn
backdroptakewithoutpicture
	call turnturboon
	jr backdropreturn

backdropdraw
	push de
	ld a,BACKDROP_SHOWN
	ld (backdropstate),a
	ld (backdropcopyhalf.draw),a
	call backdropdrawscreen
backdropreturn
	pop de
	pop hl
	ld a,e
	jp jumptopage4000

backdropdrawscreen
	ld a,(curpgc000)
	push af
	ld de,backdropimage
	ld a,(user_scr0_high) ;text, read right before mapping, see textscreen.asm
	ld hl,BACKDROP_TEXT_ROWS
	call backdropcopypage
	ld a,(user_scr0_low) ;colors
	ld hl,BACKDROP_COLOR_ROWS
	call backdropcopypage
	pop af
	SETPGC000
	ret

backdropreturnscreen
	push de
	xor a
	ld (backdropstate),a
	ld e,-1 ;the kernel gives the screen to the program that had it before GP
	OS_SETGFX
	jr backdropreturn

backdropbuildmarksize=$-backdroptakescreen ;the code up to here has addresses of main.asm in it


backdropdrawhiddenscreen
;the kernel's second screen. startup.asm sets its pages, behind the build mark
	ld a,(curpgc000)
	push af
	ld de,backdropimage
backdrophiddentextpage=$+1
	ld a,0
	ld hl,BACKDROP_TEXT_ROWS
	call backdropcopypage
backdrophiddencolorpage=$+1
	ld a,0
	ld hl,BACKDROP_COLOR_ROWS
	call backdropcopypage
	pop af
	SETPGC000
	ret

backdropcopypage
;a = screen page
;hl = first row of its lower half
;de = its part of the image
;out: de = the next part
	push hl
	push de
	SETPGC000
	pop de
	pop hl
	call backdropcopyhalf
	ld hl,0xe000+BACKDROP_ROWS_OFFSET
backdropcopyhalf
;hl = first row of the screen half
;de = image
;out: de = after the copied part of the image
	ld a,BACKDROP_ROW_COUNT
.rowloop
	push af
	push hl
	ld bc,BACKDROP_ROW_SIZE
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

backdropimage
	assert backdropimage+BACKDROP_IMAGE_SIZE <= BACKDROP_CODE_ADDR+0x4000
	assert BACKDROP_OFF == 0 && BACKDROP_SHOWN != 0 && BACKDROP_ARMED != 0 ;backdropreturnscreen and showplayerui; backdropdraw and backdroptakescreen pass the state on as the direction
