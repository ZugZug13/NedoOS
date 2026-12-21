; SPDX-License-Identifier: GPL-2.0-or-later AND BSD-2-Clause
; MoonSound MIDI player: channel events, voice allocation and the OPL4 voice registers
; Ported to NedoOS by Zorba (2025-10-13) from:
; RoboPlay players/src/mid.c and mid.h (as of 2025-05-05), (C) 2025 RoboSoft Inc., BSD-2-Clause,
;  https://gitlab.com/torihino/roboplay
; ALSA sound/drivers/opl4/opl4_synth.c, Copyright (c) 2003 by Clemens Ladisch, used under GPL-2.0-or-later
; ALSA sound/core/seq/seq_midi_emul.c, Copyright (C) 1999 Steve Ratcliffe (based on awe_wave.c by Takashi Iwai),
;  GPL-2.0-or-later: the controller switches, sostenuto and the RPN handling
; 2026-12-21: fixed and refactored in GP style by Claude Opus (Anthropic) in Claude Code
; License texts: LICENSES/ in the repository root

	macro mmid_channel_pointer
;e = channel
;out: hl = channel pointer
	ld a,e
	add a,a
	ld h,HIGH mmidchanneltable
	ld l,a
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	endm

	macro mmid_note_voice
;a = index in mmidnotevoices
;out: iy = sound, ix = voice
	add a,a
	add a,a
	ld d,0
	ld e,a
	ld hl,mmidnotevoices
	add hl,de
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
	push de
	pop iy
	ld e,(hl)
	inc hl
	ld d,(hl)
	push de
	pop ix
	endm


mmidinitchanneltable
;fills mmidchanneltable with the channel pointers
	ld hl,mmidchannels-MMIDCHANNEL.notestatus
	ld iy,MMIDCHANNELCOUNT
	ld bc,MMIDCHANNELSIZE
	ld de,mmidchanneltable
.loop
	ld a,l
	ld (de),a
	inc de
	ld a,h
	ld (de),a
	inc de
	add hl,bc
	dec iyl
	jr nz,.loop
	ret

mmidinitchannels
;no notes on, program 0, pitch bend range 2 semitones, volume 100, expression 127
	ld hl,mmidchannels
	ld iy,MMIDCHANNELCOUNT
	ld d,0 ;channel number
.loop
	xor a
	ld b,MMIDCHANNEL.pitchbendrange+1-MMIDCHANNEL.notestatus
.clear
	ld (hl),a
	inc hl
	djnz .clear
	inc a
	ld (hl),a ;high byte of pitchbendrange
	inc hl
	ld (hl),100 ;volume
	inc hl
	ld (hl),127 ;expression
	inc hl
	ld a,MMIDDRUMCHANNEL
	cp d
	ld a,0
	jr nz,.setdrum
	ld a,1
.setdrum
	ld (hl),a ;drumchannel
	inc hl
	inc d
	dec iyl
	jp nz,.loop
	ret

mmidinitvoices
;clears every voice and numbers them
	ld hl,mmidvoices
	ld iy,OPL4MAXWAVECHANNELS
	xor a
	ld (mmidvoicecount),a
	ld d,a
.loop
	ld (hl),d ;number
	inc hl
	ld b,MMIDVOICE-1
.clear
	ld (hl),a
	inc hl
	djnz .clear
	inc d
	dec iyl
	jp nz,.loop
	ret

smfsysexbyte
;moonmid ignores sysex
	ret

smfchannelevent
;b = status 0x80-0xef, c = data 1, d = data 2 (3-byte events), e = channel
;uses everything except ix
	ld a,b
	rrca
	rrca
	rrca
	rrca
	and 7
	ld h,a
	add a,a
	add a,h
	ld (.commandtable),a
.commandtable=$+1
	jr $
	jp mmidnoteoff
	jp mmidnoteon
	jp .ignore ;polyphonic pressure
	jp mmidcontrolchange
	jp mmidprogramchange
	jp .ignore ;channel pressure
	jp mmidpitchbend
.ignore
	ret

mmidnoteoff
;c = note, e = channel
;keys the note's voices off unless the sustain or sostenuto pedal holds the note
;uses everything except ix
	ld a,c
	and 0x7f
	ld c,a
	cpl
	ld (.status1),a
	ld (.status2),a
	ld (.status3),a
	ld (.status4),a
	ld (.status5),a
	ld (.status6),a
	push ix
	mmid_channel_pointer
	ld (.channel),hl
	push hl
	pop ix
.status1=$+2
	ld a,(ix+0)
	and 1<<MMIDNOTEONBIT
	jp z,.done
	ld a,(ix+MMIDCHANNEL.sustain)
	and a
	jr z,.checksostenuto
.status2=$+2
	ld a,(ix+0)
	or 1<<MMIDNOTERELEASEDBIT
.status3=$+2
	ld (ix+0),a
	jp .done
.checksostenuto
.status4=$+2
	ld a,(ix+0)
	bit MMIDNOTESOSTENUTOBIT,a
	jr z,.release
	or 1<<MMIDNOTERELEASEDBIT
.status5=$+2
	ld (ix+0),a
	jp .done
.release
.status6=$+2
	ld (ix+0),0
	ld ix,mmidvoices
	ld iy,OPL4MAXWAVECHANNELS
.voiceloop
	ld a,(ix+MMIDVOICE.note)
	cp c
	jr nz,.nextvoice
	ld a,(ix+MMIDVOICE.activated+0)
	or (ix+MMIDVOICE.activated+1)
	or (ix+MMIDVOICE.activated+2)
	or (ix+MMIDVOICE.activated+3)
	jr z,.nextvoice
	ld hl,(ix+MMIDVOICE.channel)
.channel=$+1
	ld de,0
	and a
	sbc hl,de
	jr nz,.nextvoice
	ld a,(ix+MMIDVOICE.active)
	or a
	jr z,$+6 ;a voice released earlier can match a later note off again
	ld hl,mmidvoicecount
	dec (hl)
	ld (ix+MMIDVOICE.active),0
	ld a,(ix+MMIDVOICE.regmisc)
	and 255^OPL4KEYONBIT
	ld (ix+MMIDVOICE.regmisc),a
	ld d,a
	ld a,OPL4REGMISC
	add a,(ix+MMIDVOICE.number)
	ld e,a
	call opl4writewave
.nextvoice
	ld de,MMIDVOICE
	add ix,de
	dec iyl
	jr nz,.voiceloop
.done
	pop ix
	ret

mmidcontrolchange
;c = controller, d = value, e = channel
;uses everything except ix
	push ix
	ld hl,.done
	push hl ;the controller handlers return through .done
	ld a,e
	ld (.sustainchannel),a
	ld (.sostenutochannel),a
	mmid_channel_pointer
	push hl
	pop ix
;controllers 64-69 and 80-83 are switches: values 64-127 become 128, 0-63 become 0
	ld a,c
	cp 64
	jp c,.notswitch
	cp 83+1
	jp nc,.notswitch
	cp 69+1
	jp c,.switch
	cp 80
	jp c,.notswitch
.switch
	ld a,0x40
	and d
	add a,a
	ld d,a
.notswitch
	ld a,MIDICCMODWHEEL
	cp c
	jp z,.modwheel
	ld a,MIDICCVOLUME
	cp c
	jp z,.volume
	ld a,MIDICCEXPRESSION
	cp c
	jp z,.expression
	ld a,MIDICCDATAENTRY
	cp c
	jp z,.dataentry
	ld a,MIDICCPAN
	cp c
	jp z,.pan
	ld a,MIDICCDATAENTRYLSB
	cp c
	jp z,.dataentrylsb
	ld a,MIDICCNRPNLSB
	cp c
	jp z,.nrpn
	ld a,MIDICCNRPNMSB
	cp c
	jp z,.nrpn
	ld a,MIDICCRPNLSB
	cp c
	jp z,.rpnlsb
	ld a,MIDICCRPNMSB
	cp c
	jp z,.rpnmsb
	ld a,MIDICCSUSTAIN
	cp c
	jp z,.sustain
	ld a,MIDICCSOSTENUTO
	cp c
	jp z,.sostenuto
	ret
.done
	pop ix
	ret

.volume
	ld (ix+MMIDCHANNEL.volume),d
	jr .updatevolume

.expression
	ld (ix+MMIDCHANNEL.expression),d
.updatevolume
;sets the level of the channel's sounding voices
	ld hl,.volumevoice
	jp mmidforchannelvoices
.volumevoice
	ld hl,(ix+MMIDVOICE.wave)
	push iy
	push hl
	pop iy
	ld a,(iy+YRW801SOUND.toneattenuate)
	ld (mmidupdatevolume.toneattenuate),a
	ld a,(iy+YRW801SOUND.volumefactor)
	ld (mmidupdatevolume.volumefactor),a
	pop iy
	jp mmidupdatevolume

.modwheel
;sets the vibrato depth of the channel's sounding voices, except on the drum channel
	ld (ix+MMIDCHANNEL.vibrato),d
	ld a,d
	ld (mmidupdatevibrato.modwheel),a
	ld hl,.modwheelvoice
	jp mmidforchannelvoices
.modwheelvoice
	ld a,(iy+MMIDCHANNEL.drumchannel)
	and a
	ret nz
	ld hl,(ix+MMIDVOICE.wave)
	push iy
	push hl
	pop iy
	ld a,(iy+YRW801SOUND.vibrato)
	pop iy
	ld (mmidupdatevibrato.wavevibrato),a
	jp mmidupdatevibrato

.pan
	ld a,MMIDDRUMCHANNEL
	cp e
	ret z
	ld a,d
	sub 0x40
	sra a
	sra a
	sra a
	ld (ix+MMIDCHANNEL.pan),a
;sets the pan of the channel's sounding voices
	ld hl,.panvoice
	jp mmidforchannelvoices
.panvoice
	ld hl,(ix+MMIDVOICE.wave)
	push iy
	push hl
	pop iy
	ld a,(iy+YRW801SOUND.pan)
	pop iy
	ld (mmidupdatepan.wavepan),a
	jp mmidupdatepan

.nrpn
	ld (ix+MMIDCHANNEL.nrpn),1
	ret

.rpnlsb
	ld (ix+MMIDCHANNEL.rpnlsb),d
	ld (ix+MMIDCHANNEL.nrpn),0
	ret

.rpnmsb
	ld (ix+MMIDCHANNEL.rpnmsb),d
	ld (ix+MMIDCHANNEL.nrpn),0
	ret

.dataentry
	ld (ix+MMIDCHANNEL.dataentrylsb),0
	ld (ix+MMIDCHANNEL.dataentrymsb),d
	jr .rpn

.dataentrylsb
	ld (ix+MMIDCHANNEL.dataentrylsb),d
.rpn
;applies the data entry value to the selected registered parameter
	ld h,0
	ld l,(ix+MMIDCHANNEL.dataentrymsb)
	srl h
	rr l
	ld h,l
	ld l,0
	rr l ;hl = msb*128
	ld a,l
	or (ix+MMIDCHANNEL.dataentrylsb)
	ld l,a
	push hl
	ld a,(ix+MMIDCHANNEL.nrpn)
	and a
	jr nz,.rpnignore
	ld a,(ix+MMIDCHANNEL.rpnmsb)
	and a
	jr nz,.rpnignore
	ld a,(ix+MMIDCHANNEL.rpnlsb)
	cp 0
	jr z,.rpnbendrange
	cp 1
	jr z,.rpnfinetuning
	cp 2
	jr z,.rpncoarsetuning
.rpnignore
	pop hl
	ret
.rpnbendrange
	pop hl
	ld (ix+MMIDCHANNEL.pitchbendrange),hl
	ret
.rpnfinetuning
	pop hl
	and a
	ld bc,8192
	sbc hl,bc
	add hl,hl ;hl >>= 7, signed
	ld l,h
	sbc a,a
	ld h,a
	ld (ix+MMIDCHANNEL.finetuning),hl
	ret
.rpncoarsetuning
	pop hl
	and a
	ld bc,8192
	sbc hl,bc
	ld (ix+MMIDCHANNEL.coarsetuning),hl
	ret

.sustain
	ld (ix+MMIDCHANNEL.sustain),d
	ld a,d
	and a
	ret nz
;pedal up: release the notes it held
	ld a,0xff
.sustainloop
	ld (.sustainstatus1),a
	ld (.sustainstatus2),a
	push af
	cpl
	ld c,a
.sustainchannel=$+1
	ld e,0
.sustainstatus1=$+2
	ld a,(ix+0)
	and 1<<MMIDNOTERELEASEDBIT
	jp z,.sustainnext
	call mmidnoteoff
.sustainstatus2=$+2
	ld (ix+0),0
.sustainnext
	pop af
	dec a
	cp 0x7f
	jr nz,.sustainloop
	ret

.sostenuto
	ld a,d
	and a
	jp z,.sostenutooff
;pedal down: mark the notes that are on
	ld a,0xff
.sostenutoonloop
	ld (.sostenutoonstatus1),a
	ld (.sostenutoonstatus2),a
	push af
.sostenutoonstatus1=$+2
	ld a,(ix+0)
	ld c,a
	and 1<<MMIDNOTEONBIT
	jp z,.sostenutoonnext
	ld a,c
	or 1<<MMIDNOTESOSTENUTOBIT
.sostenutoonstatus2=$+2
	ld (ix+0),a
.sostenutoonnext
	pop af
	dec a
	cp 0x7f
	jr nz,.sostenutoonloop
	ret
.sostenutooff
;pedal up: release the marked notes that got a note off
	ld a,0xff
.sostenutooffloop
	ld (.sostenutooffstatus1),a
	ld (.sostenutooffstatus2),a
	ld (.sostenutooffstatus3),a
	ld (.sostenutooffstatus4),a
	push af
	cpl
	ld c,a
.sostenutochannel=$+1
	ld e,0
.sostenutooffstatus1=$+2
	bit MMIDNOTESOSTENUTOBIT,(ix+0)
	jp z,.sostenutooffnext
.sostenutooffstatus2=$+2
	res MMIDNOTESOSTENUTOBIT,(ix+0)
.sostenutooffstatus3=$+2
	bit MMIDNOTERELEASEDBIT,(ix+0)
	jp z,.sostenutooffnext
	call mmidnoteoff
.sostenutooffstatus4=$+2
	ld (ix+0),0
.sostenutooffnext
	pop af
	dec a
	cp 0x7f
	jr nz,.sostenutooffloop
	ret

mmidprogramchange
;c = program, e = channel
	mmid_channel_pointer
	ld a,c
	and 0x7f
	ld (hl),a ;MMIDCHANNEL.instrument
	ret

mmidpitchbend
;c = value bits 0-6, d = value bits 7-13, e = channel
;updates the pitch of the channel's sounding voices
;uses everything except ix
	push ix
	mmid_channel_pointer
	push hl
	pop ix
	ld h,0
	ld l,d
	srl h
	rr l
	ld h,l
	ld l,0
	rr l ;hl = d*128
	ld a,l
	or c
	ld l,a
	ld bc,8192
	and a
	sbc hl,bc
	ld (ix+MMIDCHANNEL.pitchbend),hl
	ld hl,mmidupdatepitch
	call mmidforchannelvoices
	pop ix
	ret

mmidforchannelvoices
;ix = channel, hl = routine
;calls the routine with ix = voice, iy = channel for every sounding voice of the channel
;the routine may change everything except ix and iy
;uses everything except ix
	ld (.routine),hl
	ld (.channel),ix
	ld (.channel2),ix
	push ix
	ld ix,mmidvoices
	ld b,OPL4MAXWAVECHANNELS
.loop
	ld a,(ix+MMIDVOICE.active)
	and a
	jr z,.next
	ld hl,(ix+MMIDVOICE.channel)
.channel=$+1
	ld de,0
	and a
	sbc hl,de
	jr nz,.next
	push bc
.channel2=$+2
	ld iy,0
.routine=$+1
	call 0
	pop bc
.next
	ld de,MMIDVOICE
	add ix,de
	djnz .loop
	pop ix
	ret

mmidnoteon
;c = note, d = velocity, e = channel
;starts a voice for each of the first two regions that contain the note; velocity 0 is a note off
;uses everything except ix
	ld a,d
	and 0x7f
	jp z,mmidnoteoff
	ld (.velocity),a
	ld a,c
	and 0x7f
	ld (.note),a
	cpl
	ld (.status),a
	push ix
	mmid_channel_pointer
	ld (.channel),hl
	push hl
	pop ix
.status=$+2
	ld (ix+0),1<<MMIDNOTEONBIT
	ld a,(ix+MMIDCHANNEL.vibrato)
	ld (mmidupdatevibrato.modwheel),a
	xor a
	ld (mmidnotevoicecount),a
	ld hl,mmidnotevoices
	ld (mmidnotevoiceptr),hl
	ld a,(ix+MMIDCHANNEL.drumchannel)
	and a
	jr z,.melodic
;the drum regions are one per key, 0x23-0x52
	ld hl,mmidinstruments+0x80*2
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	ld a,c
	cp 0x23
	jp c,.done
	cp 0x53
	jp nc,.done
	sub 0x23
	ld d,0
	ld e,a
	ex de,hl
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,de
	inc hl
	inc hl ;YRW801REGION.sound
	ld de,(mmidnotevoiceptr)
	ld a,l
	ld (de),a
	inc de
	ld a,h
	ld (de),a
	ld hl,(mmidnotevoiceptr)
	ld de,4
	add hl,de
	ld (mmidnotevoiceptr),hl
	ld hl,mmidnotevoicecount
	inc (hl)
	jr .startvoices
.melodic
	ld a,(ix+MMIDCHANNEL.instrument)
	add a,a
	ld d,0
	ld e,a
	ld hl,mmidinstruments
	add hl,de
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
.regionloop
	ld a,(hl)
	cp 0xff
	jr z,.startvoices
	cp c
	jr z,.keyminmatch
	jr c,.checkkeymax
	ld de,YRW801REGION
	add hl,de
	jr .regionloop
.checkkeymax
	inc hl
	ld a,(hl)
	cp c
	jr z,.keymaxmatch
	jr nc,.keymaxmatch
	ld de,YRW801REGION-1
	add hl,de
	jr .regionloop
.keyminmatch
	inc hl
.keymaxmatch
	inc hl
	ld de,(mmidnotevoiceptr)
	ld a,l
	ld (de),a
	inc de
	ld a,h
	ld (de),a
	push hl
	ld hl,(mmidnotevoiceptr)
	ld de,4
	add hl,de
	ld (mmidnotevoiceptr),hl
	ld hl,mmidnotevoicecount
	inc (hl)
	pop hl
	ld de,YRW801SOUND
	add hl,de
	ld a,(mmidnotevoicecount)
	cp 2
	jr nc,.startvoices
	jr .regionloop
.startvoices
	ld a,(mmidnotevoicecount)
	and a
	jp z,.done
	ld (.count1),a
	ld (.count2),a
	ld (.count3),a
	ld (.count4),a
	xor a
.getvoiceloop
	push af
	add a,a
	add a,a
	ld d,0
	ld e,a
	ld hl,mmidnotevoices
	add hl,de
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
	push de ;sound
	push hl
	call mmidgetvoice
	pop hl
	ld a,ixl
	ld (hl),a
	inc hl
	ld a,ixh
	ld (hl),a
	ld a,(ix+MMIDVOICE.active)
	or a
	jr nz,$+6 ;a stolen voice stays counted
	ld hl,mmidvoicecount
	inc (hl)
	ld (ix+MMIDVOICE.active),1
	ld hl,(smfplayer.tickcounter+0)
	ld (ix+MMIDVOICE.activated+0),hl
	ld hl,(smfplayer.tickcounter+2)
	ld (ix+MMIDVOICE.activated+2),hl
.channel=$+1
	ld de,0
	ld (ix+MMIDVOICE.channel),de
.note=$+3
	ld (ix+MMIDVOICE.note),0
.velocity=$+3
	ld (ix+MMIDVOICE.velocity),0
	pop hl
	ld (ix+MMIDVOICE.wave),hl
	pop af
	inc a
.count1=$+1
	cp 0
	jr nz,.getvoiceloop
;the wave number, then what can be set while the OPL4 loads the wave header
	xor a
.setwaveloop
	push af
	mmid_note_voice
	ld a,(iy+YRW801SOUND.pan)
	ld (mmidupdatepan.wavepan),a
	ld a,(iy+YRW801SOUND.toneattenuate)
	ld (mmidupdatevolume.toneattenuate),a
	ld a,(iy+YRW801SOUND.volumefactor)
	ld (mmidupdatevolume.volumefactor),a
	ld hl,(iy+YRW801SOUND.tone)
	push hl
	ld a,h
	and OPL4TONENUMBERBIT8
	ld (ix+MMIDVOICE.regfnumber),a
	ld d,a
	ld a,(ix+MMIDVOICE.number)
	add a,OPL4REGFNUMBER
	ld e,a
	call opl4writewave
	pop hl
	ld d,l
	ld a,(ix+MMIDVOICE.number)
	add a,OPL4REGTONENUMBER
	ld e,a
	call opl4writewave ;starts loading the wave header
	ld (ix+MMIDVOICE.regmisc),OPL4LFORESETBIT
	ld hl,(ix+MMIDVOICE.channel)
	push hl
	pop iy
	call mmidupdatepan
	call mmidupdatepitch
	ld (ix+MMIDVOICE.leveldirect),OPL4LEVELDIRECTBIT
	call mmidupdatevolume
	pop af
	inc a
.count2=$+1
	cp 0
	jp nz,.setwaveloop
.waitload
	in a,(MOON_STAT)
	and 0x02
	jr nz,.waitload
;envelope, tremolo and vibrato from the sound
	xor a
.envelopeloop
	push af
	mmid_note_voice
	ld h,(ix+MMIDVOICE.number)
	ld a,(iy+YRW801SOUND.vibrato)
	ld (mmidupdatevibrato.wavevibrato),a
	ld d,(iy+YRW801SOUND.regattackdecay1)
	ld a,OPL4REGATTACKDECAY1
	add a,h
	ld e,a
	call opl4writewave
	ld d,(iy+YRW801SOUND.regleveldecay2)
	ld a,OPL4REGLEVELDECAY2
	add a,h
	ld e,a
	call opl4writewave
	ld d,(iy+YRW801SOUND.regreleasecorrection)
	ld a,OPL4REGRELEASECORRECTION
	add a,h
	ld e,a
	call opl4writewave
	ld d,(iy+YRW801SOUND.regtremolo)
	ld a,OPL4REGTREMOLO
	add a,h
	ld e,a
	call opl4writewave
	ld a,(iy+YRW801SOUND.reglfovibrato)
	ld (ix+MMIDVOICE.reglfovibrato),a
	push hl
	ld hl,(ix+MMIDVOICE.channel)
	push hl
	pop iy
	ld a,(iy+MMIDCHANNEL.drumchannel)
	and a
	call z,mmidupdatevibrato
	pop hl
	pop af
	inc a
.count3=$+1
	cp 0
	jr nz,.envelopeloop
	xor a
.keyonloop
	push af
	mmid_note_voice
	ld a,(ix+MMIDVOICE.regmisc)
	and 0x1f ;clears key on, damp and LFO reset
	or OPL4KEYONBIT
	ld (ix+MMIDVOICE.regmisc),a
	ld d,a
	ld a,OPL4REGMISC
	add a,(ix+MMIDVOICE.number)
	ld e,a
	call opl4writewave
	pop af
	inc a
.count4=$+1
	cp 0
	jr nz,.keyonloop
.done
	pop ix
	ret

mmidupdatevibrato
;ix = voice; the caller sets .modwheel and .wavevibrato
;depth = sound vibrato + (7 - sound vibrato)*mod wheel/128
;uses everything except ix
	ld hl,7
	ld d,0
.wavevibrato=$+1
	ld e,0
	push de
	and a
	sbc hl,de
	ex de,hl
.modwheel=$+1
	ld a,0
	and 0x7f
	ld hl,0
	ld c,0
	call uintmul16by8
	add hl,hl ;hl >>= 7, signed
	ld l,h
	sbc a,a
	ld h,a
	pop de
	add hl,de
	ld a,l
	and OPL4VIBRATODEPTHMASK
	ld l,a
	ld a,(ix+MMIDVOICE.reglfovibrato)
	and 255^OPL4VIBRATODEPTHMASK
	or l
	ld (ix+MMIDVOICE.reglfovibrato),a
	ld d,a
	ld a,OPL4REGLFOVIBRATO
	add a,(ix+MMIDVOICE.number)
	ld e,a
	jp opl4writewave

mmidupdatepan
;ix = voice, iy = channel; the caller sets .wavepan
;pan = sound pan + channel pan (not on the drum channel), clamped to -7..7
;uses a, de
.wavepan=$+1
	ld d,0
	ld a,(iy+MMIDCHANNEL.drumchannel)
	and a
	jr nz,.clamp
	ld a,(iy+MMIDCHANNEL.pan)
	add a,d
	ld d,a
.clamp
	bit 7,d
	ld a,d
	jr nz,.negative
	cp 8
	jr c,.write
	ld a,7
	jr .write
.negative
	cp -7
	jr nc,.write
	ld a,-7
.write
	and OPL4PANMASK
	ld d,a
	ld a,(ix+MMIDVOICE.regmisc)
	and 255^OPL4PANMASK
	or d
	ld (ix+MMIDVOICE.regmisc),a
	ld d,a
	ld a,(ix+MMIDVOICE.number)
	add a,OPL4REGMISC
	ld e,a
	jp opl4writewave

mmidupdatepitch
;ix = voice, iy = channel
;pitch in 100/128 cents = (note-60)*128*key scaling/100 (0 on the drum channel) + 60*128 + pitch offset
; + coarse tuning (not on the drum channel) + fine tuning + pitch bend*bend range/8192
;uses everything except ix, iy
	push ix
	ld hl,(ix+MMIDVOICE.wave)
	ld a,h
	or l
	jp z,.nowave
	push hl
	pop ix
	ld a,(ix+YRW801SOUND.keyscaling)
	ld hl,(ix+YRW801SOUND.pitchoffset)
	jp .setwave
.nowave
	ld a,100
	ld hl,0
.setwave
	ld (.keyscaling),a
	ld (.pitchoffset),hl
	pop ix
	ld a,(iy+MMIDCHANNEL.drumchannel)
	and a
	ld de,0
	ld h,d
	ld l,e
	jp nz,.drum
	ld l,(ix+MMIDVOICE.note)
	and a
	ld bc,60
	sbc hl,bc
	srl h
	rr l
	ld h,l
	ld l,0
	rr l ;hl = (note-60)*128
	bit 7,h
	jp z,.drum
	dec de ;dehl = sign extended hl
.drum
.keyscaling=$+1
	ld a,0
	cp 100
	jp z,.scaled
;dehl = dehl*key scaling/100, rounded down
	push de
	pop bc
	ex de,hl
	push ix
	call uintmul32by8
	push hl,ix
	pop hl,de
	bit 7,b
	jp z,.positive
	ld a,h
	cpl
	ld h,a
	ld a,l
	cpl
	ld l,a
	ld a,d
	cpl
	ld d,a
	ld a,e
	cpl
	ld e,a
	ld c,100
	call uintdiv32by8
	ld a,h
	cpl
	ld h,a
	ld a,l
	cpl
	ld l,a
	ld a,d
	cpl
	ld d,a
	ld a,e
	cpl
	ld e,a
	jp .divided
.positive
	ld c,100
	call uintdiv32by8
.divided
	pop ix
.scaled
	ld bc,60*128
	add hl,bc
	ld bc,0
	ex de,hl
	adc hl,bc
	ex de,hl
.pitchoffset=$+1
	ld bc,0
	add hl,bc
	ld bc,0
	ex de,hl
	adc hl,bc
	ex de,hl
	ld a,(iy+MMIDCHANNEL.drumchannel)
	and a
	jp nz,.nocoarsetuning
	ld bc,(iy+MMIDCHANNEL.coarsetuning)
	add hl,bc
	ld bc,0
	ex de,hl
	adc hl,bc
	ex de,hl
.nocoarsetuning
	ld bc,(iy+MMIDCHANNEL.finetuning)
	add hl,bc
	ld bc,0
	ex de,hl
	adc hl,bc
	ex de,hl
	ld bc,(iy+MMIDCHANNEL.pitchbend)
	ld a,b
	or c
	jp z,.clamp
	push de
	push hl
	ld de,(iy+MMIDCHANNEL.pitchbendrange)
	call intmul16
	exx
	ld de,0
	ld hl,0x2000
	exx
	push ix,iy
	call uintdiv32
	pop iy,ix
	pop de
	add hl,de ;only hl matters from the clamp on
	pop de
.clamp
	bit 7,h
	jp nz,.negative
	ld a,h
	cp 0x60
	jp c,.split
	ld hl,0x5fff
	jp .split
.negative
	ld hl,0
.split
	ld de,0x600
	ld a,h
	ld c,l
	call uintdiv16 ;c = octave+8, hl = pitch within the octave
	ld a,c
	sub 8
	add a,a
	add a,a
	add a,a
	add a,a
	ld (.octave),a
	add hl,hl
	ld de,mmidpitchtable
	add hl,de
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a ;F-number
	push hl
	add hl,hl ;hl >>= 7, signed
	ld l,h
	sbc a,a
	ld h,a
	ld a,l
	and OPL4FNUMBERHIGHMASK
	ld d,a
.octave=$+1
	ld a,0
	or d
	ld d,a
	ld a,OPL4REGOCTAVE
	add a,(ix+MMIDVOICE.number)
	ld e,a
	call opl4writewave
	pop hl
	ld a,l
	add a,a
	and OPL4FNUMBERLOWMASK
	ld d,a
	ld a,(ix+MMIDVOICE.regfnumber)
	and OPL4TONENUMBERBIT8
	or d
	ld (ix+MMIDVOICE.regfnumber),a
	ld d,a
	ld a,OPL4REGFNUMBER
	add a,(ix+MMIDVOICE.number)
	ld e,a
	jp opl4writewave

mmidupdatevolume
;ix = voice; the caller sets .toneattenuate and .volumefactor
;attenuation = 0x7f - (0x7f - sound attenuation - the volume, expression and velocity attenuations)*volume factor/0xfe
; - volume boost, clamped to 0..0x7e
;uses everything except ix
	ld d,0
.toneattenuate=$+1
	ld e,0
	push ix
	ld hl,(ix+MMIDVOICE.channel)
	push hl
	pop ix
	ld l,(ix+MMIDCHANNEL.volume)
	ld h,HIGH mmidvolumetable
	ld a,e
	add a,(hl)
	ld e,a
	ld a,d
	adc a,0
	ld d,a
	ld l,(ix+MMIDCHANNEL.expression)
	ld a,e
	add a,(hl)
	ld e,a
	ld a,d
	adc a,0
	ld d,a
	pop ix
	ld l,(ix+MMIDVOICE.velocity)
	ld a,e
	add a,(hl)
	ld e,a
	ld a,d
	adc a,0
	ld d,a
	ld hl,0x7f
	and a
	sbc hl,de
	ld b,h ;bit 7 = sign of 0x7f - attenuation
	bit 7,h
	jr z,.positive
	xor a
	sub l
	ld l,a
	sbc a,a
	sub h
	ld h,a
.positive
	ex de,hl
.volumefactor=$+1
	ld a,0
	ld hl,0
	ld c,0
	call uintmul16by8
	ld e,a
	ld c,0xfe
	push bc
	call uintdiv24by8 ;hl = |0x7f - attenuation|*volume factor/0xfe, rounded toward 0
	pop bc
	ex de,hl
	ld hl,0x7f
	bit 7,b
	jr nz,.add
	and a
	sbc hl,de
	jr .boost
.add
	add hl,de
.boost
	ld de,MMIDVOLUMEBOOST
	and a
	sbc hl,de
	bit 7,h
	jr nz,.negative
	ld a,h
	or a
	jr nz,.max
	ld a,l
	cp 0x7f
	jr c,.write
.max
	ld a,0x7e
	jr .write
.negative
	xor a
.write
	add a,a
	or (ix+MMIDVOICE.leveldirect)
	ld d,a
	ld a,OPL4REGLEVEL
	add a,(ix+MMIDVOICE.number)
	ld e,a
	call opl4writewave
	ld (ix+MMIDVOICE.leveldirect),0
	ret

mmidgetvoice
;out: ix = the free voice that started first, or else the sounding voice that started first, keyed off
;uses everything
	ld hl,0
	ld (mmidfreevoice),hl ;none yet
	ld ix,mmidvoices
	ld (mmidoldestvoice),ix
	ld bc,OPL4MAXWAVECHANNELS
.loop
	ld a,(ix+MMIDVOICE.active)
	and a
	jr z,.free
	ld iy,(mmidoldestvoice)
	and a
	ld l,(ix+MMIDVOICE.activated+0)
	ld h,(ix+MMIDVOICE.activated+1)
	ld e,(iy+MMIDVOICE.activated+0)
	ld d,(iy+MMIDVOICE.activated+1)
	sbc hl,de
	ld l,(ix+MMIDVOICE.activated+2)
	ld h,(ix+MMIDVOICE.activated+3)
	ld e,(iy+MMIDVOICE.activated+2)
	ld d,(iy+MMIDVOICE.activated+3)
	sbc hl,de
	jr nc,.next
	ld (mmidoldestvoice),ix
	jp .next
.free
	ld hl,(mmidfreevoice)
	ld a,h
	or l
	jr z,.takefree
	push hl
	pop iy
	and a
	ld l,(ix+MMIDVOICE.activated+0)
	ld h,(ix+MMIDVOICE.activated+1)
	ld e,(iy+MMIDVOICE.activated+0)
	ld d,(iy+MMIDVOICE.activated+1)
	sbc hl,de
	ld l,(ix+MMIDVOICE.activated+2)
	ld h,(ix+MMIDVOICE.activated+3)
	ld e,(iy+MMIDVOICE.activated+2)
	ld d,(iy+MMIDVOICE.activated+3)
	sbc hl,de
	jr nc,.next
.takefree
	ld (mmidfreevoice),ix
.next
	ld de,MMIDVOICE
	add ix,de
	dec c
	jp nz,.loop
	ld hl,(mmidfreevoice)
	ld a,h
	or l
	jr z,.steal
	push hl
	pop ix
	ret
.steal
	ld ix,(mmidoldestvoice)
	xor a
	ld (ix+MMIDVOICE.activated+0),a
	ld (ix+MMIDVOICE.activated+1),a
	ld (ix+MMIDVOICE.activated+2),a
	ld (ix+MMIDVOICE.activated+3),a
	ld a,(ix+MMIDVOICE.regmisc)
	and 255^OPL4KEYONBIT
	ld (ix+MMIDVOICE.regmisc),a
	ld d,a
	ld a,(ix+MMIDVOICE.number)
	add a,OPL4REGMISC
	ld e,a
	jp opl4writewave
