;GS memory layout
GSPROGSTART = 0x4000
GSSTACKADDR = 0x5d00
GSINTERRUPTTABLEENTRYADDR = 0x5eff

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
