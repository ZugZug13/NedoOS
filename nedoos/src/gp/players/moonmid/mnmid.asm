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

	macro mmid_voice_pointer
;a = voice number
;out: hl = voice
	add a,a
	add a,a
	add a,a
	add a,a ;only this one can carry
	ld l,a
	ld a,HIGH mmidvoices
	adc a,0
	ld h,a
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
;clears and numbers every voice; as none has a start, all of them count as started at tick 0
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
	ld hl,mmidvoiceorder
	ld (mmidorderfree),hl
	ld (mmidorderoldest),hl
	ld b,OPL4MAXWAVECHANNELS
.orderloop
	ld (hl),MMIDORDERHOLE
	inc l
	djnz .orderloop
	ld hl,mmidstarted
	ld b,OPL4MAXWAVECHANNELS
.startedloop
	ld (hl),1
	inc l
	djnz .startedloop
	ld a,OPL4MAXWAVECHANNELS
	ld (mmidstartedcount),a
	ld h,b
	ld l,b
	ld (mmidordertick+0),hl
	ld (mmidordertick+2),hl
	ret

smfsysexbyte
;moonmid ignores sysex
	ret

smfdrumchannel
;d = 0 for a melodic channel, otherwise a drum channel, e = channel
;notes that sound already keep their sound
;keeps bc, d, ix, iy
	mmid_channel_pointer
	ld a,l
	add a,MMIDCHANNEL.drumchannel
	ld l,a
	adc a,h
	sub l
	ld h,a
	ld (hl),d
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
;uses everything except ix, iy
	push ix
	mmid_channel_pointer
	push hl
	pop ix
	ld a,c
	and 0x7f
	ld c,a
	cpl
	ld e,a
	ld d,0xff
	add hl,de ;the note's status
	ld a,(hl)
	bit MMIDNOTEONBIT,a
	jr z,.done
	ld b,a
	ld a,(ix+MMIDCHANNEL.sustain)
	or a
	jr nz,.hold
	bit MMIDNOTESOSTENUTOBIT,b
	jr z,.release
.hold
	set MMIDNOTERELEASEDBIT,b
	ld (hl),b
	jr .done
.release
	ld (hl),0
	ld hl,mmidvoices+MMIDVOICE.note
	ld de,MMIDVOICE
	ld b,OPL4MAXWAVECHANNELS/4
	assert OPL4MAXWAVECHANNELS%4 == 0
	ld a,c
.voiceloop
	dup 4
	cp (hl)
	call z,.samenote
	add hl,de
	edup
	djnz .voiceloop
.done
	pop ix
	ret
.samenote
;keeps a, bc, de, hl
	push hl
	dec l
	dec l
	dec l
	ld a,(hl) ;MMIDVOICE.channel
	cp ixh
	jr nz,.skipvoice
	dec l
	ld a,(hl)
	cp ixl
	jr nz,.skipvoice
	dec l
	ld a,(hl) ;MMIDVOICE.activated
	dec l
	or (hl)
	dec l
	or (hl)
	dec l
	or (hl)
	jr z,.skipvoice
	dec l
	ld a,(hl) ;MMIDVOICE.active
	or a
	jr z,.keyoff ;a voice released earlier can match a later note off again
	ld (hl),0
	ld a,(mmidvoicecount)
	dec a
	ld (mmidvoicecount),a
	ld a,mmidvoiceorder%256
	ld (mmidorderfree),a ;the free voice may come before the ones found sounding
.keyoff
	dec l
	ld a,(hl) ;MMIDVOICE.number
	add a,OPL4REGMISC
	ld e,a
	ld a,l
	add a,MMIDVOICE.regmisc
	ld l,a
	ld a,(hl)
	and 255^OPL4KEYONBIT
	ld (hl),a
	ld d,a
	opl4_write_wave
	ld de,MMIDVOICE
.skipvoice
	pop hl
	ld a,c
	ret
mmidcontrolchange
;c = controller, d = value, e = channel
;uses everything except ix
	push ix
	ld hl,.done
	push hl ;the controller handlers return through .done
	mmid_channel_pointer
	push hl
	pop ix
;the most frequent controllers come first
	ld a,c
	cp MIDICCVOLUME
	jp z,.volume
	cp MIDICCEXPRESSION
	jp z,.expression
	cp MIDICCMODWHEEL
	jp z,.modwheel
	cp MIDICCPAN
	jp z,.pan
	cp MIDICCSUSTAIN
	jp z,.sustain
	cp MIDICCDATAENTRY
	jp z,.dataentry
	cp MIDICCDATAENTRYLSB
	jp z,.dataentrylsb
	cp MIDICCSOSTENUTO
	jp z,.sostenuto
	cp MIDICCNRPNLSB
	ret c
	jp z,.nrpn
	cp MIDICCNRPNMSB
	jp z,.nrpn
	cp MIDICCRPNLSB
	jp z,.rpnlsb
	cp MIDICCRPNMSB
	jp z,.rpnmsb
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
	ld hl,mmidupdatevolume
	jp mmidforchannelvoices

.modwheel
;sets the vibrato depth of the channel's sounding voices, except on the drum channel
	ld (ix+MMIDCHANNEL.vibrato),d
	ld a,(ix+MMIDCHANNEL.drumchannel)
	or a
	ret nz
	ld hl,mmidupdatevibrato
	jp mmidforchannelvoices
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
	ld hl,mmidupdatepan
	jp mmidforchannelvoices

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
	jp mmidupdatepitchadjust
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
	jp mmidupdatepitchadjust
.rpncoarsetuning
	pop hl
	and a
	ld bc,8192
	sbc hl,bc
	ld (ix+MMIDCHANNEL.coarsetuning),hl
	jp mmidupdatepitchadjust

.sustain
;values 64-127 are pedal down, 0-63 pedal up
	ld a,d
	and 0x40
	ld (ix+MMIDCHANNEL.sustain),a
	ret nz
;pedal up: release the notes it held
	ld a,e
	ld (.sustainchannel),a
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
;values 64-127 are pedal down, 0-63 pedal up
	bit 6,d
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
	ld a,e
	ld (.sostenutochannel),a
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
	call mmidupdatepitchadjust
	ld hl,mmidupdatepitch
	call mmidforchannelvoices
	pop ix
	ret

mmidforchannelvoices
;ix = channel, hl = routine
;calls the routine with ix = voice, iy = channel for every sounding voice of the channel
;the routine may change everything except ix and iy
;uses everything except ix
	ld a,(mmidvoicecount)
	or a
	ret z
	ld c,a ;sounding voices left
	ld (.routine),hl
	push ix
	push ix
	pop iy
	ld hl,mmidvoices+MMIDVOICE.active
	ld de,MMIDVOICE
	ld b,OPL4MAXWAVECHANNELS
.loop
	ld a,(hl)
	or a
	jr nz,.active
.next
	add hl,de
	djnz .loop
.done
	pop ix
	ret
.active
	ld a,l
	add a,MMIDVOICE.channel-MMIDVOICE.active
	ld l,a
	ld a,(hl) ;the low byte identifies the channel
	cp iyl
	ld a,l
	ld l,MMIDVOICE.channel-MMIDVOICE.active
	jr nz,.skip
	push bc
	sub MMIDVOICE.channel
	ld l,a
	push hl
	pop ix
	push hl
.routine=$+1
	call 0
	pop hl
	inc l
	pop bc
	ld de,MMIDVOICE
	dec c
	jr nz,.next
	jr .done
.skip
	sub l
	ld l,a
	dec c
	jr nz,.next
	jr .done
mmidnoteon
;c = note, d = velocity, e = channel
;starts a voice for each of the first two regions that contain the note; velocity 0 is a note off
;uses everything except ix
	ld a,d
	and 0x7f
	jp z,mmidnoteoff
	ld (.velocity),a
	call midmarknote
	push ix
	mmid_channel_pointer
	push hl
	pop iy ;iy = channel from here on
	ld a,c
	and 0x7f
	ld (.note),a
	cpl
	ld e,a
	ld d,0xff
	add hl,de
	ld (hl),1<<MMIDNOTEONBIT
	ld a,(iy+MMIDCHANNEL.drumchannel)
	or a
	jr z,.melodic
;the drum regions are one per key, 0x23-0x52
	ld a,c
	sub 0x23
	jr c,.done
	cp 0x53-0x23
	jr nc,.done
	ld h,0
	ld l,a
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,hl
	ld de,(mmidinstruments+0x80*2)
	add hl,de
	inc hl
	inc hl ;YRW801REGION.sound
	ex de,hl
	call .takevoice
	jr .onevoice
.melodic
	ld h,a
	ld l,(iy+MMIDCHANNEL.instrument)
	add hl,hl
	ld de,mmidinstruments
	add hl,de
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	call .findregion
	jr z,.done
	push hl
	ld de,YRW801SOUND
	add hl,de
	call .findregion
	pop de
	jr nz,.twovoices
	call .takevoice
.onevoice
	call .setwave
	call .waitload
	call .setenvelope
	call .keyon
.done
	pop ix
	ret
.twovoices
	push hl
	call .takevoice
	pop de
	push ix
	call .takevoice
	ld (.secondvoice1),ix
	ld (.secondvoice2),ix
	ld (.secondvoice3),ix
	pop ix
	push ix
	call .setwave
.secondvoice1=$+2
	ld ix,0
	call .setwave
	call .waitload
	pop ix
	push ix
	call .setenvelope
.secondvoice2=$+2
	ld ix,0
	call .setenvelope
	pop ix
	call .keyon
.secondvoice3=$+2
	ld ix,0
	call .keyon
	pop ix
	ret

.findregion
;hl = region list, c = note
;out: zf=0 and hl = sound of the first region that contains the note, zf=1 if there is none
	ld de,YRW801REGION
.regionloop
	ld a,(hl) ;YRW801REGION.keymin
	cp c
	jr c,.checkkeymax
	jr z,.keyminmatch
	inc a
	ret z ;0xff ends the list
	add hl,de
	jr .regionloop
.checkkeymax
	inc hl
	ld a,(hl)
	dec hl
	cp c
	jr nc,.keymaxmatch
	add hl,de
	jr .regionloop
.keyminmatch
	inc a
	ret z
.keymaxmatch
	inc hl
	inc hl
	or 1
	ret

.takevoice
;de = sound, iy = channel
;out: ix = voice with its note data set
	push de
	call mmidgetvoice
	inc l
	ld a,(hl) ;MMIDVOICE.active
	or a
	jr nz,.counted ;a stolen voice stays counted
	inc (hl)
	ld a,(mmidvoicecount)
	inc a
	ld (mmidvoicecount),a
.counted
	ld a,l
	add a,MMIDVOICE.channel-MMIDVOICE.active
	ld l,a
	ld a,iyl
	ld (hl),a
	inc l
	ld a,iyh
	ld (hl),a
	inc l
	pop de
	ld (hl),e ;MMIDVOICE.wave
	inc l
	ld (hl),d
	inc l
.note=$+1
	ld (hl),0
	inc l
.velocity=$+1
	ld (hl),0
	ret

.setwave
;ix = voice, iy = channel
;sets the wave number, then what can be set while the OPL4 loads the wave header
	ld hl,(ix+MMIDVOICE.wave)
	ld c,(hl) ;YRW801SOUND.tone
	inc hl
	ld a,(hl)
	and OPL4TONENUMBERBIT8
	ld (ix+MMIDVOICE.regfnumber),a
	ld d,a
	ld a,(ix+MMIDVOICE.number)
	add a,OPL4REGFNUMBER
	ld e,a
	opl4_write_wave
	ld d,c
	ld a,e
	sub OPL4REGFNUMBER-OPL4REGTONENUMBER
	ld e,a
	opl4_write_wave ;starts loading the wave header
	ld (ix+MMIDVOICE.regmisc),OPL4LFORESETBIT
	call mmidupdatepan
	call mmidupdatepitch
	ld (ix+MMIDVOICE.leveldirect),OPL4LEVELDIRECTBIT
	jp mmidupdatevolume

.waitload
	in a,(MOON_STAT)
	and 0x02
	jr nz,.waitload
	ret

.setenvelope
;ix = voice, iy = channel
;sets the envelope, tremolo and vibrato from the sound
	ld hl,(ix+MMIDVOICE.wave)
	ld de,YRW801SOUND.reglfovibrato
	add hl,de
	ld a,(hl)
	ld (ix+MMIDVOICE.reglfovibrato),a
	ld a,(ix+MMIDVOICE.number)
	add a,OPL4REGATTACKDECAY1
	ld e,a
	ld b,4
.envelopeloop
	inc hl
	ld d,(hl)
	opl4_write_wave
	ld a,e
	add a,OPL4REGLEVELDECAY2-OPL4REGATTACKDECAY1
	ld e,a
	djnz .envelopeloop
	ld a,(iy+MMIDCHANNEL.drumchannel)
	or a
	ret nz
	jp mmidupdatevibrato

.keyon
;ix = voice
	ld a,(ix+MMIDVOICE.regmisc)
	and 0x1f ;clears key on, damp and LFO reset
	or OPL4KEYONBIT
	ld (ix+MMIDVOICE.regmisc),a
	ld d,a
	ld a,OPL4REGMISC
	add a,(ix+MMIDVOICE.number)
	ld e,a
	opl4_write_wave
	ret
mmidupdatevibrato
;ix = voice, iy = channel
;depth = sound vibrato + (7 - sound vibrato)*mod wheel/128
;uses everything except ix, iy
	ld hl,(ix+MMIDVOICE.wave)
	ld de,YRW801SOUND.vibrato
	add hl,de
	ld a,(iy+MMIDCHANNEL.vibrato)
	and 0x7f
	ld b,a
	ld a,(hl)
	jr z,.write
	ld c,a
	ld a,7
	sub c
	ld e,a
	ld a,b
	ld b,c
	ld hl,0
	ld c,l
	call uintmul16by8
	add hl,hl ;h = product/128
	ld a,h
	add a,b
.write
	and OPL4VIBRATODEPTHMASK
	ld d,a
	ld a,(ix+MMIDVOICE.reglfovibrato)
	and 255^OPL4VIBRATODEPTHMASK
	or d
	ld (ix+MMIDVOICE.reglfovibrato),a
	ld d,a
	ld a,OPL4REGLFOVIBRATO
	add a,(ix+MMIDVOICE.number)
	ld e,a
	opl4_write_wave
	ret
mmidupdatepan
;ix = voice, iy = channel
;pan = sound pan + channel pan (not on the drum channel), clamped to -7..7
;uses a, de, hl
	ld hl,(ix+MMIDVOICE.wave)
	ld de,YRW801SOUND.pan
	add hl,de
	ld d,(hl)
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
	opl4_write_wave
	ret

mmidupdatepitchadjust
;ix = channel
;pitch adjustment = coarse tuning (not on the drum channel) + fine tuning + pitch bend*bend range/8192, rounded down
;uses a, bc, de, hl
	ld de,0
	ld bc,(ix+MMIDCHANNEL.pitchbend)
	ld a,b
	or c
	jr z,.nobend
	ld de,(ix+MMIDCHANNEL.pitchbendrange)
	call intmul16
	dup 3 ;de = dehl >> 13
	add hl,hl
	rl e
	rl d
	edup
.nobend
	ld hl,(ix+MMIDCHANNEL.finetuning)
	add hl,de
	ld a,(ix+MMIDCHANNEL.drumchannel)
	or a
	jr nz,.store
	ld de,(ix+MMIDCHANNEL.coarsetuning)
	add hl,de
.store
	ld (ix+MMIDCHANNEL.pitchadjust),hl
	ret

mmidupdatepitch
;ix = voice, iy = channel
;pitch in 100/128 cents = (note-60)*128*key scaling/100 (0 on the drum channel) + 60*128 + pitch offset
; + the channel's pitch adjustment, clamped to 0..0x5fff
;uses everything except ix, iy
	ld hl,(ix+MMIDVOICE.wave)
	inc hl
	inc hl
	ld c,(hl) ;YRW801SOUND.pitchoffset
	inc hl
	ld b,(hl)
	inc hl
	ld de,60*128
	ld a,(iy+MMIDCHANNEL.drumchannel)
	or a
	jr nz,.scaled
	ld d,(ix+MMIDVOICE.note)
	srl d
	rr e ;de = note*128, e was 0
	ld a,(hl) ;YRW801SOUND.keyscaling
	cp 100
	call nz,.scale
.scaled
	ld hl,(iy+MMIDCHANNEL.pitchadjust)
	add hl,de
	add hl,bc
	ld a,h
	cp 0x60
	jr c,.split
	rla
	ld hl,0x5fff
	jr nc,.split
	ld hl,0
.split
	ld a,h
	add a,mmidoctavetable%256
	ld e,a
	ld d,HIGH mmidoctavetable
	ld a,(de)
	ld c,a ;bits 4-7 = octave, bits 0-2 = high byte of the pitch within the octave
	and 7
	sla l
	adc a,a
	add a,HIGH mmidpitchtable
	ld h,a
	ld e,(hl)
	inc l
	ld d,(hl) ;de = F-number, 10 bits
	ld b,e
	sla e
	rl d ;d = F-number bits 7-9
	ld a,c
	and 0xf0
	or d
	ld d,a
	ld a,OPL4REGOCTAVE
	add a,(ix+MMIDVOICE.number)
	ld e,a
	opl4_write_wave
	ld a,(ix+MMIDVOICE.regfnumber)
	and OPL4TONENUMBERBIT8
	sla b
	or b
	ld (ix+MMIDVOICE.regfnumber),a
	ld d,a
	ld a,e
	sub OPL4REGOCTAVE-OPL4REGFNUMBER
	ld e,a
	opl4_write_wave
	ret

.scale
;a = key scaling, not 0 (no region in the table has it: a zero product of a note below 60 would divide wrongly), de = note*128
;out: de = (note*128 - 60*128)*key scaling/100 + 60*128, rounded down
;keeps bc
	push bc
	ld hl,-60*128
	add hl,de
	ld bc,0
	bit 7,h
	jr z,$+3
	dec bc ;bchl = sign extended hl
	ex de,hl
	push ix
	call uintmul32by8
	push hl,ix
	pop hl,de
	bit 7,b
	jr z,.positive
	call .invert
	ld c,100
	call uintdiv32by8
	call .invert
	jr .divided
.positive
	ld c,100
	call uintdiv32by8
.divided
	pop ix
	ld de,60*128
	add hl,de
	ex de,hl
	pop bc
	ret
.invert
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
	ret
mmidupdatevolume
;ix = voice, iy = channel
;attenuation = 0x7f - (0x7f - sound attenuation - the volume, expression and velocity attenuations)*volume factor/0xfe
; - volume boost, clamped to 0..0x7e; the quotient is rounded toward 0
;uses everything except ix, iy
	ld hl,(ix+MMIDVOICE.wave)
	ld de,YRW801SOUND.toneattenuate
	add hl,de
	ld a,(hl)
	inc hl
	ld e,(hl) ;YRW801SOUND.volumefactor, d is 0
	ld h,HIGH mmidvolumetable
	ld l,(iy+MMIDCHANNEL.volume)
	add a,(hl)
	jr c,.min
	ld l,(iy+MMIDCHANNEL.expression)
	add a,(hl)
	jr c,.min
	ld l,(ix+MMIDVOICE.velocity)
	add a,(hl)
	jr c,.min ;256 and more end at 0x7e with every volume factor from 32 up, the lowest in the table is 40
	ld l,d
	sub 0x7f
	jr nc,.quiet
	neg
	call .scale
	ld a,0x7f-MMIDVOLUMEBOOST
	sub h
	jr nc,.write
	xor a
	jr .write
.quiet
	call .scale
	ld a,0x7f-MMIDVOLUMEBOOST
	add a,h
	cp 0x7f
	jr c,.write
.min
	ld a,0x7e
.write
	add a,a
	or (ix+MMIDVOICE.leveldirect)
	ld d,a
	ld a,OPL4REGLEVEL
	add a,(ix+MMIDVOICE.number)
	ld e,a
	ld (ix+MMIDVOICE.leveldirect),0
	opl4_write_wave
	ret

.scale
;a = 0..0x80, de = volume factor, l = 0
;out: h = a*volume factor/0xfe
	ld h,a
	dup 8
	add hl,hl
	jr nc,$+3
	add hl,de
	edup
;hl/0xfe = h + (2*h + l)/0xfe, and 2*h + l is below 3*0xfe
	ld a,h
	add a,a
	add a,l
	jr c,.over
	cp 0xfe
	ret c
	inc h
	ret
.over
	inc h
	cp 0xfc ;the sum less 0x100, so 2*0xfe is 0xfc here
	ret c
	inc h
	ret
mmidgetvoice
;out: hl, ix = the free voice that started first, or else the sounding voice that started first, keyed off
;the voice gets the current tick as its start
;mmidvoiceorder has the voices that started before mmidordertick, by start tick, then by number; a voice taken from it
;leaves a hole and is marked in mmidstarted. The first start in a new tick closes the holes and appends the marked
;voices in number order.
;uses a, bc, de
	ld hl,(smfplayer.tickcounter+0)
	ld de,(mmidordertick+0)
	or a
	sbc hl,de
	jp nz,.newtick
	ld hl,(smfplayer.tickcounter+2)
	ld de,(mmidordertick+2)
	sbc hl,de
	jp nz,.newtick
.search
	ld a,(mmidvoicecount)
	cp OPL4MAXWAVECHANNELS
	jr z,.steal
	ld de,(mmidorderfree)
.findloop
	ld a,e
	cp (mmidvoiceorder+OPL4MAXWAVECHANNELS)%256
	jr z,.findstarted
	ld a,(de)
	inc e
	cp MMIDORDERHOLE
	jr z,.findloop
	ld c,a
	mmid_voice_pointer
	inc l
	ld a,(hl) ;MMIDVOICE.active
	or a
	jr nz,.findloop
	ld (mmidorderfree),de
	dec l
	push hl
	pop ix
.take
;c = voice number, de = the place after the voice's
	dec e
	ld a,MMIDORDERHOLE
	ld (de),a
	ld a,c
	add a,mmidstarted%256
	ld e,a
	ld a,1
	ld (de),a
	ld a,(mmidstartedcount)
	inc a
	ld (mmidstartedcount),a
	ld de,(smfplayer.tickcounter+0)
	ld (ix+MMIDVOICE.activated+0),de
	ld de,(smfplayer.tickcounter+2)
	ld (ix+MMIDVOICE.activated+2),de
	ret

.findstarted
;every voice left in mmidvoiceorder is sounding, so the free one has started in this tick and keeps its place
	ld hl,mmidvoices+MMIDVOICE.active
	ld de,MMIDVOICE
.findstartedloop
	ld a,(hl)
	or a
	jr z,.startedfound
	add hl,de
	jr .findstartedloop
.startedfound
	dec l
	push hl
	pop ix
	ret

.steal
	ld de,(mmidorderoldest)
.stealloop
	ld a,e
	cp (mmidvoiceorder+OPL4MAXWAVECHANNELS)%256
	jr z,.stealstarted
	ld a,(de)
	inc e
	cp MMIDORDERHOLE
	jr z,.stealloop
	ld (mmidorderoldest),de
	ld c,a
	mmid_voice_pointer
	push hl
	pop ix
	push de
	call .keyoff
	pop de
	jr .take
.stealstarted
;all the voices have started in this tick, the first one is voice 0 and keeps its place
	ld hl,mmidvoices
	ld ix,mmidvoices
.keyoff
;ix = voice
;keeps c, hl
	ld a,(ix+MMIDVOICE.regmisc)
	and 255^OPL4KEYONBIT
	ld (ix+MMIDVOICE.regmisc),a
	ld d,a
	ld a,(ix+MMIDVOICE.number)
	add a,OPL4REGMISC
	ld e,a
	jp opl4writewave

.newtick
	ld hl,(smfplayer.tickcounter+0)
	ld (mmidordertick+0),hl
	ld hl,(smfplayer.tickcounter+2)
	ld (mmidordertick+2),hl
	ld hl,mmidvoiceorder
	ld (mmidorderfree),hl
	ld (mmidorderoldest),hl
	ld a,(mmidstartedcount) ;as many as there are holes
	or a
	jp z,.search
	ld de,hl
	ld b,a
	xor a
	ld (mmidstartedcount),a
	jr .closeloop
.keep
	dec a
	ld (de),a
	inc e
.closeloop
	ld a,(hl)
	inc l
	inc a
	jr nz,.keep
	djnz .closeloop
;no holes left: move the rest at once
	ld a,(mmidvoiceorder+OPL4MAXWAVECHANNELS)%256
	sub l
	jr z,.append
	ld c,a ;b is 0
	ldir
.append
	ld hl,mmidstarted
.appendloop
	ld a,(hl)
	or a
	jr z,.nextstarted
	ld (hl),0
	ld a,l
	sub mmidstarted%256
	ld (de),a
	inc e
	ld a,e
	cp (mmidvoiceorder+OPL4MAXWAVECHANNELS)%256
	jp z,.search
.nextstarted
	inc l
	jr .appendloop
