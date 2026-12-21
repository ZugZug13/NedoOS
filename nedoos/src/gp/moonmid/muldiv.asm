; SPDX-License-Identifier: GPL-2.0-or-later
; MoonSound MIDI player: arithmetic helpers
; By Zorba (2025-10-13)
; 2026-12-21: fixed and refactored in GP style by Claude Opus (Anthropic) in Claude Code
; License texts: LICENSES/ in the repository root

intmul16
;bc, de = signed factors
;out: dehl = bc*de
;uses a
	xor a
	ld h,a
	ld l,a
	bit 7,d
	jr z,.dpositive
	sbc hl,bc
.dpositive
	or b
	jp p,.bpositive
	sbc hl,de
.bpositive
	ld a,16
.loop
	add hl,hl
	rl e
	rl d
	jr nc,.nextbit
	add hl,bc
	jr nc,.nextbit
	inc de
.nextbit
	dec a
	jr nz,.loop
	ret

uintdiv16
;ac = dividend
;de = divisor
;out: ac = quotient, hl = remainder
;uses b
	ld hl,0
	ld b,16
.loop
	sll c
	rla
	adc hl,hl
	sbc hl,de
	jr nc,$+4
	add hl,de
	dec c
	djnz .loop
	ret

uintdiv24by8
;ehl = dividend
;c = divisor
;out: ehl = quotient, a = remainder
;uses b
	xor a
	ld b,24
.loop
	add hl,hl
	rl e
	rla
	jr c,$+5 ;the remainder went over 255, so it is over the divisor too
	cp c
	jr c,$+4
	sub c
	inc l
	djnz .loop
	ret

uintdiv32by8
;dehl = dividend
;c = divisor, at most 128 (the remainder is shifted in a)
;out: dehl = quotient, a = remainder
	xor a
	dup 32
	add hl,hl
	rl e
	rl d
	rla
	cp c
	jr c,$+4
	inc l
	sub c
	edup
	ret

uintmul32by8
;bcde, a = factors
;out: ahlix = bcde*a, bc and de unchanged
	ld ix,0
	ld hl,0
	call .twice ;the nested calls run .bit 8 times
.twice	call .once
.once	call .bit
.bit	add ix,ix
	adc hl,hl
	rla
	ret nc
	add ix,de
	adc hl,bc
	adc a,0
	ret

uintmul16by8
;de, a = factors
;hl = 0, c = 0
;out: ahl = de*a
	add a,a
	jr nc,$+4
	ld h,d
	ld l,e
	dup 7
	add hl,hl
	rla
	jr nc,$+4
	add hl,de
	adc a,c
	edup
	ret
