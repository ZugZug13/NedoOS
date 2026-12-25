;GS memory layout
GSPROGSTART = 0x4000
GSSTACKADDR = 0x5d00
GSINTERRUPTTABLEENTRYADDR = 0x5eff

;A program is uploaded over these variables of the GS firmware. Until the start command comes, the main loop of the firmware runs the
;music engine if PROCESS is not 0 and BUSY is 0, and that writes into the program. Each program has an assert at its end, if it fails,
;move the code by a byte or two
FWPROCESS = 0x4084
FWBUSY = 0x4086
;GS commands
CMDRESET = 0
CMDGETFREEBUFFERSPACE = 1
CMDGETCHIPID = 2
CMDRESTARTSTREAM = 3
CMDVOLUMEUP = 4
CMDVOLUMEDOWN = 5
CMDGETSTREAMINFO = 6
CMDGETDMAHASH = 7 ;sends the DATAHASH of the first DMATESTSIZE bytes in the ring buffer, then restarts the stream
CMDDMAOFF = 8
CMDDMAON = 9 ;has to be the last one, see processcommand

;The program for WAV files leaves the variables of the firmware alone, so the firmware can continue without its memory test. The stack
;of the firmware ends at this address
WAVPROGSTART = 0x4400
FWCOMMANDF3 = 0x0346 ;address of the warm start in the command table of the firmware
;Commands of wavcode.asm, also CMDDMAOFF and CMDDMAON. 0xf3 and all others return to the firmware
WAVCMDGETFREEBUFFERSPACE = 1
WAVCMDPLAY = 2
WAVBUFFEREMPTY = 127 ;free buffer space when everything has been played
WAVFULL16BIT = 2

	struct WAVPARAMS ;behind the jump at the start of wavcode.asm
step dw 0 ;distance of two frames in the file, 1/65536 of a frame
shortstep db 0 ;the same without the fraction, in bytes
longstep db 0 ;one frame more, when the fraction overflows
isstereo db 0
is16bit db 0 ;1 = the card gets only the high bytes, WAVFULL16BIT = both
	ends

	MACRO WDC
;	in a,(SSTAT)
;	and M_MCRDY
;	jr z,$-4
;TODO: why MCRDY polling works fine on real hardware, but not in UnrealSpeccy?
;Neo Player Light does this
	call noper
	ENDM

	MACRO WDD
	in a,(SSTAT)
	rrca
	jr nc,$-3
	ENDM

;In DMA mode NeoGS puts everything the main CPU writes to 0x0000..0x3fff into its ring buffer, no matter to which address
DMABURSTSIZE = 512 ;bytes between CMDDMAON and CMDDMAOFF
DMATESTSIZE = 0x2000

	macro DATAHASH datasize
;de = data, aligned to 256 bytes
;out: hl = hash. A wrong byte always changes it, lost or repeated bytes almost always
	ld hl,0
.hashloop
	ld b,h
	ld c,l
	add hl,hl
	add hl,hl
	add hl,bc
	ld a,(de)
	add a,l
	ld l,a
	jr nc,$+3
	inc h
	inc e
	jr nz,.hashloop
	inc d
	ld a,d
	cp (0x8000+datasize)/256 ;the data starts at 0x8000 on both sides
	jr nz,.hashloop
	endm
