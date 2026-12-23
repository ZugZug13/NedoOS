S3MMAXINSTRUMENTS = 128
S3MWAVEHEADERBUFFERSIZE = S3MMAXINSTRUMENTS*MOONWAVEHEADERSIZE
S3MSAMPLEDATASTART = MODSAMPLEDATASTART
S3MMAXCHANNELS = 32
S3MMAXPATTERNS = 100
S3MPATTERNSTEPCOUNT = 64
S3MMAXORDER = 256
S3MHEADERADDR = 0xc000
S3MMINPERIOD = 4
S3MMAXPERIOD = 29015
S3MNOSAMPLE = 0xff ;S3MINSTRUMENT.tunefactorshift of an instrument without a sample (real shifts are below 32)
S3MRETRIGMULTIPLY = 0x40 ;s3mretrigvolumetable: multiplier entries, between the additions 0..16 and -16..-1 (0xf0..0xff)
	assert S3MRETRIGMULTIPLY > 16 && S3MRETRIGMULTIPLY+32 < 0x80 ;s3mretrig tells multipliers apart with two compares

	struct S3MHEADER
songname ds 28
byte1a ds 1
filetype ds 1
unused1 ds 2
ordernum ds 2
instnum ds 2
pattnum ds 2
flags ds 2
createdwith ds 2
fileversion ds 2
id ds 4
globalvol ds 1
initialspeed ds 1
initialtempo ds 1
mastermult ds 1
ultraclicks ds 1
panningmagic ds 1
unused2 ds 8
special ds 2
chsettings ds S3MMAXCHANNELS
	ends

	struct S3MINSTRUMENT
type ds 1
dosname ds 12
paraptr ds 3
length ds 4
loopstart ds 4
loopend ds 4
volume ds 1
disknum ds 1
pack ds 1
flags ds 1
c2spd ds 4
tunefactorcoeff ds 2
tunefactorshift ds 1
unused ds 9
name ds 28
id ds 4
	ends

	struct S3MCHANNEL
index ds 1
voice MODVOICE
instrument ds 1
oldinstrument ds 1
period ds 2
note ds 1
volume ds 1
targetperiod ds 2 ;0 = no tone portamento running
vibratocommand ds 1
vibratotableposition ds 1
tremolocommand ds 1
tremolotableposition ds 1
wavecontrol ds 1 ;bits 0-2 = S3x data, bits 4-6 = S4x data
tunefactorcoeff ds 2
tunefactorshift ds 1
tunefactorcoeffoverride ds 2
tunefactorshiftoverride ds 1
portaspeed ds 1
tpspeed ds 1
arpeggiointerval ds 1
pitchbent ds 1 ;nonzero after vibrato or arpeggio left the frequency off period
volumeslide ds 1
tremorcommand ds 1
tremorcount ds 1 ;bit 7 = at the volume, bits 0-6 = ticks left
retrigcommand ds 1
retrigcount ds 1
	ends

	assert S3MCHANNEL.index == MODCHANNEL.index && S3MCHANNEL.voice == MODCHANNEL.voice ;modwritevoices serves both players

	struct S3MSTEPDATA
note ds 1
instrument ds 1
volume ds 1
effectcommand ds 1
effectdata ds 1
extendedcommand ds 1
	ends

	struct S3MINFO
instparapointers ds 2
pattparapointers ds 2
choffset ds S3MMAXCHANNELS
chpanning ds S3MMAXCHANNELS
chnum ds 1
chinitsize ds 2
samplesizesinkb ds 2
instnum ds 1
	ends

	struct S3MPLAYER
patterntableindex ds 1
patternstepindex ds 1
jumporder ds 1
jumpstep ds 1
patternloopstep ds 1
patternloopcount ds 1
arpeggio ds 1
tick ds 1
patterndelay ds 1
speed ds 1
speedstep ds 1
channels ds S3MCHANNEL*S3MMAXCHANNELS
stepdatabuffer ds S3MSTEPDATA*(S3MMAXCHANNELS+1)
	ends

	assert S3MPLAYER.patternstepindex == S3MPLAYER.patterntableindex+1 && S3MPLAYER.jumpstep == S3MPLAYER.jumporder+1 ;s3mplay and s3mjump copy and compare the positions as words
	assert S3MPLAYER.tick == S3MPLAYER.arpeggio+1 ;s3mplay clears both as a word

s3mpatterntable equ s3mheader+S3MHEADER

s3mload
;de = input file name
;out: zf=1 if the file is ready for playing, zf=0 otherwise
	ld (s3mloadsamples.filename),de
	call memorystreamloadfile
	ret nz
;map header to S3MHEADERADDR
	ld a,(memorystreampages)
	SETPGC000
	call opl4init
	call s3mloadpatterns
	jp nz,memorystreamfree ;sets zf=0
	call s3mloadsamples
	jp nz,memorystreamfree ;sets zf=0
;init player state
	ld hl,s3mplayer
	ld de,s3mplayer+1
	ld bc,S3MPLAYER-1
	ld (hl),0
	ldir
;init channels
	ld ix,s3minfo.chpanning
	ld iy,s3mplayer.channels
	ld a,(s3minfo.chnum)
	ld b,a
	ld c,0
.initchloop
	ld (iy+S3MCHANNEL.index),c
	ld (iy+S3MCHANNEL.tunefactorshiftoverride),0xff
;channels start on instrument 1 at volume 0
	ld a,1
	call s3mloadinstrument
	ld (iy+S3MCHANNEL.volume),0
	ld a,(ix)
	call s3msetpanning
	ld de,S3MCHANNEL
	add iy,de
	inc ix
	inc c
	djnz .initchloop
;init player state
	ld a,(s3mheader.initialtempo)
	call s3msetbpm
	ld a,(s3mheader.globalvol)
	call s3msetglobalvolume
	ld a,0x21 ;ld hl,nn
	ld (s3mplay.updatevolumes),a
	xor a
	call s3msetnextstep
	ld hl,(s3mplayer.patterntableindex)
	ld (s3mplayer.jumporder),hl
	ld a,(s3mheader.initialspeed)
	ld (s3mplayer.speed),a
	ld a,1
	ld (s3mplayer.speedstep),a
	xor a
	ld (s3mheader.byte1a),a
	ret

s3mloadpatterns
;out: zf=1 if ok, zf=0 if the order list has no pattern before its first 255
	ld a,(s3mheader.ordernum)
	ld b,a
	or a
	jr z,.nopattern
	ld hl,s3mpatterntable
.findpattern
	ld a,(hl)
	inc hl
	cp 254
	jr c,.foundpattern
	jr nz,.nopattern
	djnz .findpattern
.nopattern
	or 1
	ret
.foundpattern
	call getpanningfunc
	ld (.getpanning),hl
;parapointers
	ld a,(s3mheader.ordernum)
	ld e,a
	ld d,0
	ld hl,s3mpatterntable
	add hl,de
	ld (s3minfo.instparapointers),hl
	ld a,(s3mheader.instnum)
	ld e,a
	add hl,de
	add hl,de
	ld (s3minfo.pattparapointers),hl
;fill channel tables
	ld a,(s3mheader.pattnum)
	ld e,a
	add hl,de
	add hl,de
	ld de,s3minfo.choffset
	ld bc,s3minfo.chpanning
	ld ix,s3mheader.chsettings
	ld iy,S3MMAXCHANNELS
	xor a
	ex af,af'
.chloop	ld a,(ix)
	cp 16
	jr nc,.choff
.getpanning=$+1
	call 0
	ld (bc),a
	inc bc
	ex af,af'
	ld (de),a
	add a,S3MSTEPDATA
	ex af,af'
	inc de
	inc iyh
	ld a,iyh
	cp OPL4MAXWAVECHANNELS
	jr nc,.channelscapped
.choff	inc hl
	inc ix
	dec iyl
	jr nz,.chloop
	ld a,iyh
.channelscapped
	ld (s3minfo.chnum),a
	ld a,S3MMAXCHANNELS+1
	sub iyh
	ld b,a
	ex af,af'
	dec b
	jr z,.nofill
	ld (de),a
	inc de
	djnz $-2
.nofill	cp S3MSTEPDATA*2
	jr nc,$+4
	ld a,S3MSTEPDATA*2
	sub S3MSTEPDATA
	ld l,a
	ld h,0
	ld (s3minfo.chinitsize),hl
	xor a
	ret

getpanningfunc
;out: hl = channel panning routine (a = channel settings, hl = default panning entry; out: a = panning)
	ld a,(s3mheader.mastermult)
	rla
	ld hl,.chsetttingspanning
	jr c,$+5
	ld hl,.monopanning
	ld a,(s3mheader.panningmagic)
	cp 252
	ret nz
	ld (.undefinedpanning),hl
	ld hl,.readdefaultpanning
	ret
.chsetttingspanning
	cp 8
	ld a,0x03
	ret c
	ld a,0x0c
	ret
.monopanning
	ld a,0x08
	ret
.readdefaultpanning
	bit 5,(hl)
.undefinedpanning=$+1
	jp z,0
	ld a,(hl)
	and 15
	ret

s3mfilestreamseekfast
;dehl = offset
	ld (.fileoffsetlo),hl
	ld (.fileoffsethi),de
	ld hl,(filestreamcurrentaddr)
	res 6,h
	res 7,h
	ld de,(filereadoffset+0)
	add hl,de
	ld bc,(filereadoffset+2)
	jr nc,$+3
	inc bc
	ex de,hl
.fileoffsetlo=$+1
	ld hl,0
	sub hl,de
	ex de,hl
.fileoffsethi=$+1
	ld hl,0
	sbc hl,bc
	ld a,h
	or l
	or d
	ld b,e
	ld hl,(.fileoffsetlo)
	ld de,(.fileoffsethi)
	jp nz,s3mfilestreamseek
	inc b
	dec b
	ret z
	ld hl,(filestreamcurrentaddr)
.loop	bit 6,h
	call nz,s3mloadfiledata
	inc hl
	djnz .loop
	ld (filestreamcurrentaddr),hl
	ret

s3mfilestreamseek
;dehl = offset
	push ix
	push iy
	ld a,(filehandle)
	ld b,a
	OS_SEEKHANDLE
	ld hl,0xffff
	ld (filestreamcurrentaddr),hl
	pop iy
	pop ix
	ret

s3mloadfiledata
	push af,bc,de
	exx
	ex af,af'
	push af,bc,de,hl,ix,iy
	ld a,(filehandle)
	ld b,a
	OS_TELLHANDLE
	ld (filereadoffset+0),hl
	ld (filereadoffset+2),de
	ld de,0x8000
	ld hl,0x4000
	call readstream_file
	pop iy,ix,hl,de,bc,af
	exx
	ex af,af'
	pop de,bc,af
	ld hl,0x8000
	ret

filestreamcurrentaddr ds 2
filereadoffset ds 4

s3mloadsamples
;output: zf=1 if samples are loaded, zf=0 otherwise
	ld (.savedsp),sp
;file version 2 has unsigned samples, version 1 signed ones
	ld a,(s3mheader.fileversion)
	cp 2
	ld a,0x80
	jr z,$+3
	xor a
	ld (.signconversion8),a
	ld (.signconversion8last),a
	ld (.signconversion16),a
	ld (.signconversion16last),a
.filename=$+1
	ld de,0
	call openstream_file
	or a
	ret nz
	ld a,(s3mheader.instnum)
	call setprogressdelta
	ld hl,0
	ld (filestreamcurrentaddr),hl
	dec hl
	ld (filereadoffset+0),hl
	ld (filereadoffset+2),hl
	ld a,(modfilebufferpage)
	SETPG8000
;read samples data from file
	ld hl,S3MSAMPLEDATASTART%65536
	ld a,S3MSAMPLEDATASTART/65536
	ld (.sampleaddresslo),hl
	ld (.sampleaddresshi),a
	ld hl,(s3minfo.instparapointers)
	ld iy,s3mwaveheaderbuffer
	ld a,(s3mheader.instnum)
	ld b,a
	ld c,0
.mainloop
	push bc
;convert instrument parapointer to memory address
	ld e,(hl)
	inc hl
	ld d,(hl)
	dec hl
	ex de,hl
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,hl
	ld bc,S3MHEADERADDR
	add hl,bc
	ex de,hl
	ld ix,de
;replace parapointer with pointer
	ld (hl),e
	inc hl
	ld (hl),d
	inc hl
	push hl
	ld a,(ix+S3MINSTRUMENT.volume)
	clamp_volume_in_a
	ld (ix+S3MINSTRUMENT.volume),a
;start filling wavetable entry
	bit 0,(ix+S3MINSTRUMENT.flags)
	jr z,.noloop
	ld de,(ix+S3MINSTRUMENT.loopend)
	ld bc,(ix+S3MINSTRUMENT.loopstart)
	ld hl,de
	dec de
	sub hl,bc
	jr nz,.hasloop
.noloop
	ld bc,(ix+S3MINSTRUMENT.length)
	ld de,bc
	dec bc
.hasloop
	ld hl,0xffff
	sub hl,de
	ld (iy+ 3),b ;loop hi
	ld (iy+ 4),c ;loop lo
	ld (iy+ 5),h ;end hi
	ld (iy+ 6),l ;end lo
	ld (iy+ 7),0x00 ;LFO, VIB
	ld (iy+ 8),0xd0 ;AR, D1R: AR 13 fades a note in over 0.8 ms against clicks (15 = instant)
	ld (iy+ 9),0xff ;DL, D2R
	ld (iy+10),0xff ;rate correction off (the attack time stays the same in every octave), RR
	ld (iy+11),0x00 ;AM
.sampleaddresslo=$+1
	ld hl,0
.sampleaddresshi=$+1
	ld d,0
	ld a,(ix+S3MINSTRUMENT.flags)
	rrca
	rrca
	rrca
	and 0x80
	or d
	ld (iy+0),a ;8/16 bits data, addr hi
	ld (iy+1),h ;addr mi
	ld (iy+2),l ;addr lo
;only type 1 has a sample (AdLib instruments are empty)
	ld a,(ix+S3MINSTRUMENT.type)
	dec a
	jr nz,.nosample
	ld bc,(ix+S3MINSTRUMENT.length)
	ld a,b
	or c
	jr nz,.uploadsample
.nosample
	ld (ix+S3MINSTRUMENT.tunefactorshift),S3MNOSAMPLE
	xor a
	jp .nextsample
.uploadsample
	push de
	push hl
	ld a,c
	dec bc
	inc b
	ld c,b
	ld b,a
	push bc
	call opl4setmemoryaddress
	ld de,0x1102
	call opl4writewave
;seek to samples data
	ld d,0
	ld e,(ix+S3MINSTRUMENT.paraptr+0)
	ld l,(ix+S3MINSTRUMENT.paraptr+1)
	ld h,(ix+S3MINSTRUMENT.paraptr+2)
	add hl,hl : rl de
	add hl,hl : rl de
	add hl,hl : rl de
	add hl,hl : rl de
	call s3mfilestreamseekfast
	pop bc
	ld hl,(filestreamcurrentaddr)
;start uploading
	opl4_wait
	ld a,6
	out (MOON_WREG),a
	bit 2,(ix+S3MINSTRUMENT.flags)
	jr nz,.uploadloop16bits
.uploadloop8bits
	bit 6,h
	call nz,s3mloadfiledata
	ld d,(hl)
	inc hl
	opl4_wait
	ld a,d
.signconversion8=$+1
	add a,0x80
	out (MOON_WDAT),a
	djnz .uploadloop8bits
	dec c
	jr nz,.uploadloop8bits
;duplicate the last data sample
	opl4_wait
	ld a,d
.signconversion8last=$+1
	add a,0x80
	out (MOON_WDAT),a
	jr .doneupload
.uploadloop16bits
	bit 6,h
	call nz,s3mloadfiledata
	ld e,(hl)
	inc hl
	bit 6,h
	call nz,s3mloadfiledata
	ld d,(hl)
	inc hl
	opl4_wait
	ld a,d
.signconversion16=$+1
	add a,0x80
	out (MOON_WDAT),a
	opl4_wait
	ld a,e
	out (MOON_WDAT),a
	djnz .uploadloop16bits
	dec c
	jr nz,.uploadloop16bits
	opl4_wait
	ld a,d
.signconversion16last=$+1
	add a,0x80
	out (MOON_WDAT),a
	opl4_wait
	ld a,e
	out (MOON_WDAT),a
.doneupload
	ld de,0x1002
	call opl4writewave
	ld (filestreamcurrentaddr),hl
	pop hl
	pop de
;set next write address
	ld bc,(ix+S3MINSTRUMENT.length)
	xor a
	bit 2,(ix+S3MINSTRUMENT.flags)
	jr z,.alreadyinbytes
	sla bc
	rla
.alreadyinbytes
	add hl,bc
	adc a,d
	ld bc,2 ; add +2 to account for duping the last data sample
	add hl,bc
	adc a,b
	ld (.sampleaddresslo),hl
	ld (.sampleaddresshi),a
;process c2spd
	ld hl,(ix+S3MINSTRUMENT.c2spd)
	push ix
	push iy
	call s3mgettunefactor
	pop iy
	pop ix
	ld (ix+S3MINSTRUMENT.tunefactorcoeff),hl
	ld (ix+S3MINSTRUMENT.tunefactorshift),a
;draw progress
	push ix
	push iy
	call drawsampleloadingprogress
	jp nz,.cancelloading
	pop iy
	pop ix
	ld a,1
.nextsample
	ld bc,MOONWAVEHEADERSIZE
	add iy,bc
	pop hl
	pop bc
	add a,c
	ld c,a
	exx
	call updateprogress
	exx
	dec b
	jp nz,.mainloop
	ld a,c
	ld (s3minfo.instnum),a
	ld hl,(.sampleaddresslo)
	ld a,(.sampleaddresshi)
	ld bc,(1023-S3MSAMPLEDATASTART)&0xffff
	add hl,bc
	adc a,((1023-S3MSAMPLEDATASTART)>>16)&0xff
	ld l,h
	srl a : rr l
	srl a : rr l
	ld h,a
	ld (s3minfo.samplesizesinkb),hl
;switch back to memory steam
	call closestream_file
	ld a,(memorystreamcurrentpage)
	SETPG8000
;write headers
	ld ix,s3mwaveheaderbuffer
	ld hl,MOONSOUNDROMSIZE%65536
	ld d,MOONSOUNDROMSIZE/65536
	ld bc,S3MWAVEHEADERBUFFERSIZE
	call opl4writememory
	xor a
	jp initprogress
.cancelloading
.savedsp=$+1
	ld sp,0
	call closestream_file
	or 1
	ret

s3munload
	call opl4mute
	jp memorystreamfree

s3mplay
	call s3mwaittimer
	ld iy,s3mplayer.channels
	ld a,(s3minfo.chnum)
	ld bc,S3MCHANNEL
	call modwritevoices
;call (0xcd) on the tick after Vxx
.updatevolumes
	ld hl,s3mupdatevolumes
	ld a,(s3mplayer.speedstep)
	dec a
	jp nz,.tn
;row tick, also on pattern delay repeats: tick and arpeggio phase restart
	ld hl,0
	ld (s3mplayer.arpeggio),hl
	ld a,(s3mplayer.patterndelay)
	or a
	jr z,.nopatterndelay
	dec a
	ld (s3mplayer.patterndelay),a
	jr .setspeedstep
.nopatterndelay
	call s3mjump
	call s3mreadstepdata
	ld hl,(s3mplayer.patterntableindex)
	ld (s3mplayer.jumporder),hl
	xor a
	ld (s3mhandlecommandT0.patternbreak),a
	ld ix,s3mplayer.stepdatabuffer
	ld iy,s3mplayer.channels
	ld a,(s3minfo.chnum)
.t0loop	push af
	ld d,(ix+S3MSTEPDATA.effectcommand)
	ld e,(ix+S3MSTEPDATA.extendedcommand)
	ld hl,0x130d
	sub hl,de
	jr z,.notedelay
.startstep
	call s3msetinstrument
	call s3mnewnote
	ld a,(ix+S3MSTEPDATA.volume)
	cp 255
	jr z,.novolumecmd
	clamp_volume_in_a
	ld (iy+S3MCHANNEL.volume),a
.novolumecmd
;the row starts at period and volume; H/K/U keep the vibrato pitch, R/I the volume unless an instrument or volume is given
	ld a,(iy+S3MCHANNEL.pitchbent)
	or a
	call nz,s3mresetpitch
	ld a,(ix+S3MSTEPDATA.effectcommand)
	cp 18
	jr z,.keepvolume
	cp 9
	jr z,.keepvolume
.resetvolume
	ld a,(iy+S3MCHANNEL.volume)
	call s3msetvolume
.effects
	call s3mhandlecommandT0
	ld de,S3MSTEPDATA
	add ix,de
	ld e,S3MCHANNEL
	add iy,de
	pop af
	dec a
	jp nz,.t0loop
;after the row: Axx sets the speed of its own row
.setspeedstep
	ld a,(s3mplayer.speed)
	ld (s3mplayer.speedstep),a
	ret
.keepvolume
	ld a,(ix+S3MSTEPDATA.instrument)
	or a
	jr nz,.resetvolume
	ld a,(ix+S3MSTEPDATA.volume)
	inc a
	jr nz,.resetvolume
	jr .effects
;SDx leaves instrument, note and volume column for tick x, SD0 plays them now
.notedelay
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	jr z,.startstep
	jr .novolumecmd
.tn	ld (s3mplayer.speedstep),a
	ld hl,s3mplayer.tick
	inc (hl)
	ld a,(s3mplayer.arpeggio)
	inc a
	cp 3
	jr c,$+3
	xor a
	ld (s3mplayer.arpeggio),a
	ld ix,s3mplayer.stepdatabuffer
	ld iy,s3mplayer.channels
	ld a,(s3minfo.chnum)
	ld b,a
.tnloop	push bc
	call s3mhandlecommandTN
	ld de,S3MSTEPDATA
	add ix,de
	ld e,S3MCHANNEL
	add iy,de
	pop bc
	djnz .tnloop
	ret

s3msetinstrument
;ix = step data
;iy = channel data
	ld a,(ix+S3MSTEPDATA.instrument)
	or a
	ret z
s3mloadinstrument
;iy = channel data
;a = instrument number
	ld (iy+S3MCHANNEL.instrument),a
	dec a
	ld hl,(s3minfo.instparapointers)
	ld e,a
	ld d,0
	add hl,de
	add hl,de
	ld e,(hl)
	inc hl
	ld d,(hl)
	push ix
	ld ix,de
	ld a,(ix+S3MINSTRUMENT.tunefactorshift)
	cp S3MNOSAMPLE
	jr z,.nosample
	ld (iy+S3MCHANNEL.tunefactorshift),a
	ld de,(ix+S3MINSTRUMENT.tunefactorcoeff)
	ld (iy+S3MCHANNEL.tunefactorcoeff),de
.setvolume
	ld a,(ix+S3MINSTRUMENT.volume)
	ld (iy+S3MCHANNEL.volume),a
	pop ix
	ret
;without a sample the volume still loads, notes keep the old one playing (s3mnewnote ignores instrument 0)
.nosample
	ld (iy+S3MCHANNEL.instrument),0
	jr .setvolume

s3mresetpitch
;ix = step data
;iy = channel data
	ld a,(ix+S3MSTEPDATA.effectcommand)
	cp 8
	ret z
	cp 11
	ret z
	cp 21
	ret z
	xor a
	ld (iy+S3MCHANNEL.pitchbent),a
	ld hl,(iy+S3MCHANNEL.period)
	jp s3msetfrequency

s3mhandlecommandT0
;ix = step data
;iy = channel data
	ld a,(ix+S3MSTEPDATA.effectcommand)
	cp 25
	ret nc
	ld b,a
	add a,a
	add a,b
	ld (.effectcommandtable),a
.effectcommandtable=$+1
	jr $
	ret : ds 2          ;  0 -
	jp .doeffectA       ;  1 [Set Speed]
	jp .doeffectB       ;  2 [Pattern Jump]
	jp .doeffectC       ;  3 [Pattern Break]
	jp s3mvolumeslideT0 ;  4 [Volume Slide/Fine Volume Slide up/down]
	jp .doeffectE       ;  5 [Porta Down/Fine Porta Down/Xtra Fine Porta]
	jp .doeffectF       ;  6 [Porta Up/Fine Porta Up/Extra Fine Porta Down]
	jp .doeffectG       ;  7 [Porta to note]
	jp .doeffectH       ;  8 [Vibrato]
	jp .doeffectI       ;  9 [Tremor]
	jp .doeffectJ       ; 10 [Arpeggio]
	jp s3mvolumeslideT0 ; 11 [Vibrato+Volume Slide]
	jp s3mvolumeslideT0 ; 12 [Porta+Volume Slide]
	ret : ds 2          ; 13 -
	ret : ds 2          ; 14 -
	ret : ds 2          ; 15 [Sample Offset]
	ret : ds 2          ; 16 -
	jp .doeffectQ       ; 17 [Retrig + Volume Slide]
	jp .doeffectR       ; 18 [Tremolo]
	jp .doeffectS       ; 19 [Extended Command]
	jp .doeffectT       ; 20 [Set Tempo]
	jp .doeffectU       ; 21 [Fine Vibrato]
	jp .doeffectV       ; 22 [Global Volume]
	ret : ds 2          ; 23 -
;;;;;;;;;;;;;;;;;;;;;;;;;;;;; 24 [Panning]
;00-80 left to right, above 80 mirrored ("from behind")
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	jp p,$+4
	cpl
	rrca
	rrca
	rrca
	and 15
	jp s3msetpanning
;channels before this one keep the old global volume until the next tick
.doeffectV
	ld a,(ix+S3MSTEPDATA.effectdata)
	call s3msetglobalvolume
	ld a,0xcd ;call
	ld (s3mplay.updatevolumes),a
	ld a,(iy+S3MCHANNEL.volume)
	jp s3msetvolume
.doeffectR
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	ret z
	ld (iy+S3MCHANNEL.tremolocommand),a
	ret
.doeffectI
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	ret z
	ld (iy+S3MCHANNEL.tremorcommand),a
	ret
.doeffectQ
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	jr z,$+5
	ld (iy+S3MCHANNEL.retrigcommand),a
	jp s3mretrig
.doeffectG
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	ret z
	ld (iy+S3MCHANNEL.tpspeed),a
	ret
.doeffectJ
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	ret z
	ld (iy+S3MCHANNEL.arpeggiointerval),a
	ret
.doeffectE
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	jr z,$+5
	ld (iy+S3MCHANNEL.portaspeed),a
	ld a,(iy+S3MCHANNEL.portaspeed)
	cp 0xe0
	ret c
	ld b,a
	and 15
	ld e,a
	ld d,0
	bit 4,b
	jp z,s3mportadown.slide
	ex de,hl
	add hl,hl
	add hl,hl
	ex de,hl
	jp s3mportadown.slide
.doeffectF
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	jr z,$+5
	ld (iy+S3MCHANNEL.portaspeed),a
	ld a,(iy+S3MCHANNEL.portaspeed)
	cp 0xe0
	ret c
	ld b,a
	and 15
	ld e,a
	ld d,0
	bit 4,b
	jp z,s3mportaup.slide
	ex de,hl
	add hl,hl
	add hl,hl
	ex de,hl
	jp s3mportaup.slide
;nonzero data sets the depth, and the speed if it isn't 0
.doeffectH
.doeffectU
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	ret z
	cp 0x10
	jr nc,.setvibrato
	ld b,a
	ld a,(iy+S3MCHANNEL.vibratocommand)
	and 0xf0
	or b
.setvibrato
	ld (iy+S3MCHANNEL.vibratocommand),a
	ret
.doeffectA
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	ret z
	ld (s3mplayer.speed),a
	ret
;B, C and SBx change jumporder/jumpstep, the position of the row before the next one (s3mjump)
.doeffectB
	ld a,(ix+S3MSTEPDATA.effectdata)
	dec a
	ld l,a
	ld h,S3MPATTERNSTEPCOUNT-1
	ld (s3mplayer.jumporder),hl
	ret
.doeffectC
.patternbreak=$+1
	ld a,0
	or a
	ret nz
	inc a
	ld (.patternbreak),a
	ld hl,s3mplayer.jumporder
	inc (hl)
	ld a,(ix+S3MSTEPDATA.effectdata)
	ld b,a
	and 0xf0
	xor b
	ld c,a
	xor b
	rrca
	rrca
	rrca
	rrca
	add a,a
	ld b,a
	add a,a
	add a,a
	add a,b
	add a,c
	dec a
	ld (s3mplayer.jumpstep),a
	ret
.doeffectT
	ld a,(ix+S3MSTEPDATA.effectdata)
	cp 0x21
	ret c
	jp s3msetbpm
.doeffectS
	ld a,(ix+S3MSTEPDATA.extendedcommand)
	ld b,a
	add a,a
	add a,b
	ld (.exteffcommandtable),a
.exteffcommandtable=$+1
	jr $
	ret : ds 2    ;  0 [Set Filter on/off]
	ret : ds 2    ;  1 [Set Glissando on/off]
	jp .doexteff2 ;  2 [Set FineTune]
	jp .doexteff3 ;  3 [Set Vibrato Waveform]
	jp .doexteff4 ;  4 [Set Tremolo Waveform]
	ret : ds 2    ;  5 -
	ret : ds 2    ;  6 -
	ret : ds 2    ;  7 -
	jp .doexteff8 ;  8 [Set Pan Position]
	ret : ds 2    ;  9 -
	ret : ds 2    ; 10 [Stereo Control]
	jp .doexteffB ; 11 [Pattern Loop]
	ret : ds 2    ; 12 [Cut Note]
	ret : ds 2    ; 13 [Delay Note]
	jp .doexteffE ; 14 [Pattern Delay]
	ret           ; 15 [Funk Repeat]
.doexteff8
	ld a,(ix+S3MSTEPDATA.effectdata)
	jp s3msetpanning
;S2x retunes the row's note (already started) and the channel until the next note
.doexteff2
	ld a,(ix+S3MSTEPDATA.note)
	cp 254
	ret nc
	ld a,(ix+S3MSTEPDATA.effectdata)
	ld b,a
	add a,a
	add a,b
	get_array_value b,s3mfinetunefactors
	inc hl
	ld c,(hl)
	ld (iy+S3MCHANNEL.tunefactorcoeffoverride),bc
	inc hl
	ld a,(hl)
	ld (iy+S3MCHANNEL.tunefactorshiftoverride),a
	ld a,(ix+S3MSTEPDATA.note)
	call s3mnotetoperiod
	call s3mtuneperiod
	ld (iy+S3MCHANNEL.period),hl
	jp s3msetfrequency
.doexteff3
	ld a,(iy+S3MCHANNEL.wavecontrol)
	and 0xf0
	ld b,a
	ld a,(ix+S3MSTEPDATA.effectdata)
	and 7
	or b
	ld (iy+S3MCHANNEL.wavecontrol),a
	ret
.doexteff4
	ld a,(iy+S3MCHANNEL.wavecontrol)
	and 0x0f
	ld b,a
	ld a,(ix+S3MSTEPDATA.effectdata)
	and 7
	rlca
	rlca
	rlca
	rlca
	or b
	ld (iy+S3MCHANNEL.wavecontrol),a
	ret
.doexteffE
	ld a,(ix+S3MSTEPDATA.effectdata)
	ld (s3mplayer.patterndelay),a
	ret
.doexteffB
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	jr nz,.patternloop
	ld a,(s3mplayer.jumpstep)
	ld (s3mplayer.patternloopstep),a
	ret
.patternloop
	ld hl,s3mplayer.patternloopcount
	ld b,(hl)
	dec b
	jp m,.startpatternloop
	ld (hl),b
	ret z
	jr .looppattern
.startpatternloop
	ld (hl),a
.looppattern
	ld a,(s3mplayer.patternloopstep)
	dec a
	ld (s3mplayer.jumpstep),a
	ret

s3mhandlecommandTN
;ix = step data
;iy = channel data
	ld a,(ix+S3MSTEPDATA.effectcommand)
	cp 23
	ret nc
	ld b,a
	add a,a
	add a,b
	ld (.effectcommandtable),a
.effectcommandtable=$+1
	jr $
	ret : ds 2       ;  0 -
	ret : ds 2       ;  1 [Set Speed]
	ret : ds 2       ;  2 [Pattern Jump]
	ret : ds 2       ;  3 [Pattern Break]
	jp s3mvolumeslideTN ; 4 [Volume Slide/Fine Volume Slide up/down]
	jp s3mportadown  ;  5 [Porta Down/Fine Porta Down/Xtra Fine Porta]
	jp s3mportaup    ;  6 [Porta Up/Fine Porta Up/Extra Fine Porta Down]
	jp s3mtoneporta  ;  7 [Porta to note]
	jp s3mvibrato    ;  8 [Vibrato]
	jp s3mtremor     ;  9 [Tremor]
	jp .doeffectJ    ; 10 [Arpeggio]
	jp .doeffectK    ; 11 [Vibrato+Volume Slide]
	jp .doeffectL    ; 12 [Porta+Volume Slide]
	ret : ds 2       ; 13 -
	ret : ds 2       ; 14 -
	ret : ds 2       ; 15 [Sample Offset]
	ret : ds 2       ; 16 -
	jp s3mretrig     ; 17 [Retrig + Volume Slide]
	jp s3mtremolo    ; 18 [Tremolo]
	jp .doeffectS    ; 19 [Extended Command]
	ret : ds 2       ; 20 [Set Tempo]
	jp s3mfvibrato   ; 21 [Fine Vibrato]
;;;;;;;;;;;;;;;;;;;;;;;;;; 22 [Global Volume]
	ret
.doeffectK
	call s3mvibrato
	jp s3mvolumeslideTN
.doeffectL
	call s3mtoneporta
	jp s3mvolumeslideTN
.doeffectJ
	ld (iy+S3MCHANNEL.pitchbent),a ;a = table offset, nonzero
	ld a,(iy+S3MCHANNEL.arpeggiointerval)
	ld hl,(s3mplayer.arpeggio)
	dec l
	jr z,.datahi
	inc l
	jr nz,.datalo
	ld hl,(iy+S3MCHANNEL.period)
	jp s3msetfrequency
.datahi	rrca
	rrca
	rrca
	rrca
.datalo	and 15
	add a,(iy+S3MCHANNEL.note)
	cp 96
	jr c,$+4
	ld a,95
	call s3mnotetoperiod
	call s3mtuneperiod
	jp s3msetfrequency
.doeffectS
	ld a,(ix+S3MSTEPDATA.extendedcommand)
	ld b,a
	add a,a
	add a,b
	ld (.exteffcommandtable),a
.exteffcommandtable=$+1
	jr $
	ret : ds 2    ;  0 [Set Filter on/off]
	ret : ds 2    ;  1 [Set Glissando on/off]
	ret : ds 2    ;  2 [Set FineTune]
	ret : ds 2    ;  3 [Set Vibrato Waveform]
	ret : ds 2    ;  4 [Set Tremolo Waveform]
	ret : ds 2    ;  5 -
	ret : ds 2    ;  6 -
	ret : ds 2    ;  7 -
	ret : ds 2    ;  8 [Set Pan Position]
	ret : ds 2    ;  9 -
	ret : ds 2    ; 10 [Stereo Control]
	ret : ds 2    ; 11 [Pattern Loop]
	jp .doexteffC ; 12 [Cut Note]
	jp .doexteffD ; 13 [Delay Note]
	ret : ds 2    ; 14 [Pattern Delay]
	ret           ; 15 [Funk Repeat]
;SCx and SDx act on tick x of the row
.doexteffC
	ld a,(s3mplayer.tick)
	cp (ix+S3MSTEPDATA.effectdata)
	ret nz
	xor a
	ld (iy+S3MCHANNEL.volume),a
	jp s3msetvolume
.doexteffD
	ld a,(s3mplayer.tick)
	cp (ix+S3MSTEPDATA.effectdata)
	ret nz
	call s3msetinstrument
	call s3mnewnote
	ld a,(ix+S3MSTEPDATA.volume)
	cp 255
	jr z,.delayedvolume
	clamp_volume_in_a
	ld (iy+S3MCHANNEL.volume),a
	jp s3msetvolume
.delayedvolume
	ld a,(iy+S3MCHANNEL.volume)
	jp s3msetvolume

s3mnewnote
;ix = step data
;iy = channel data
	ld a,(ix+S3MSTEPDATA.note)
	cp 254
	jr c,.validnote
	ret nz
;^^ keys off, also with tone portamento
	ld (iy+S3MCHANNEL.voice.trigger),MODTRIGGERKEYOFF
	ld (iy+S3MCHANNEL.volume),0
	ret
.validnote
	ld b,a
	ld a,(iy+S3MCHANNEL.instrument)
	or a
	ret z
	ld (iy+S3MCHANNEL.note),b
	ld (iy+S3MCHANNEL.tunefactorshiftoverride),0xff
;the note restarts the retrig and tremor counts, and the vibrato and tremolo phases unless S3x/S4x bit 2 keeps them
	ld a,(iy+S3MCHANNEL.wavecontrol)
	and 0x44
	jr nz,.keepphases
	ld (iy+S3MCHANNEL.vibratotableposition),a
	ld (iy+S3MCHANNEL.tremolotableposition),a
.resetcounts
	ld (iy+S3MCHANNEL.retrigcount),a
	ld (iy+S3MCHANNEL.tremorcount),a
	ld a,(ix+S3MSTEPDATA.effectcommand)
	cp 0x07
	jr z,.toneporta
	cp 0x0C
	jr z,.toneporta
.startnote
	ld (iy+S3MCHANNEL.voice.trigger),MODTRIGGERNOTE
	set VISUALIZEREVENTBIT,(iy+S3MCHANNEL.voice.visualizerlevel)
	set VISUALIZERNOTEBIT,(iy+S3MCHANNEL.voice.visualizerlevel)
	ld a,b
	call s3mnotetoperiod
	call s3mtuneperiod
	ld (iy+S3MCHANNEL.period),hl
	call s3msetfrequency
	xor a
	ld (iy+S3MCHANNEL.targetperiod),a
	ld (iy+S3MCHANNEL.targetperiod+1),a
	ld (iy+S3MCHANNEL.pitchbent),a
	ld a,(iy+S3MCHANNEL.instrument)
	cp (iy+S3MCHANNEL.oldinstrument)
	ret z
	ld (iy+S3MCHANNEL.oldinstrument),a
	jp s3msetsamplenumber
;tone portamento on a stopped voice starts the note
.toneporta
	bit 7,(iy+S3MCHANNEL.voice.pankeyon)
	jr z,.startnote
	ld a,b
	call s3mnotetoperiod
	call s3mtuneperiod
	ld (iy+S3MCHANNEL.targetperiod),hl
	ret
.keepphases
	ld c,a
	xor a
	bit 2,c
	jr nz,$+5
	ld (iy+S3MCHANNEL.vibratotableposition),a
	bit 6,c
	jr nz,.resetcounts
	ld (iy+S3MCHANNEL.tremolotableposition),a
	jr .resetcounts

s3mskipmarkers
;intput: a = pattern table index
;output: a = pattern table index pointing at non-marker
	ld hl,s3mheader.ordernum
	ld b,(hl)
	ld e,a
	ld d,0
	ld hl,s3mpatterntable
	add hl,de
.loop	cp b
	jr nc,.restart
	ld c,a
	ld a,(hl)
	cp 254
	ld a,c
	ret c
	jr nz,.restart ;255 restarts the song
	inc hl
	inc a
	jr .loop
.restart
	xor a
	ld hl,s3mpatterntable
	jr .loop

s3mgetpatternpos
;a = pattern table index
;out: dehl = file stream position
	ld e,a
	ld d,0
	ld hl,s3mpatterntable
	add hl,de
	ld e,(hl)
	ld hl,(s3minfo.pattparapointers)
	add hl,de
	add hl,de
;parapointer, 0 = empty pattern
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	or h
	ld (s3mreadstepdata.patternpresent),a
	xor a
	add hl,hl : rla
	add hl,hl : rla
	add hl,hl : rla
	add hl,hl : rla
	ld e,a
;skip the first two bytes containing pattern data size
	inc l
	inc l
	ret

memorystreamnextpagewrap
;wraps read address rather than resetting to 0x8000
	push hl
	call memorystreamnextpage
	pop hl
	res 6,h
	set 7,h
	ret

s3mjump
;out: memory stream at the row after jumporder/jumpstep, if the last row's effects changed them
	ld hl,(s3mplayer.jumporder)
	ld de,(s3mplayer.patterntableindex)
	sub hl,de
	ret z
	add hl,de
	inc h
	ld a,h
	cp S3MPATTERNSTEPCOUNT
	jr c,.setorder
	inc l
	xor a
.setorder
	ld (s3mplayer.jumpstep),a
	ld a,l
	call s3mskipmarkers
	ld (s3mplayer.patterntableindex),a
	ld a,(s3mplayer.jumpstep)
	jp s3msetnextstep

s3msetnextstep
;a = step index
;output: memory stream at patterntableindex/patternstepindex
	dec a ;save decremented patternstepindex to cancel out its increment in T0
	ld (s3mplayer.patternstepindex),a
	ld a,(s3mplayer.patterntableindex)
	call s3mgetpatternpos
	call memorystreamseek
	ld a,(s3mreadstepdata.patternpresent)
	or a
	ret z
	ld a,(s3mplayer.patternstepindex)
	inc a
	ret z
	ld b,a
	ld d,0 ;memorystreamseek leaves d != 0
	ld hl,(memorystreamcurrentaddr)
.steploop
	ld a,(hl)
	or a
	jr z,.nextstep
.loop	and 0xe0
	ld e,d
	add a,a
	rl e
	add a,a
	rl e
	rlca
	adc a,e
	inc a
	ld e,a
	add hl,de
	bit 6,h
	call nz,memorystreamnextpagewrap
	ld a,(hl)
	or a
	jp nz,.loop
.nextstep
	inc hl
	djnz .steploop
	ld (memorystreamcurrentaddr),hl
	ret

s3mreadstepdata
;input: memory stream
;output: filled stepdatabuffer, memory stream at next pattern step
	ld a,(s3mplayer.patternstepindex)
	inc a
	cp S3MPATTERNSTEPCOUNT
	jr c,.nextpatternstep
	ld a,(s3mplayer.patterntableindex)
	inc a
	call s3mskipmarkers
	ld (s3mplayer.patterntableindex),a
	call s3mgetpatternpos
	call memorystreamseek
	xor a
.nextpatternstep
	ld (s3mplayer.patternstepindex),a
;set defaults
	ld ix,s3mplayer.stepdatabuffer
	ld (ix+S3MSTEPDATA.note),0xff
	ld (ix+S3MSTEPDATA.volume),0xff
	ld (ix+S3MSTEPDATA.instrument),0
	ld (ix+S3MSTEPDATA.effectcommand),0xff
	ld hl,s3mplayer.stepdatabuffer
	ld de,s3mplayer.stepdatabuffer+S3MSTEPDATA
	ld bc,(s3minfo.chinitsize)
	ldir
;read data
.patternpresent=$+1
	ld a,0
	or a
	ret z
	ld hl,(memorystreamcurrentaddr)
	memory_stream_read_byte a
	or a
	jr z,.skiploop
.loop	ld b,a
	and 0x1f
	ex de,hl
	get_array_value l,s3minfo.choffset
	ex de,hl
	ld d,0
	ld ix,s3mplayer.stepdatabuffer
	add ix,de
	bit 5,b
	jr z,.skipnoteinstrument
	memory_stream_read_byte a
	cp 254
	jr nc,.specialnote
	ld c,a
	rrca
	rrca
	and 0x3c
	neg
	add a,c
.specialnote
	ld (ix+S3MSTEPDATA.note),a
	memory_stream_read_byte a
	ld (ix+S3MSTEPDATA.instrument),a
.skipnoteinstrument
	bit 6,b
	jr z,.skipvolume
	memory_stream_read_byte a
	ld (ix+S3MSTEPDATA.volume),a
.skipvolume
	bit 7,b
	jr z,.skipeffect
	memory_stream_read_byte a
	memory_stream_read_byte c
	ld (ix+S3MSTEPDATA.effectcommand),a
	cp 19
	ld a,c
	jr nz,.notextended
	srl c
	srl c
	srl c
	srl c
	ld (ix+S3MSTEPDATA.extendedcommand),c
	and 15
.notextended
	ld (ix+S3MSTEPDATA.effectdata),a
.skipeffect
	memory_stream_read_byte a
	or a
	jr nz,.loop
.skiploop
	ld (memorystreamcurrentaddr),hl
	ret

s3mnotetoperiod
;a = note
;out: hl = period
	add a,a
	get_array_value a,st3periods
	inc hl
	ld h,(hl)
	ld l,a
	ret

s3mtuneperiod
;iy = channel data
;hl = period
;out: hl = period
	ld bc,(iy+S3MCHANNEL.tunefactorcoeffoverride)
	ld a,(iy+S3MCHANNEL.tunefactorshiftoverride)
	or a
	jp p,.hasoverride
	ld bc,(iy+S3MCHANNEL.tunefactorcoeff)
	ld a,(iy+S3MCHANNEL.tunefactorshift)
	or a
.hasoverride
	push af
	ex de,hl
	call uintmul16
	pop af
	jr z,.noshift
	ld b,a
.shiftloop
	add hl,hl
	rl de
	djnz .shiftloop
.noshift
	ld hl,-S3MMINPERIOD
	add hl,de
	ex de,hl
	ret c
	ld hl,S3MMINPERIOD
	ret

s3mgettunefactor
;hl = c2spd
;output: hl = factor, a = shift
;poor man's floating point: period*8363/c2spd = (period*factor)>>(16-shift)
	ld de,0
	exx
	ld de,8363
	ld hl,0
	call uintdiv32
	ld a,d
	or e
	ret z
	ex de,hl
	push hl
	ld b,16
	add hl,hl
	dec b
	jr nc,$-2
	ld a,h
	or l
	jr z,$+3
	inc b
	inc b
	pop hl
	ex de,hl
	ld a,b
.shiftloop
	srl de
	rr hl
	djnz .shiftloop
	ret

s3msetbpm equ modsetbpm
s3mwaittimer equ modwaittimer

s3msetfrequency
;iy = channel data
;hl = period
	ld a,(modperiodlookuppage)
	SETPGC000
	ld a,h
	sub 0x10
	jp c,.firsthalf
;periods from 36864 play the table's last entry
	jp p,$+7
	ld a,0x7f
	ld l,0xff
;(hl-4096)/8+4096
	srl a : rr l
	srl a : rr l
	srl a : rr l
	add a,0x10
	ld h,a
.firsthalf
	add hl,hl
;two-bytes lookup
	ld de,S3MHEADERADDR-2
	add hl,de
	ld d,(hl)
	inc hl
	ld l,(hl)
	ld a,(memorystreampages)
	SETPGC000
	ld (iy+S3MCHANNEL.voice.frequency),d
	ld (iy+S3MCHANNEL.voice.frequency+1),l
	ret

s3mportaup
;iy = channel data
	ld a,(iy+S3MCHANNEL.portaspeed)
	cp 0xe0
	ret nc
	rlca
	rlca
	ld d,a
	and 0xfc
	ld e,a
	xor d
	ld d,a
.slide	ld hl,(iy+S3MCHANNEL.period)
	sub hl,de
	jr c,.voiceoff
	jr z,.voiceoff
	ex de,hl
	ld hl,-S3MMINPERIOD
	add hl,de
	ex de,hl
	jr c,$+5
.clamp	ld hl,S3MMINPERIOD
	ld (iy+S3MCHANNEL.period),hl
	jp s3msetfrequency
;below period 1 the voice stops
.voiceoff
	ld a,(iy+S3MCHANNEL.voice.trigger)
	or a
	jr nz,.keyoff
	bit 7,(iy+S3MCHANNEL.voice.pankeyon)
	jr z,.clamp
.keyoff	ld (iy+S3MCHANNEL.voice.trigger),MODTRIGGERKEYOFF
	jr .clamp

s3mportadown
;iy = channel data
	ld a,(iy+S3MCHANNEL.portaspeed)
	cp 0xe0
	ret nc
	rlca
	rlca
	ld d,a
	and 0xfc
	ld e,a
	xor d
	ld d,a
.slide	ld hl,(iy+S3MCHANNEL.period)
	add hl,de
	ex de,hl
	ld hl,-(S3MMAXPERIOD+1)
	add hl,de
	ex de,hl
	jr nc,$+5
	ld hl,S3MMAXPERIOD
	ld (iy+S3MCHANNEL.period),hl
	jp s3msetfrequency

s3mtoneporta
;iy = channel data
	ld bc,(iy+S3MCHANNEL.targetperiod)
	ld a,b
	or c
	ret z
	ld e,(iy+S3MCHANNEL.tpspeed)
	ld d,0
	sla de
	sla de
	ld hl,(iy+S3MCHANNEL.period)
	sub hl,bc
	ret z
	jr c,.periodup
	sbc hl,de
	jr c,.reached
	jr nz,.notreached
.reached
	xor a
	ld (iy+S3MCHANNEL.targetperiod),a
	ld (iy+S3MCHANNEL.targetperiod+1),a
	ld hl,bc
	jr .finalize
.periodup
	add hl,de
	jr c,.reached
.notreached
	add hl,bc
.finalize
	ld (iy+S3MCHANNEL.period),hl
	jp s3msetfrequency

	macro s3m_vibrato is_fine
	ld (iy+S3MCHANNEL.pitchbent),a ;a = s3mhandlecommandTN table offset, nonzero
;the phase advances before the table is read
	ld a,(iy+S3MCHANNEL.vibratocommand)
	ld c,a
	rrca
	rrca
	and 0x3c
	add a,(iy+S3MCHANNEL.vibratotableposition)
	ld (iy+S3MCHANNEL.vibratotableposition),a
	ld e,a
	ld a,(iy+S3MCHANNEL.wavecontrol)
	and 3
	ld b,a
	ld a,c
	and 15
	call s3mwaveform
;period + value*depth/8 (fine: /32), a negative value rounded down
	jr nc,.periodup
	ld de,7+is_fine*24
	add hl,de
	add hl,hl
	add hl,hl
	add hl,hl
	if !is_fine
	add hl,hl
	add hl,hl
	endif
	ld e,h
	ld d,0
	ld hl,(iy+S3MCHANNEL.period)
	sub hl,de
	jr c,.minperiod
	ld a,h
	or a
	jr nz,.finalize
	ld a,l
	cp S3MMINPERIOD
	jr nc,.finalize
.minperiod
	ld hl,S3MMINPERIOD
	jr .finalize
.periodup
	add hl,hl
	add hl,hl
	add hl,hl
	if !is_fine
	add hl,hl
	add hl,hl
	endif
	ld e,h
	ld d,0
	ld hl,(iy+S3MCHANNEL.period)
	add hl,de
	jr c,.maxperiod
	ld a,h
	cp S3MMAXPERIOD/256
	jr c,.finalize
	jr nz,.maxperiod
	ld a,l
	cp S3MMAXPERIOD%256+1
	jr c,.finalize
.maxperiod
	ld hl,S3MMAXPERIOD
.finalize
	jp s3msetfrequency
	endm

s3mfvibrato
;iy = channel data
	s3m_vibrato 1

s3mvibrato
;iy = channel data
	s3m_vibrato 0

s3mwaveform
;e = phase, b = waveform (0 sine, 1 ramp, 2 square, 3 inverted sine), a = depth
;out: hl = |table value|*depth, cf = 1 if the table value is negative
	ld hl,0
	or a
	ret z
	ld c,a
	ld a,e
	dec b
	jr z,.ramp
	dec b
	jr z,.square
	dec b
	jr nz,.sine
	xor 0x80 ;the inverted sine is the sine half a period later
.sine	ld b,a
	rrca
	rrca
	and 0x1f
	get_array_value e,s3msinetable
	ld a,b
	jr .multiply
;the ramp is the phase/2 as a signed number
.ramp	ld b,a
	or a
	jp p,$+5
	neg
	rrca
	ld e,a
	ld a,b
	jr .multiply
.square	ld e,64
;a = phase, e = magnitude, c = depth
.multiply
	ld b,a
	ld hl,0
	ld a,c
	ld c,b
	call mul8x8
	rl c
	ret

s3msetvolume
;iy = channel data
;a = volume
;total level = modvolumetable[volume] + modvolumetable[global volume], at most 0x7f
	get_array_value a,modvolumetable
.globaltotallevel=$+1
	add a,0
	jp p,$+5
	ld a,0x7f
	sll a
	cp (iy+S3MCHANNEL.voice.totallevel)
	ret z
	ld (iy+S3MCHANNEL.voice.totallevel),a
	set VISUALIZEREVENTBIT,(iy+S3MCHANNEL.voice.visualizerlevel)
	ret

s3msetglobalvolume
;a = global volume
	clamp_volume_in_a
	get_array_value a,modvolumetable
	ld (s3msetvolume.globaltotallevel),a
	ret

s3mupdatevolumes
;out: every channel's total level at the global volume Vxx set on the last tick
	ld a,0x21 ;ld hl,nn
	ld (s3mplay.updatevolumes),a
	ld iy,s3mplayer.channels
	ld a,(s3minfo.chnum)
	ld b,a
.loop	ld a,(iy+S3MCHANNEL.volume)
	call s3msetvolume
	ld de,S3MCHANNEL
	add iy,de
	djnz .loop
	ret

s3msetsamplenumber
;iy = channel data
;a = sample number
	add a,0x7f
	ld (iy+S3MCHANNEL.voice.wave),a
	ret

s3mvolumeslideT0
;ix = step data
;iy = channel data
	ld a,(ix+S3MSTEPDATA.effectdata)
	or a
	jr z,$+5
	ld (iy+S3MCHANNEL.volumeslide),a
	ld a,(iy+S3MCHANNEL.volumeslide)
	cp 0xf0
	jr c,.checkslideup
	cp 0xff ;DFF slides up
	jr z,.checkslideup
	and 15
	ld b,a
	ld a,(iy+S3MCHANNEL.volume)
	sub b
	jr nc,$+3
	xor a
	ld (iy+S3MCHANNEL.volume),a
	jp s3msetvolume
.checkslideup
	rrca
	rrca
	rrca
	rrca
	cp 0xf0
	ret c
	and 15
	add a,(iy+S3MCHANNEL.volume)
	clamp_volume_in_a
	ld (iy+S3MCHANNEL.volume),a
	jp s3msetvolume

s3mvolumeslideTN
;iy = channel data
	ld a,(iy+S3MCHANNEL.volumeslide)
	cp 0x10
	jr nc,.checkslideup
	ld b,a
	ld a,(iy+S3MCHANNEL.volume)
	sub b
	jr nc,$+3
	xor a
	ld (iy+S3MCHANNEL.volume),a
	jp s3msetvolume
.checkslideup
	rrca
	rrca
	rrca
	rrca
	cp 0x10
	ret nc
	add a,(iy+S3MCHANNEL.volume)
	clamp_volume_in_a
	ld (iy+S3MCHANNEL.volume),a
	jp s3msetvolume

s3msetpanning
;iy = channel data
;a = panning
	get_array_value a,modpantable
	ld (iy+S3MCHANNEL.voice.pan),a
	ret

s3mtremolo
;iy = channel data
;the phase advances before the table is read
	ld a,(iy+S3MCHANNEL.tremolocommand)
	ld c,a
	rrca
	rrca
	and 0x3c
	add a,(iy+S3MCHANNEL.tremolotableposition)
	ld (iy+S3MCHANNEL.tremolotableposition),a
	ld e,a
	ld a,(iy+S3MCHANNEL.wavecontrol)
	rrca
	rrca
	rrca
	rrca
	and 3
	jr nz,$+4
	ld a,3 ;the reference's tremolo sine is the inverted one
	ld b,a
	ld a,c
	and 15
	call s3mwaveform
;volume + value*depth/16, a negative value rounded down
	jr nc,.volumeup
	ld de,15
	add hl,de
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,hl
	ld b,h
	ld a,(iy+S3MCHANNEL.volume)
	sub b
	jp nc,s3msetvolume
	xor a
	jp s3msetvolume
.volumeup
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,hl
	ld a,h
	add a,(iy+S3MCHANNEL.volume)
	clamp_volume_in_a
	jp s3msetvolume

s3msinetable
;the reference's sine at phases 0, 4, ... 124 (the second half is the same, negative)
	db  0, 6,12,19,24,30,36,41,45,49,53,56,59,61,63,64
	db 64,64,63,61,59,56,53,49,45,41,36,30,24,19,12, 6

s3mtremor
;iy = channel data
;x+1 ticks at the volume, then y+1 ticks silent
	ld a,(iy+S3MCHANNEL.tremorcount)
	ld b,a
	and 0x7f
	ld a,b
	jr nz,.count
	ld a,(iy+S3MCHANNEL.tremorcommand)
	bit 7,b
	jr nz,.turnoff
	rrca
	rrca
	rrca
	rrca
	and 15
	or 0x80
	jr .setcount
.turnoff
	and 15
	jr .setcount
.count	dec a
.setcount
	ld (iy+S3MCHANNEL.tremorcount),a
	rla
	ld a,(iy+S3MCHANNEL.volume)
	jr c,$+3
	xor a
	jp s3msetvolume

s3mretrig
;ix = step data
;iy = channel data
;the note restarts every y ticks, its volume changes by x
	ld a,(iy+S3MCHANNEL.retrigcommand)
	and 15
	cp (iy+S3MCHANNEL.retrigcount)
	jr z,.retrig
	jr c,.retrig
	inc (iy+S3MCHANNEL.retrigcount)
	ret
.retrig
	ld a,(iy+S3MCHANNEL.note)
	call s3mnewnote.validnote
	inc (iy+S3MCHANNEL.retrigcount)
	ld a,(iy+S3MCHANNEL.retrigcommand)
	rrca
	rrca
	rrca
	rrca
	and 15
	get_array_value a,s3mretrigvolumetable
	cp S3MRETRIGMULTIPLY
	jr c,.add
	cp 0x80
	jr nc,.add
;volume*factor/16
	and 0x3f
	ld e,(iy+S3MCHANNEL.volume)
	ld hl,0
	call mul8x8
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,hl
	ld a,h
	jr .setvolume
.add	add a,(iy+S3MCHANNEL.volume)
	jp p,.setvolume
	xor a
.setvolume
	clamp_volume_in_a
	ld (iy+S3MCHANNEL.volume),a
	jp s3msetvolume

s3mretrigvolumetable
;signed volume change, or S3MRETRIGMULTIPLY+factor in 16ths
	db 0,-1,-2,-4,-8,-16,S3MRETRIGMULTIPLY+11,S3MRETRIGMULTIPLY+8
	db 0,1,2,4,8,16,S3MRETRIGMULTIPLY+24,S3MRETRIGMULTIPLY+32

s3mfinetunefactors
	db 0x87,0x96,0x01 ;7895
	db 0x86,0xcd,0x01 ;7941
	db 0x86,0x0f,0x01 ;7985
	db 0x85,0x0b,0x01 ;8046
	db 0x84,0x0a,0x01 ;8107
	db 0x83,0x0a,0x01 ;8169
	db 0x82,0x09,0x01 ;8232
	db 0x81,0x48,0x01 ;8280
	db 0x80,0x00,0x01 ;8363 (No finetune)
	db 0xfe,0x7a,0x00 ;8413
	db 0xfc,0xf9,0x00 ;8463
	db 0xfb,0x04,0x00 ;8529
	db 0xf9,0x7f,0x00 ;8581
	db 0xf7,0x7a,0x00 ;8651
	db 0xf5,0x6f,0x00 ;8723
	db 0xf4,0x7b,0x00 ;8757

st3periods
	;    C     C#    D     D#    E     F     F#    G     G#    A     A#    B
	dw 27392,25856,24384,23040,21696,20480,19328,18240,17216,16256,15360,14512 ;0
	dw 13696,12928,12192,11520,10848,10240, 9664, 9120, 8608, 8128, 7680, 7256 ;1
	dw  6848, 6464, 6096, 5760, 5424, 5120, 4832, 4560, 4304, 4064, 3840, 3628 ;2
	dw  3424, 3232, 3048, 2880, 2712, 2560, 2416, 2280, 2152, 2032, 1920, 1814 ;3
	dw  1712, 1616, 1524, 1440, 1356, 1280, 1208, 1140, 1076, 1016,  960,  907 ;4
	dw   856,  808,  762,  720,  678,  640,  604,  570,  538,  508,  480,  453 ;5
	dw   428,  404,  381,  360,  339,  320,  302,  285,  269,  254,  240,  226 ;6
	dw   214,  202,  190,  180,  170,  160,  151,  143,  135,  127,  120,  113 ;7
	dw   107,  101,   95,   90,   85,   80,   75,   71,   67,   63,   60,   56 ;8
st3periodtablesize=($-st3periods)/2
