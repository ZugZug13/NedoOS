timetostring
;hl'hl = 32 bit time, the including player defines TIMEUNITSPERMINUTE and TIMEUNITSPERSECOND
;de = string buffer
;out: de = end of the string
	ld bc,-TIMEUNITSPERMINUTE&0xffff
	exx
	ld bc,-TIMEUNITSPERMINUTE>>16
	exx
	call .writefield ;minutes
	ld a,':'
	ld (de),a
	inc de
	ld bc,-TIMEUNITSPERSECOND&0xffff
	exx
	ld bc,-TIMEUNITSPERSECOND>>16
	exx
	call .writefield ;seconds
	xor a
	ld (de),a
	ret
.writefield
	ld a,255
.loop	inc a
	add hl,bc : exx
	adc hl,bc : exx
	jr c,.loop
	sbc hl,bc : exx
	sbc hl,bc : exx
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
