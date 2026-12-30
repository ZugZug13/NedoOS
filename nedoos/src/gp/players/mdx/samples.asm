; Scans MDX songs for their length and the samples they use, loads these from the PDX file and plays the notes of the ADPCM channels. The YM2608 is in samplesopna.asm, the MoonSound in samplesopl4.asm
; The decoder of the MSM6258 follows oki_codec.c by superctr
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

MDXFIRSTSAMPLECHANNEL = 8
MDXSAMPLERATES = 5 ;the others are PCM formats of PCM8
MDXDEFAULTSAMPLERATE = 4
MDXSAMPLESOFFFADE = 0x0b ;without PCM8 MXDRV starts no audible samples once a fade-out has reached this
MDXUNCHANGEDVOLUME = 8 ;the PCM8 volume that plays a sample as it was recorded
MDXBANKSAMPLES = 96
MDXMAXSAMPLES = 128
MDXMAXSCANEVENTS = 65535
MDXSHOWNPDXNAMELENGTH = 27
MDXMAXSHOWNTIME = 100*TIMEUNITSPERMINUTE-1
MDXSAMPLECHUNKSIZE = 1024 ;the progress bar moves after each chunk
MDXMSMSTATES = 0xc000
MDXMSMSTATESIZE = 8*4 ;for each magnitude the delta and the address of the next state
MDXMSMSTATECOUNT = 49

	struct MDXPDXENTRY ;big-endian
offset ds 4
length ds 4
	ends

	struct MDXSAMPLE ;addresses in units of 4 bytes
number ds 2 ;bank*MDXBANKSAMPLES+note
start ds 2
stop ds 2
loudness ds 1 ;8*log2
isloaded ds 1
	ends

	struct MDXSAMPLESOURCE ;the same entry before the sample is loaded
number ds 2
offset ds 3
length ds 3
	ends

	struct MDXLOADER
scanticks ds 3 ;of this channel
scanpassesleft ds 1
scaneventsleft ds 2 ;0 = repeats aren't run any more
codectablespage ds 1 ;the shared pages, copied together
samplebufferpage ds 1
samplebufferpos ds 2
samplebufferunit ds 2 ;where the buffer goes in the memory of the YM2608
loadedbytes ds 3
loadedsample ds 2
bytesleft ds 3 ;of this sample
waveaddr ds 3 ;where the buffer goes in the memory of the MoonSound
wavestart ds 3 ;of this sample
wavelength ds 2 ;in values
waveis8bit ds 1
waveramend ds 1 ;high byte
pdxentry ds MDXPDXENTRY
pdxname ds MDXSHOWNPDXNAMELENGTH+1
samplechunk ds MDXSAMPLECHUNKSIZE ;also the name of the PDX file
	ends

	assert MDXPDXENTRY == 8 ;mdxreadpdxentries multiplies by shifting
	assert MDXSAMPLE == MDXSAMPLESOURCE
	assert MDXMSMSTATESIZE == 32 ;mdxinitmsmstates shifts, mdxdecodenibble replaces the low 5 bits

mdxloadsongsamples
;out: zf=0 if loading was cancelled, zf=1 otherwise, a song without its PDX file plays without samples
	call mdxscansong
	push af
	call mdxprintinfo
	ld hl,mdxopnahandlers ;also with a MoonSound if the song doesn't use PCM8, its voices hold only 32 KB at full quality
	ld a,(mdxplayer.channelcount)
	cp MDXCHANNELS
	jr nz,.sethandlers
.moonsoundstatus=$+1
	ld a,0
	cp 2
	jr nz,.sethandlers
	ld hl,mdxopl4handlers
.sethandlers
	ld de,mdxsamplehandlers
	ld bc,mdxsamplehandlersend-mdxsamplehandlers
	ldir
	pop af
	ret z
	call mdxopenpdx
	jr nz,.nosamples
	call mdxloadsamples
	push af
	call closestream_file
	pop af
	ret
.nosamples
	xor a
	ret

mdxscansong
;out: zf=1 if the song has no samples, mdxplayer.channelcount = MDXCHANNELS if it needs PCM8, mdxplayer.songlength = ticks of the longest channel, mdxplayer.songtime = their time
	ld hl,MDXMAXSCANEVENTS
	ld (mdxloader.scaneventsleft),hl
	ld a,MDXDEFAULTTEMPO
	ld (mdxplayer.timedtempo),a
	ld ix,mdxplayer.channels
.loop	call mdxscanchannel
	ld hl,(mdxplayer.songlength)
	ld de,(mdxloader.scanticks)
	sub hl,de
	ld hl,mdxloader.scanticks+2
	ld a,(mdxplayer.songlength+2)
	sbc a,(hl)
	jr nc,.isshorter
	ld (mdxplayer.songlength),de
	ld a,(hl)
	ld (mdxplayer.songlength+2),a
.isshorter
	ld a,(ix+MDXCHANNEL.index)
	inc a
	ld de,MDXCHANNEL
	add ix,de
	ld hl,mdxplayer.channelcount
	cp (hl)
	jr c,.loop
	ld hl,(mdxplayer.songlength)
	ld a,(mdxplayer.songlength+2)
	call mdxaddsongtime
	ld a,(mdxplayer.samplecount)
	or a
	ret

mdxaddsongtime
;ahl = ticks, adds the time since mdxplayer.timedticks
	ld de,(mdxplayer.timedticks)
	ld (mdxplayer.timedticks),hl
	sub hl,de
	ex de,hl
	ld hl,mdxplayer.timedticks+2
	ld c,(hl)
	ld (hl),a
	sbc a,c
	ld c,a
	ld a,(mdxplayer.timedtempo)
	neg
	ld b,a
.loop	ld hl,(mdxplayer.songtime)
	add hl,de
	ld (mdxplayer.songtime),hl
	ld hl,mdxplayer.songtime+2
	ld a,(hl)
	adc a,c
	ld (hl),a
	inc hl
	jr nc,$+3
	inc (hl)
	djnz .loop
	ret

mdxprintinfo
	ld a,(mdxplayer.samplecount)
	or a
	jr z,.setpcmchannels
	ld a,(mdxplayer.channelcount)
	sub MDXFIRSTSAMPLECHANNEL
.setpcmchannels
	add a,'0'
	ld (pcmchannelsstr),a
;some songs play for hours
	ld hl,(mdxplayer.songtime+2)
	ld de,-(MDXMAXSHOWNTIME>>16)
	add hl,de
	jr nc,.canbeshown
	ld hl,MDXMAXSHOWNTIME&0xffff
	ld (mdxplayer.songtime+0),hl
	ld hl,MDXMAXSHOWNTIME>>16
	ld (mdxplayer.songtime+2),hl
	ld hl,0
	ld (mdxplayer.firstpasstime+0),hl
	ld (mdxplayer.firstpasstime+2),hl
.canbeshown
	ld de,songlengthstr
	ld hl,(mdxplayer.firstpasstime+0)
	ld a,h
	or l
	exx
	ld hl,(mdxplayer.firstpasstime+2)
	or h
	or l
	exx
	jr z,.printtime
	call timetostring
	ld a,' ' : ld (de),a : inc de
	ld a,'+' : ld (de),a : inc de
	ld a,' ' : ld (de),a : inc de
.printtime
;the whole time, or the second pass
	ld hl,(mdxplayer.songtime+0)
	ld bc,(mdxplayer.firstpasstime+0)
	sub hl,bc
	exx
	ld hl,(mdxplayer.songtime+2)
	ld bc,(mdxplayer.firstpasstime+2)
	sbc hl,bc
	exx
	jp timetostring

mdxscanchannel
;counts the ticks until the song has been played MDXPASSES times and puts the samples of all notes into the list, only ADPCM channels have samples
;ix = MDXCHANNEL
	ld hl,5
	ld (.pitchoffset),hl
	xor a
	ld (.bank),a
	ld h,a
	ld l,a
	ld (mdxloader.scanticks),hl
	ld (mdxloader.scanticks+2),a
	ld a,MDXPASSES
	ld (mdxloader.scanpassesleft),a
	ld hl,(ix+MDXCHANNEL.position)
.seek	call mdxseek
.loop	ld hl,(mdxloader.scaneventsleft)
	ld a,h
	or l
	jr z,$+3
	dec hl
	ld (mdxloader.scaneventsleft),hl
	call memorystreamgetpos
	ld a,e
	or a
	ret nz
	ex de,hl
	ld hl,(mdxcheckheader.lastposition)
	sub hl,de
	ret c
	memory_stream_read_1 a
	cp 0x80
	jr c,.addticks
	cp 0xe0
	jr nc,.command
	and 0x7f
	ld h,a
	ld l,0
	srl h : rr l
	srl h : rr l
.pitchoffset=$+1
	ld de,0
	add hl,de
	bit 3,(ix+MDXCHANNEL.index)
	jr z,.readlength
.bank=$+1
	ld e,0
	call mdxfindsample
	jr z,.readlength
	jr c,.readlength
	ld a,(mdxplayer.samplecount)
	cp MDXMAXSAMPLES
	jr nc,.readlength
	inc a
	ld (mdxplayer.samplecount),a
	ld (hl),de
.readlength
	memory_stream_read_1 a
.addticks
;a = number of ticks-1
	ld hl,mdxloader.scanticks
	scf
	adc a,(hl)
	ld (hl),a
	jr nc,.loop
	inc hl
	inc (hl)
	jr nz,.loop
	inc hl
	inc (hl)
	jr .loop
.skipbyte
	ld b,1
.skip	call memorystreamskip
	jp .loop
.command
	sub 0xe8
	jp c,.extendedorend
	jr z,.pcm8
	cp 0xf1-0xe8
	jp z,.songloop
	cp 0xf3-0xe8
	jr z,.detune
	cp 0xfd-0xe8
	jr z,.setbank
	ld hl,.loop
	push hl
	cp 0xf4-0xe8
	jp z,mdxcmdloopexit
	cp 0xf5-0xe8
	jp z,.loopend
	cp 0xf6-0xe8
	jp z,mdxcmdloopstart
	cp 0xfe-0xe8
	jp z,.register
	cp 0xff-0xe8
	jp z,.tempo
	pop hl
	ld e,a
	ld d,0
	ld hl,mdxargumentcounts-1
	add hl,de
	ld b,(hl)
	inc b
	jr z,.lfo
	dec b
	jp z,.loop
	jr .skip
.pcm8	ld a,MDXCHANNELS
	ld (mdxplayer.channelcount),a
	jp .loop
.setbank
	memory_stream_read_1 a
	ld (.bank),a
	jp .loop
.lfo	memory_stream_read_1 a
	or a
	jp m,.loop
	ld b,4
	jr .skip
.detune	memory_stream_read_2 d,e
	ld hl,5
	add hl,de
	ld (.pitchoffset),hl
	jp .loop
.extendedorend
	inc a
	ret nz
	memory_stream_read_1 a
	cp 2 ;PCM8 call
	ld b,6
	jp z,.skip
	dec a
	cp 6
	jp c,.skipbyte
	ret
.loopend
	ld hl,(mdxloader.scaneventsleft)
	ld a,h
	or l
	jp nz,mdxcmdloopend
	ld b,2
	jp memorystreamskip
.register
	memory_stream_read_1 a
	cp 0x12
	ld b,1
	jp nz,memorystreamskip
.tempo	memory_stream_read_1 c
	ld hl,mdxplayer.tempochannel
	ld b,(ix+MDXCHANNEL.index)
	inc b
	ld a,(hl)
	or a
	jr nz,$+3
	ld a,b
	cp b
	ret nz
	ld (hl),a
	ld a,(mdxplayer.timedtempo)
	cp c
	ret z
	push bc
	call .addtime
	pop bc
	ld a,c
	ld (mdxplayer.timedtempo),a
	ret
.addtime
	ld hl,(mdxloader.scanticks)
	ld a,(mdxloader.scanticks+2)
	jp mdxaddsongtime
.songloop
	ld hl,mdxloader.scanpassesleft
	dec (hl)
	ret z
	call mdxreadoffset
	add hl,de
	ret nc
	push hl
	ld a,(mdxplayer.tempochannel)
	dec a
	cp (ix+MDXCHANNEL.index)
	jr nz,.jump
	call .addtime
	ld hl,(mdxplayer.songtime+0)
	ld (mdxplayer.firstpasstime+0),hl
	ld hl,(mdxplayer.songtime+2)
	ld (mdxplayer.firstpasstime+2),hl
.jump	pop hl
	jp .seek

mdxfindsample
;hl = pitch
;e = bank, only PCM8 has banks
;out: zf=1 and hl = MDXSAMPLE if the list has the sample, otherwise zf=0, hl = end of the list and de = MDXSAMPLE.number, cf=1 if no PDX file has such a sample
	ld a,h
	cp MDXBANKSAMPLES/4
	jr c,.valid
	or 1
	scf
	ret
.valid	ld a,(mdxplayer.channelcount)
	sub MDXCHANNELS
	jr z,$+4
	ld e,0
	add hl,hl
	add hl,hl
	ld a,h
	ld d,0
	ld hl,de
	add hl,hl
	add hl,de
	dup 5
	add hl,hl
	edup
	ld e,a
	add hl,de
	ex de,hl
	assert MDXBANKSAMPLES == 3<<5
	ld hl,mdxplayer.samples
	ld a,(mdxplayer.samplecount)
	ld b,a
	inc b
	jr .next
.loop	ld a,(hl)
	inc hl
	cp e
	jr nz,.different
	ld a,(hl)
	cp d
	jr nz,.different
	dec hl
	ret
.different
	ld a,l
	add a,MDXSAMPLE-1
	ld l,a
	jr nc,$+3
	inc h
.next	djnz .loop
	or 1
	ret

mdxsetpdxname
;the start of the file is at 0x8000
	ld hl,samplesokstr
	ld (playerwindowui.samplestatus+CUSTOMUIPRINTTEXT.straddr),hl
	ld hl,(mdxpdxnameaddr)
	ld a,(hl)
	or a
	jr nz,$+5
	ld hl,nonestr
	ld de,mdxloader.pdxname
	ld bc,MDXSHOWNPDXNAMELENGTH
	jp romanize

mdxopenpdx
;out: zf=1 if the file is open
	ld hl,0
	call mdxseek
	ld hl,(mdxpdxnameaddr)
	ld a,(hl)
	cp 1
	sbc a,a
	ret nz
	ld hl,(mdxsongnameaddr)
	ld de,mdxloader.samplechunk
	ld bc,de ;end of the folder
.copypathloop
	ld a,(hl)
	inc hl
	ld (de),a
	inc de
	cp '/'
	jr nz,$+4
	ld bc,de
	or a
	jr nz,.copypathloop
	ld de,bc
	ld hl,(mdxpdxnameaddr)
	ld bc,'.'
.copynameloop
	ld a,(hl)
	ld (de),a
	inc hl
	or a
	jr z,.copied
	inc de
	cp c
	jr nz,.copynameloop
	inc b
	jr .copynameloop
.copied	inc b
	djnz .open
	ld hl,mdxpdxextensionstr
	ld bc,mdxpdxextensionstrend-mdxpdxextensionstr
	ldir
.open	ld de,mdxloader.samplechunk
	call openstream_file
	or a
	ret z
	ld hl,pdxmissingstr
	ld (playerwindowui.samplestatus+CUSTOMUIPRINTTEXT.straddr),hl
	ret

mdxloadsamples
;out: zf=0 if loading was cancelled
	ld de,mdxloader.pdxentry
	ld hl,MDXPDXENTRY
	call readstream_file
	ld hl,mdxloader.pdxentry
	call mdxiscompressed
	ld hl,pdxpackedstr
	jr z,.setstatus
	call mdxreadpdxentries
	ld a,(mdxloader.samplebufferpage)
	SETPG8000
	ld a,(mdxloader.codectablespage)
	SETPGC000
	call mdxinitmsmstates
	call mdxbeginsamples
	ld ix,mdxplayer.samples
	ld a,(mdxplayer.samplecount)
	ld b,a
.loop	push bc
	push ix
	call mdxloadsample
	pop ix
	pop bc
	ret nz
	ld de,MDXSAMPLE
	add ix,de
	djnz .loop
	call mdxfinishsamples
	xor a
	ret
.setstatus
	ld (playerwindowui.samplestatus+CUSTOMUIPRINTTEXT.straddr),hl
	ret

mdxreadpdxentries
;fills in all MDXSAMPLESOURCE and prepares the progress bar
	ld hl,0
	ld (mdxloader.loadedbytes),hl
	ld (mdxloader.loadedbytes+1),hl
	ld ix,mdxplayer.samples
	ld a,(mdxplayer.samplecount)
	ld b,a
.loop	push bc
	push ix
	ld hl,(ix+MDXSAMPLESOURCE.number)
	xor a
	dup 3
	add hl,hl
	rla
	edup
	ld e,a
	ld d,0
	ld a,(filehandle)
	ld b,a
	OS_SEEKHANDLE
	or a
	ld hl,0
	ld de,mdxloader.pdxentry
	jr nz,.checksize
	ld l,MDXPDXENTRY
	call readstream_file
.checksize
	pop ix
	ld a,l
	cp MDXPDXENTRY
	call z,mdxgetsamplelength
	jr z,.setsource
	ld c,0 ;there is no such sample
	ld de,0
.setsource
	ld a,(mdxloader.pdxentry+MDXPDXENTRY.offset+3)
	ld (ix+MDXSAMPLESOURCE.offset+0),a
	ld a,(mdxloader.pdxentry+MDXPDXENTRY.offset+2)
	ld (ix+MDXSAMPLESOURCE.offset+1),a
	ld a,(mdxloader.pdxentry+MDXPDXENTRY.offset+1)
	ld (ix+MDXSAMPLESOURCE.offset+2),a
	ld (ix+MDXSAMPLESOURCE.length),de
	ld (ix+MDXSAMPLESOURCE.length+2),c
	ld hl,(mdxloader.loadedbytes)
	add hl,de
	ld (mdxloader.loadedbytes),hl
	ld a,(mdxloader.loadedbytes+2)
	adc a,c
	ld (mdxloader.loadedbytes+2),a
	pop bc
	ld de,MDXSAMPLESOURCE
	add ix,de
	djnz .loop
	ld c,a
	ld hl,(mdxloader.loadedbytes)
	ld de,0
	ld (mdxloader.loadedbytes),de
	ld (mdxloader.loadedbytes+1),de

mdxsetprogresssize
;chl = size, the progress is a byte
	ld b,0
.shiftloop
	ld a,c
	or h
	jr z,.shifted
	srl c : rr h : rr l
	inc b
	jr .shiftloop
.shifted
	ld a,b
	ld (mdxupdateprogress.shift),a
	ld a,l
	jp setprogressdelta

mdxgetsamplelength
;out: zf=1 and cde = length of the sample in mdxloader.pdxentry, zf=0 if it can't be loaded
	ld a,(mdxloader.pdxentry+MDXPDXENTRY.length+2)
	ld d,a
	ld a,(mdxloader.pdxentry+MDXPDXENTRY.length+3)
	ld e,a
	ld a,(mdxplayer.channelcount)
	cp MDXCHANNELS
	ld a,(mdxloader.pdxentry+MDXPDXENTRY.length+1)
	ld c,a
	jr z,.checksize
	ld c,0 ;without PCM8 the length has 16 bits
	ld a,d
	inc a
	jr nz,.checksize
	ld e,a ;MXDRV plays 0xff00 bytes at most
.checksize
	ld a,(mdxloader.loadedbytes+2)
	and 0x80 ;the sum has 24 bits
	ret nz
	ld a,(mdxloader.pdxentry+MDXPDXENTRY.offset+0)
	or a
	ret nz
	jp mdxlimitsamplelength

mdxloadsample
;ix = MDXSAMPLESOURCE, becomes MDXSAMPLE
;out: zf=0 if loading was cancelled
	ld (mdxloader.loadedsample),ix
	ld hl,(ix+MDXSAMPLESOURCE.length)
	ld a,(ix+MDXSAMPLESOURCE.length+2)
	ld (mdxloader.bytesleft),hl
	ld (mdxloader.bytesleft+2),a
	or h
	or l
	ret z
	ld hl,(ix+MDXSAMPLESOURCE.offset)
	ld e,(ix+MDXSAMPLESOURCE.offset+2)
	ld d,0
	ld (ix+MDXSAMPLE.isloaded),d
	push de
	push hl
	call mdxreservesample
	pop hl
	pop de
	jr c,.memoryisfull
	ld a,(filehandle)
	ld b,a
	OS_SEEKHANDLE
	or a
	jr nz,.skip
	ld hl,MDXMSMSTATES
	ld (mdxdecodenibble.state),hl
	ld hl,0x8000
	ld (mdxdecodenibble.pcm),hl
.chunkloop
	ld hl,(mdxloader.bytesleft)
	ld de,MDXSAMPLECHUNKSIZE
	ld a,(mdxloader.bytesleft+2)
	or a
	jr nz,.wholechunk
	ld a,h
	cp d
	jr c,$+3
.wholechunk
	ex de,hl
	ld de,mdxloader.samplechunk
	call readstream_file
	ld a,h
	or l
	jr z,.endoffile
	ld (.chunksize),hl
	call mdxconvertchunk
.chunksize=$+1
	ld de,0
	push de
	ld c,0
	call mdxupdatesampleprogress
	pop de
	ret nz
	ld a,e
	and 3
	jr nz,.endoffile ;a chunk that isn't the last one is a multiple of 4
	ld hl,(mdxloader.bytesleft)
	ld a,(mdxloader.bytesleft+2)
	sub hl,de
	sbc a,0
	ld (mdxloader.bytesleft),hl
	ld (mdxloader.bytesleft+2),a
	or h
	or l
	jr nz,.chunkloop
.endoffile
	call mdxfinishsample
	xor a
	ret
.memoryisfull
	ld hl,samplesdontfitstr
	ld (playerwindowui.samplestatus+CUSTOMUIPRINTTEXT.straddr),hl
.skip	ld de,(mdxloader.bytesleft)
	ld a,(mdxloader.bytesleft+2)
	ld c,a
	jp mdxupdatesampleprogress

mdxupdatesampleprogress
;cde = number of bytes since the last call
;out: zf=0 if loading was cancelled
	ld hl,(mdxloader.loadedbytes)
	add hl,de
	ld (mdxloader.loadedbytes),hl
	ld a,(mdxloader.loadedbytes+2)
	adc a,c
	ld (mdxloader.loadedbytes+2),a
	ld c,a
	call mdxupdateprogress
.callback=$+1
	jp 0

mdxupdateprogress
;chl = position
.shift=$+1
	ld b,0
	inc b
	jr .next
.loop	srl c : rr h : rr l
.next	djnz .loop
	ld a,l
	jp updateprogress

mdxinitmsmstates
	ld ix,mdxmsmsteps
	ld hl,MDXMSMSTATES
	ld c,0
.stateloop
	ld b,0
.magnitudeloop
	push hl
	ld de,(ix+0)
	ld hl,0
	ld a,b
	rrca
	rrca
	rrca
	dup 3
	add a,a
	jr nc,$+3
	add hl,de
	srl d : rr e
	edup
	add hl,de
	dup 4
	add hl,hl
	edup
	ex de,hl
	pop hl
	ld (hl),e
	inc hl
	ld (hl),d
	inc hl
	ld a,b
	sub 4
	jr c,.smaller
	inc a
	add a,a
	add a,c
	cp MDXMSMSTATECOUNT
	jr c,.setstate
	ld a,MDXMSMSTATECOUNT-1
	jr .setstate
.smaller
	ld a,c
	or a
	jr z,.setstate
	dec a
.setstate
	ld d,a
	ld e,0
	dup 3
	srl d : rr e
	edup
	ld a,d
	add a,MDXMSMSTATES/256
	ld (hl),e
	inc hl
	ld (hl),a
	inc hl
	inc b
	bit 3,b
	jr z,.magnitudeloop
	inc ix
	inc ix
	inc c
	ld a,c
	cp MDXMSMSTATECOUNT
	jr nz,.stateloop
	ret

mdxdecodenibble
;a = MSM6258 value in bits 0-3
;out: hl = PCM value, unsigned, 0x8000 = silence
	ld c,a
	add a,a
	add a,a
	and 7*4
.state=$+1
	ld hl,0
	or l
	ld l,a
	ld e,(hl)
	inc l
	ld d,(hl)
	inc l
	ld a,(hl)
	inc l
	ld h,(hl)
	ld l,a
	ld (.state),hl
.pcm=$+1
	ld hl,0
	bit 3,c
	jr nz,.pcmdown
	add hl,de
	jr nc,.pcmready
	ld hl,0xfff0 ;the MSM6258 has 12 bits
	jr .pcmready
.pcmdown
	sub hl,de
	jr nc,.pcmready
	ld hl,0
.pcmready
	ld (.pcm),hl
	ret

mdxwritesamplechannel
;ix = MDXCHANNEL
	bit MDXFLAG_NOTE,(ix+MDXCHANNEL.flags)
	ret z
	ld a,(ix+MDXCHANNEL.keyondelayticks)
	or a
	jr z,.keyon
	dec (ix+MDXCHANNEL.keyondelayticks)
	ret
.keyon	res MDXFLAG_NOTE,(ix+MDXCHANNEL.flags)
	bit MDXFLAG_KEYON,(ix+MDXCHANNEL.flags)
	ret nz
	set MDXFLAG_KEYON,(ix+MDXCHANNEL.flags)
	ld a,(ix+MDXCHANNEL.samplerate)
	cp MDXSAMPLERATES
	ret nc
	ld hl,(ix+MDXCHANNEL.pitch)
	ld e,(ix+MDXCHANNEL.samplebank)
	call mdxfindsample
	ret nz
	ld iy,hl
	ld a,(iy+MDXSAMPLE.isloaded)
	or a
	ret z
	ld a,(mdxplayer.channelcount)
	cp MDXCHANNELS
	jr z,.pcm8
	ld a,(mdxplayer.fade)
	cp MDXSAMPLESOFFFADE
	jp nc,mdxstopchannelsample
	ld (ix+MDXCHANNEL.writtenvolume),0
	ld a,MDXUNCHANGEDVOLUME
	jr .setvolume
.pcm8	ld a,(ix+MDXCHANNEL.volume)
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
	cp mdxpcm8volumesend-mdxpcm8volumes
	jp nc,mdxstopchannelsample
	ld (ix+MDXCHANNEL.writtenvolume),a
	ld l,a
	ld h,0
	ld de,mdxpcm8volumes
	add hl,de
	ld a,(hl)
.setvolume
	ld c,a
	ld b,0
	ld a,(ix+MDXCHANNEL.pan)
	and 0xc0
	jp z,mdxstopchannelsample
	jp mdxplaysample

mdxsamplehandlers ;jumps to the functions for the YM2608 or the MoonSound
mdxlimitsamplelength ds 3
mdxbeginsamples ds 3
mdxreservesample ds 3
mdxconvertchunk ds 3
mdxfinishsample ds 3
mdxfinishsamples ds 3
mdxplaysample ds 3
mdxstopchannelsample ds 3
mdxstopsamples ds 3
mdxsamplehandlersend

mdxpcm8volumes ;for each attenuation
	db 15,15,15,14,14,14,13,13,13,12,12,11,11,11,10,10,10,9,9,8,8,8
	db 7,7,7,6,6,5,5,5,4,4,4,3,3,2,2,2,1,1,1,0,0
mdxpcm8volumesend
mdxargumentcounts ;of the commands E9-FF, 255 = the LFOs, F1, F3 and FD have their own code
	db 1,255,255,255,1,0,1
	db 1,0,2,0,2,2,2,0,1,0,0,1,1,1,2,1
mdxmsmsteps
	dw 16,17,19,21,23,25,28,31,34,37,41,45,50,55,60,66,73,80,88,97,107,118,130,143,157
	dw 173,190,209,230,253,279,307,337,371,408,449,494,544,598,658,724,796,876,963,1060,1166,1282,1411,1552
mdxpdxextensionstr
	db ".PDX",0
mdxpdxextensionstrend
