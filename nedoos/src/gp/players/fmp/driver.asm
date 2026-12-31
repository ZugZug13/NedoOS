; Plays FMP songs as the driver of the PC-98 does: header, title, channels, commands, FM, SSG, rhythm and ADPCM
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
;
; The format was learned from 98fmplayer, Copyright (c) 2016, Takamichi Horikawa, BSD-2-Clause, https://github.com/myon98/98fmplayer
; TODO: LFO of the chip

FMPSIGNATURESIZE = 4 ;"FMC" and the version
FMPRAWTITLESIZE = 256
FMPLINEEND = 0x0a
FMPESCAPE = 0x1b
FMPPOSITIONSOFFSET = 2 ;in the header, in all formats
FMPFORMAT1LOOPS = 0x0e
FMPNOSLOT = 0xff
FMPNOPOSITION = 0xffff
FMPNOFM = 7 ;bits in FMPCHANNEL.registeroffset
FMPSSG = 6 ;bits 0-1 are the number of the SSG channel
FMPADPCM = 5
FMPADPCMCHANNEL = 6
FMPFIRSTEXTENDEDCHANNEL = 10 ;three more channels for the operators of FM3
FMPRHYTHMCHANNEL = 13
FMPCHANNELS = 14
FMPALLCHANNELS = 0x1f3f ;as in FMPCHANNEL.mask, the song doesn't wait for the extended channels
FMPPASSES = 2 ;a song that loops is played twice
FMPMAXCOMMANDS = 1024 ;without a note in between, songs have up to 468
FMPMAXSTUCKJUMPS = 32 ;while the only channels that haven't looped wait
FMPDEFAULTTIMERB = 0xca
FMPDEFAULTVOLUME = 0x1a
FMPLEVELBOOST = 8 ;FM of the YM2608 is quieter than that of the YM2203
FMPLOWESTFNUM = 0x26a
FMPHIGHESTFNUM = 0x4d3
FMPREST = 0x61
FMPFIRSTCOMMAND = 0x62
FMPLASTFMCOMMAND = 0xe3
FMPLOOPENDSIZE = 4 ;without the command
FMPVOICESIZE = 25 ;fmpcmdfmvoice multiplies with it
FMPVOICELEVELS = 4 ;offset in a voice
FMPYM2608VERSION = 0x2a ;older songs have only the channels of the YM2203
FMPVOICELEVELSVERSION = 6 ;older songs ignore the levels of the carriers
FMPOPERATORS = 4
FMPFM3KEYOFFVALUE = 2 ;FM3, its operators can have their own pitch and key
FMPTIMERCONTROL = 0x2a ;register 0x27: timer B runs, its flag is reset
FMPTIMERCONTROL_FM3PITCHES = 6
FMPPITCHLFOS = 3 ;P, Q, R
FMPWAVEFORMS = 7
FMPWAVEFORM_TRIANGLE = 0
FMPWAVEFORM_STAIRCASE = 4
FMPWAVEFORM_RANDOM = 6
FMPDEFAULTRHYTHMLEVEL = 0x3c
FMPDEFAULTRHYTHMSOUND = 0xdc ;both sides, volume 0x1c
FMPRHYTHMVOLUMES = 0x20
FMPDEFAULTSSGMIXER = 0x38 ;tone without noise
FMPDEFAULTSSGVOLUME = 0x0e
FMPMAXSSGVOLUME = 0x10 ;for command 6B, 69 can set more
FMPDEFAULTRELEASERATE = 0x0a
FMPDEFAULTADPCMVOLUME = 0x80
FMPDEFAULTADPCMPAN = 0xc0
FMPADPCMNOTES = 48 ;the pitches repeat behind them

	struct FMPFORMAT
versionsend db 0 ;the first version behind this format
size db 0 ;of the header without the bar length and the flags behind it
loops db 0 ;offset of the loop positions
voices db 0 ;offset of the FM voices
	ends

	struct FMPLOADER
lastposition ds 2 ;in the file
signatureposition ds 2 ;behind the song data
version ds 1
format ds 2 ;address of FMPFORMAT.size
rawtitle ds FMPRAWTITLESIZE ;Shift-JIS
	ends

	struct FMPLFOTIMER
delay ds 1 ;0 = the LFO never moves
delayticks ds 1
speed ds 1
speedticks ds 1
	ends

	struct FMPPITCHLFO
timer FMPLFOTIMER
rate ds 2
step ds 2
depth ds 1
depthticks ds 1
waveform ds 1
	ends

	struct FMPVOLUMELFO
timer FMPLFOTIMER
rate ds 1
step ds 1
depth ds 1
depthticks ds 1
	ends

	struct FMPLEVELLFO
lfo FMPVOLUMELFO
offset ds 1 ;to the levels of the voice
operators ds 1 ;bit 0 = the one at 0x40, bit 7 = restart at each note
	ends

	struct FMPENVELOPE ;as in the song
startlevel ds 1
attackrate ds 1
decayrate ds 1
sustainlevel ds 1
sustainrate ds 1
releaserate ds 1
	ends

	struct FMPSAMPLE ;as in the song
start ds 2 ;in units of 32 bytes
end ds 2 ;the last unit
pitch ds 2 ;delta-N, the one of the note is added
	ends

	struct FMPCHANNEL
mask ds 2 ;bit of this channel in FMPPLAYER, low and high byte as the two groups of command 6F
keyoffvalue ds 1 ;register 0x28, bit 2 = second register bank
registeroffset ds 1
commandtable ds 2
index ds 1
state ds 1
flags ds 1
position ds 2 ;of the next event in the file
loopposition ds 2
ticksleft ds 1
defaultlength ds 1
gate ds 1 ;ticks between key off and the next event
gateeighths ds 1 ;of the length until key off, for songs with FMPSONGFLAG_GATEEIGHTHS
keyondelay ds 1
keyondelayticks ds 1
note ds 1
transpose ds 1
pitch ds 2 ;block and F-number, SSG: period in the lowest octave
writtenpitch ds 2
detune ds 2
volume ds 1 ;attenuation, SSG: 1 = silent
playedvolume ds 1 ;with the LFO, SSG: level of the envelope
pan ds 1 ;register 0xB4
carriers ds 1
voicelevels ds FMPOPERATORS
operatormask ds 1 ;operators this channel doesn't play: bits 0-3 for the registers, bits 4-7 for the key
bendnote ds 1
bendtarget ds 2
benddelay ds 1
bendspeed ds 1
bendspeedticks ds 1
bendrate ds 1
lfos ds 1
pitchlfos ds FMPPITCHLFO*FMPPITCHLFOS
volumelfo FMPVOLUMELFO
levellfo FMPLEVELLFO
envelope FMPENVELOPE
envelopeflags ds 1
envelopepeak ds 1
octave ds 1
writtenvolume ds 1
ppz8sample ds 1 ;number in the PVI file
	ends

FMPCHANNELSETUPSIZE = FMPCHANNEL.index
	assert FMPCHANNEL <= 128 ;all fields are addressed with ix

	struct FMPPLAYER
playingchannels ds 2
unloopedchannels ds 2 ;in this pass of the song
waitingchannels ds 2
passesleft ds 1
stuckjumps ds 1
time ds 3 ;since the start of the song, in units of 288 microseconds
commandsleft ds 2
timerb ds 1
timercontrol ds 1
fm3keys ds 1 ;as in register 0x28
fm3algorithm ds 1
fm3detunes ds FMPOPERATORS
songflags ds 1 ;from the header
voicesposition ds 2 ;in the file
envelopesposition ds 2
samplesposition ds 2
sample FMPSAMPLE
ssgmixer ds 1
voicelevelsmask ds 1
random ds 1
rhythmlevel ds 1
rhythmsounds ds 8 ;registers 0x18-0x1D, a damaged song can use two more
bars ds FMPBAR*FMPBARS
voice ds FMPVOICESIZE
channels ds FMPCHANNEL*FMPCHANNELS
	ends

FMPSONGFLAG_GATEEIGHTHS = 0 ;fmpstartnote shifts it out
FMPSONGFLAG_PPZ8 = 1 ;names a file for PPZ8
FMPSONGFLAG_FIXOCTAVE = 2

FMPSTATE_ENDED = 0
FMPSTATE_START = 1 ;the next event starts without waiting for the end of a note

FMPFLAG_KEYON = 0
FMPFLAG_SLUR = 1
FMPFLAG_TIECONTINUES = 2
FMPFLAG_NEWNOTE = 3
FMPFLAG_PITCHBEND = 4
FMPFLAG_REST = 5
FMPFLAG_TIE = 6
FMPFLAG_KEYDOWN = 7 ;FM only, a key on that finds it set starts no note

FMPENVELOPE_KEYON = 0
FMPENVELOPE_RELEASE = 1
FMPENVELOPE_ATTACKDONE = 2
FMPENVELOPE_DECAYDONE = 3
FMPENVELOPE_SILENT = 4
FMPENVELOPE_PPZ8 = 5 ;tone and noise are off, the channel plays samples

FMPLFO_E = 0 ;as in command 75
FMPLFO_W = 1
FMPLFO_A = 2
FMPLFO_R = 3
FMPLFO_Q = 4
FMPLFO_P = 5
FMPLFO_RESETPITCH = 6 ;at the next key on
FMPLFOSWITCHES = 0x3f

fmpcheckheader
;out: cf=1 if this isn't an FMP song or a part of it is missing, otherwise the comment is the next in the stream
	ld hl,(memorystreamsize)
	ld a,(memorystreamsize+2)
	ld de,1
	sub hl,de
	sbc a,0
	ret c
	ld (fmploader.lastposition),hl
	ld hl,0
	ld de,hl
	call memorystreamseek
	call memorystreamread2
	ld (fmploader.signatureposition),de
	ld hl,(fmploader.lastposition)
	sub hl,de
	ret c
	ld bc,FMPSIGNATURESIZE-1
	sbc hl,bc
	ret c
	ex de,hl
	ld de,0
	call memorystreamseek
	call memorystreamread4
	ld e,a
	ld hl,'MF'
	sub hl,bc
	scf
	ret nz
	ld a,d
	cp 'C'
	scf
	ret nz
	ld a,e
	ld (fmploader.version),a
	ld hl,fmpformats
	ld de,FMPFORMAT
	ld b,FMPFORMATS
.formatloop
	cp (hl)
	jr c,.checksize
	add hl,de
	djnz .formatloop
	scf
	ret
.checksize
	inc hl
	ld (fmploader.format),hl
	ld e,(hl)
	dec e
	ld hl,(fmploader.lastposition)
	sub hl,de
	ret

fmpsettitle
;the first line of the comment is the title, fmpcheckheader has to be called before
;GP shows the file name if titlestr is empty
	ld hl,(fmploader.lastposition)
	ld de,(fmploader.signatureposition)
	sub hl,de
	ld de,FMPSIGNATURESIZE-2 ;.read counts before it reads, so one more than the comment has
	sbc hl,de
	inc h
	dec h
	jr z,$+4
	ld l,FMPRAWTITLESIZE-1
	ld b,l
	ld de,fmploader.rawtitle
.loop	call .read
	jr z,.end
	cp FMPESCAPE
	jr z,.escape
	ld (de),a
	inc de
	jr .loop
.escape
	call .read
	jr z,.end
	cp '!'
	jr z,.skipcharacter
	cp '['
	jr nz,.loop
.parameterloop
	call .read
	jr z,.end
	and 0xf0
	cp 0x30 ;digits, semicolon and the other parameter characters
	jr z,.parameterloop
	jr .loop
.skipcharacter
	call .read
	jr nz,.loop
.end	xor a
	ld (de),a
	ld hl,fmploader.rawtitle
	ld de,titlestr
	ld bc,TITLELENGTH
	jp romanize

.read
;b = remaining characters+1
;out: a = character, zf=1 at the end of the line
;keeps de
	dec b
	ret z
	call memorystreamread1
	or a
	ret z
	cp FMPLINEEND
	ret

fmpsetboardname
;the board the song was written for, fmploadsamples changes it for songs with ADPCM samples
	ld hl,board26kstr
	ld a,(fmploader.version)
	cp FMPYM2608VERSION
	jr c,$+5
	ld hl,board86str
	ld (playerwindowui.board+CUSTOMUIPRINTTEXT.straddr),hl
	ret

fmpseek
;hl = position in the file
;out: hl = read address
	ld de,0
	jp memorystreamseek

fmpsecurefileend
;damaged songs can point anywhere in 64 KB, so this must be memory of the song
	ld a,(memorystreampagecount)
	ld e,a
	ld d,0
	ld hl,memorystreampages
	ld c,(hl)
	add hl,de
.pageloop
	cp MEMORYSTREAMMAXPAGES
	ret nc
	ld (hl),c
	inc hl
	inc a
	jr .pageloop

fmpinitchannels
;fmpcheckheader has to be called before
	ld hl,fmpplayer
	ld de,fmpplayer+1
	ld bc,FMPPLAYER-1
	ld (hl),0
	ldir
	ld hl,(fmploader.signatureposition)
	dec hl
	dec hl
	call fmpseek
	call memorystreamread2
	ld (fmpplayer.envelopesposition),de
	ld hl,0
	call fmpseek ;now the header is at 0x8000
	ld a,FMPPASSES
	ld (fmpplayer.passesleft),a
	ld a,FMPDEFAULTTIMERB
	ld (fmpplayer.timerb),a
	ld a,FMPTIMERCONTROL
	ld (fmpplayer.timercontrol),a
	ld hl,FMPALLCHANNELS
	ld (fmpplayer.playingchannels),hl
	ld (fmpplayer.unloopedchannels),hl
	ld a,(fmploader.version)
	and 0x0f
	cp FMPVOICELEVELSVERSION
	sbc a,a
	cpl
	ld (fmpplayer.voicelevelsmask),a
	ld hl,(fmploader.format)
	ld e,(hl)
	ld d,0x80
	inc hl
	ld a,(hl)
	ld (.loopsoffset),a
	inc hl
	ld l,(hl)
	ld h,0
	ld (fmpplayer.voicesposition),hl
	ld a,(de) ;ticks in a bar
	srl a
	srl a
	ld (.defaultlength),a
	inc e
	ld a,(de)
	ld (fmpplayer.songflags),a
	inc e
	ex de,hl
	ld e,(hl)
	inc hl
	ld d,(hl)
	ld (fmpplayer.samplesposition),de
	ld ix,fmpplayer.channels
	ld hl,fmpchannelsetups
	xor a
.loop	ld (ix+FMPCHANNEL.index),a
	ld de,ix
	ld bc,FMPCHANNELSETUPSIZE
	ldir
	ld a,(.loopsoffset)
	cp FMPFORMAT1LOOPS
	ld a,(hl)
	inc hl
	jr nz,$+3
	ld a,(hl)
	inc hl
	push hl
	ld hl,FMPNOPOSITION
	ld de,hl
	cp FMPNOSLOT
	jr z,.setpositions
	add a,a
	ld c,a
	add a,FMPPOSITIONSOFFSET
	ld b,a
	ld a,(.loopsoffset)
	dec a
	cp b
	jr c,.setpositions ;this format doesn't have the channel
	ld l,b
	ld h,0x80
	ld e,(hl)
	inc hl
	ld d,(hl)
	ld a,c
.loopsoffset=$+1
	add a,0
	ld l,a
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
.setpositions
	ld (ix+FMPCHANNEL.position),de
	ld (ix+FMPCHANNEL.loopposition),hl
	pop hl
.defaultlength=$+3
	ld (ix+FMPCHANNEL.defaultlength),0
	ld (ix+FMPCHANNEL.gate),1
	ld (ix+FMPCHANNEL.gateeighths),8
	ld (ix+FMPCHANNEL.volume),FMPDEFAULTVOLUME
	ld (ix+FMPCHANNEL.playedvolume),FMPDEFAULTVOLUME
	set FMPSTATE_START,(ix+FMPCHANNEL.state)
	bit FMPSSG,(ix+FMPCHANNEL.registeroffset)
	call nz,fmpinitssgchannel
	ld a,(ix+FMPCHANNEL.index)
	ld de,FMPCHANNEL
	add ix,de
	inc a
	cp FMPCHANNELS
	jr nz,.loop
	ld a,0xff
	ld (fmpplayer.channels+FMPCHANNEL*FMPFIRSTEXTENDEDCHANNEL+FMPCHANNEL.operatormask),a
	ld (fmpplayer.channels+FMPCHANNEL*(FMPFIRSTEXTENDEDCHANNEL+1)+FMPCHANNEL.operatormask),a
	ld (fmpplayer.channels+FMPCHANNEL*(FMPFIRSTEXTENDEDCHANNEL+2)+FMPCHANNEL.operatormask),a
	ret

fmpinitssgchannel
;ix = FMPCHANNEL
;keeps hl
	ld (ix+FMPCHANNEL.volume),FMPDEFAULTSSGVOLUME
	xor a
	ld (ix+FMPCHANNEL.playedvolume),a
	dec a
	ld (ix+FMPCHANNEL.envelope.startlevel),a
	ld (ix+FMPCHANNEL.envelope.attackrate),a
	ld (ix+FMPCHANNEL.envelope.decayrate),a
	ld (ix+FMPCHANNEL.envelope.sustainlevel),a
	ld (ix+FMPCHANNEL.envelope.releaserate),FMPDEFAULTRELEASERATE
	ret

fmpinitchip
;opnainit has to be called before
	ld a,FMPDEFAULTSSGMIXER
	call fmpsetssgmixer
	ld a,FMPDEFAULTRHYTHMLEVEL
	call fmpsetrhythmlevel
	ld hl,fmpplayer.rhythmsounds
	ld de,FMPDEFAULTRHYTHMSOUND*256+0x18
.rhythmloop
	ld (hl),d
	inc hl
	call opnawritefm1
	inc e
	ld a,e
	cp 0x1e
	jr nz,.rhythmloop
	ld ix,fmpplayer.channels+FMPCHANNEL*FMPADPCMCHANNEL
	ld (ix+FMPCHANNEL.gate),0
	ld (ix+FMPCHANNEL.pan),FMPDEFAULTADPCMPAN
	call fmpwriteadpcmpan
	ld a,FMPDEFAULTADPCMVOLUME
	call fmpsetadpcmvolume
	jp fmpwritetempo

fmpupdatechannels
	ld ix,fmpplayer.channels
.loop	bit FMPSTATE_ENDED,(ix+FMPCHANNEL.state)
	jr nz,.next
	ld a,(ix+FMPCHANNEL.index)
	cp FMPRHYTHMCHANNEL
	jp z,fmpupdaterhythm
	call fmpupdatechannel
	bit FMPSTATE_ENDED,(ix+FMPCHANNEL.state)
	jr z,.write
	ld a,(ix+FMPCHANNEL.index) ;the end of an extended channel comes one update earlier
	cp FMPFIRSTEXTENDEDCHANNEL
	jr nc,.next
.write	bit FMPNOFM,(ix+FMPCHANNEL.registeroffset)
	call z,fmpwritechannel
	bit FMPSSG,(ix+FMPCHANNEL.registeroffset)
	call nz,fmpwritessgchannel
	bit FMPADPCM,(ix+FMPCHANNEL.registeroffset)
	call nz,fmpwriteadpcmchannel
.next	ld a,(ix+FMPCHANNEL.index)
	cp FMPRHYTHMCHANNEL
	ret z
	ld de,FMPCHANNEL
	add ix,de
	jr .loop

fmpupdatechannel
;ix = FMPCHANNEL
	ld hl,(fmpplayer.waitingchannels)
	ld a,l
	and (ix+FMPCHANNEL.mask)
	ret nz
	ld a,h
	and (ix+FMPCHANNEL.mask+1)
	ret nz
	bit FMPSTATE_START,(ix+FMPCHANNEL.state)
	jr nz,fmpstartevent
	ld a,(ix+FMPCHANNEL.keyondelayticks)
	or a
	jr z,.nokeyondelay
	dec (ix+FMPCHANNEL.keyondelayticks)
	call z,fmpstartnote
.nokeyondelay
	ld a,(ix+FMPCHANNEL.flags)
	and (1<<FMPFLAG_TIE)|(1<<FMPFLAG_REST)
	jr nz,.keepkey
	ld a,(ix+FMPCHANNEL.ticksleft)
	or a
	jr z,.keepkey
	cp (ix+FMPCHANNEL.gate)
	call z,fmpkeyoffbygate
.keepkey
	bit FMPFLAG_PITCHBEND,(ix+FMPCHANNEL.flags)
	call nz,fmpupdatepitchbend
	dec (ix+FMPCHANNEL.ticksleft)
	ret nz
	bit FMPFLAG_TIE,(ix+FMPCHANNEL.flags)
	jr nz,.tied
	res FMPFLAG_PITCHBEND,(ix+FMPCHANNEL.flags)
	call fmpkeyoff
	jr fmpstartevent
.tied	res FMPFLAG_TIE,(ix+FMPCHANNEL.flags)
	res FMPFLAG_SLUR,(ix+FMPCHANNEL.flags)
	set FMPFLAG_TIECONTINUES,(ix+FMPCHANNEL.flags)
fmpstartevent
	ld de,fmpreadevent
fmpseekevent
;ix = FMPCHANNEL
;de = fmpreadevent or fmpreadrhythmevent
	push de
	res FMPSTATE_START,(ix+FMPCHANNEL.state)
	ld hl,FMPMAXCOMMANDS
	ld (fmpplayer.commandsleft),hl
	ld hl,(ix+FMPCHANNEL.position)
	ld de,(fmploader.lastposition) ;the end of the comment, no song has events there
	sub hl,de
	jp nc,fmpcmdsongloop
	add hl,de
	jp fmpseek

fmpcountcommand
;out: zf=1 if the channel has read too many commands without a note
	ld hl,(fmpplayer.commandsleft)
	dec hl
	ld (fmpplayer.commandsleft),hl
	ld a,h
	or l
	ret

fmpreadevent
	ld de,fmpreadevent
	push de
	call fmpcountcommand
	jp z,fmpcmdgiveup
	memory_stream_read_1 a
	ld c,a
	and 0x7f
	cp FMPFIRSTCOMMAND
	jr nc,fmpruncommand
	pop de
	ld d,a
	ld a,(ix+FMPCHANNEL.defaultlength)
	bit 7,c
	jr nz,.setlength
	memory_stream_read_1 a
.setlength
	ld (ix+FMPCHANNEL.ticksleft),a
	ld a,d
	cp FMPREST
	jr z,.rest
	add a,(ix+FMPCHANNEL.transpose)
	ld b,a
	res FMPFLAG_REST,(ix+FMPCHANNEL.flags)
	ld a,(ix+FMPCHANNEL.keyondelay)
	ld (ix+FMPCHANNEL.keyondelayticks),a
	or a
	call z,fmpstartnote
	ld a,b
	cp (ix+FMPCHANNEL.note)
	ld (ix+FMPCHANNEL.note),b
	jr nz,.newnote
	bit FMPFLAG_TIECONTINUES,(ix+FMPCHANNEL.flags)
	jr nz,fmpstoreposition
.newnote
	set FMPFLAG_NEWNOTE,(ix+FMPCHANNEL.flags)
	res FMPFLAG_TIECONTINUES,(ix+FMPCHANNEL.flags)
	bit FMPFLAG_SLUR,(ix+FMPCHANNEL.flags)
	call nz,fmpkeyoff
	jr fmpstoreposition
.rest	ld (ix+FMPCHANNEL.note),a
	ld a,(ix+FMPCHANNEL.flags)
	and 255-(1<<FMPFLAG_TIE)-(1<<FMPFLAG_PITCHBEND)
	or 1<<FMPFLAG_REST
	ld (ix+FMPCHANNEL.flags),a
	call fmpkeyoff
fmpstoreposition
	call memorystreamgetpos
	ld (ix+FMPCHANNEL.position),hl
	ret

fmpruncommand
;ix = FMPCHANNEL
;c = command, a = its bits 0-6
	bit 7,c
	jr nz,.fmcommand
	sub FMPFIRSTCOMMAND
	add a,a
	ld e,a
	ld d,0
	ld hl,(ix+FMPCHANNEL.commandtable)
	add hl,de
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	jp (hl)
.fmcommand
	ld a,c
	cp FMPLASTFMCOMMAND+1
	jr nc,.invalid
	bit FMPNOFM,(ix+FMPCHANNEL.registeroffset)
	jp z,fmpcmdskip2 ;E2, E3 [Level Of Single Operators]
.invalid
	pop de
	ld hl,FMPNOPOSITION
	ld (ix+FMPCHANNEL.position),hl
	ret

fmpupdaterhythm
;ix = FMPCHANNEL
	bit FMPSTATE_START,(ix+FMPCHANNEL.state)
	jr nz,.startevent
	dec (ix+FMPCHANNEL.ticksleft)
	ret nz
.startevent
	ld de,fmpreadrhythmevent
	jp fmpseekevent

fmpreadrhythmevent
	ld de,fmpreadrhythmevent
	push de
	call fmpcountcommand
	jp z,fmpcmdgiveup
	memory_stream_read_1 a
	or a
	jp p,.drums
	cp 0xc0
	jp nc,fmpcmdrhythmlevel
	cp 0xa0
	jp nc,fmpcmdrhythmpan
	cp 0x90
	jr c,.volume
	jp z,fmpcmddefaultlength
	cp 0x92
	jp c,fmpcmdloopend
	jp z,fmpcmdloopexit
	cp 0x94
	jp c,fmpcmdsongloop
	jp z,fmpcmdrhythmlouder
	cp 0x96
	jp c,fmpcmdrhythmquieter
	cp 0x98
	jp nc,fmpcmdrhythmsoundquieter
	jp fmpcmdrhythmvolume
.volume	cp 0x88
	jp nc,fmpcmdrhythmsoundlouder
	jp fmpcmdrhythmvolume
.drums	pop de
	push af
	and 0x3f
	ld d,a
	ld e,0x10
	call opnawritefm1
	call fmpreportdrums
	pop af
	bit 6,a
	ld a,(ix+FMPCHANNEL.defaultlength)
	jr nz,.setlength
	memory_stream_read_1 a
.setlength
	ld (ix+FMPCHANNEL.ticksleft),a
	jp fmpstoreposition

fmpstartnote
;ix = FMPCHANNEL
;keeps b
	set FMPFLAG_KEYON,(ix+FMPCHANNEL.flags)
	bit FMPSSG,(ix+FMPCHANNEL.registeroffset)
	call nz,fmprestartenvelope
	ld a,(fmpplayer.songflags)
	rra
	ret nc
	ld e,(ix+FMPCHANNEL.ticksleft)
	ld a,e
	cp 16
	jr c,.multiply
	rrca
	rrca
	rrca
	and 0x1f
.multiply
	ld d,a
	ld l,(ix+FMPCHANNEL.gateeighths)
	inc l
	xor a
.multiplyloop
	dec l
	jr z,.multiplied
	add a,d
	jr .multiplyloop
.multiplied
	ld l,a
	ld a,e
	cp 16
	jr nc,.setgate
	srl l
	srl l
	srl l
.setgate
	sub l
	ld (ix+FMPCHANNEL.gate),a
	ret

fmpkeyoffbygate
;ix = FMPCHANNEL
	bit FMPADPCM,(ix+FMPCHANNEL.registeroffset)
	call nz,fmpstopsample
	bit FMPENVELOPE_PPZ8,(ix+FMPCHANNEL.envelopeflags)
	call nz,fmpmuteppz8sample
fmpkeyoff
;ix = FMPCHANNEL
;a sample goes on until the next note, only the gate stops it
	res FMPFLAG_TIECONTINUES,(ix+FMPCHANNEL.flags)
	bit FMPSSG,(ix+FMPCHANNEL.registeroffset)
	jp nz,fmpreleaseenvelope
	bit FMPNOFM,(ix+FMPCHANNEL.registeroffset)
	ret nz
fmpwritekeyoff
;ix = FMPCHANNEL
	res FMPFLAG_KEYDOWN,(ix+FMPCHANNEL.flags)
	ld a,(ix+FMPCHANNEL.keyoffvalue)
	cp FMPFM3KEYOFFVALUE
	jr nz,fmpwritekeys
	ld a,(ix+FMPCHANNEL.operatormask)
	ld hl,fmpplayer.fm3keys
	and (hl)
	jr fmpwritefm3keys

fmpwritekeyon
;ix = FMPCHANNEL
	bit FMPFLAG_KEYDOWN,(ix+FMPCHANNEL.flags)
	set FMPFLAG_KEYDOWN,(ix+FMPCHANNEL.flags)
	call z,fmpreportfmnote
	ld a,(ix+FMPCHANNEL.keyoffvalue)
	cp FMPFM3KEYOFFVALUE
	ld a,0xf0
	jr nz,fmpwritekeys
	ld a,(ix+FMPCHANNEL.operatormask)
	cpl
	ld hl,fmpplayer.fm3keys
	or (hl)
fmpwritefm3keys
	and 0xf0
	ld (hl),a
fmpwritekeys
;ix = FMPCHANNEL
;a = operators, bits 0-3 as in FMPCHANNEL.keyoffvalue or 0
	or (ix+FMPCHANNEL.keyoffvalue)
	ld d,a
	ld e,0x28
	jp opnawritefm1

fmpupdatepitchbend
;ix = FMPCHANNEL
	dec (ix+FMPCHANNEL.benddelay)
	ret nz
	inc (ix+FMPCHANNEL.benddelay)
	dec (ix+FMPCHANNEL.bendspeedticks)
	ret nz
	ld a,(ix+FMPCHANNEL.bendspeed)
	ld (ix+FMPCHANNEL.bendspeedticks),a
	ld a,(ix+FMPCHANNEL.bendrate)
	or a
	ret z
	ld e,a
	rla
	sbc a,a
	ld d,a
	ld hl,(ix+FMPCHANNEL.pitch)
	add hl,de
	ld (ix+FMPCHANNEL.pitch),hl
	bit FMPSSG,(ix+FMPCHANNEL.registeroffset)
	jr nz,fmpcheckssgpitchbend
	ld bc,(ix+FMPCHANNEL.bendtarget)
	sub hl,bc
	jr z,.targetreached
	sbc a,a
	xor d
	ret nz
.targetreached
	ld (ix+FMPCHANNEL.pitch),bc
	ld a,(ix+FMPCHANNEL.bendnote)
	ld (ix+FMPCHANNEL.note),a
	res FMPFLAG_PITCHBEND,(ix+FMPCHANNEL.flags)
	ld de,fmprestartpitchlfowithoutdelay
	jr fmpforpitchlfos

fmpcheckssgpitchbend
;ix = FMPCHANNEL
;hl = FMPCHANNEL.pitch
;d = 0xff if it falls, otherwise 0
	call fmpshiftperiod
	ld bc,(ix+FMPCHANNEL.bendtarget)
	sub hl,bc
	ret z
	sbc a,a
	xor d
	ret nz
	res FMPFLAG_PITCHBEND,(ix+FMPCHANNEL.flags)
	ld a,(ix+FMPCHANNEL.bendnote)
	ld (ix+FMPCHANNEL.note),a
	jp fmpsetssgnote

fmprestartpitchlfos
;ix = FMPCHANNEL
	ld de,fmprestartpitchlfo
fmpforpitchlfos
;ix = FMPCHANNEL
;de = function, called for each LFO that is on with iy = FMPPITCHLFO
	ld a,(ix+FMPCHANNEL.lfos)
	and (1<<FMPLFO_P)|(1<<FMPLFO_Q)|(1<<FMPLFO_R)
	ret z
	ld (.function),de
	ld de,FMPCHANNEL.pitchlfos
	call fmpgetlfo
	add a,a
	add a,a
	ld b,FMPPITCHLFOS
.loop	add a,a
	push af
	push bc
.function=$+1
	call c,0
	pop bc
	pop af
	ld de,FMPPITCHLFO
	add iy,de
	djnz .loop
	ret

fmpgetlfo
;ix = FMPCHANNEL
;de = offset of the LFO in FMPCHANNEL
;out: iy = address of the LFO
;keeps a
	ld iy,ix
	add iy,de
	ret

fmpcountlfo
;iy = FMPLFOTIMER
;out: zf=1 if the LFO moves now
	ld a,(iy+FMPLFOTIMER.delay)
	or a
	jr z,.off
	dec (iy+FMPLFOTIMER.delayticks)
	ret nz
	inc (iy+FMPLFOTIMER.delayticks)
	dec (iy+FMPLFOTIMER.speedticks)
	ret nz
	ld a,(iy+FMPLFOTIMER.speed)
	ld (iy+FMPLFOTIMER.speedticks),a
	ret
.off	inc a
	ret

fmprestartpitchlfo
;iy = FMPPITCHLFO
	ld a,(iy+FMPPITCHLFO.timer.delay)
	ld (iy+FMPPITCHLFO.timer.delayticks),a
fmprestartpitchlfowithoutdelay
	ld (iy+FMPPITCHLFO.timer.speedticks),1
	ld a,(iy+FMPPITCHLFO.depth)
	srl a
	ld (iy+FMPPITCHLFO.depthticks),a
	ld de,(iy+FMPPITCHLFO.rate)
	ld a,(iy+FMPPITCHLFO.waveform)
	cp FMPWAVEFORM_TRIANGLE
	jr z,.setstep
	ld hl,0
	cp FMPWAVEFORM_RANDOM
	jr z,.waveformchecked
	ld a,(iy+FMPPITCHLFO.depth)
	call fmpmultiply
	ld a,(iy+FMPPITCHLFO.waveform)
	cp FMPWAVEFORM_STAIRCASE
	jr nz,.waveformchecked
	ld (iy+FMPPITCHLFO.depthticks),1
	sra h
	rr l
.waveformchecked
	ex de,hl
.setstep
	ld (iy+FMPPITCHLFO.step),de
	ret

fmpmultiply
;out: hl = de*a
	ld hl,0
	ld b,8
.loop	add hl,hl
	add a,a
	jr nc,$+3
	add hl,de
	djnz .loop
	ret

fmpupdatepitchlfo
;ix = FMPCHANNEL
;iy = FMPPITCHLFO
	call fmpcountlfo
	ret nz
	ld hl,(ix+FMPCHANNEL.pitch)
	ld de,(iy+FMPPITCHLFO.step)
	ld b,(iy+FMPPITCHLFO.depth)
	ld a,(iy+FMPPITCHLFO.waveform)
	cp FMPWAVEFORMS
	jr c,$+3
	xor a
	add a,a
	ld (.waveformjump),a
.waveformjump=$+1
	jr .waveforms
.waveforms
	jr .triangle  ; 0
	jr .sawtooth  ; 1
	jr .square    ; 2
	jr .linear    ; 3
	jr .staircase ; 4
	jr .triangle  ; 5
	jr .random    ; 6
.staircase
	ld b,2
.triangle
	add hl,de
	ld (ix+FMPCHANNEL.pitch),hl
	dec (iy+FMPPITCHLFO.depthticks)
	ret nz
	ld (iy+FMPPITCHLFO.depthticks),b
.negatestep
	ld hl,0
	sub hl,de
	ld (iy+FMPPITCHLFO.step),hl
	ret
.square	ld bc,de
	ld a,(iy+FMPPITCHLFO.depthticks)
	or a
	jr z,.addsquare
	ld (iy+FMPPITCHLFO.depthticks),0
	sra b
	rr c
.addsquare
	add hl,bc
	ld (ix+FMPCHANNEL.pitch),hl
	jr .negatestep
.linear	ld a,(iy+FMPPITCHLFO.depthticks)
	or a
	ret z
	dec (iy+FMPPITCHLFO.depthticks)
	ld de,(iy+FMPPITCHLFO.rate)
.addstep
	add hl,de
	ld (ix+FMPCHANNEL.pitch),hl
	ret
.sawtooth
	ld de,(iy+FMPPITCHLFO.rate)
	add hl,de
	ld (ix+FMPCHANNEL.pitch),hl
	dec (iy+FMPPITCHLFO.depthticks)
	ret nz
	ld (iy+FMPPITCHLFO.depthticks),b
	ld de,(iy+FMPPITCHLFO.step)
	sub hl,de
	ld (ix+FMPCHANNEL.pitch),hl
	ret
.random
	sub hl,de
	push hl
	ld a,(fmpplayer.random)
	ld c,a
	and 0xb8 ;the parity of these bits is shifted in
	jp po,$+4
	scf
	rr c
	ld a,c
	ld (fmpplayer.random),a
	ld e,(iy+FMPPITCHLFO.depthticks)
	ld d,0
	ld (iy+FMPPITCHLFO.depthticks),a
	call fmpmultiply
	ld a,h
	ld c,l
	ld de,(iy+FMPPITCHLFO.rate)
	ld hl,0
	ld b,16
.divideloop
	sla c
	rla
	adc hl,hl
	jr c,.subtract
	sbc hl,de
	jr nc,.nextbit
	add hl,de
	jr .nextbit
.subtract
	sub hl,de
.nextbit
	djnz .divideloop
	srl d
	rr e
	ex de,hl
	sub hl,de
	ld (iy+FMPPITCHLFO.step),hl
	pop de
	jr .addstep

fmprestartvolumelfo
;ix = FMPCHANNEL
	ld c,(ix+FMPCHANNEL.volume)
	ld a,(ix+FMPCHANNEL.lfos)
	and (1<<FMPLFO_A)|(1<<FMPLFO_E)
	jr nz,.resetvolume
	ld a,(ix+FMPCHANNEL.playedvolume)
	cp c
	jr z,.volumeset
.resetvolume
	ld (ix+FMPCHANNEL.playedvolume),c
	ld a,1
	call fmpwritelevels
.volumeset
	ld de,FMPCHANNEL.volumelfo
	call fmpgetlfo
fmprestartlfo
;iy = FMPVOLUMELFO
	ld a,(iy+FMPVOLUMELFO.timer.delay)
	ld (iy+FMPVOLUMELFO.timer.delayticks),a
	ld a,(iy+FMPVOLUMELFO.timer.speed)
	ld (iy+FMPVOLUMELFO.timer.speedticks),a
	ld a,(iy+FMPVOLUMELFO.rate)
	ld (iy+FMPVOLUMELFO.step),a
	ld a,(iy+FMPVOLUMELFO.depth)
	ld (iy+FMPVOLUMELFO.depthticks),a
	ret

fmpcountlfodepth
;iy = FMPVOLUMELFO
	dec (iy+FMPVOLUMELFO.depthticks)
	ret nz
	ld a,(iy+FMPVOLUMELFO.depth)
	ld (iy+FMPVOLUMELFO.depthticks),a
	xor a
	sub (iy+FMPVOLUMELFO.step)
	ld (iy+FMPVOLUMELFO.step),a
	ret

fmpupdatevolumelfo
;ix = FMPCHANNEL
	ld a,(ix+FMPCHANNEL.lfos)
	and (1<<FMPLFO_A)|(1<<FMPLFO_E)
	ret z
	ld de,FMPCHANNEL.volumelfo
	call fmpgetlfo
	call fmpcountlfo
	ret nz
	ld c,(iy+FMPVOLUMELFO.step)
	ld a,(ix+FMPCHANNEL.playedvolume)
	add a,c
	jp p,.setvolume
	xor a
	bit 7,c
	jr nz,.setvolume
	ld a,0x7f
.setvolume
	ld (ix+FMPCHANNEL.playedvolume),a
	bit FMPLFO_E,(ix+FMPCHANNEL.lfos)
	jr nz,.restartnote
	call fmpwritevolume
	jr fmpcountlfodepth
.restartnote
;waits for the speed and the depth in turns
	call fmpwritekeyoff
	call fmpwritevolume
	call fmpwritekeyon
	ld c,(iy+FMPVOLUMELFO.depthticks)
	ld (iy+FMPVOLUMELFO.timer.speedticks),c
	ld a,(iy+FMPVOLUMELFO.timer.speed)
	cp c
	jr nz,.setdepthticks
	ld a,(iy+FMPVOLUMELFO.depth)
.setdepthticks
	ld (iy+FMPVOLUMELFO.depthticks),a
	ret

fmprestartlevellfo
;ix = FMPCHANNEL
	bit FMPLFO_W,(ix+FMPCHANNEL.lfos)
	ret z
	ld de,FMPCHANNEL.levellfo
	call fmpgetlfo
	bit 7,(iy+FMPLEVELLFO.operators)
	ret z
	ld (iy+FMPLEVELLFO.offset),0
	call fmpwritelevellfo
	jp fmprestartlfo

fmpupdatelevellfo
;ix = FMPCHANNEL
	bit FMPLFO_W,(ix+FMPCHANNEL.lfos)
	ret z
	ld de,FMPCHANNEL.levellfo
	call fmpgetlfo
	call fmpcountlfo
	ret nz
	ld a,(iy+FMPLEVELLFO.offset)
	add a,(iy+FMPLEVELLFO.lfo.step)
	ld (iy+FMPLEVELLFO.offset),a
	call fmpwritelevellfo
	jp fmpcountlfodepth

fmpwritelevellfo
;ix = FMPCHANNEL
;iy = FMPLEVELLFO
	ld hl,ix
	ld de,FMPCHANNEL.voicelevels
	add hl,de
	ld a,0x40
	add a,(ix+FMPCHANNEL.registeroffset)
	ld e,a
	ld a,(iy+FMPLEVELLFO.operators)
.loop	rra
	push af
	jr nc,.next
	ld a,(hl)
	add a,(iy+FMPLEVELLFO.offset)
	jp p,.write
	xor a
	bit 7,(iy+FMPLEVELLFO.offset)
	jr nz,.write
	ld a,0x7f
.write	ld d,a
	call fmpwritefm
.next	inc hl
	ld a,e
	add a,4
	ld e,a
	pop af
	bit 4,e
	jr z,.loop
	ret

fmpgetnote
;a = note
;hl = table with a pitch for each note of an octave
;out: hl = pitch, e = octave
	ld e,-1
.octaveloop
	inc e
	sub 12
	jr nc,.octaveloop
	add a,12
fmpgettablepitch
;a = index
;hl = table
;out: hl = pitch
;keeps de
	add a,a
	ld c,a
	ld b,0
	add hl,bc
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	ret

fmpgetssgpitch
;ix = FMPCHANNEL
;a = note
;out: hl = period in the lowest octave, e = octave
	ld hl,fmpssgpitches
	bit FMPENVELOPE_PPZ8,(ix+FMPCHANNEL.envelopeflags)
	jr z,$+5
	ld hl,fmpppz8pitches
	call fmpgetnote
	ld bc,(ix+FMPCHANNEL.detune)
	add hl,bc
	ret

fmpgetpitch
;a = note
;out: hl = block and F-number
	ld hl,fmppitches
	call fmpgetnote
	ld a,e
	add a,a
	add a,a
	add a,a
	add a,h
	ld h,a
	ret

fmpresetpitch
;ix = FMPCHANNEL
	ld a,(ix+FMPCHANNEL.note)
	bit FMPSSG,(ix+FMPCHANNEL.registeroffset)
	jr nz,.ssg
	call fmpgetpitch
	jr .setpitch
.ssg	call fmpgetssgpitch
.setpitch
	ld (ix+FMPCHANNEL.pitch),hl
	ld hl,0
	ld (ix+FMPCHANNEL.writtenpitch),hl
	ret

fmpwritefm
;ix = FMPCHANNEL
;e = register
;d = value
;keeps de, hl
	bit 2,(ix+FMPCHANNEL.keyoffvalue)
	jp z,opnawritefm1
	jp opnawritefm2

fmpwritechannel
;ix = FMPCHANNEL
	bit FMPFLAG_NEWNOTE,(ix+FMPCHANNEL.flags)
	jr z,.samenote
	res FMPFLAG_NEWNOTE,(ix+FMPCHANNEL.flags)
	call fmprestartpitchlfos
	call fmprestartlevellfo
	call fmprestartvolumelfo
	ld a,(ix+FMPCHANNEL.note)
	call fmpgetpitch
	ld (ix+FMPCHANNEL.pitch),hl
.samenote
	bit FMPFLAG_PITCHBEND,(ix+FMPCHANNEL.flags)
	jr nz,.fixoctave
	ld a,(fmpplayer.songflags)
	bit FMPSONGFLAG_FIXOCTAVE,a
	jr z,.writepitch
.fixoctave
	ld hl,(ix+FMPCHANNEL.pitch)
	ld a,h
	and 7
	ld d,a
	ld e,l
	ld bc,0x800-FMPLOWESTFNUM+1
	push hl
	ld hl,FMPHIGHESTFNUM
	sub hl,de
	pop hl
	jr c,.nextoctave
	push hl
	ld hl,FMPLOWESTFNUM-1
	sub hl,de
	pop hl
	jr c,.writepitch
	sub hl,bc
	jp p,.setpitch
	ld hl,0x200
	jr .setpitch
.nextoctave
	add hl,bc
.setpitch
	ld (ix+FMPCHANNEL.pitch),hl
.writepitch
	ld hl,(ix+FMPCHANNEL.pitch)
	ld de,(ix+FMPCHANNEL.detune)
	add hl,de
	ld de,(ix+FMPCHANNEL.writtenpitch)
	sub hl,de
	jr z,.pitchwritten
	add hl,de
	ld (ix+FMPCHANNEL.writtenpitch),hl
	call fmpwritepitch
.pitchwritten
	bit FMPFLAG_KEYON,(ix+FMPCHANNEL.flags)
	jr z,.updatelfos
	res FMPFLAG_KEYON,(ix+FMPCHANNEL.flags)
	bit FMPLFO_RESETPITCH,(ix+FMPCHANNEL.lfos)
	res FMPLFO_RESETPITCH,(ix+FMPCHANNEL.lfos)
	call nz,fmpresetpitch
	call fmpwritekeyon
.updatelfos
	ld de,fmpupdatepitchlfo
	call fmpforpitchlfos
	call fmpupdatelevellfo
	jp fmpupdatevolumelfo

fmpwritessgchannel
;ix = FMPCHANNEL
	bit FMPFLAG_NEWNOTE,(ix+FMPCHANNEL.flags)
	jr z,.samenote
	res FMPFLAG_NEWNOTE,(ix+FMPCHANNEL.flags)
	call fmprestartpitchlfos
	call fmpsetssgnote
.samenote
	bit FMPFLAG_KEYON,(ix+FMPCHANNEL.flags)
	jr z,.keyonchecked
	res FMPFLAG_KEYON,(ix+FMPCHANNEL.flags)
	bit FMPLFO_RESETPITCH,(ix+FMPCHANNEL.lfos)
	res FMPLFO_RESETPITCH,(ix+FMPCHANNEL.lfos)
	call nz,fmpresetpitch
	bit FMPENVELOPE_PPZ8,(ix+FMPCHANNEL.envelopeflags)
	jp nz,fmpplayppz8sample
	set FMPENVELOPE_KEYON,(ix+FMPCHANNEL.envelopeflags)
.keyonchecked
	bit FMPENVELOPE_PPZ8,(ix+FMPCHANNEL.envelopeflags)
	ret nz
	call fmpupdateenvelope
	ld hl,(ix+FMPCHANNEL.pitch)
	call fmpshiftperiod
	ld de,(ix+FMPCHANNEL.writtenpitch)
	sub hl,de
	jr z,.pitchwritten
	add hl,de
	ld (ix+FMPCHANNEL.writtenpitch),hl
	ld a,(ix+FMPCHANNEL.registeroffset)
	add a,a
	and 6
	ld e,a
	ld d,l
	call opnawritefm1
	inc e
	ld d,h
	call opnawritefm1
.pitchwritten
	ld de,fmpupdatepitchlfo
	jp fmpforpitchlfos

fmpsetssgnote
;ix = FMPCHANNEL
	ld a,(ix+FMPCHANNEL.note)
	call fmpgetssgpitch
	ld (ix+FMPCHANNEL.pitch),hl
	ld (ix+FMPCHANNEL.octave),e
	ret

fmpshiftperiod
;ix = FMPCHANNEL
;hl = period in the lowest octave
;out: hl = period for the SSG
;keeps de
	ld b,(ix+FMPCHANNEL.octave)
fmpshiftperiodtooctave
;hl = period in the lowest octave
;b = octave
;out: hl = period for the SSG
;keeps de
	inc b
	jr .next
.loop	srl h
	rr l
.next	djnz .loop
	ret

fmpwriteadpcmchannel
;ix = FMPCHANNEL
	bit FMPFLAG_KEYON,(ix+FMPCHANNEL.flags)
	ret z
	res FMPFLAG_KEYON,(ix+FMPCHANNEL.flags)
	bit FMPFLAG_TIECONTINUES,(ix+FMPCHANNEL.flags)
	ret nz
	call fmpstopsample
	ld hl,(fmpplayer.sample.start)
	ld de,(fmppvi.loadedunits)
	sub hl,de
	ret nc ;the RAM can still have samples of another song there
	add hl,de
	call fmpwriteadpcmpan
	inc e
	xor a
	call fmpwritesampleaddress
	ld hl,(fmpplayer.sample.end)
	ld bc,(fmppvi.loadedunits)
	sub hl,bc
	jr c,$+5
	ld hl,-1
	add hl,bc
	ld a,7
	call fmpwritesampleaddress
	ld a,(ix+FMPCHANNEL.note)
.noteloop
	sub FMPADPCMNOTES
	jr nc,.noteloop
	add a,FMPADPCMNOTES
	ld hl,fmpadpcmpitches
	call fmpgettablepitch
	ld d,(ix+FMPCHANNEL.detune) ;FMP swaps the bytes, too
	ld e,(ix+FMPCHANNEL.detune+1)
	add hl,de
	ld de,(fmpplayer.sample.pitch)
	add hl,de
	ld d,l
	ld e,0x09
	call opnawritefm2
	ld d,h
	inc e
	call opnawritefm2
	ld de,0xa000
	call opnawritefm2
	jp fmpreportadpcmnote

fmpstopsample
	ld de,0x0000
	call opnawritefm2
	ld de,0x0100
	jp opnawritefm2

fmpwritesampleaddress
;hl = address in units of 32 bytes
;a = the 4-byte unit in it, the RAM is used in 1-bit mode
;e = register
;out: e = next register
	add hl,hl
	add hl,hl
	add hl,hl
	or l
	ld d,a
	call opnawritefm2
	inc e
	ld d,h
	call opnawritefm2
	inc e
	ret

fmprestartenvelope
;ix = FMPCHANNEL
;keeps b
	bit FMPFLAG_TIECONTINUES,(ix+FMPCHANNEL.flags)
	ret nz
	ld a,(ix+FMPCHANNEL.envelopeflags)
	bit FMPENVELOPE_PPZ8,a
	ret nz
	and 1<<FMPENVELOPE_KEYON
	ld e,a
	ld c,(ix+FMPCHANNEL.envelopepeak)
	ld a,(ix+FMPCHANNEL.envelope.sustainlevel)
	cp c
	jr c,$+4
	set FMPENVELOPE_DECAYDONE,e
	ld a,(ix+FMPCHANNEL.envelope.startlevel)
	cp c
	jr c,$+5
	set FMPENVELOPE_ATTACKDONE,e
	ld a,c
	ld (ix+FMPCHANNEL.playedvolume),a
	ld (ix+FMPCHANNEL.envelopeflags),e
	jp fmpreportssgnote

fmpreleaseenvelope
;ix = FMPCHANNEL
	ld (ix+FMPCHANNEL.writtenvolume),0xff
	set FMPENVELOPE_RELEASE,(ix+FMPCHANNEL.envelopeflags)
	res FMPENVELOPE_KEYON,(ix+FMPCHANNEL.envelopeflags)
	ld a,(ix+FMPCHANNEL.envelope.releaserate)
	or a
	ret nz
	ld (ix+FMPCHANNEL.playedvolume),a
	ret

fmpupdateenvelope
;ix = FMPCHANNEL
	ld a,(ix+FMPCHANNEL.playedvolume)
	bit FMPENVELOPE_KEYON,(ix+FMPCHANNEL.envelopeflags)
	jr z,.release
	bit FMPENVELOPE_ATTACKDONE,(ix+FMPCHANNEL.envelopeflags)
	jr nz,.decay
	add a,(ix+FMPCHANNEL.envelope.attackrate)
	jr c,.attackdone
	cp (ix+FMPCHANNEL.envelopepeak)
	jr c,.setlevel
.attackdone
	set FMPENVELOPE_ATTACKDONE,(ix+FMPCHANNEL.envelopeflags)
	ld a,(ix+FMPCHANNEL.envelopepeak)
.decay	bit FMPENVELOPE_DECAYDONE,(ix+FMPCHANNEL.envelopeflags)
	jr nz,.sustain
	sub (ix+FMPCHANNEL.envelope.decayrate)
	jr c,.decaydone
	cp (ix+FMPCHANNEL.envelope.sustainlevel)
	jr z,.decaydone
	jr nc,.setlevel
.decaydone
	set FMPENVELOPE_DECAYDONE,(ix+FMPCHANNEL.envelopeflags)
	ld a,(ix+FMPCHANNEL.envelope.sustainlevel)
.sustain
	bit FMPENVELOPE_SILENT,(ix+FMPCHANNEL.envelopeflags)
	jr nz,.setlevel
	sub (ix+FMPCHANNEL.envelope.sustainrate)
	jr nc,.setlevel
	res FMPENVELOPE_KEYON,(ix+FMPCHANNEL.envelopeflags)
	jr .silent
.release
	bit FMPENVELOPE_RELEASE,(ix+FMPCHANNEL.envelopeflags)
	ret z
	bit FMPENVELOPE_SILENT,(ix+FMPCHANNEL.envelopeflags)
	jr nz,.setlevel
	sub (ix+FMPCHANNEL.envelope.releaserate)
	jr nc,.setlevel
	res FMPENVELOPE_RELEASE,(ix+FMPCHANNEL.envelopeflags)
.silent	set FMPENVELOPE_SILENT,(ix+FMPCHANNEL.envelopeflags)
	xor a
.setlevel
	ld (ix+FMPCHANNEL.playedvolume),a
	ld e,(ix+FMPCHANNEL.volume)
	ld d,0
	call fmpmultiply
	ld a,h
	cp (ix+FMPCHANNEL.writtenvolume)
	ret z
	ld (ix+FMPCHANNEL.writtenvolume),a
	ld d,a
	ld a,(ix+FMPCHANNEL.registeroffset)
	and 3
	or 8
	ld e,a
	jp opnawritefm1

fmpwritepitch
;ix = FMPCHANNEL
;hl = block and F-number
	ld a,(ix+FMPCHANNEL.keyoffvalue)
	cp FMPFM3KEYOFFVALUE
	jr nz,.onepitch
	ld a,(fmpplayer.timercontrol)
	bit FMPTIMERCONTROL_FM3PITCHES,a
	jr nz,.fourpitches
.onepitch
	ld a,0xa4
	add a,(ix+FMPCHANNEL.registeroffset)
	ld e,a
.write	ld d,h
	call fmpwritefm
	ld d,l
	ld a,e
	sub 4
	ld e,a
	jp fmpwritefm
.fourpitches
	ld (.pitch),hl
	ld hl,fmpplayer.fm3detunes
	ld de,fmpfm3pitchregisters
	ld c,(ix+FMPCHANNEL.operatormask)
	ld b,FMPOPERATORS
.loop	rr c
	push bc
	jr c,.next
	push de
	push hl
	ld a,(de)
	ld e,a
	ld a,(hl)
	ld l,a
	rla
	sbc a,a
	ld h,a
.pitch=$+1
	ld bc,0
	add hl,bc
	call .write
	pop hl
	pop de
.next	pop bc
	inc de
	inc hl
	djnz .loop
	ret

fmpwritevolume
;ix = FMPCHANNEL
	xor a
fmpwritelevels
;ix = FMPCHANNEL
;a = 0 to write only the operators that the volume changes, otherwise all
	ld (.withmodulators),a
	ld a,(ix+FMPCHANNEL.playedvolume)
	sub FMPLEVELBOOST
	jp p,$+4
	xor a
	ld (.level),a
	ld a,(fmpplayer.voicelevelsmask)
	ld (.voicelevelsmask),a
	ld c,(ix+FMPCHANNEL.carriers)
	ld b,(ix+FMPCHANNEL.operatormask)
	ld hl,ix
	ld de,FMPCHANNEL.voicelevels
	add hl,de
	ld a,0x40
	add a,(ix+FMPCHANNEL.registeroffset)
	ld e,a
.loop	ld a,(hl)
	inc hl
	srl c
	jr nc,.modulator
.voicelevelsmask=$+1
	and 0
.level=$+1
	add a,0
	jp p,$+5
	ld a,0x7f
	ld d,a
.write	bit 0,b
	push bc
	call z,fmpwritefm
	pop bc
.next	srl b
	ld a,e
	add a,4
	ld e,a
	cp 0x50
	jr c,.loop
	ret
.modulator
	ld d,a
.withmodulators=$+1
	ld a,0
	or a
	jr nz,.write
	jr .next

;commands
;ix = FMPCHANNEL
;can spoil all other registers, the read address is in memorystreamcurrentaddr
;the return address is the event reader, commands that stop reading remove it

fmpcmdgiveup
;a loop without notes
	ld hl,FMPNOPOSITION
	ld (ix+FMPCHANNEL.loopposition),hl
fmpcmdsongloop
	ld hl,(fmpplayer.unloopedchannels)
	call fmpremovechannel
	jr nz,.passgoeson
	ld (fmpplayer.stuckjumps),a
	ld hl,fmpplayer.passesleft
	ld a,(hl)
	or a
	jr z,$+3
	dec (hl)
	ld hl,(fmpplayer.playingchannels)
.passgoeson
	ld (fmpplayer.unloopedchannels),hl
	ld hl,(ix+FMPCHANNEL.loopposition)
	ld a,h
	and l
	inc a
	jr z,.end
	call fmpseek
	ld hl,(fmpplayer.unloopedchannels)
	call fmpremovewaitingchannels
	ret nz
	ld hl,fmpplayer.stuckjumps
	inc (hl)
	ld a,(hl)
	cp FMPMAXSTUCKJUMPS
	ret c
	xor a
	ld (fmpplayer.passesleft),a
	ret
.end	pop de
	set FMPSTATE_ENDED,(ix+FMPCHANNEL.state)
	ld (ix+FMPCHANNEL.note),FMPREST
	bit FMPSSG,(ix+FMPCHANNEL.registeroffset)
	jr z,$+6
	ld (ix+FMPCHANNEL.playedvolume),0
	call fmpkeyoff
	ld hl,(fmpplayer.unloopedchannels)
	call fmpremovechannel
	ld (fmpplayer.unloopedchannels),hl
	ld hl,(fmpplayer.playingchannels)
	call fmpremovechannel
	ld (fmpplayer.playingchannels),hl
fmpchecksongend
;the song also ends when all channels wait for another one
	ld hl,(fmpplayer.playingchannels)
	call fmpremovewaitingchannels
	ret nz
	ld (fmpplayer.passesleft),a
	ret

fmpremovechannel
;ix = FMPCHANNEL
;hl = channels
;out: hl = channels without this one, a = 0 and zf=1 if there are no others
	ld a,(ix+FMPCHANNEL.mask)
	cpl
	and l
	ld l,a
	ld a,(ix+FMPCHANNEL.mask+1)
	cpl
	and h
	ld h,a
	or l
	ret

fmpremovewaitingchannels
;hl = channels
;out: a = 0 and zf=1 if all of them wait
	ld de,(fmpplayer.waitingchannels)
	ld a,e
	cpl
	and l
	ld l,a
	ld a,d
	cpl
	and h
	or l
	ret

fmpcmdwait
	pop de
	call fmpstoreposition
	set FMPSTATE_START,(ix+FMPCHANNEL.state)
	ld hl,fmpplayer.waitingchannels
	ld a,(ix+FMPCHANNEL.mask)
	or (hl)
	ld (hl),a
	inc hl
	ld a,(ix+FMPCHANNEL.mask+1)
	or (hl)
	ld (hl),a
	jr fmpchecksongend

fmpcmdwake
	memory_stream_read_1 a
	ld hl,fmpplayer.waitingchannels
	bit 7,a
	jr z,$+3
	inc hl
	cpl
	and (hl)
	cp (hl)
	ret z
	ld (hl),a
	xor a
	ld (fmpplayer.stuckjumps),a
	ret

fmpreadoffset
;out: de = offset, hl = position behind it
	memory_stream_read_2 e,d
	push de
	call memorystreamgetpos
	pop de
	ret

fmpcmdloopend
;the counter is in the song: counter, offset to the start of the loop, number of repeats
	ld hl,(memorystreamcurrentaddr)
	bit 6,h
	call nz,memorystreamnextpage
	dec (hl)
	inc hl
	ld (memorystreamcurrentaddr),hl
	jr z,.leave
	call fmpreadoffset
	sub hl,de
	jp fmpseek
.leave	call memorystreamgetpos
	inc hl
	inc hl
	inc hl
	jr fmpleaveloop

fmpcmdloopexit
	call fmpreadoffset
	push hl
	add hl,de
	jr c,.noloop
	push hl
	ld de,-FMPLOOPENDSIZE
	add hl,de
	call fmpseek
	ld a,(hl)
	pop de
	pop hl
	dec a
	jp nz,fmpseek
	ex de,hl
	jr fmpleaveloop
.noloop	pop hl
	jp fmpcmdsongloop

fmpleaveloop
;hl = position behind the end of the loop
	push hl
	dec hl
	call fmpseek
	ld a,(hl)
	pop hl
	push hl
	push af
	ld de,-FMPLOOPENDSIZE
	add hl,de
	call fmpseek
	pop af
	ld (hl),a
	pop hl
	jp fmpseek

fmpwaittimer
;fmpwritetempo resets the flag
	ld bc,OPNA1_REG
	in a,(c)
	and 2
	jr z,$-4
	ret

fmpcmdtempo
	memory_stream_read_1 a
	ld (fmpplayer.timerb),a
fmpwritetempo
	ld a,(fmpplayer.timerb)
	ld d,a
	ld e,0x26
	call opnawritefm1
fmpwritetimercontrol
	ld a,(fmpplayer.timercontrol)
	ld d,a
	ld e,0x27
	jp opnawritefm1

fmpcmddefaultlength
	memory_stream_read_1 a
	ld (ix+FMPCHANNEL.defaultlength),a
	ret

fmpcmdgate
	memory_stream_read_1 a
	ld hl,fmpplayer.songflags
	bit FMPSONGFLAG_GATEEIGHTHS,(hl)
	jr nz,.eighths
	ld (ix+FMPCHANNEL.gate),a
	ret
.eighths
	ld (ix+FMPCHANNEL.gateeighths),a
	ret

fmpcmdtie
	set FMPFLAG_TIE,(ix+FMPCHANNEL.flags)
	res FMPFLAG_SLUR,(ix+FMPCHANNEL.flags)
	ret

fmpcmdslur
	set FMPFLAG_TIE,(ix+FMPCHANNEL.flags)
	set FMPFLAG_SLUR,(ix+FMPCHANNEL.flags)
	ret

fmpcmdkeyondelay
	memory_stream_read_1 a
	ld (ix+FMPCHANNEL.keyondelay),a
	ret

fmpcmdtranspose
	memory_stream_read_1 a
	or a
	jr z,$+5
	add a,(ix+FMPCHANNEL.transpose)
	ld (ix+FMPCHANNEL.transpose),a
	ret

fmpcmdfadeoutordetune
	memory_stream_read_1 a
	or a
	ret nz ;the number of passes until the fade-out, GP has its own
	ld de,(ix+FMPCHANNEL.detune)
	jr fmpadddetune

fmpcmddetune
	ld de,0
fmpadddetune
;de = detune, the next byte of the song is added
	memory_stream_read_1 a
	ld l,a
	rla
	sbc a,a
	ld h,a
	add hl,de
	ld (ix+FMPCHANNEL.detune),hl
	ret

fmpcmdregister
;without the two registers that can stop the timer or hide its flag, a damaged song could hang GP
	memory_stream_read_2 e,d
	ld a,e
	cp 0x27
	ret z
	bit 2,(ix+FMPCHANNEL.keyoffvalue)
	jp z,opnawritefm1
	cp 0x10
	ret z
	jp opnawritefm2

fmpcmdpitchbend
	memory_stream_read_1 a
	add a,(ix+FMPCHANNEL.transpose)
	cp FMPREST
	jr c,$+3
	xor a
	ld (ix+FMPCHANNEL.bendnote),a
	bit FMPSSG,(ix+FMPCHANNEL.registeroffset)
	jr nz,.ssg
	call fmpgetpitch
	jr .settarget
.ssg	call fmpgetssgpitch
	ld b,e
	call fmpshiftperiodtooctave
.settarget
	ld (ix+FMPCHANNEL.bendtarget),hl
	memory_stream_read_2 a,c
	ld (ix+FMPCHANNEL.benddelay),a
	ld (ix+FMPCHANNEL.bendspeed),c
	ld (ix+FMPCHANNEL.bendspeedticks),c
	memory_stream_read_1 a
	bit FMPSSG,(ix+FMPCHANNEL.registeroffset)
	jr z,$+4
	neg ;a higher note has a shorter period
	ld (ix+FMPCHANNEL.bendrate),a
	set FMPFLAG_PITCHBEND,(ix+FMPCHANNEL.flags)
	ret

fmpcmdfmvolumestep
	memory_stream_read_1 a
	ld l,a
	ld h,0
	ld de,fmpfmvolumes
	add hl,de
	cp FMPFMVOLUMESTEPS
	ld a,0x7f
	jr nc,$+3
	ld a,(hl)
	jr fmpsetfmvolume

fmpcmdfmvolume
	memory_stream_read_1 a
fmpsetfmvolume
;a = attenuation
	ld (ix+FMPCHANNEL.volume),a
	ld (ix+FMPCHANNEL.playedvolume),a
	jp fmpwritevolume

fmpcmdfmquieter
	ld a,-3
	jr fmpaddfmvolume

fmpcmdfmlouder
	ld a,3
	jr fmpaddfmvolume

fmpcmdfmrelativevolume
	memory_stream_read_1 a
fmpaddfmvolume
;a = signed difference, positive values are louder
	ld c,a
	ld a,(ix+FMPCHANNEL.volume)
	sub c
	jp p,fmpsetfmvolume
	xor a
	bit 7,c
	jr z,fmpsetfmvolume
	ld a,0x7f
	jr fmpsetfmvolume

fmpcmdfmvoice
	memory_stream_read_1 a
	ld l,a
	ld h,0
	ld de,hl
	add hl,hl
	add hl,de
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,de
	ld de,(fmpplayer.voicesposition)
	add hl,de
	push hl
	call memorystreamgetpos
	ex (sp),hl
	call fmpseek
	ld de,fmpplayer.voice
	ld bc,FMPVOICESIZE
	call memorystreamread
	pop hl
	call fmpseek
	ld hl,fmpplayer.voice+FMPVOICELEVELS
	ld de,ix
	ld a,FMPCHANNEL.voicelevels
	add a,e
	ld e,a
	jr nc,$+3
	inc d
	ld bc,FMPOPERATORS
	ldir
	ld a,(ix+FMPCHANNEL.operatormask)
	and 0x0f
	ld b,a
	rlca
	rlca
	rlca
	rlca
	or b
	ld b,a ;now it repeats itself while it is rotated
	ld d,0x0f
	ld a,0x80
	add a,(ix+FMPCHANNEL.registeroffset)
	ld e,a
.releaseloop
	rrc b
	push bc
	call nc,fmpwritefm
	pop bc
	ld a,e
	add a,4
	ld e,a
	cp 0x90
	jr c,.releaseloop
	ld hl,fmpplayer.voice
	ld a,0x30
	add a,(ix+FMPCHANNEL.registeroffset)
	ld e,a
.loop	ld d,(hl)
	inc hl
	rrc b
	push bc
	call nc,fmpwritefm
	pop bc
	ld a,e
	add a,4
	ld e,a
	cp 0x90
	jr c,.loop
	add a,0x20
	ld e,a
	ld d,(hl)
	ld a,(ix+FMPCHANNEL.keyoffvalue)
	cp FMPFM3KEYOFFVALUE
	jr nz,.writealgorithm
	ld hl,fmpplayer.fm3algorithm
	bit 0,b
	jr z,.setalgorithm
	ld a,d ;the feedback belongs to the first operator
	and 0x38
	or (hl)
	ld d,a
.setalgorithm
	ld a,d
	and 7
	ld (hl),a
.writealgorithm
	call fmpwritefm
	ld a,d
	and 7
	ld l,a
	ld h,0
	ld de,fmpcarriers
	add hl,de
	ld a,(hl)
	ld (ix+FMPCHANNEL.carriers),a
	jp fmpwritevolume

fmpcmdlfop
	ld a,1<<FMPLFO_P
	ld de,FMPCHANNEL.pitchlfos
	jr fmpsetpitchlfo

fmpcmdlfoq
	ld a,1<<FMPLFO_Q
	ld de,FMPCHANNEL.pitchlfos+FMPPITCHLFO
	jr fmpsetpitchlfo

fmpcmdlfor
	ld a,1<<FMPLFO_R
	ld de,FMPCHANNEL.pitchlfos+FMPPITCHLFO*2
fmpsetpitchlfo
;a = bit in FMPCHANNEL.lfos
;de = offset of the LFO in FMPCHANNEL
	or 1<<FMPLFO_RESETPITCH
	or (ix+FMPCHANNEL.lfos)
	ld (ix+FMPCHANNEL.lfos),a
	call fmpgetlfo
	memory_stream_read_2 a,c
	ld (iy+FMPPITCHLFO.timer.delay),a
	ld (iy+FMPPITCHLFO.timer.speed),c
	memory_stream_read_3 e,c,a
	ld (iy+FMPPITCHLFO.depth),c
	ld (iy+FMPPITCHLFO.waveform),a
	cp FMPWAVEFORM_RANDOM
	jr z,.random
	ld a,e
	rla
	sbc a,a
	ld d,a
	jr .setrate
.random	ld d,0
	ld a,c
	call fmpmultiply
	ex de,hl
.setrate
	ld (iy+FMPPITCHLFO.rate),de
	jp fmprestartpitchlfos

fmpcmdvolumelfo
	set FMPLFO_A,(ix+FMPCHANNEL.lfos)
	res FMPLFO_E,(ix+FMPCHANNEL.lfos)
	ld de,FMPCHANNEL.volumelfo
fmpsetlfo
;ix = FMPCHANNEL
;de = offset of the FMPVOLUMELFO in FMPCHANNEL
;out: iy = FMPVOLUMELFO
	call fmpgetlfo
	memory_stream_read_2 a,c
	ld (iy+FMPVOLUMELFO.timer.delay),a
	ld (iy+FMPVOLUMELFO.timer.speed),c
	memory_stream_read_2 a,c
	ld (iy+FMPVOLUMELFO.rate),a
	ld (iy+FMPVOLUMELFO.depth),c
	jp fmprestartlfo

fmpcmdlfodelay
	memory_stream_read_2 a,c
	cp FMPPITCHLFOS
	jr z,.volumelfo
	ret nc
	ld iy,ix
	ld de,FMPPITCHLFO
	ld b,a
	inc b
	jr .next
.loop	add iy,de
.next	djnz .loop
	ld (iy+FMPCHANNEL.pitchlfos+FMPPITCHLFO.timer.delay),c
	ret
.volumelfo
	ld (ix+FMPCHANNEL.volumelfo.timer.delay),c
	ret

fmpcmdfmpan
;TODO: the LFO of the chip
	memory_stream_read_1 a
	bit 0,a
	jr nz,.chiplfo
	bit 1,a
	jr nz,.levellfo
	bit 2,a
	jr nz,.operators
	ld d,a
	ld a,(ix+FMPCHANNEL.pan)
	and 0x3f
	or d
	ld (ix+FMPCHANNEL.pan),a
	ld d,a
	ld a,0xb4
	add a,(ix+FMPCHANNEL.registeroffset)
	ld e,a
	jp fmpwritefm
.operators
	memory_stream_read_1 a
	ld hl,fmpplayer.timercontrol
	set FMPTIMERCONTROL_FM3PITCHES,(hl)
	inc a
	jr nz,.setmask
	res FMPTIMERCONTROL_FM3PITCHES,(hl)
	call fmpkeyoff
	xor a
.setmask
	dec a
	ld (ix+FMPCHANNEL.operatormask),a
	ret
.levellfo
	set FMPLFO_W,(ix+FMPCHANNEL.lfos)
	ld de,FMPCHANNEL.levellfo
	call fmpsetlfo
	memory_stream_read_1 a
	ld (iy+FMPLEVELLFO.operators),a
	ld (iy+FMPLEVELLFO.offset),0
	ret
.chiplfo
	memory_stream_read_2 a,a
	or a
	jp p,fmpcmdskip1
	ret

fmpcmdlfoswitch
	memory_stream_read_1 a
	bit 7,a
	jr z,.fm3
	bit 6,a
	jr z,.off
	and FMPLFOSWITCHES
	or (ix+FMPCHANNEL.lfos)
	bit FMPLFO_E,a
	jr z,$+4
	res FMPLFO_A,a
	ld (ix+FMPCHANNEL.lfos),a
	ret
.off	cpl
	or 255-FMPLFOSWITCHES
	and (ix+FMPCHANNEL.lfos)
	ld (ix+FMPCHANNEL.lfos),a
	jp fmpresetpitch
.fm3	ld hl,fmpplayer.timercontrol
	res FMPTIMERCONTROL_FM3PITCHES,(hl)
	bit 6,a
	jr z,.writetimercontrol
	set FMPTIMERCONTROL_FM3PITCHES,(hl)
	bit 5,a
	jr z,.writetimercontrol
	memory_stream_read_2 a,c
	ld (fmpplayer.fm3detunes),a
	ld a,c
	ld (fmpplayer.fm3detunes+2),a
	memory_stream_read_2 a,c
	ld (fmpplayer.fm3detunes+1),a
	ld a,c
	ld (fmpplayer.fm3detunes+3),a
.writetimercontrol
	jp fmpwritetimercontrol

fmpcmdrhythmlouder
	ld a,(fmpplayer.rhythmlevel)
	cp 0x3f
	ret z
	inc a
	jr fmpsetrhythmlevel

fmpcmdrhythmquieter
	ld a,(fmpplayer.rhythmlevel)
	or a
	ret z
	dec a
	jr fmpsetrhythmlevel

fmpcmdrhythmlevel
;a = command, bits 0-5 = level
	and 0x3f
fmpsetrhythmlevel
	ld (fmpplayer.rhythmlevel),a
	ld d,a
	ld e,0x11
	jp opnawritefm1

fmpgetrhythmsound
;a = command, bits 0-2 = sound
;out: hl = address in FMPPLAYER.rhythmsounds, e = register
;keeps a, bc
	push af
	and 7
	add a,0x18
	ld e,a
	ld d,0
	ld hl,fmpplayer.rhythmsounds-0x18
	add hl,de
	pop af
	ret

fmpcmdrhythmpan
;a = command, bits 3-4 = pan
	call fmpgetrhythmsound
	and 0x18
	add a,a
	add a,a
	add a,a
	ld b,a
	ld a,(hl)
	and 0x3f
	or b
	jr fmpwriterhythmsound

fmpcmdrhythmsoundlouder
;a = command
	call fmpgetrhythmsound
	ld a,(hl)
	and 0x3f
	inc a
	cp FMPRHYTHMVOLUMES
	jr c,fmpsetrhythmvolume
	ld a,FMPRHYTHMVOLUMES-1
	jr fmpsetrhythmvolume

fmpcmdrhythmsoundquieter
;a = command
	call fmpgetrhythmsound
	ld a,(hl)
	and 0x3f
	dec a
	cp FMPRHYTHMVOLUMES
	jr c,fmpsetrhythmvolume
	xor a
	jr fmpsetrhythmvolume

fmpcmdrhythmvolume
;a = command
	call fmpgetrhythmsound
	push hl
	memory_stream_read_1 a
	pop hl
fmpsetrhythmvolume
;a = volume
;hl = address in FMPPLAYER.rhythmsounds, e = register
	ld b,a
	ld a,(hl)
	and 0xc0
	or b
fmpwriterhythmsound
;a = pan and volume
;hl = address in FMPPLAYER.rhythmsounds, e = register
	ld (hl),a
	ld d,a
	jp opnawritefm1

fmpcmdskip4
	ld b,4
	jp memorystreamskip

fmpcmdssgmixer
	memory_stream_read_2 a,c
	or a
	jp p,fmpcmdskip2
	ld hl,fmpplayer.ssgmixer
	and (hl)
	or c
	call fmpsetssgmixer
fmpcheckppz8
;ix = FMPCHANNEL
	res FMPENVELOPE_PPZ8,(ix+FMPCHANNEL.envelopeflags)
	ld a,(ix+FMPCHANNEL.registeroffset)
	and 3
	ld b,a
	inc b
	ld a,(fmpplayer.ssgmixer)
	jr .next
.loop	rrca
.next	djnz .loop
	cpl
	and 9 ;tone and noise of the first channel
	ret nz
	set FMPENVELOPE_PPZ8,(ix+FMPCHANNEL.envelopeflags)
	ret

fmpsetssgmixer
;a = register 7
	ld (fmpplayer.ssgmixer),a
	ld d,a
	ld e,7
	jp opnawritefm1

fmpcmdssgnoise
	memory_stream_read_1 a
	or a
	ret m
	ld d,a
	ld e,6
	jp opnawritefm1

fmpcmdssgquieter
	ld a,(ix+FMPCHANNEL.volume)
	dec a
	jr fmpsetssgvolume

fmpcmdssglouder
	ld a,(ix+FMPCHANNEL.volume)
	cp FMPMAXSSGVOLUME
	jr nc,fmpsetssgvolume
	inc a
	jr fmpsetssgvolume

fmpcmdssgvolume
	memory_stream_read_1 a
	inc a
fmpsetssgvolume
;ix = FMPCHANNEL
;a = volume, 0 is the same as 1
	or a
	jr nz,$+3
	inc a
	ld (ix+FMPCHANNEL.volume),a
	bit FMPENVELOPE_PPZ8,(ix+FMPCHANNEL.envelopeflags)
	jp nz,fmpwriteppz8volume
	ld c,a
	ld a,255
	ld b,0
.divideloop ;b = (volume-1)*256/volume
	dec b
	sub c
	jr nc,.divideloop
	ld (ix+FMPCHANNEL.envelopepeak),b
	ret

fmpcmdssgenvelope
	call fmpreadenvelope
	jr fmpcheckppz8

fmpcmdssgsongenvelope
	memory_stream_read_1 a
	ld (ix+FMPCHANNEL.ppz8sample),a
	ld l,a
	ld h,0
	add hl,hl
	ld de,hl
	add hl,hl
	add hl,de
	ld de,(fmpplayer.envelopesposition)
	add hl,de
	ld de,(fmploader.lastposition) ;some songs use envelopes that they don't have
	sub hl,de
	jp nc,fmpcheckppz8
	add hl,de
	push hl
	call memorystreamgetpos
	ex (sp),hl
	call fmpseek
	call fmpreadenvelope
	pop hl
	call fmpseek
	jp fmpcheckppz8

fmpreadenvelope
;ix = FMPCHANNEL
	ld hl,ix
	ld de,FMPCHANNEL.envelope
	add hl,de
	ex de,hl
	ld bc,FMPENVELOPE
	jp memorystreamread

fmpcmdadpcmquieter
	ld a,-3
	jr fmpaddadpcmvolume

fmpcmdadpcmlouder
	ld a,3
	jr fmpaddadpcmvolume

fmpcmdadpcmrelativevolume
	memory_stream_read_1 a
fmpaddadpcmvolume
;a = signed difference
	ld c,a
	add a,(ix+FMPCHANNEL.volume)
	bit 7,c
	jr nz,.quieter
	jr nc,fmpsetadpcmvolume
	ld a,255
	jr fmpsetadpcmvolume
.quieter
	jr c,fmpsetadpcmvolume
	xor a
	jr fmpsetadpcmvolume

fmpcmdadpcmvolume
	memory_stream_read_1 a
fmpsetadpcmvolume
;ix = FMPCHANNEL
;a = volume
	ld (ix+FMPCHANNEL.volume),a
	ld d,a
	ld e,0x0b
	jp opnawritefm2

fmpcmdadpcmpan
	memory_stream_read_1 a
	and 0xc0
	ld (ix+FMPCHANNEL.pan),a
fmpwriteadpcmpan
;ix = FMPCHANNEL
;out: e = 0x01
	ld d,(ix+FMPCHANNEL.pan)
	ld e,0x01
	jp opnawritefm2

fmpcmdadpcmsample
	memory_stream_read_1 a
	or a
	jp m,fmpsetpvisample
	ld l,a
	ld h,0
	add hl,hl
	ld de,hl
	add hl,hl
	add hl,de
	ld de,(fmpplayer.samplesposition)
	add hl,de
	ld de,(fmploader.lastposition)
	sub hl,de
	ret nc
	add hl,de
	push hl
	call memorystreamgetpos
	ex (sp),hl
	call fmpseek
	ld de,fmpplayer.sample
	ld bc,FMPSAMPLE
	call memorystreamread
	pop hl
	jp fmpseek

fmpcmdskip5
	ld b,5
	jp memorystreamskip

fmpcmdskip2
	ld b,2
	jp memorystreamskip

fmpcmdskip1
	ld b,1
	jp memorystreamskip

fmpfmcommands
	dw fmpcmdtempo            ; 62 [Tempo]
	dw fmpcmdfmvolume         ; 63 [Volume]
	dw fmpcmdloopend          ; 64 [End Of The Loop]
	dw fmpcmdloopexit         ; 65 [Leave The Loop]
	dw fmpcmdtie              ; 66 [Tie]
	dw fmpcmdgate             ; 67 [Gate Time]
	dw fmpcmdpitchbend        ; 68 [Pitch Bend]
	dw fmpcmdfmvolumestep     ; 69 [Volume In 16 Steps]
	dw fmpcmdfmquieter        ; 6A [Volume Down]
	dw fmpcmdfmlouder         ; 6B [Volume Up]
	dw fmpcmdkeyondelay       ; 6C [Key On Delay]
	dw fmpcmddetune           ; 6D [Detune]
	dw fmpcmdregister         ; 6E [YM2608 Register]
	dw fmpcmdwake             ; 6F [Wake Other Channels]
	dw fmpcmdwait             ; 70 [Wait For Another Channel]
	dw fmpcmdfmvoice          ; 71 [Voice]
	dw fmpcmddefaultlength    ; 72 [Default Length]
	dw fmpcmdfmrelativevolume ; 73 [Relative Volume]
	dw fmpcmdsongloop         ; 74 [Song Loop Or End]
	dw fmpcmdlfoswitch        ; 75 [LFOs On And Off]
	dw fmpcmdlfop             ; 76 [LFO P]
	dw fmpcmdlfoq             ; 77 [LFO Q]
	dw fmpcmdlfor             ; 78 [LFO R]
	dw fmpcmdvolumelfo        ; 79 [Volume LFO]
	dw fmpcmdslur             ; 7A [Slur]
	dw fmpcmdtranspose        ; 7B [Transpose]
	dw fmpcmdfmpan            ; 7C [Pan]
	dw fmpcmdskip1            ; 7D [No Effect]
	dw fmpcmdfadeoutordetune  ; 7E [Fade Out Or Relative Detune]
	dw fmpcmdlfodelay         ; 7F [LFO Delay]

fmpssgcommands
	dw fmpcmdtempo            ; 62 [Tempo]
	dw fmpcmdssgmixer         ; 63 [Mixer]
	dw fmpcmdloopend          ; 64 [End Of The Loop]
	dw fmpcmdloopexit         ; 65 [Leave The Loop]
	dw fmpcmdtie              ; 66 [Tie]
	dw fmpcmdgate             ; 67 [Gate Time]
	dw fmpcmdpitchbend        ; 68 [Pitch Bend]
	dw fmpcmdssgvolume        ; 69 [Volume]
	dw fmpcmdssgquieter       ; 6A [Volume Down]
	dw fmpcmdssglouder        ; 6B [Volume Up]
	dw fmpcmdkeyondelay       ; 6C [Key On Delay]
	dw fmpcmddetune           ; 6D [Detune]
	dw fmpcmdregister         ; 6E [YM2608 Register]
	dw fmpcmdwake             ; 6F [Wake Other Channels]
	dw fmpcmdwait             ; 70 [Wait For Another Channel]
	dw fmpcmdskip1            ; 71 [No Effect]
	dw fmpcmddefaultlength    ; 72 [Default Length]
	dw fmpcmdssgnoise         ; 73 [Noise]
	dw fmpcmdsongloop         ; 74 [Song Loop Or End]
	dw fmpcmdlfoswitch        ; 75 [LFOs On And Off]
	dw fmpcmdlfop             ; 76 [LFO P]
	dw fmpcmdlfoq             ; 77 [LFO Q]
	dw fmpcmdlfor             ; 78 [LFO R]
	dw fmpcmdssgenvelope      ; 79 [Envelope]
	dw fmpcmdslur             ; 7A [Slur]
	dw fmpcmdtranspose        ; 7B [Transpose]
	dw fmpcmdssgsongenvelope  ; 7C [Envelope Of The Song]
	dw fmpcmdskip1            ; 7D [No Effect]
	dw fmpcmdfadeoutordetune  ; 7E [Fade Out Or Relative Detune]
	dw fmpcmdlfodelay         ; 7F [LFO Delay]

fmpadpcmcommands
	dw fmpcmdtempo            ; 62 [Tempo]
	dw fmpcmdadpcmvolume      ; 63 [Volume]
	dw fmpcmdloopend          ; 64 [End Of The Loop]
	dw fmpcmdloopexit         ; 65 [Leave The Loop]
	dw fmpcmdtie              ; 66 [Tie]
	dw fmpcmdgate             ; 67 [Gate Time]
	dw fmpcmdskip1            ; 68 [No Effect]
	dw fmpcmdskip1            ; 69 [No Effect]
	dw fmpcmdadpcmquieter     ; 6A [Volume Down]
	dw fmpcmdadpcmlouder      ; 6B [Volume Up]
	dw fmpcmdkeyondelay       ; 6C [Key On Delay]
	dw fmpcmddetune           ; 6D [Detune]
	dw fmpcmdregister         ; 6E [YM2608 Register]
	dw fmpcmdwake             ; 6F [Wake Other Channels]
	dw fmpcmdwait             ; 70 [Wait For Another Channel]
	dw fmpcmdadpcmsample      ; 71 [Sample]
	dw fmpcmddefaultlength    ; 72 [Default Length]
	dw fmpcmdadpcmrelativevolume ; 73 [Relative Volume]
	dw fmpcmdsongloop         ; 74 [Song Loop Or End]
	dw fmpcmdlfoswitch        ; 75 [LFOs On And Off]
	dw fmpcmdskip5            ; 76 [LFO P]
	dw fmpcmdskip5            ; 77 [LFO Q]
	dw fmpcmdskip5            ; 78 [LFO R]
	dw fmpcmdskip4            ; 79 [Volume LFO]
	dw fmpcmdslur             ; 7A [Slur]
	dw fmpcmdtranspose        ; 7B [Transpose]
	dw fmpcmdadpcmpan         ; 7C [Pan]
	dw fmpcmdskip1            ; 7D [No Effect]
	dw fmpcmdfadeoutordetune  ; 7E [Fade Out Or Relative Detune]
	dw fmpcmdskip2            ; 7F [LFO Delay]

fmpformats
	FMPFORMAT 0x2a,0x1a,FMPFORMAT1LOOPS,0x1c
	FMPFORMAT 0x4a,0x2e,0x18,0x32
	FMPFORMAT 0x6a,0x5e,0x30,0x66
FMPFORMATS = ($-fmpformats)/FMPFORMAT

	macro FMPCHANNELSETUP mask,keyoffvalue,registeroffset,commandtable,slot,format1slot
;the slots are the places in the tables of the header
	dw mask
	db keyoffvalue,registeroffset
	dw commandtable
	db slot,format1slot
	endm

fmpchannelsetups ;in the order in which FMP plays the channels
	FMPCHANNELSETUP 0x0001,0,0,fmpfmcommands,0,0
	FMPCHANNELSETUP 0x0002,1,1,fmpfmcommands,1,1
	FMPCHANNELSETUP 0x0004,2,2,fmpfmcommands,2,2
	FMPCHANNELSETUP 0x0100,4,0,fmpfmcommands,3,FMPNOSLOT
	FMPCHANNELSETUP 0x0200,5,1,fmpfmcommands,4,FMPNOSLOT
	FMPCHANNELSETUP 0x0400,6,2,fmpfmcommands,5,FMPNOSLOT
	FMPCHANNELSETUP 0x0800,0,(1<<FMPNOFM)|(1<<FMPADPCM),fmpadpcmcommands,10,FMPNOSLOT
	FMPCHANNELSETUP 0x0008,0,(1<<FMPNOFM)|(1<<FMPSSG)|0,fmpssgcommands,6,3
	FMPCHANNELSETUP 0x0010,0,(1<<FMPNOFM)|(1<<FMPSSG)|1,fmpssgcommands,7,4
	FMPCHANNELSETUP 0x0020,0,(1<<FMPNOFM)|(1<<FMPSSG)|2,fmpssgcommands,8,5
	FMPCHANNELSETUP 0x0080,2,2,fmpfmcommands,11,FMPNOSLOT ;command 6F can't wake these three
	FMPCHANNELSETUP 0x2000,2,2,fmpfmcommands,12,FMPNOSLOT
	FMPCHANNELSETUP 0x4000,2,2,fmpfmcommands,13,FMPNOSLOT
	FMPCHANNELSETUP 0x1000,0,1<<FMPNOFM,0,9,FMPNOSLOT ;the rhythm channel has its own reader

fmppitches
	dw 0x026a,0x028f,0x02b6,0x02df,0x030b,0x0339,0x036a,0x039e,0x03d5,0x0410,0x044e,0x048f
fmpssgpitches
	dw 0x0ee8,0x0e12,0x0d48,0x0c89,0x0bd5,0x0b2b,0x0a8a,0x09f3,0x0964,0x08dd,0x085e,0x07e6
fmpppz8pitches
	dw 0x8000,0x87a6,0x8fb3,0x9838,0xa146,0xaade,0xb4ff,0xbfcc,0xcb34,0xd747,0xe418,0xf1a5
fmpadpcmpitches ;added to the one of the sample: from its own pitch up, 1 octave higher, 2 lower, 1 lower
	dw 0x0000,0x0463,0x0909,0x0df6,0x132d,0x1864,0x1e8a,0x24bd,0x2b4e,0x3244,0x39a3,0x4173
	dw 0x49ba,0x527e,0x5bc8,0x65a0,0x700d,0x7b19,0x86cc,0x9336,0xa057,0xae42,0xbd01,0xcca2
	dw 0xc8b4,0xc9cc,0xcaf5,0xcc30,0xcd7e,0xcedf,0xd056,0xd1e3,0xd387,0xd544,0xd71c,0xd911
	dw 0xdb22,0xdd53,0xdfa6,0xe21c,0xe4b7,0xe777,0xea65,0xed7f,0xf0c8,0xf443,0xf7f4,0xfbdc
	assert $-fmpadpcmpitches == FMPADPCMNOTES*2
fmpfmvolumes
	db 64,59,56,52,48,42,40,37,34,32,29,26,24,21,18,16
FMPFMVOLUMESTEPS = $-fmpfmvolumes
fmpfm3pitchregisters ;for each operator, bits 8-13
	db 0xad,0xac,0xae,0xa6
fmpcarriers ;for each algorithm, bit 0 = the operator at 0x40
	db 0x08,0x08,0x08,0x08,0x0c,0x0e,0x0e,0x0f
