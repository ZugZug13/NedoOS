;periodlookup.bin:
;for s3m_period in 1...4095      -> lookup_table[s3m_period-1] = opl4_regs(s3m_period)
;for s3m_period in 4096...32767  -> lookup_table[(s3m_period-4096)/8+4096] = opl4_regs(s3m_period)
;xmperiodlookup.bin:
;for xm_period in 0...8191       -> lookup_table[xm_period] = opl4_regs(8363*2^((4608-xm_period)/768) Hz)

	DEVICE ZXSPECTRUM128
	include "../_sdk/sys_h.asm"

	org PROGSTART
begin
	ld sp,0x4000
	OS_HIDEFROMPARENT
	ld e,6 ;textmode
	OS_SETGFX
	ld e,7
	OS_CLS
	ld hl,generatingstr
	call print_hl
	ld de,0x8000
	ld hl,1
	ld bc,4096
	ld a,1
	call writetablechunk
	ld bc,4096
	ld a,8
	call writetablechunk
	ld de,outfilenamestr
	call writetable
	ld hl,generatingxmstr
	call print_hl
	call generatexmtable
	ld de,xmoutfilenamestr
	call writetable
	xor a
	QUIT

writetable
;de = file name
;out: the table at 0x8000 written to the file
	push de
	ld hl,writingstr
	call print_hl
	pop de
	push de
	call openstream_file
	pop de
	or a
	jr z,.openedfile
	OS_CREATEHANDLE
	or a
	ld hl,unabletowriteoutputstr
	jp nz,printerrorandexit
	ld a,b
	ld (filehandle),a
.openedfile
	ld a,(filehandle)
	ld b,a
	ld de,0x8000
	ld hl,0x4000
	OS_WRITEHANDLE
	jp closestream_file

printerrorandexit
	call print_hl
	ld hl,pressanykeystr
	call print_hl
	YIELDGETKEYLOOP
	QUIT

writetablechunk
;hl = s3m period
;de = write addr
;bc = iterations
;a = period increment
	ld (.increment),a
.loop	push bc
	push hl
	call writelookupentry
	pop hl
.increment=$+1
	ld bc,0
	add hl,bc
	pop bc
	dec bc
	ld a,b
	or c
	jr nz,.loop
	ret

writelookupentry
;hl = s3m period
;de = write addr
	push de
	call opl4period
	pop de
writepitch
;hl = f-number
;b = octave
;de = write addr
	add hl,hl
	ld a,b
	add a,a
	add a,a
	add a,a
	add a,a
	or h
	ld (de),a
	inc de
	ld a,l
	or 1
	ld (de),a
	inc de
	ret

opl4period
;hl = s3m period
;out: hl = f-number, b = octave
	ld de,0
	exx
	ld de,0x0512
	ld hl,0xb383
	call uintdiv32
	push de
	push hl
	ld b,-7
	exx
	pop hl
	pop de
	srl de : rr h
	srl de : rr h
	srl de : rr h
	ld a,d
	or e
	or h
	jr z,.skip
.loop	exx
	inc b
	srl de : rr hl
	exx
	srl de : rr h
	ld a,d
	or e
	or h
	jr nz,.loop
.skip	exx
	ld a,h
	and 0x3
	ld h,a
	ret

generatexmtable
;out: the XM linear period table at 0x8000
	ld hl,xmstartperiod
	ld de,xmperiod
	ld bc,8
	ldir
	ld de,0x8000
	ld bc,8192
.loop
	push bc
	push de
	call xmlinearpitch
	pop de
	call writepitch
	push de
	call xmnextperiod
	pop de
	pop bc
	dec bc
	ld a,b
	or c
	jr nz,.loop
	ret

xmlinearpitch
;out: hl = f-number, b = octave of q = xmperiod>>40, the f-number is q's low 10 bits once 1024 <= q < 2048
	ld hl,(xmperiod+5)
	ld a,(xmperiod+7)
	ld b,-7
.normalize
	or a
	jr nz,.shift
	ld c,a
	ld a,h
	cp 8
	ld a,c
	jr c,.done
.shift
	srl a
	rr h
	rr l
	inc b
	jr .normalize
.done
	ld a,h
	and 0x3
	ld h,a
	ret

xmnextperiod
;out: xmperiod = high 64 bits of xmperiod*xmperiodstep, the frequency of the next period
	ld hl,xmproduct
	ld b,8
.clear
	ld (hl),0
	inc hl
	djnz .clear
	ld hl,xmperiodstep
.byteloop
	ld c,(hl)
	inc hl
	push hl
	ld b,8
;the step's bits from the lowest: add the period for a set bit, then halve the sum
.bitloop
	srl c
	jr nc,.shift
	ld hl,xmproduct
	ld de,xmperiod
	or a
	dup 8
	ld a,(de)
	adc a,(hl)
	ld (hl),a
	inc hl
	inc de
	edup
.shift
	ld hl,xmproduct+7
	dup 8
	rr (hl)
	dec hl
	edup
	djnz .bitloop
	pop hl
	ld a,l
	cp (xmperiodstep+8)&0xff
	jr nz,.byteloop
	ld hl,xmproduct
	ld de,xmperiod
	ld bc,8
	ldir
	ret

;period 0 plays at 8363*64 Hz, as opl4period scales it: 8363*64*2^18/44100 = 8363*2^24/44100, a 24.40 fixed point number
xmstartperiod
	dd 0x761eb260,0x308c1011 ;floor(8363*2^64/44100)
;one period lower is 2^(-1/768) of the frequency, a 64-bit fraction
xmperiodstep
	dd 0xc2b3595b,0xffc4e0cc ;floor(2^64*2^(-1/768))
xmperiod
	ds 8
xmproduct
	ds 8

	include "../_sdk/file.asm"
	include "common/muldiv.asm"

print_hl
	ld a,(hl)
	or a
	ret z
	push hl
	PRCHAR
	pop hl
	inc hl
	jp print_hl

generatingstr
	db "Generating table...\r\n",0
writingstr
	db "Writing table...\r\n",0
outfilenamestr
	db "periodlookup.bin",0
generatingxmstr
	db "Generating XM table...\r\n",0
xmoutfilenamestr
	db "xmperiodlookup.bin",0
unabletowriteoutputstr
	db "Failed to write output",0
pressanykeystr
	db "!\r\nPress any key to exit...\r\n",0
end

	savebin "generateperiodlookup.com",begin,end-begin
