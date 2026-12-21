; Number to decimal string conversion, moved here from moonxm.asm and moonmod.asm

atodecimalstring
;a = number
;de = string buffer
	ld l,a
	ld h,0
hltodecimalstring
;hl = number
;de = string buffer
	ld ixl,e
	ld bc,-10000
	inc ixl
	call .writedigit
	ld bc,-1000
	call .writedigit
	ld bc,-100
	call .writedigit
	ld bc,-10
	call .writedigit
	ld bc,-1
	dec ixl ;ensure the last zero is printed
	call .writedigit
	xor a
	ld (de),a
	ret
.writedigit
	ld a,'0'-1
	inc a
	add hl,bc
	jr c,$-2
	sbc hl,bc
	ld (de),a
	inc de
	cp '0'
	ret nz
;remove leading zeroes
	ld a,e
	cp ixl
	ret nz
	dec de
	ret
