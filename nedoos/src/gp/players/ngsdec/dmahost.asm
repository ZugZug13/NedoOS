; DMA transfers to NeoGS, the side of the main CPU, part of mp3.asm
; The side of NeoGS is receivedma in ngsstreamer.asm (mp3, ogg, aac) and receivedma in gswav.asm (WAV), shared constants are in gscodedefs.asm
;
; A transfer (dmaburst):
; 1. CMDDMAON: NeoGS points its DMA at the write position of its ring buffer, switches it on and answers
; 2. The main CPU writes DMABURSTSIZE bytes, they go straight to the ring buffer
; 3. CMDDMAOFF: NeoGS switches DMA off and answers. If the command doesn't come, it switches DMA off by itself after about 40 ms
;
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

DMANOANSWERINTEST = '1'
DMAWRONGDATAINTEST = '2'
DMANOANSWERINSONG = '3'

	macro WAITGSCOMMAND failaddr
;must not write to memory, DMA can be on
;spoils a, de
	ld de,0
.waitloop
	in a,(GSCOM)
	rrca
	jr nc,.taken
	dec de
	ld a,d
	or e
	jr nz,.waitloop
	jp failaddr
.taken
	endm

initdma
;ix = GPSETTINGS
;the main CPU must be slower than NeoGS during DMA (20 MHz)
	ld a,(ix+GPSETTINGS.cpuspeed)
	cp MIN_CPU_SPEED_FPGA
	ret nc
;a burst takes 2 ms at 3.5 MHz, so this many bursts take 12 ms on every computer
	ld b,a
	srl a
	srl a
	neg
	add a,b
	ld (playwav.burstspercall),a
	ld hl,(ix+GPSETTINGS.neogsdma)
	ld (selecttransfermode.dmasettingaddr),hl
	ld de,ix
	ld hl,GPSETTINGS.tempdw
	add hl,de
	ex de,hl
	ld hl,sendpage
	ld b,256/2
.wordloop
	ld (hl),0xe1 ;pop hl
	inc hl
	ld (hl),0x22 ;ld (tempdw),hl
	inc hl
	ld (hl),e
	inc hl
	ld (hl),d
	inc hl
	djnz .wordloop
	ld (hl),0xc3 ;jp dmaburst.pagesent
	inc hl
	ld (hl),dmaburst.pagesent%256
	inc hl
	ld (hl),dmaburst.pagesent/256
	ret

selecttransfermode
;sets isdmaon
;out: zf=1 if NeoGS is ready, zf=0 if it doesn't answer anymore
	xor a
	ld (isdmaon),a
	ld (playmp3dma.burstsleft),a
	ld hl,nodmastr
	call setdmastatustext
.dmasettingaddr=$+1
	ld hl,0
	ld a,h
	or l
	ret z
	ld a,(hl)
	cp NEOGSDMA_OFF
	ret z
	cp NEOGSDMA_FAILED+'0'
	jr nc,.showfailure
	cp NEOGSDMA_TESTED
	jr z,.usedma
	call testdma
	jr nz,.testfailed
	ld hl,(.dmasettingaddr)
	ld (hl),NEOGSDMA_TESTED
.usedma
	ld a,1
	ld (isdmaon),a
	ld hl,dmaonstr
	jr .setstatus
.testfailed
	call storedmafailure
	call resetgsandcheckanswer
	jr z,.dead
	call startmp3program
.showfailure
	ld hl,(.dmasettingaddr)
	ld a,(hl)
	sub NEOGSDMA_FAILED
	ld (dmafailedstr.reason),a
	ld hl,dmafailedstr
.setstatus
	call setdmastatustext
	xor a
	ret
.dead
	inc a
	ret

setdmastatustext
;hl = string
	ld (mp3dmastatustext+CUSTOMUIPRINTTEXT.straddr),hl
	ld (wavdmastatustext+CUSTOMUIPRINTTEXT.straddr),hl
	ret

testdma
;out: zf=1 if the data has arrived, otherwise a = reason for storedmafailure
	ld hl,PLAYERSTART
	ld de,BUFADDR
	ld bc,DMATESTSIZE
	ldir
	ld hl,BUFADDR
	ld (dmaburst.source),hl
	ld b,DMATESTSIZE/DMABURSTSIZE
.burstloop
	push bc
	YIELD ;the bursts mustn't delay the timer interrupts
	call dmaburst
	pop bc
	jr c,.failed
	djnz .burstloop
	ld a,CMDGETDMAHASH
	call querygs
	jr c,.failed
	ld (.hash),a
	call readgsbyte
	jr c,.failed
	ld (.hash+1),a
	ld de,BUFADDR
	DATAHASH DMATESTSIZE
.hash=$+1
	ld de,0
	sub hl,de
	ld a,DMAWRONGDATAINTEST
	ret
.failed
	ld a,DMANOANSWERINTEST
	or a
	ret

dmaburst
;sends DMABURSTSIZE bytes from .source
;out: cf=1 if NeoGS doesn't answer
;while DMA is on every write to 0x0000..0x3fff ends up in the music, also the ones to the stack: no push, call, rst or interrupt
	ld (.stack),sp
	di
	ld a,CMDDMAON
	out (GSCOM),a
	WAITGSCOMMAND .failed
.source=$+1
	ld sp,0
	ld b,DMABURSTSIZE/256
	jp sendpage
.pagesent
	djnz .nextpage
	ld a,CMDDMAOFF
	out (GSCOM),a
	WAITGSCOMMAND .failed
	ld (.source),sp
	ld sp,(.stack)
	ei
	or a
	ret
.nextpage
	jp sendpage
.failed
	ld a,C_GRST
	out (GSCTR),a ;DMA has to be off before the stack is used again
	ld b,0
	djnz $
.stack=$+1
	ld sp,0
	ei
	scf
	ret

storedmafailure
;a = DMANOANSWERINTEST, DMAWRONGDATAINTEST or DMANOANSWERINSONG
	add a,NEOGSDMA_FAILED
	ld hl,(selecttransfermode.dmasettingaddr)
	ld (hl),a
	ret

dmaonstr
	db "DMA",0
dmafailedstr
	db "Ports (DMA failed "
.reason
	db "?)",0
nodmastr
	db "Ports",0
