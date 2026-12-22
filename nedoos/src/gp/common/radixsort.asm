RADIXSORT_HISTOGRAM = 0xc000 ;256 low bytes, then 256 high bytes
RADIXSORT_WORKBUFFER = RADIXSORT_HISTOGRAM + 512
	assert RADIXSORT_HISTOGRAM%256 == 0 ;indexed by the low address byte
	assert RADIXSORT_WORKBUFFER%2 == 0 ;the shuffle loop steps the low address byte only

radixsort
;a = key size in bytes
;ix = array of words, each element is an offset to n-th byte of the key, less than 256
;hl = items ptr (input)
;de = item size
;bc = num items
;iy = sorted items ptr (output)
;out: de = end of the sorted items
	push iy
	push ix
	ld (.keysize),a
	ld (.itemsize),de
	ld (.itemcount),bc
;adjust data for djnz+dec_c loop
	ld a,c
	dec bc
	inc b
	ld c,b
	ld b,a
	ld (.numitems),bc
;create array with pointers to items
	ld ix,RADIXSORT_WORKBUFFER
	ld (.srcbuf),ix
.fillptrsloop
	ld (ix),hl
	add hl,de
	inc ix
	inc ix
	djnz .fillptrsloop
	dec c
	jr nz,.fillptrsloop
	ld (.dstbuf),ix
	pop ix
;main loop iterating through the key
.keysizeloop
	ld a,(ix)
	inc ix
	inc ix
	ld (.keyoffset),a
	ld (.keyoffset1),a
;clear histogram
	ld hl,RADIXSORT_HISTOGRAM
	ld de,RADIXSORT_HISTOGRAM+1
	ld bc,511
	ld (hl),0
	ldir
;fill histogram
.srcbuf=$+1
	ld hl,0
.numitems=$+1
	ld bc,0
.buildhistogramloop
	ld a,(hl)
	inc hl
.keyoffset=$+1
	add a,0
	ld e,a
	ld a,(hl)
	inc hl
	adc a,0
	ld d,a
	ld a,(de)
	ld e,a
	ld d,RADIXSORT_HISTOGRAM/256
	ex de,hl
	inc (hl)
	jr nz,.nocarry
	inc h
	inc (hl)
.nocarry
	ex de,hl
	djnz .buildhistogramloop
	dec c
	jr nz,.buildhistogramloop
;the order doesn't change if all items have the same key byte as the last one
	ld d,RADIXSORT_HISTOGRAM/256
	ld e,a
.itemcount=$+1
	ld hl,0
	ld a,(de)
	cp l
	jr nz,.sortitems
	inc d
	ld a,(de)
	cp h
	jr z,.nextkeybyte
.sortitems
;histogram prefix sum
.dstbuf=$+1
	ld bc,0
	ld hl,RADIXSORT_HISTOGRAM
.prefixsumloop
	ld e,(hl)
	ld (hl),c
	inc h
	ld d,(hl)
	ld (hl),b
	dec h
	ex de,hl
	add hl,hl
	add hl,bc
	ld bc,hl
	ex de,hl
	inc l
	jr nz,.prefixsumloop
;shuffle pointers
	ld iy,(.numitems)
	ld hl,(.srcbuf)
.copypointersloop
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
	push hl
.keyoffset1=$+1
	ld hl,0
	add hl,de
	ld l,(hl)
	ld h,RADIXSORT_HISTOGRAM/256
	ld c,(hl)
	inc h
	ld b,(hl)
	ld a,e
	ld (bc),a
	inc c
	ld a,d
	ld (bc),a
	inc bc
	ld (hl),b
	dec h
	ld (hl),c
	pop hl
	dec iyh
	jr nz,.copypointersloop
	dec iyl
	jr nz,.copypointersloop
;swap buffers
	ld hl,(.srcbuf)
	ld de,(.dstbuf)
	ld (.srcbuf),de
	ld (.dstbuf),hl
.nextkeybyte
.keysize=$+1
	ld a,0
	dec a
	ld (.keysize),a
	jp nz,.keysizeloop
;move sorted items to destination buffer
	ld iy,(.numitems)
	ld hl,(.srcbuf)
	pop de
.copyitemsloop
	ld c,(hl)
	inc hl
	ld b,(hl)
	inc hl
	push hl
	ld hl,bc
.itemsize=$+1
	ld bc,0
	ldir
	pop hl
	dec iyh
	jr nz,.copyitemsloop
	dec iyl
	jr nz,.copyitemsloop
	ret
