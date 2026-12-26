; Runs in a page of its own at GUNZIP_CODE_ADDR
; gunzip.asm calls the handlers in the player page through the thunks here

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

readinputbufferthunk
	ld hl,GzipReadInputBuffer
	jr jumptoplayer

writeoutputbufferthunk
;hl = size
	ex de,hl
	ld hl,GzipWriteOutputBuffer
	jr jumptoplayer

throwexceptionthunk
	ld hl,GzipThrowException
	jr jumptoplayer

	define GzipReadInputBuffer readinputbufferthunk
	define GzipWriteOutputBuffer writeoutputbufferthunk
	define GzipThrowException throwexceptionthunk
	define GzipExitWithError throwexceptionthunk
	include "common/gunzip.asm"
GzipOutputBuffersStart
