; SPDX-License-Identifier: GPL-2.0-or-later AND BSD-2-Clause
; MoonSound MIDI player: constants and record layouts
; Ported to NedoOS by Zorba (2025-10-13) from:
; RoboPlay players/src/mid.c and mid.h (as of 2025-05-05), (C) 2025 RoboSoft Inc., BSD-2-Clause,
;  https://gitlab.com/torihino/roboplay
; ALSA sound/drivers/opl4/opl4_synth.c and yrw801.c, Copyright (c) 2003 by Clemens Ladisch, used under GPL-2.0-or-later
; ALSA sound/core/seq/seq_midi_emul.c and include/sound/seq_midi_emul.h, Copyright (C) 1999 Steve Ratcliffe (based on awe_wave.c by Takashi Iwai),
;  GPL-2.0-or-later: the note status bits and the RPN fields
; 2026-12-21: fixed and refactored in GP style by Claude Opus (Anthropic) in Claude Code
; License texts: LICENSES/ in the repository root

MIDICCMODWHEEL = 1
MIDICCDATAENTRY = 6
MIDICCVOLUME = 7
MIDICCPAN = 10
MIDICCEXPRESSION = 11
MIDICCDATAENTRYLSB = 38
MIDICCSUSTAIN = 64
MIDICCSOSTENUTO = 66
MIDICCNRPNLSB = 98
MIDICCNRPNMSB = 99
MIDICCRPNLSB = 100
MIDICCRPNMSB = 101

;bits of MMIDCHANNEL.notestatus
MMIDNOTEONBIT = 0
MMIDNOTERELEASEDBIT = 1 ;note off received while the sustain or sostenuto pedal holds the note
MMIDNOTESOSTENUTOBIT = 2 ;the note was on when the sostenuto pedal went down

MMIDORDERHOLE = 255 ;in mmidvoiceorder: the voice has started again; mmidgetvoice finds holes with inc a

;a YRW801 sound, the part of a region after its key range (yrw801imap_robo.asm)
	struct YRW801SOUND
tone ds 2 ;bits 0-8 = wave number
pitchoffset ds 2 ;signed, 100/128 cents
keyscaling ds 1 ;percent, 100 = one semitone per key
pan ds 1 ;signed, -7..7
vibrato ds 1 ;vibrato depth with the mod wheel at 0
toneattenuate ds 1
volumefactor ds 1 ;0xfe = full scale
reglfovibrato ds 1 ;register values for the banks OPL4REGLFOVIBRATO..OPL4REGTREMOLO
regattackdecay1 ds 1
regleveldecay2 ds 1
regreleasecorrection ds 1
regtremolo ds 1
	ends
	assert YRW801SOUND.tone == 0 && YRW801SOUND.pitchoffset == 2 && YRW801SOUND.keyscaling == 4 && YRW801SOUND.volumefactor == YRW801SOUND.toneattenuate+1 ;mmidupdatepitch and mmidupdatevolume read them in order
	assert YRW801SOUND.regtremolo == YRW801SOUND.reglfovibrato+4 ;mmidnoteon writes the last four in a loop

	struct YRW801REGION
keymin ds 1 ;0xff ends the region list of an instrument
keymax ds 1
sound YRW801SOUND
	ends

;the channel pointers in mmidchanneltable point at .instrument; note n has its status at .notestatus+127-n,
;so it is (ix+(n xor 255)) relative to the pointer
	struct MMIDCHANNEL,-128
notestatus ds 128
instrument ds 1
vibrato ds 1 ;mod wheel
pitchbend ds 2 ;signed, -8192..8191
coarsetuning ds 2 ;signed, 100/128 cents
finetuning ds 2 ;signed, 100/128 cents
pitchadjust ds 2 ;signed, 100/128 cents: both tunings and the pitch bend, kept by mmidupdatepitchadjust
rpnmsb ds 1
rpnlsb ds 1
dataentrymsb ds 1
dataentrylsb ds 1
nrpn ds 1 ;1 after CC 98/99: data entry goes to a non-registered parameter, which is ignored
sustain ds 1
pan ds 1 ;signed, -8..7
pitchbendrange ds 2 ;100/128 cents
volume ds 1
expression ds 1
drumchannel ds 1
	ends
MMIDCHANNELSIZE = MMIDCHANNEL-MMIDCHANNEL.notestatus ;with a start offset, MMIDCHANNEL is the end offset
	assert MMIDCHANNELSIZE%32 != 0 ;no two channels share the low byte of their pointer, mmidforchannelvoices compares only that
	assert MMIDCHANNEL.instrument == 0 ;mmidprogramchange writes through the channel pointer
	assert MMIDCHANNEL.volume == MMIDCHANNEL.pitchbendrange+2 && MMIDCHANNEL.expression == MMIDCHANNEL.volume+1 && MMIDCHANNEL.drumchannel == MMIDCHANNEL.expression+1 && MMIDCHANNEL.drumchannel+1 == MMIDCHANNEL ;mmidinitchannels writes them in order

	struct MMIDVOICE
number ds 1 ;OPL4 wave channel
active ds 1
activated ds 4 ;tick counter at the note start, 0 = never used
channel ds 2 ;MMIDCHANNEL pointer
wave ds 2 ;YRW801SOUND pointer
note ds 1
velocity ds 1
leveldirect ds 1
regfnumber ds 1 ;last values of the registers
regmisc ds 1
reglfovibrato ds 1
	ends
	assert MMIDVOICE == 16 && OPL4MAXWAVECHANNELS <= 32 ;mmid_voice_pointer
	assert MMIDVOICE.number == 0 && MMIDVOICE.active == 1 && MMIDVOICE.activated == 2 && MMIDVOICE.channel == 6 && MMIDVOICE.wave == 8 && MMIDVOICE.note == 10 && MMIDVOICE.velocity == 11 ;mmidgetvoice, mmidnoteon and mmidnoteoff step from one to the next with inc l and dec l
