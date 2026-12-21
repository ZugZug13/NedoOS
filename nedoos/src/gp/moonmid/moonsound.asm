; SPDX-License-Identifier: GPL-2.0-or-later
; MoonSound MIDI player: OPL4 wave registers
; Ported to NedoOS by Zorba (2025-10-13) from
; ALSA sound/drivers/opl4/opl4_local.h, Copyright (c) 2003 by Clemens Ladisch, used under GPL-2.0-or-later
; 2026-12-21: fixed and refactored in GP style by Claude Opus (Anthropic) in Claude Code
; License texts: LICENSES/ in the repository root

;OPL4 wave register banks: the register of a channel is the bank plus the channel number (0-23)
OPL4REGTONENUMBER = 0x08 ;wave number bits 0-7
OPL4REGFNUMBER = 0x20 ;bit 0 = wave number bit 8, bits 1-7 = F-number bits 0-6
OPL4REGOCTAVE = 0x38 ;bits 4-7 = octave, bits 0-2 = F-number bits 7-9
OPL4REGLEVEL = 0x50 ;bits 1-7 = total level, bit 0 = level direct
OPL4REGMISC = 0x68 ;key on, damp, LFO reset, output channel, pan
OPL4REGLFOVIBRATO = 0x80 ;bits 3-5 = LFO frequency, bits 0-2 = vibrato depth
OPL4REGATTACKDECAY1 = 0x98
OPL4REGLEVELDECAY2 = 0xb0
OPL4REGRELEASECORRECTION = 0xc8
OPL4REGTREMOLO = 0xe0
	assert OPL4REGLEVELDECAY2-OPL4REGATTACKDECAY1 == 0x18 && OPL4REGRELEASECORRECTION-OPL4REGLEVELDECAY2 == 0x18 && OPL4REGTREMOLO-OPL4REGRELEASECORRECTION == 0x18 ;mmidnoteon steps through these four banks

OPL4TONENUMBERBIT8 = 0x01
OPL4FNUMBERLOWMASK = 0xfe
OPL4FNUMBERHIGHMASK = 0x07
OPL4LEVELDIRECTBIT = 0x01
OPL4KEYONBIT = 0x80
OPL4LFORESETBIT = 0x20
OPL4PANMASK = 0x0f
OPL4VIBRATODEPTHMASK = 0x07

	macro opl4_write_wave
;opl4writewave without the call, for the paths that run for every note
;e = register
;d = value
;uses a
	opl4_wait
	ld a,e
	out (MOON_WREG),a
	opl4_wait
	ld a,d
	out (MOON_WDAT),a
	endm
