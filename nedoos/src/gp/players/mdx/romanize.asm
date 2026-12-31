; Writes Japanese text (Shift-JIS) in Latin letters
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; - kana and full-width letters are exact, kanji have one reading each in kanjireadings.asm, some words have their own
; - a space goes where the kind of characters changes, usually a new word starts there. Hiragana behind kanji belong to them
; - ? = kanji or symbol of row 0x87 without a reading, * = other unknown symbol
; - several spaces become one, many titles are padded for the window of a program on the X68000

MDXTITLEEND = 0x0d
MDXPDXNAMESTART = 0x1a
ROMANIZELATIN = 1 ;kinds of characters, 0 = symbols and spaces
ROMANIZEHIRAGANA = 2
ROMANIZEKANJI = 4
ROMANIZEKATAKANA = 5
	assert ROMANIZEKANJI-ROMANIZEHIRAGANA == 2 && ROMANIZEKATAKANA-ROMANIZEKANJI != 2 && ROMANIZEKATAKANA-ROMANIZEHIRAGANA != 2 ;.setkind finds hiragana behind kanji by the difference

romanize
;hl = text, ends with 0, MDXTITLEEND or MDXPDXNAMESTART
;de = buffer, the byte in front of it and some bytes behind it are overwritten
;bc = maximum length
;out: de = end of the text
	dec de
	ld a,' '
	ld (de),a
	ex de,hl
	add hl,bc
	ld (.lastaddr),hl
	sbc hl,bc
	ex de,hl
	xor a
	ld (.kind),a
	ld (.istwice),a
.loop
;de = last character
	push hl
.lastaddr=$+1
	ld hl,0
	or a
	sbc hl,de
	pop hl
	jr z,.end
	jr c,.cut
	ld a,(hl)
	inc hl
	or a
	jr z,.end
	cp MDXTITLEEND
	jr z,.end
	cp MDXPDXNAMESTART
	jr z,.end
	cp ' '
	jr c,.control
	cp 0x7f
	jr c,.ascii
	jr z,.control
	cp 0xa1
	jr c,.doublebyte
	cp 0xe0
	jp c,.halfwidth
.doublebyte
	ld b,a
	ld a,(hl)
	cp ' '
	jr c,.end
	inc hl
	ld c,a
	cp 0x9f
	ld a,b
	sbc a,0x88
	jp nc,.kanji
	ld a,b
	sub 0x81
	jr z,.symbol
	dec a
	jr z,.row82
	dec a
	jr nz,.necrow
	ld a,c
	sub 0x40
	cp 0x40
	jr c,$+3
	dec a
	cp 86
	ld c,ROMANIZEKATAKANA
	jp c,.kana
.unknown
	ld a,'*'
	jr .putsymbol
.cut	ld de,(.lastaddr)
.end	inc de
	xor a
	ld (de),a
	ret
.row82	ld a,c
	sub 0x9f
	jr c,.fullwidthlatin
	cp 83
	ld c,ROMANIZEHIRAGANA
	jp c,.kana
	jr .unknown
.fullwidthlatin
	ld a,c
	cp 0x80
	ccf
	sbc a,0x1f
	ld b,a
	call .getkind
	jr z,.unknown
	jr .put
.symbol	ld a,c
	cp 0x5b
	jr z,.longvowel
	sub 0x40
	cp romanizesymbolsend-romanizesymbols
	jr nc,.unknown
	ld c,a
	ld b,0
	push hl
	ld hl,romanizesymbols
	add hl,bc
	ld a,(hl)
	pop hl
.putsymbol
	ld b,a
	ld c,0
	jr .put
.control
	ld a,' '
.ascii	ld b,a
	call .getkind
.put
;b = character
;c = its kind
	xor a
	ld (.istwice),a
	call .setkind
	ld a,b
	call .write
	jp .loop

.longvowel
	ld a,(de)
	call .isvowel
	jr z,$+4
	ld a,'-'
	call .writechar
	jp .loop

.necrow
;a = first byte-0x83
	cp 0x87-0x83
	jp z,.kanji
	cp 0x85-0x83
	jr nz,.unknown
;half-width ASCII
	ld a,c
	sub 0x40
	cp 0x9f-0x40
	jr nc,.unknown
	cp 0x40
	ccf
	sbc a,-'!'
	jr .ascii

.getkind
;b = ASCII character
;out: c = ROMANIZELATIN and zf=0 for letters and digits, otherwise c = 0 and zf=1
	ld c,ROMANIZELATIN
	ld a,b
	sub '0'
	cp 10
	jr c,.islatin
	ld a,b
	cp '9'+1
	jr c,.isnotlatin
	or 0x20
	sub 'a'
	cp 26
	jr c,.islatin
.isnotlatin
	dec c
	ret
.islatin
	inc a ;a < 26
	ret

.setkind
;c = kind of the next character
;keeps b, c, hl
.kind=$+1
	ld a,0
	or a
	jr z,.store
	inc c
	dec c
	jr z,.store
	sub c
	ret z
	cp ROMANIZEKANJI-ROMANIZEHIRAGANA
	ld a,' '
	call nz,.write
.store	ld a,c
	ld (.kind),a
	ret

.write
;a = character, a second space is left out
	cp ' '
	jr nz,.writechar
	ld a,(de)
	cp ' '
	ret z
	ld a,' '
.writechar
	inc de
	ld (de),a
	ret

.isvowel
;out: zf=1 if a is a vowel
;keeps a
	cp 'a'
	ret z
	cp 'i'
	ret z
	cp 'u'
	ret z
	cp 'e'
	ret z
	cp 'o'
	ret

.kanji
	xor a
	ld (.istwice),a
	ld c,ROMANIZEKANJI
	call .setkind
	dec hl
	dec hl
	push de
	ld de,romanizekanji
.entryloop
	push hl
.characterloop
	ld a,(de)
	or a
	jp p,.found
	cp (hl)
	inc hl
	inc de
	jr nz,.isdifferent
	ld a,(de)
	cp (hl)
.isdifferent
	inc hl
	inc de
	jr z,.characterloop
.skipcharacters
	ld a,(de)
	or a
	jp p,.skipreading
	inc de
	inc de
	jr .skipcharacters
.skipreading
	inc de
	ld a,(de)
	or a
	jp p,.skipreading
	pop hl
	inc a
	jr nz,.entryloop
	inc hl
	inc hl
	pop de
	ld a,'?'
	call .writechar
	jp .loop
.found	pop bc
	ex (sp),hl
	ex de,hl
.copyreading
;hl = reading, the text is on the stack
	ld a,(hl)
	inc hl
	or a
	jp m,.copied
	call .writechar
	jr .copyreading
.copied	pop hl
	jp .loop

.halfwidth
	cp 0xde
	jp nc,.loop
	cp 0xb0
	jp z,.longvowel
	sub 0xa1
	ld c,a
	ld b,0
	push hl
	ld hl,romanizehalfwidth
	add hl,bc
	cp 0xa6-0xa1
	ld a,(hl)
	pop hl
	jp c,.putsymbol
	ld b,a
	ld a,(hl)
	sub 0xde
	cp 2
	jr nc,.kanaisready
;voiced or half voiced
	inc hl
	inc a
	ld c,a
	ld a,b
	cp 5 ;u
	jr nz,$+4
	ld b,83
	cp 10
	jr c,.kanaisready
	cp 61
	jr nc,.kanaisready
	add a,c
	ld b,a
.kanaisready
	ld a,b
	ld c,ROMANIZEKATAKANA
.kana
;a = index in romanizekana
;c = kind
	ld b,a
	call .setkind
	push hl
	ld hl,romanizekana
	inc b
	jr .nextkana
.skipkana
	bit 7,(hl)
	inc hl
	jr z,.skipkana
.nextkana
	djnz .skipkana
	ld a,(hl)
	bit 5,a
	jr nz,.checktwice
;small kana change the one in front of them
	inc hl
	or a
	jp m,.smalltsu
	ld a,(de)
	call .isvowel
	jr nz,.checktwice
	ld b,a
	ld a,(hl)
	cp 'y'
	jr z,.smally
	dec de
	ld a,(de)
	cp 'a'
	jr c,.keepvowel
	call .isvowel
	jr nz,.checktwice
.keepvowel
	inc de
	ld a,b
	cp 'u'
	jr nz,.checktwice
	ld a,'w'
	ld (de),a
	jr .checktwice
.smally	ld a,b
	cp 'i'
	jr nz,.checktwice
	dec de
	ld a,(de)
	cp 'j'
	jr z,.dropy
	cp 'h'
	jr nz,.checktwice
	dec de
	ld a,(de)
	inc de
	cp 's'
	jr z,.dropy
	cp 'c'
	jr nz,.checktwice
.dropy	inc hl
.checktwice
.istwice=$+1
	ld a,0
	or a
	jr z,.copykana
	xor a
	ld (.istwice),a
	ld a,(hl)
	and 0x7f
	call .isvowel
	jr z,.copykana
	cp 'n'
	jr z,.copykana
	cp 'c'
	jr nz,$+4
	ld a,'t'
	call .writechar
.copykana
	ld a,(hl)
	and 0x7f
	call .writechar
	bit 7,(hl)
	inc hl
	jr z,.copykana
	pop hl
	jp .loop
.smalltsu
	ld (.istwice),a
	pop hl
	jp .loop

romanizesymbols ;0x8140-0x8197
	db " ,.,. :;?!**'`*^*_********O---/",0x5c,"~*|..''",0x22,0x22
	db "()[][]{}<><>",0x22,0x22,0x22,0x22,"[]+-*x**=*<>**************%#&*@"
romanizesymbolsend
romanizehalfwidth ;0xa1-0xdd: symbols, then indexes in romanizekana
	db '.',0x22,0x22,',',' '
	db 81,0,2,4,6,8,66,68,70,34,0,1,3,5,7,9,10,12,14,16,18,20,22,24,26,28,30,32,35,37,39
	db 41,42,43,44,45,46,49,52,55,58,61,62,63,64,65,67,69,71,72,73,74,75,76,78,82
romanizekana ;in the order of Shift-JIS, a capital letter in front of small ones
	dc "Aa","a","Ai","i","Au","u","Ae","e","Ao","o"
	dc "ka","ga","ki","gi","ku","gu","ke","ge","ko","go"
	dc "sa","za","shi","ji","su","zu","se","ze","so","zo"
	dc "ta","da","chi","ji","T","tsu","zu","te","de","to","do"
	dc "na","ni","nu","ne","no"
	dc "ha","ba","pa","hi","bi","pi","fu","bu","pu","he","be","pe","ho","bo","po"
	dc "ma","mi","mu","me","mo"
	dc "Yya","ya","Yyu","yu","Yyo","yo"
	dc "ra","ri","ru","re","ro"
	dc "wa","wa","i","e","o","n","vu","ka","ke"
romanizekanji
	db 0xec,0x44,"(c)" ;user-defined character in the titles of FMP songs
	db 0x87,0x54,"I",0x87,0x55,"II",0x87,0x56,"III",0x87,0x57,"IV",0x87,0x58,"V"
	db 0x87,0x59,"VI",0x87,0x5a,"VII",0x87,0x5b,"VIII",0x87,0x5c,"IX",0x87,0x5d,"X"
	include "kanjireadings.asm"
	db 0xff
