; Plays MDX songs as the MXDRV driver does: header, channels, commands, effects and YM2151. The samples of the ADPCM channels are in samples.asm
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

MDXTITLEEND = 0x0d
MDXPDXNAMESTART = 0x1a
MDXPDXNAMESIZE = 256
MDXBASECHANNELS = 9 ;8 of the YM2151 and the first ADPCM channel
MDXCHANNELS = 16 ;with the ADPCM channels that only PCM8 has
MDXOFFSETSSIZE = 2+MDXBASECHANNELS*2 ;the voices, then the channels
MDXVOICESIZE = 27 ;the number, then the registers
MDXDEFAULTTEMPO = 200
MDXMINTIMERATEMPO = 184 ;slower ticks are too long for timer A
MDXPASSES = 2 ;a song that loops is played twice
MDXMAXPITCH = 0x17ff
MDXMAXFADE = 0x3e
MDXMAXSTUCKJUMPS = 32 ;more than in all songs but one whose waiting channels are woken in the end
MDXRANDOMSEED = 0x1234
MDXPROGRESSBARSIZE = 64

	struct MDXCHANNEL
ticksleft ds 1
gateticks ds 1
gate ds 1
volume ds 1
writtenvolume ds 1 ;the attenuation, also of the last sample of an ADPCM channel
visualizerlevel ds 1 ;level of the bar and its events, see barvisualizer.asm; right after writtenvolume for visualizergetlimit
flags ds 1
state ds 1
pan ds 1 ;register 0x20: also FL and CON of the voice
carriers ds 1 ;bit 0 = the operator at 0x60
keyonvalue ds 1
index ds 1
position ds 2 ;of the next event in the file
pitch ds 2 ;in 1/64 of a semitone
detune ds 2
writtenpitch ds 2
keyondelay ds 1
keyondelayticks ds 1
lfodelay ds 1
lfodelayticks ds 1
chiplfosensitivity ds 1 ;register 0x38
samplerate ds 1 ;only for the ADPCM channels, as the next one
samplebank ds 1
portamento ds 2 ;for each tick, in 1/256 of the pitch unit
portamentooffset ds 3 ;the pitch offsets have 8 fractional bits
pitchlfowave ds 1
pitchlfoperiod ds 2
pitchlfofirstperiod ds 2
pitchlfoticks ds 2
pitchlfodepth ds 3
pitchlfostep ds 3
pitchlfooffset ds 3
volumelfowave ds 1
volumelfoperiod ds 2
volumelfoticks ds 2
volumelfodepth ds 2
volumelfostep ds 2
volumelfostart ds 2
volumelfooffset ds 2 ;the high byte is added to the attenuation
voice ds MDXVOICESIZE-1
	ends

	assert MDXCHANNEL <= 128 ;all fields are addressed with ix

	struct MDXPLAYER
songlength ds 3 ;in ticks
playedticks ds 3
songtime ds 4 ;in units of 256 microseconds, up to timedticks
firstpasstime ds 4 ;0 = no loop
timedticks ds 3
timedtempo ds 1
tempochannel ds 1 ;index+1 of the first channel with tempo commands, the scan ignores those of the others
passesleft ds 1
commandsleft ds 1
stuckjumps ds 1 ;while the only channels that haven't looped wait
fadeperiod ds 1 ;0 = no fade-out
fadeticks ds 1
fade ds 1 ;added to the attenuation of all channels
register1b ds 1 ;as written with FE, bits 6 and 7 aren't for the LFO
randomstate ds 2
channelcount ds 1
samplecount ds 1
samples ds MDXSAMPLE*MDXMAXSAMPLES
sampleowner ds 1 ;index of the channel whose sample plays
samplelevel ds 1 ;of this sample, 0 = stopped
newsamplechannel ds 2 ;high byte = 0: no sample starts in this tick
newsample ds 2
newsamplelevel ds 1
newsampleloudness ds 1
voicepositions ds 256*2 ;0 = there is no such voice
channels ds MDXCHANNEL*MDXCHANNELS
	ends

MDXVOICELEVELS = 6 ;offset in MDXCHANNEL.voice

MDXFLAG_NOTE = 0
MDXFLAG_VOICE = 1
MDXFLAG_PAN = 2
MDXFLAG_KEYON = 3
MDXFLAG_LEGATO = 4
MDXFLAG_PORTAMENTO = 5
MDXFLAG_PITCHLFO = 6
MDXFLAG_VOLUMELFO = 7

MDXSTATE_ENDED = 0
MDXSTATE_LOOPED = 1 ;in this pass of the song
MDXSTATE_WAITING = 2
MDXSTATE_WOKEN = 3 ;by another channel, maybe before it waits
MDXSTATE_RESTARTCHIPLFO = 4 ;at each key on

MDXLFO_SAWTOOTH = 0
MDXLFO_SQUARE = 1
MDXLFO_TRIANGLE = 2
MDXLFO_RANDOM = 3

mdxcheckheader
;out: cf=1 if this isn't an MDX file or a part of it is missing, the start of the file is at 0x8000
	ld hl,(memorystreamsize)
	ld a,(memorystreamsize+2)
	ld de,1
	sub hl,de
	sbc a,0
	ret c
	ld (.lastposition),hl
	ld hl,0
	ld de,hl
	call memorystreamseek
	ld bc,0x4000-MDXPDXNAMESIZE-MDXOFFSETSSIZE
	ld a,MDXPDXNAMESTART
	cpir
	scf
	ret nz
	ld bc,MDXPDXNAMESIZE
	xor a
	cpir
	scf
	ret nz
	ld (mdxbaseaddr),hl
	ld de,hl
	ld a,MDXPDXNAMESTART ;some titles have this character, too
	dec hl
	cpdr
	inc hl
	inc hl
	ld (mdxpdxnameaddr),hl
	res 7,d
.lastposition=$+1
	ld hl,0
	sub hl,de
	ret c
	ld bc,MDXOFFSETSSIZE-1
	sbc hl,bc
	ret c
	add hl,bc
	ld (.lastoffset),hl
	ld hl,(mdxbaseaddr)
	call mdxiscompressed
	scf
	ret z
	ld hl,(mdxbaseaddr)
	inc hl
	inc hl ;the voices may start at the end of the file, that means there are none
	ld b,MDXBASECHANNELS
.offsetloop
	ld d,(hl)
	inc hl
	ld e,(hl)
	inc hl
	push hl
.lastoffset=$+1
	ld hl,0
	sub hl,de
	pop hl
	ret c
	djnz .offsetloop
	ret

mdxiscompressed
;hl = data
;out: zf=1 if the data was packed with LZX
	ld de,4
	add hl,de
	ld a,(hl)
	cp 'L'
	ret nz
	inc hl
	ld a,(hl)
	cp 'Z'
	ret nz
	inc hl
	ld a,(hl)
	cp 'X'
	ret

mdxsettitle
;the start of the file is at 0x8000
;GP shows the file name if titlestr is empty
	ld hl,0x8000
	ld de,titlestr
	ld bc,TITLELENGTH
	jp romanize

mdxinitchannels
;the start of the file is at 0x8000
	ld hl,mdxplayer
	ld de,mdxplayer+1
	ld bc,MDXPLAYER-1
	ld (hl),0
	ldir
	ld a,MDXPASSES
	ld (mdxplayer.passesleft),a
	ld a,MDXBASECHANNELS
	ld (mdxplayer.channelcount),a
	ld hl,MDXRANDOMSEED
	ld (mdxplayer.randomstate),hl
	ld ix,mdxplayer.channels
	ld hl,(mdxbaseaddr)
	ld bc,hl
	res 7,b
	inc hl
	inc hl
	xor a
.loop	ld d,(hl)
	inc hl
	ld e,(hl)
	inc hl
	ex de,hl
	add hl,bc
	ld (ix+MDXCHANNEL.position),hl
	ex de,hl
	ld (ix+MDXCHANNEL.index),a
	ld (ix+MDXCHANNEL.ticksleft),1
	ld (ix+MDXCHANNEL.gate),8
	ld (ix+MDXCHANNEL.volume),8
	ld (ix+MDXCHANNEL.writtenvolume),0xff
	ld (ix+MDXCHANNEL.writtenpitch+1),0xff
	ld (ix+MDXCHANNEL.pan),0xc0
	ld (ix+MDXCHANNEL.samplerate),MDXDEFAULTSAMPLERATE
	ld de,MDXCHANNEL
	add ix,de
	inc a
	cp MDXCHANNELS
	jr nz,.loop
	ret

mdxinitvoices
;the start of the file is at 0x8000
	ld hl,(mdxbaseaddr)
	ld d,(hl)
	inc hl
	ld e,(hl)
	dec hl
	res 7,h
	add hl,de
	ret c
.loop	ex de,hl
	ld hl,(mdxcheckheader.lastposition)
	sub hl,de
	ret c
	push de
	ex de,hl
	call mdxseek
	ld a,(hl)
	call mdxgetvoiceposition
	pop de
	jr nz,.numberisused
	ld (hl),d
	dec hl
	ld (hl),e
.numberisused
	ld hl,MDXVOICESIZE
	add hl,de
	jr nc,.loop
	ret

mdxsecurefileend
;damaged songs can point anywhere in 64 KB, so this must be memory of the song
	ld a,(memorystreampagecount)
	ld e,a
	ld d,0
	ld hl,memorystreampages
	ld c,(hl)
	add hl,de
.pageloop
	cp MEMORYSTREAMMAXPAGES
	jr nc,.clearloopstart
	ld (hl),c
	inc hl
	inc a
	jr .pageloop
.clearloopstart
;the last voice may be cut off
	ld hl,(mdxcheckheader.lastposition)
	call mdxseek
	ld b,MDXVOICESIZE
.clearloop
	inc hl
	bit 6,h
	ret nz
	ld (hl),0
	djnz .clearloop
	ret

mdxseek
;hl = position in the file
;out: hl = read address
	ld de,0
	jp memorystreamseek


mdxgetvoiceposition
;a = voice number
;out: zf=1 if there is no such voice, de = position in the file, hl = address of its high byte
	ld l,a
	ld h,0
	add hl,hl
	ld de,mdxplayer.voicepositions
	add hl,de
	ld e,(hl)
	inc hl
	ld d,(hl)
	ld a,d
	or e
	ret

mdxsettempo
;a = tempo, a tick has (256-tempo)*256 microseconds
	ld hl,256
	ld e,a
	ld d,0
	sub hl,de
	cp MDXMINTIMERATEMPO
	push af
	ld b,3 ;timer B counts in steps of 288 microseconds
	jr c,$+4
	ld b,7 ;timer A in steps of 18
	add hl,hl
	djnz $-1
	ld de,4
	add hl,de
	xor a
	ld b,16
.dividebynineloop
	add hl,hl
	rla
	cp 9
	jr c,$+5
	sub 9
	inc l
	djnz .dividebynineloop
	ex de,hl
	ld hl,0
	sub hl,de
	pop af
	jr c,.usetimerb
	ld a,h
	ld d,l
	rrca : rr d
	rrca : rr d
	ld e,0x24
	call opnawritefm1
	ld d,l
	inc e
	call opnawritefm1
	ld de,0x0527 ;the flag stays, the next tick may be due already
	jp opnawritefm1
.usetimerb
	ld d,l
	ld e,0x26
	call opnawritefm1
	ld de,0x0a27
	jp opnawritefm1

mdxcounttick
;moves the progress bar
	ld a,(musicprogress+1)
	cp MDXPROGRESSBARSIZE
	ret nc ;the song is longer than expected
	ld hl,(mdxplayer.playedticks)
	ld a,(mdxplayer.playedticks+2)
	ld bc,1
	add hl,bc
	adc a,b
	ld (mdxplayer.playedticks),hl
	ld (mdxplayer.playedticks+2),a
	ld c,a
	jp mdxupdateprogress

mdxupdatefade
	ld hl,mdxplayer.fadeperiod
	ld a,(hl)
	or a
	ret z
	inc hl
	dec (hl)
	ret nz
	ld (hl),a
	ld hl,mdxplayer.fade
	ld a,(hl)
	inc (hl)
	cp MDXMAXFADE
	ret c
	xor a
	ld (mdxplayer.passesleft),a
	ret

mdxupdateeffects
;ix = MDXCHANNEL
	bit 3,(ix+MDXCHANNEL.index)
	ret nz
	ld c,(ix+MDXCHANNEL.keyondelayticks)
	bit MDXFLAG_PORTAMENTO,(ix+MDXCHANNEL.flags)
	jr z,.updatelfos
	inc c
	dec c
	jr nz,.updatelfos
	ld de,(ix+MDXCHANNEL.portamento)
	ld hl,(ix+MDXCHANNEL.portamentooffset)
	add hl,de
	ld (ix+MDXCHANNEL.portamentooffset),hl
	ld a,(ix+MDXCHANNEL.portamentooffset+2)
	adc a,0
	bit 7,d
	jr z,$+3
	dec a
	ld (ix+MDXCHANNEL.portamentooffset+2),a
.updatelfos
	ld a,(ix+MDXCHANNEL.lfodelay)
	or a
	jr z,.nolfodelay
	inc c
	dec c
	ret nz
	ld a,(ix+MDXCHANNEL.lfodelayticks)
	or a
	jr nz,mdxcountlfodelay
.nolfodelay
	bit MDXFLAG_PITCHLFO,(ix+MDXCHANNEL.flags)
	call nz,mdxupdatepitchlfo
	bit MDXFLAG_VOLUMELFO,(ix+MDXCHANNEL.flags)
	ret z
	jp mdxupdatevolumelfo

mdxcountlfodelay
	dec (ix+MDXCHANNEL.lfodelayticks)
	ret nz
	bit MDXFLAG_PITCHLFO,(ix+MDXCHANNEL.flags)
	call nz,mdxrestartpitchlfo
	bit MDXFLAG_VOLUMELFO,(ix+MDXCHANNEL.flags)
	ret z
mdxrestartvolumelfo
	ld de,(ix+MDXCHANNEL.volumelfoperiod)
	ld (ix+MDXCHANNEL.volumelfoticks),de
	ld de,(ix+MDXCHANNEL.volumelfodepth)
	ld (ix+MDXCHANNEL.volumelfostep),de
	ld de,(ix+MDXCHANNEL.volumelfostart)
	ld (ix+MDXCHANNEL.volumelfooffset),de
	ret

mdxrestartpitchlfo
	ld de,(ix+MDXCHANNEL.pitchlfofirstperiod)
	ld (ix+MDXCHANNEL.pitchlfoticks),de
	ld de,(ix+MDXCHANNEL.pitchlfodepth)
	ld b,(ix+MDXCHANNEL.pitchlfodepth+2)
	ld (ix+MDXCHANNEL.pitchlfostep),de
	ld (ix+MDXCHANNEL.pitchlfostep+2),b
	ld a,(ix+MDXCHANNEL.pitchlfowave)
	cp MDXLFO_TRIANGLE
	jr z,mdxsetpitchlfooffset
mdxclearpitchlfooffset
	ld de,0
	ld b,d
mdxsetpitchlfooffset
;bde = offset
	ld (ix+MDXCHANNEL.pitchlfooffset),de
	ld (ix+MDXCHANNEL.pitchlfooffset+2),b
	ret

mdxupdatepitchlfo
	ld hl,(ix+MDXCHANNEL.pitchlfoticks)
	dec hl
	ld a,h
	or l
	ld c,a ;0 = the period is over
	jr nz,.setticks
	ld hl,(ix+MDXCHANNEL.pitchlfoperiod)
.setticks
	ld (ix+MDXCHANNEL.pitchlfoticks),hl
	ld de,(ix+MDXCHANNEL.pitchlfostep)
	ld b,(ix+MDXCHANNEL.pitchlfostep+2)
	ld a,(ix+MDXCHANNEL.pitchlfowave)
	cp MDXLFO_RANDOM
	jr z,.random
	cp MDXLFO_SQUARE
	jr z,.square
	ld hl,(ix+MDXCHANNEL.pitchlfooffset)
	add hl,de
	ld (ix+MDXCHANNEL.pitchlfooffset),hl
	ld a,(ix+MDXCHANNEL.pitchlfooffset+2)
	adc a,b
	ld (ix+MDXCHANNEL.pitchlfooffset+2),a
	inc c
	dec c
	ret nz
	bit 1,(ix+MDXCHANNEL.pitchlfowave) ;is it the triangle?
	jr nz,.negatestep
	ld b,a
	ex de,hl
	call .negate
	jr mdxsetpitchlfooffset
.square	call mdxsetpitchlfooffset
	inc c
	dec c
	ret nz
.negatestep
	ld de,(ix+MDXCHANNEL.pitchlfostep)
	ld b,(ix+MDXCHANNEL.pitchlfostep+2)
	call .negate
	ld (ix+MDXCHANNEL.pitchlfostep),de
	ld (ix+MDXCHANNEL.pitchlfostep+2),b
	ret
.negate
;bde = value
	ld hl,0
	sub hl,de
	ex de,hl
	ld a,0
	sbc a,b
	ld b,a
	ret
.random	inc c
	dec c
	ret nz
	call mdxrandom
	ld bc,hl
	ld a,(ix+MDXCHANNEL.pitchlfostep)
	ld e,a
	rla
	sbc a,a
	ld d,a
	push bc
	push de
	call uintmul16
	ld a,e
	pop de
	pop bc
	bit 7,b ;both factors are signed
	jr z,$+3
	sub e
	bit 7,d
	jr z,$+3
	sub c
	ld b,a
	ex de,hl
	jp mdxsetpitchlfooffset

mdxupdatevolumelfo
	ld a,(ix+MDXCHANNEL.volumelfowave)
	cp MDXLFO_RANDOM+1
	ret nc
	ld b,a
	ld hl,(ix+MDXCHANNEL.volumelfoticks)
	dec hl
	ld a,h
	or l
	ld c,a ;0 = the period is over
	jr nz,.setticks
	ld hl,(ix+MDXCHANNEL.volumelfoperiod)
.setticks
	ld (ix+MDXCHANNEL.volumelfoticks),hl
	bit 0,b
	jr z,.sawtoothortriangle
	or a
	ret nz
	bit 1,b
	jr nz,.random
	call .addstep
.negatestep
	ld de,(ix+MDXCHANNEL.volumelfostep)
	ld hl,0
	sub hl,de
	ld (ix+MDXCHANNEL.volumelfostep),hl
	ret
.sawtoothortriangle
	call .addstep
	ld a,c
	or a
	ret nz
	bit 1,b
	jr nz,.negatestep
	ld hl,(ix+MDXCHANNEL.volumelfostart)
	ld (ix+MDXCHANNEL.volumelfooffset),hl
	ret
.addstep
	ld hl,(ix+MDXCHANNEL.volumelfooffset)
	ld de,(ix+MDXCHANNEL.volumelfostep)
	add hl,de
	ld (ix+MDXCHANNEL.volumelfooffset),hl
	ret
.random	call mdxrandom
	ld bc,hl
	ld de,(ix+MDXCHANNEL.volumelfostep)
	call uintmul16
	ld (ix+MDXCHANNEL.volumelfooffset),hl
	ret

mdxrandom
;out: hl = random value
	ld bc,(mdxplayer.randomstate)
	ld de,0xc549
	call uintmul16
	ld bc,12
	add hl,bc
	jr nc,$+3
	inc e
	ld (mdxplayer.randomstate),hl
	ld l,h
	ld h,e
	ret

mdxupdatechannel
;ix = MDXCHANNEL
	bit MDXSTATE_WAITING,(ix+MDXCHANNEL.state)
	jr nz,.waiting
	bit MDXFLAG_LEGATO,(ix+MDXCHANNEL.flags)
	jr nz,.keepkey
	dec (ix+MDXCHANNEL.gateticks)
	call z,mdxkeyoff
.keepkey
	dec (ix+MDXCHANNEL.ticksleft)
	ret nz
.startevent
	res MDXFLAG_LEGATO,(ix+MDXCHANNEL.flags)
	res MDXFLAG_PORTAMENTO,(ix+MDXCHANNEL.flags)
	ld a,0x7f
	bit MDXSTATE_ENDED,(ix+MDXCHANNEL.state)
	jp nz,mdxrest
	ld de,(ix+MDXCHANNEL.position)
	ld hl,(mdxcheckheader.lastposition)
	sub hl,de
	jp c,mdxendchannel
	xor a
	ld (mdxplayer.commandsleft),a
	ex de,hl
	call mdxseek
	jr mdxreadevent
.waiting
	bit MDXSTATE_WOKEN,(ix+MDXCHANNEL.state)
	ret z
	res MDXSTATE_WOKEN,(ix+MDXCHANNEL.state)
	res MDXSTATE_WAITING,(ix+MDXCHANNEL.state)
	xor a
	ld (mdxplayer.stuckjumps),a
	jr .startevent

mdxreadevent
	ld a,(mdxplayer.commandsleft)
	dec a
	ld (mdxplayer.commandsleft),a
	jp z,mdxendchannel ;a loop without notes
	memory_stream_read_1 a
	cp 0x80
	jr c,mdxrest
	cp 0xe0
	jr c,mdxnote
	ld de,mdxreadevent
	push de
mdxruncommand
;a = command
	sub 0xe0
	ld e,a
	add a,a
	add a,e
	ld (.commandtable),a
.commandtable=$+1
	jr $
	dup 7
	jp mdxcmdend       ; E0-E6
	edup
	jp mdxcmdextended  ; E7
	jp mdxcmdpcm8      ; E8 [PCM8 Mode]
	jp mdxcmdlfodelay  ; E9 [LFO Delay]
	jp mdxcmdchiplfo   ; EA [LFO Of The Chip]
	jp mdxcmdvolumelfo ; EB [Volume LFO]
	jp mdxcmdpitchlfo  ; EC [Pitch LFO]
	jp mdxcmdnoise     ; ED [Noise]
	jp mdxcmdwait      ; EE [Wait For Another Channel]
	jp mdxcmdwake      ; EF [Wake Another Channel]
	jp mdxcmdkeydelay  ; F0 [Key On Delay]
	jp mdxcmdsongloop  ; F1 [Song Loop Or End]
	jp mdxcmdportamento ; F2 [Portamento]
	jp mdxcmddetune    ; F3 [Detune]
	jp mdxcmdloopexit  ; F4 [Leave The Loop]
	jp mdxcmdloopend   ; F5 [End Of The Loop]
	jp mdxcmdloopstart ; F6 [Start Of The Loop]
	jp mdxcmdlegato    ; F7 [Legato]
	jp mdxcmdgate      ; F8 [Gate Time]
	jp mdxcmdlouder    ; F9 [Volume Up]
	jp mdxcmdquieter   ; FA [Volume Down]
	jp mdxcmdvolume    ; FB [Volume]
	jp mdxcmdpan       ; FC [Pan]
	jp mdxcmdvoice     ; FD [Voice]
	jp mdxcmdregister  ; FE [YM2151 Register]
	;;;;;;;;;;;;;;;;;;;; FF [Tempo]
	memory_stream_read_1 a
	jp mdxsettempo

mdxrest
;a = number of ticks-1
	ld c,a
	jr mdxsetlength

mdxnote
;a = note
	and 0x7f
	ld h,a
	ld l,0
	srl h : rr l
	srl h : rr l
	ld bc,5
	add hl,bc
	ld bc,(ix+MDXCHANNEL.detune)
	add hl,bc
	ld (ix+MDXCHANNEL.pitch),hl
	set MDXFLAG_NOTE,(ix+MDXCHANNEL.flags)
	ld a,(ix+MDXCHANNEL.keyondelay)
	ld (ix+MDXCHANNEL.keyondelayticks),a
	memory_stream_read_1 c
	ld a,(ix+MDXCHANNEL.gate)
	or a
	jp m,.countfromend
	ld de,bc
	ld d,0
	ld hl,0
	ld b,7
	add a,a
.multiplyloop
	add hl,hl
	add a,a
	jr nc,$+3
	add hl,de
	djnz .multiplyloop
	ld a,l
	srl h : rra
	srl h : rra
	srl h : rra
	jr mdxsetlength
.countfromend
	add a,c
	jr c,mdxsetlength
	xor a
mdxsetlength
;a = number of ticks-1 until key off
;c = number of ticks-1 until the next event
	inc a
	ld (ix+MDXCHANNEL.gateticks),a
	inc c
	ld (ix+MDXCHANNEL.ticksleft),c
	call memorystreamgetpos
	ld (ix+MDXCHANNEL.position),hl
	ret

mdxkeyoff
	bit MDXFLAG_KEYON,(ix+MDXCHANNEL.flags)
	ret z
	res MDXFLAG_KEYON,(ix+MDXCHANNEL.flags)
	ld e,0x08
	ld d,(ix+MDXCHANNEL.index)
	bit 3,d
	jp z,opmwritechip0
	jp mdxstopchannelsample

;commands
;ix = MDXCHANNEL
;can spoil all other registers, the read address is in memorystreamcurrentaddr

mdxcmdpcm8
;the song waits for all PCM8 channels again, those that have ended end once more at their next event
	ld a,MDXCHANNELS
	ld (mdxplayer.channelcount),a
	push ix
	ld ix,mdxplayer.channels+MDXBASECHANNELS*MDXCHANNEL
	ld de,MDXCHANNEL
	ld b,MDXCHANNELS-MDXBASECHANNELS
.loop	res MDXSTATE_LOOPED,(ix+MDXCHANNEL.state)
	bit MDXSTATE_ENDED,(ix+MDXCHANNEL.state)
	jr z,.next
	res MDXSTATE_ENDED,(ix+MDXCHANNEL.state)
	ld hl,0xffff
	ld (ix+MDXCHANNEL.position),hl
.next	add ix,de
	djnz .loop
	pop ix
	ret

mdxcmdlfodelay
	memory_stream_read_1 a
	ld (ix+MDXCHANNEL.lfodelay),a
	ret

mdxcmdkeydelay
	memory_stream_read_1 a
	ld (ix+MDXCHANNEL.keyondelay),a
	ret

mdxcmdportamento
	memory_stream_read_2 d,e
	ld (ix+MDXCHANNEL.portamento),de
	set MDXFLAG_PORTAMENTO,(ix+MDXCHANNEL.flags)
	ret

mdxcmdpitchlfo
	set MDXFLAG_PITCHLFO,(ix+MDXCHANNEL.flags)
	ld hl,(memorystreamcurrentaddr)
	memory_stream_read_byte a
	or a
	jp m,.switch
	ld c,a
	and 3
	ld (ix+MDXCHANNEL.pitchlfowave),a
	memory_stream_read_byte d
	memory_stream_read_byte e
	ld (ix+MDXCHANNEL.pitchlfoperiod),de
	ld a,(ix+MDXCHANNEL.pitchlfowave)
	cp MDXLFO_SQUARE
	jr z,.setfirstperiod
	srl d : rr e
	cp MDXLFO_RANDOM
	jr nz,.setfirstperiod
	ld de,1
.setfirstperiod
	ld (ix+MDXCHANNEL.pitchlfofirstperiod),de
	memory_stream_read_byte d
	memory_stream_read_byte e
	ld (memorystreamcurrentaddr),hl
	ld a,d
	rla
	sbc a,a
	ld b,a
	ld a,c
	cp 4
	jr c,.setdepth
	ld b,d
	ld d,e
	ld e,0
.setdepth
	ld (ix+MDXCHANNEL.pitchlfodepth),de
	ld (ix+MDXCHANNEL.pitchlfodepth+2),b
	jp mdxrestartpitchlfo
.switch	ld (memorystreamcurrentaddr),hl
	rrca
	jp c,mdxrestartpitchlfo
	res MDXFLAG_PITCHLFO,(ix+MDXCHANNEL.flags)
	jp mdxclearpitchlfooffset

mdxcmdvolumelfo
	set MDXFLAG_VOLUMELFO,(ix+MDXCHANNEL.flags)
	ld hl,(memorystreamcurrentaddr)
	memory_stream_read_byte a
	or a
	jp m,.switch
	ld (ix+MDXCHANNEL.volumelfowave),a
	memory_stream_read_byte d
	memory_stream_read_byte e
	ld (ix+MDXCHANNEL.volumelfoperiod),de
	memory_stream_read_byte d
	memory_stream_read_byte e
	ld (memorystreamcurrentaddr),hl
	ld (ix+MDXCHANNEL.volumelfodepth),de
	bit 0,(ix+MDXCHANNEL.volumelfowave)
	jr nz,.setstart
	ld bc,(ix+MDXCHANNEL.volumelfoperiod)
	call uintmul16
	ex de,hl
.setstart
	ld hl,0
	sub hl,de
	bit 7,h
	jr z,$+5
	ld hl,0
	ld (ix+MDXCHANNEL.volumelfostart),hl
	jp mdxrestartvolumelfo
.switch	ld (memorystreamcurrentaddr),hl
	rrca
	jp c,mdxrestartvolumelfo
	res MDXFLAG_VOLUMELFO,(ix+MDXCHANNEL.flags)
	ld (ix+MDXCHANNEL.volumelfooffset),0
	ld (ix+MDXCHANNEL.volumelfooffset+1),0
	ret

mdxcmdchiplfo
	memory_stream_read_1 a
	or a
	jp m,.switch
	res MDXSTATE_RESTARTCHIPLFO,(ix+MDXCHANNEL.state)
	bit 6,a
	jr z,$+6
	set MDXSTATE_RESTARTCHIPLFO,(ix+MDXCHANNEL.state)
	and 0x3f
	ld d,a
	ld a,(mdxplayer.register1b)
	and 0xc0
	or d
	ld d,a
	ld e,0x1b
	call opmwritechip0
	ld e,0x18
	call .copytoregister
	inc e
	call .copytoregister
	call .copytoregister
	memory_stream_read_1 a
	ld (ix+MDXCHANNEL.chiplfosensitivity),a
.setsensitivity
	ld d,a
	ld a,(ix+MDXCHANNEL.index)
	bit 3,a
	jr z,$+4
	xor 0x88 ;MXDRV writes the registers from 0xB8 on for the ADPCM channels
	or 0x38
	ld e,a
	jp opmwritechip0
.switch	rrca
	ld a,(ix+MDXCHANNEL.chiplfosensitivity)
	jr c,.setsensitivity
	xor a
	jr .setsensitivity
.copytoregister
	memory_stream_read_1 d
	jp opmwritechip0

mdxcmdnoise
	memory_stream_read_1 d
	bit 3,(ix+MDXCHANNEL.index)
	jr nz,.samplerate
	ld e,0x0f
	jp opmwritechip0
.samplerate
	ld a,d
	and 7
	ld (ix+MDXCHANNEL.samplerate),a
	ret

mdxcmdwait
	bit MDXSTATE_WOKEN,(ix+MDXCHANNEL.state)
	res MDXSTATE_WOKEN,(ix+MDXCHANNEL.state)
	ret nz
	set MDXSTATE_WAITING,(ix+MDXCHANNEL.state)
	pop de
	call memorystreamgetpos
	ld (ix+MDXCHANNEL.position),hl
	jp mdxchecksongend

mdxcmdwake
	memory_stream_read_1 a
	cp MDXCHANNELS
	ret nc
	ld hl,mdxplayer.channels+MDXCHANNEL.state
	ld de,MDXCHANNEL
	or a
	jr z,.found
	add hl,de
	dec a
	jr nz,$-2
.found	set MDXSTATE_WOKEN,(hl)
	ret

mdxcmdextended
	memory_stream_read_1 a
	cp 7
	jr nc,mdxcmdend
	add a,a
	ld (.commandtable),a
.commandtable=$+1
	jr $
	jr mdxcmdend        ; 0 [End]
	jr .fadeout         ; 1 [Fade Out]
	jr .skip6bytes      ; 2 [PCM8 Call]
	jr .skipbyte        ; 3 [Key Off Disabled]
	jr .skipothersevent ; 4 [Event Of Another Channel]
	jr .rest            ; 5 [Note Without Pitch]
	;;;;;;;;;;;;;;;;;;;;; 6 [No Effect]
.skipbyte
	memory_stream_read_1 a
	ret
.fadeout
	memory_stream_read_1 a
	srl a
	add a,2
	ld (mdxplayer.fadeperiod),a
	ld (mdxplayer.fadeticks),a
	ret
.skip6bytes
	ld b,6
	jp memorystreamskip
.skipothersevent
	memory_stream_read_2 a,a
	cp 0x80
	ret c
	cp 0xe0
	jr c,.skipbyte
	jp mdxruncommand
.rest	memory_stream_read_1 a
	pop de
	jp mdxrest

mdxcmdsongloop
	call mdxreadoffset
	ld a,d
	or a
	jr z,mdxcmdend
	add hl,de
	jr nc,mdxcmdend
	call mdxseek
	jp mdxcountpass

mdxcmdend
	pop de
mdxendchannel
	set MDXSTATE_ENDED,(ix+MDXCHANNEL.state)
	call mdxchecksongend
	ld a,0x7f
	jp mdxrest

mdxchecksongend
	ld c,(1<<MDXSTATE_ENDED)|(1<<MDXSTATE_WAITING)
	call mdxcheckallchannels
	ret z
	xor a
	ld (mdxplayer.passesleft),a
	ret

mdxcheckallchannels
;c = mask for MDXCHANNEL.state
;out: zf=1 if a channel has none of these bits, hl and b are spoiled, de = MDXCHANNEL
	ld a,(mdxplayer.channelcount)
	ld b,a
	ld hl,mdxplayer.channels+MDXCHANNEL.state
	ld de,MDXCHANNEL
.loop	ld a,(hl)
	bit MDXSTATE_WOKEN,a
	jr z,$+4
	res MDXSTATE_WAITING,a
	and c
	ret z
	add hl,de
	djnz .loop
	ret

mdxcountpass
;a pass is over when all channels have jumped back or ended
	set MDXSTATE_LOOPED,(ix+MDXCHANNEL.state)
	ld c,(1<<MDXSTATE_LOOPED)|(1<<MDXSTATE_ENDED)
	call mdxcheckallchannels
	jr nz,.passisover
	ld c,(1<<MDXSTATE_LOOPED)|(1<<MDXSTATE_ENDED)|(1<<MDXSTATE_WAITING)
	call mdxcheckallchannels
	ret z
	ld a,(mdxplayer.fadeperiod)
	or a
	ret nz ;the fade-out ends the song
	ld hl,mdxplayer.stuckjumps
	inc (hl)
	ld a,(hl)
	cp MDXMAXSTUCKJUMPS
	ret c
	xor a
	ld (mdxplayer.passesleft),a
	ret
.passisover
	ld hl,mdxplayer.channels+MDXCHANNEL.state
	ld b,MDXCHANNELS
.resetloop
	res MDXSTATE_LOOPED,(hl)
	add hl,de
	djnz .resetloop
	ld hl,mdxplayer.passesleft
	ld a,(hl)
	or a
	ret z
	dec (hl)
	ret

mdxreadoffset
;out: de = offset, hl = position behind it
	memory_stream_read_2 d,e
	push de
	call memorystreamgetpos
	pop de
	ret

mdxcmdloopstart
;the byte behind the number of repeats is the counter
	ld hl,(memorystreamcurrentaddr)
	memory_stream_read_byte a
	memory_stream_write_byte a
	ld (memorystreamcurrentaddr),hl
	ret

mdxcmdloopend
	call mdxreadoffset
	push hl
	add hl,de
	jr nc,.goon
	push hl
	dec hl
	call mdxseek
	dec (hl)
	pop hl
	jr z,.goon
	pop de
	jp mdxseek
.goon	pop hl
	jp mdxseek

mdxcmdloopexit
;the offset leads to the argument of the loop's end
	call mdxreadoffset
	push hl
	add hl,de
	jr c,.stay
	call mdxseek
	call mdxreadoffset
	push hl
	add hl,de
	dec hl
	call mdxseek
	ld a,(hl)
	pop hl
	dec a
	jr nz,.stay
	pop de
	jp mdxseek
.stay	pop hl
	jp mdxseek

mdxcmddetune
	memory_stream_read_2 d,e
	ld (ix+MDXCHANNEL.detune),de
	ret

mdxcmdregister
	memory_stream_read_2 e,d
	ld a,e
	cp 0x12
	jr z,.tempo
	cp 0x1b
	jr nz,.notwaveform
	ld a,d
	ld (mdxplayer.register1b),a
	ld a,e
.notwaveform
	cp 0x10
	jp c,opmwritechip0
	cp 0x15
	jp nc,opmwritechip0
	ret
.tempo	ld a,d
	jp mdxsettempo

mdxcmdlegato
	set MDXFLAG_LEGATO,(ix+MDXCHANNEL.flags)
	ret

mdxcmdgate
	memory_stream_read_1 a
	ld (ix+MDXCHANNEL.gate),a
	ret

mdxcmdlouder
	ld a,(ix+MDXCHANNEL.volume)
	or a
	jp m,.attenuation
	cp 0x0f
	ret z
	inc (ix+MDXCHANNEL.volume)
	ret
.attenuation
	cp 0x80
	ret z
	dec (ix+MDXCHANNEL.volume)
	ret

mdxcmdquieter
	ld a,(ix+MDXCHANNEL.volume)
	or a
	ret z
	jp m,.attenuation
	dec (ix+MDXCHANNEL.volume)
	ret
.attenuation
	inc a
	ret z
	ld (ix+MDXCHANNEL.volume),a
	ret

mdxcmdvolume
	memory_stream_read_1 a
	ld (ix+MDXCHANNEL.volume),a
	ret

mdxcmdpan
	memory_stream_read_1 a
	rrca
	rrca
	and 0xc0
	ld c,a
	ld a,(ix+MDXCHANNEL.pan)
	and 0x3f
	or c
	ld (ix+MDXCHANNEL.pan),a
	set MDXFLAG_PAN,(ix+MDXCHANNEL.flags)
	ret

mdxcmdvoice
	memory_stream_read_1 a
	bit 3,(ix+MDXCHANNEL.index)
	jr nz,.samplebank
	call mdxgetvoiceposition
	ret z
	set MDXFLAG_VOICE,(ix+MDXCHANNEL.flags)
	push de
	call memorystreamgetpos
	ex (sp),hl
	inc hl
	call mdxseek
	ld hl,ix
	ld de,MDXCHANNEL.voice
	add hl,de
	ex de,hl
	ld bc,MDXVOICESIZE-1
	call memorystreamread
	pop hl
	jp mdxseek
.samplebank
	ld (ix+MDXCHANNEL.samplebank),a
	ret

mdxwritechannel
;ix = MDXCHANNEL
	bit 3,(ix+MDXCHANNEL.index)
	jp nz,mdxwritesamplechannel
	bit MDXFLAG_NOTE,(ix+MDXCHANNEL.flags)
	jr z,.nokeyon
	ld a,(ix+MDXCHANNEL.keyondelayticks)
	or a
	jr z,.keyon
	dec (ix+MDXCHANNEL.keyondelayticks)
.nokeyon
	call mdxwritepitch
	jp mdxwritevolume
.keyon	res MDXFLAG_NOTE,(ix+MDXCHANNEL.flags)
	bit MDXFLAG_VOICE,(ix+MDXCHANNEL.flags)
	call nz,mdxwritevoice
	bit MDXFLAG_PAN,(ix+MDXCHANNEL.flags)
	call nz,mdxwritepan
	bit MDXFLAG_KEYON,(ix+MDXCHANNEL.flags)
	call z,mdxrestartlfos
	xor a
	ld (ix+MDXCHANNEL.portamentooffset),a
	ld (ix+MDXCHANNEL.portamentooffset+1),a
	ld (ix+MDXCHANNEL.portamentooffset+2),a
	call mdxwritepitch
	call mdxwritevolume
	bit MDXFLAG_KEYON,(ix+MDXCHANNEL.flags)
	ret nz
	set MDXFLAG_KEYON,(ix+MDXCHANNEL.flags)
	call mdxreportnote
	ld e,0x08
	ld d,(ix+MDXCHANNEL.keyonvalue)
	jp opmwritechip0

mdxrestartlfos
	ld a,(ix+MDXCHANNEL.lfodelay)
	ld (ix+MDXCHANNEL.lfodelayticks),a
	or a
	jr z,.nodelay
	call mdxclearpitchlfooffset
	ld (ix+MDXCHANNEL.volumelfooffset),0
	ld (ix+MDXCHANNEL.volumelfooffset+1),0
	call mdxcountlfodelay
.nodelay
	bit MDXSTATE_RESTARTCHIPLFO,(ix+MDXCHANNEL.state)
	ret z
	ld de,0x0201
	call opmwritechip0
	ld d,0
	jp opmwritechip0

mdxwritevoice
	res MDXFLAG_VOICE,(ix+MDXCHANNEL.flags)
	set MDXFLAG_PAN,(ix+MDXCHANNEL.flags)
	ld (ix+MDXCHANNEL.writtenvolume),0xff
	ld a,(ix+MDXCHANNEL.pan)
	and 0xc0
	or (ix+MDXCHANNEL.voice+0)
	ld (ix+MDXCHANNEL.pan),a
	and 7
	ld l,a
	ld h,0
	ld de,mdxcarriers
	add hl,de
	ld a,(hl)
	ld (ix+MDXCHANNEL.carriers),a
	ld a,(ix+MDXCHANNEL.voice+1)
	add a,a
	add a,a
	add a,a
	or (ix+MDXCHANNEL.index)
	ld (ix+MDXCHANNEL.keyonvalue),a
	ld hl,ix
	ld de,MDXCHANNEL.voice+2
	add hl,de
	ld a,(ix+MDXCHANNEL.carriers)
	add a,a
	add a,a
	add a,a
	add a,a
	ld d,a ;bits 4-7, the first four registers have no level
	ld a,0x40
	or (ix+MDXCHANNEL.index)
	ld e,a
	ld bc,OPM0_DAT
.loop	ld a,(hl)
	inc hl
	in f,(c)
	jp m,$-2
	ld bc,OPM0_REG
	out (c),e
	ld bc,OPM0_DAT
	srl d
	jr nc,$+4
	ld a,0x7f ;silent until mdxwritevolume
	in f,(c)
	jp m,$-2
	out (c),a
	ld a,e
	add a,8
	ld e,a
	jr nc,.loop
	ret

mdxwritepan
	res MDXFLAG_PAN,(ix+MDXCHANNEL.flags)
	ld a,0x20
	or (ix+MDXCHANNEL.index)
	ld e,a
	ld d,(ix+MDXCHANNEL.pan)
	jp opmwritechip0

mdxwritepitch
;a song may have changed the registers with FE, that lasts until the pitch changes
	ld hl,(ix+MDXCHANNEL.pitch)
	ld de,(ix+MDXCHANNEL.portamentooffset+1)
	add hl,de
	ld de,(ix+MDXCHANNEL.pitchlfooffset+1)
	add hl,de
	ld de,(ix+MDXCHANNEL.writtenpitch)
	ld a,l
	cp e
	jr nz,.changed
	ld a,h
	cp d
	ret z
.changed
	ld (ix+MDXCHANNEL.writtenpitch),hl
	ld a,h
	cp (MDXMAXPITCH+1)/256
	jr c,.inrange
	rla
	ld hl,0
	jr c,.inrange
	ld hl,MDXMAXPITCH
.inrange
	add hl,hl
	add hl,hl
	ld d,l
	ld a,0x30
	or (ix+MDXCHANNEL.index)
	ld e,a
	call opmwritechip0
	ld l,h
	ld h,0
	ld bc,mdxkeycodes
	add hl,bc
	ld d,(hl)
	ld a,e
	sub 8
	ld e,a
	jp opmwritechip0

mdxwritevolume
	ld a,(ix+MDXCHANNEL.volume)
	or a
	jp m,.attenuation
	ld l,a
	ld h,0
	ld de,mdxvolumes
	add hl,de
	ld a,(hl)
.attenuation
	and 0x7f
	ld hl,mdxplayer.fade
	add a,(hl)
	jp p,$+5
	ld a,0x7f
	add a,(ix+MDXCHANNEL.volumelfooffset+1)
	jr c,.silent
	jp p,$+5
.silent	ld a,0x7f
	cp (ix+MDXCHANNEL.writtenvolume)
	ret z
	ld (ix+MDXCHANNEL.writtenvolume),a
	set VISUALIZEREVENTBIT,(ix+MDXCHANNEL.visualizerlevel)
	ld (.volume),a
	ld a,(ix+MDXCHANNEL.carriers)
	ld (.carriers),a
	ld hl,ix
	ld de,MDXCHANNEL.voice+MDXVOICELEVELS
	add hl,de
	ld a,0x60
	or (ix+MDXCHANNEL.index)
	ld e,a
.loop
.carriers=$+1
	ld a,0
	srl a
	ld (.carriers),a
	ld a,(hl)
	inc hl
	jr nc,.modulator
.volume=$+1
	add a,0
	jp p,$+5
	ld a,0x7f
	ld d,a
	call opmwritechip0
.modulator
	ld a,e
	add a,8
	ld e,a
	jp p,.loop
	ret

mdxkeycodes ;the chip has 16 codes for 12 semitones
.semitone=0
	dup 96
	db .semitone+.semitone/3
.semitone=.semitone+1
	edup
mdxvolumes
	db 0x2a,0x28,0x25,0x22,0x20,0x1d,0x1a,0x18,0x15,0x12,0x10,0x0d,0x0a,0x08,0x05,0x02
mdxcarriers ;for each CON
	db 0x08,0x08,0x08,0x08,0x0c,0x0e,0x0e,0x0f
