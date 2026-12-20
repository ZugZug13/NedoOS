; MIDI UART connected to AY/YM2608 IOA port bit 2, set up by startup (setupmidiuart)
; midsendbyte is cycle-counted, so it lives in gp.com's page 0x0000: the player page at 0x4000 can be contended
;
; What changes the timing on ZX Evolution, from the FPGA sources (pentevo fpga/baseconf/trunk):
; - contention: only at 3.5 MHz, in the 48K/128K rasters, on picture lines, for 0x4000-0x7FFF
;   (also 0xC000 with an odd 7FFD page in 128K) and for even ports
;   z80/zclock.v:276-282 contend_addr/contend_wait, z80/zclock.v:267 iorq_n_a, video/video_sync_h.v:264-273 contend
; - 14 MHz: every RAM read that misses a one-word cache waits for DRAM, +2..+6 28 MHz clocks depending on the DRAM phase
;   z80/zmem.v:231 cache_hit (za[15:1]), :241 dram_beg, :249-262 wait tables, :300 cpu_stall, top.v:396 zclk_stall
;   so a loop's speed depends on its address parity, see the align before midsendbyte
; - 14 MHz: OUT to an external port gets a fixed wait, z80/zclock.v:166-191 io_wait
; - 3.5/7 MHz: the CPU waits only when the arbiter must give the cycle to video, dram/arbiter.v:263-293 cpu_next;
;   video takes cycles only on picture lines, video/video_fetch.v:64-68 video_go
; - the raster changes only the frame length (video/video_top.v:65-68), TV/VGA only the output (video/video_outmux.v:54-58),
;   so startup's detectcpuspeed compares the wait loop at turbo and at 3.5 MHz instead of trusting a frame rate
; - NedoOS turbo is 14 MHz, noturbo 3.5 MHz: top.v:397 turbo = {atm_turbo,~peff7[4]}, z80/zports.v:851-854 atm_turbo from port xx77 bit 3

BAUD_RATE = 31250
WAIT_LOOP_TSTATES = 14
SPINCOUNT_3_5MHZ = 3500000/(BAUD_RATE*WAIT_LOOP_TSTATES) ;wait_32us counts per bit at 3.5 MHz

	assert SPINCOUNT_3_5MHZ == 8 ;detectcpuspeed in startup.asm multiplies by it with shifts

	macro wait_32us reducebytstates
	ld a,(waitspincount)
	add a,-(20+reducebytstates+7)/14
.loop	dec a
	jp z,.done
	dec a
	jp z,.done
	dec a
	jp z,.done
	dec a
	jp nz,.loop
.done   ;that's all, folks
	endm

midinitport
.callturnturbooff
	ld hl,turnturbooff
	ld bc,(midsendbyte.regaddr)
.ymselector=$+1
	ld a,%11111110
	out (c),a
	ld a,7
	out (c),a
	ld bc,(midsendbyte.dataddr)
	ld a,0xfc
	out (c),a
	ret

;at 14 MHz ZX Evolution's one-word cache makes the wait loops' timing depend on their address parity
;here midsendbyte always starts at a deterministic address parity, so MidiUartDelayOverride values don't drift between builds
	align 2
waitspincount
	db 0

midsendbyte
;d = data
	di
.regaddr=$+1
	ld bc,0xfffd
	ld a,14
	out (c),a
.dataddr=$+1
	ld bc,0xbffd
	ld a,%11111010
	out (c),a
	wait_32us 42
	scf
	rr d
.loop	sbc a,a
	and %00000100
	add a,%11111010
	out (c),a
.bitwait ;startup's measurewaitloop times a copy of this wait at the same address parity, the CPU's one-word cache at 14 MHz makes it matter
	wait_32us 48
	srl d
	jp nz,.loop
	nop
	nop
	nop
	ld a,%11111110
	out (c),a
	wait_32us 0
	ei
	ret

	assert $ <= PLAYERSTART ;the cycle-counted code and its spin count must stay out of the contended page at 0x4000
