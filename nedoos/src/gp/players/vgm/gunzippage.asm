; Runs in a page of its own at GUNZIP_CODE_ADDR
; gunzip.asm calls the handlers in the player page through the stubs here

gunzipstart
;d = player page
;ix = GPSETTINGS.jumptopage4000
	ld a,d
	ld (jumptoplayer.playerpage),a
	ld (jumptoplayer.jumptopage4000),ix
	call GzipExtract
	pop hl
jumptoplayer
;hl = address in the player page
.playerpage=$+1
	ld a,0
.jumptopage4000=$+1
	jp 0

readinputbufferstub
	ld hl,GzipReadInputBuffer
	jr jumptoplayer

writeoutputbufferstub
;hl = size
	ex de,hl
	ld hl,GzipWriteOutputBuffer
	jr jumptoplayer

throwexceptionstub
	ld hl,GzipThrowException
	jr jumptoplayer

	define GzipReadInputBuffer readinputbufferstub
	define GzipWriteOutputBuffer writeoutputbufferstub
	define GzipThrowException throwexceptionstub
	define GzipExitWithError throwexceptionstub
	include "common/gunzip.asm"
GzipOutputBuffersStart
