; Printing to the 80x25 text screen, directly or with OS calls
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; Define DIRECT_PRINTING to print directly to the screen memory, much faster than PRCHAR.
; Otherwise the same functions use OS calls.
;
; Only GP draws. Players ask for it through the callbacks in GPSETTINGS: drawcustomui and drawverticalbar.
;
; settextpos and settextcolor replace OS_SETXY and OS_SETCOLOR and take the same parameters
; no line breaks, no scrolling
;
; The rest is about direct printing.
;
; Why it is safe with multitasking:
; a background app must not draw over the app in focus. PRCHAR checks the focus for every
; character, here the memory mapping does the same job for free:
; - user_scr0_high and user_scr0_low hold the page numbers of the app's text and colors
; - when the app loses focus, the kernel (in the interrupt) replaces both numbers with a dummy page
; - if a screen page is mapped at that moment, the kernel replaces it with the dummy page as well,
;   so the rest of the line goes to the dummy page even if the switch happens in the middle of it
; - what was printed in background is lost, but the app gets key_redraw when the focus returns
; So never keep the page numbers, read them right before each SETPGC000. If the switch happens
; between the two, a part of one line can still get to the screen of the other app. This is rare,
; and that app gets key_redraw at the same moment anyway.
; OS_SCROLLUP and OS_SCROLLDOWN don't check the focus.
;
; Why it is fast:
; PRCHAR takes about 700 t-states per character: the system call, the focus check, the address and
; the page switching are repeated every time. Here they are done once per line.
;
; Mixing with OS calls:
; both write to the same screen, so OS_CLS and PRCHAR can be used as well, but the OS has its own
; position and color. Set them again after switching from one way of printing to the other.
;
; Screen layout, with the page at 0xc000:
; - text: 0xc1c0+y*64+x/2, +0x2000 for odd x
; - colors: the text address with bit 13 flipped, +1 for odd x
; - characters are in the screen font encoding, codes >= 0x80 have to be converted from cp866

	ifdef DIRECT_PRINTING

settextpos
;de = yx
	ld (textpos),de
	ret

settextcolor
;e = color
	ld (textcolor),de
	ret

	else

settextpos
;de = yx
	OS_SETXY
	ret

settextcolor
;e = color
	OS_SETCOLOR
	ret

	endif

printtext_hl
;hl = null-terminated string, must be below 0xc000
	ld d,h
	ld e,l
	ld b,-1
	xor a
	inc b
	cp (hl)
	inc hl
	jr nz,$-3
	or b
	ret z
printtext_de
;prints at the current position and moves it
;de = characters, must be below 0xc000
;b = character count, not 0, must fit in the line

	ifdef DIRECT_PRINTING

textpos=$+1
	ld hl,0
	ld a,l
	ld c,a
	add a,b
	ld (textpos),a
;text address = 0xc1c0+y*64+x/2, +0x2000 for odd x
	ld a,h
	add a,7
	ld h,a
	xor a
	srl h
	rra
	srl h
	rra
	srl c
	push af ;cf = odd x
	add a,c
	ld l,a
	pop af
	ld a,h
	jr nc,$+4
	or 0x20
	or 0xc0
	ld h,a
	ld a,(curpgc000)
	push af
	push hl
	push bc
	ld a,(user_scr0_high) ;text, read right before mapping, see above
	SETPGC000
	pop bc
	push bc
	bit 5,h
	jr nz,.textodd
.texteven
	ld a,(de)
	inc de
	or a
	call m,recodechar
	ld (hl),a
	set 5,h
	djnz .textodd
	jr .textdone
.textodd
	ld a,(de)
	inc de
	or a
	call m,recodechar
	ld (hl),a
	res 5,h
	inc l
	djnz .texteven
.textdone
	ld a,(user_scr0_low) ;colors
	SETPGC000
	pop bc
	pop hl
textcolor=$+1
	ld de,0
	bit 5,h
	jr nz,.colorodd
	set 5,h
.coloreven
	ld (hl),e
	res 5,h
	inc l
	djnz .colornextodd
	jr .done
.colorodd
	res 5,h
	inc l
.colornextodd
	ld (hl),e
	set 5,h
	djnz .coloreven
.done
	pop af
	SETPGC000
	ret

recodechar
;a = character code >= 0x80
;out: a = screen font code
	push hl
	ld hl,recodetable-0x80
	add a,l
	ld l,a
	adc a,h
	sub l
	ld h,a
	ld a,(hl)
	pop hl
	ret

recodetable
	incbin "../_sdk/codepage/866toatm",0x80,0x80

	else

	ld a,(de)
	or a
	jr nz,$+4
	ld a,' ' ;direct printing shows zeros as spaces
	push bc
	push de
	PRCHAR
	pop de
	pop bc
	inc de
	djnz printtext_de
	ret

	endif

drawverticalbar
;draws the rows of a vertical bar that change with its height, does nothing in background
;keeps the colors that are on the screen
;de = yx of the bottom row, x must be even
;b = width
;a = new height in half blocks
;c = height on the screen, must be different
;out: zf=1 if nothing was drawn because GP is in background. The version with OS calls can't tell, it always returns zf=0
	ld h,a
	cp c
	jr c,.falling
	ld a,c
	ld c,h
.falling
;a = lower height, c = higher height, h = new height
	and 0xfe
	ld l,a ;half blocks below the first row to draw
	ld a,c
	inc a
	sub l
	srl a
	ld c,a ;row count
	ld a,h
	sub l
	ld h,a ;height of the bar above the start of the first row
	srl l
	ld a,d
	sub l

	ifdef DIRECT_PRINTING

	ld d,h
;text address, see above
	add a,7
	ld h,a
	xor a
	srl h
	rra
	srl h
	rra
	srl e
	or e
	ld l,a
	ld a,h
	or 0xc0
	ld h,a
	ld a,(user_scr0_low)
	ld e,a
	ld a,(user_scr0_high)
	cp e
	ret z ;in background both are the dummy page
	ld a,(curpgc000)
	push af
	push bc
	ld a,(user_scr0_high) ;read right before mapping, see above
	SETPGC000
	pop bc
.rowloop
	push hl
	ld e,b
	ld a,d
	dec a
	ld a,' '
	jp m,.columnloop
	ld a,(recodetable+0xdc-0x80) ;lower half block
	jr z,.columnloop
	ld a,(recodetable+0xdb-0x80) ;full block
.columnloop
	ld (hl),a
	dec b
	jr z,.rowdone
	set 5,h
	ld (hl),a
	res 5,h
	inc l
	djnz .columnloop
.rowdone
	ld b,e
	pop hl
;one row up
	ld a,l
	sub 64
	ld l,a
	jr nc,$+3
	dec h
	dec d
	dec d
	dec c
	jr nz,.rowloop
	pop af
	SETPGC000
	or 1 ;zf=0
	ret

	else

	ld d,a
.rowloop
	push hl,bc,de
	OS_SETXY
	OS_GETATTR ;PRCHAR writes the color too
	ld e,a
	OS_SETCOLOR
	pop de,bc,hl
	push hl,bc,de
	ld a,h
	dec a
	ld a,' '
	jp m,.columnloop
	ld a,0xdc ;lower half block
	jr z,.columnloop
	ld a,0xdb ;full block
.columnloop
	push af,bc
	PRCHAR
	pop bc,af
	djnz .columnloop
	pop de,bc,hl
	dec d
	dec h
	dec h
	dec c
	jr nz,.rowloop
	inc c ;zf=0
	ret

	endif
