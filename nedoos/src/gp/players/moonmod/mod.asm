; Derived from RoboPlay Amiga MOD player
; Copyright 2023 RoboSoft Inc.
; https://gitlab.com/torihino/roboplay/-/blob/master/players/src/mod.c

MODSAMPLECOUNT = 31
MODOLDSAMPLECOUNT = 15 ;in files without MODHEADER.moduletype
MODWAVEHEADERBUFFERSIZE = MODSAMPLECOUNT*MOONWAVEHEADERSIZE
MODSAMPLEDATASTART = MOONRAMWAVETABLESIZE*MOONWAVEHEADERSIZE+MOONSOUNDROMSIZE
MODPATTERNSTEPCOUNT = 64
MODSTEPDATASIZE = 4
MODMAXPATTERNS = 128
MODMAXCHANNELS = 24
MODHEADERADDR = 0xc000
MODMINPERIOD = 1
MODMAXPERIOD = 6999
MODMINPROTRACKERPERIOD = 113 ;slides in 4 channel modules stop at these two
MODMAXPROTRACKERPERIOD = 856
MODSAMPLEHALVEDBIT = 4 ;MODSAMPLEINFO.finetune, set by the loader: every other byte was skipped to fit 64KB OPL4 limit
MODSAMPLEEMPTYBIT = 5 ;MODSAMPLEINFO.finetune, set by the loader

	struct MODSAMPLEINFO
samplename ds 22
samplelength ds 2
finetune ds 1 ;the loader clears the high half and puts MODSAMPLE*BIT there
volume ds 1
samplerepeatpoint ds 2
samplerepeatlength ds 2
	ends

	struct MODHEADER
songname ds 20
samples ds MODSAMPLEINFO*MODSAMPLECOUNT
songlength ds 1
dummy ds 1
patterntable ds 128
moduletype ds 4
	ends

MODMISSINGSAMPLESSIZE = (MODSAMPLECOUNT-MODOLDSAMPLECOUNT)*MODSAMPLEINFO

	struct MODSTEPDATA
samplenumber ds 1
period ds 2
effectcommand ds 1
effectdata ds 1
extendedcommand ds 1
	ends

MODTRIGGERKEYOFF = 1
MODTRIGGERNOTE = 2
MODQUIETTOTALLEVEL = 0x40*2+1 ;register 0x50 value of volume 4, quiet enough for a pan change
	assert {b modvolumetable+4}*2+1 == MODQUIETTOTALLEVEL ;modsetvolume stores the table value*2+1

	struct MODVOICE
frequency ds 2 ;values of registers 0x38 and 0x20
writtenfrequency ds 2
totallevel ds 1
visualizerlevel ds 1 ;level of the bar and its events, see barvisualizer.asm; right after totallevel for visualizergetlimit
writtentotallevel ds 1
wave ds 1 ;wave register value for the next note start, 0 = unchanged
trigger ds 1 ;MODTRIGGER* for the next modwritevoices
pan ds 1 ;modpantable value
pankeyon ds 1 ;register 0x68 as written
	ends

	struct MODCHANNEL
index ds 1
voice MODVOICE
samplenumber ds 1
oldsamplenumber ds 1 ;the sample that plays, 0 = no note yet
playingfinetune ds 1 ;its MODSAMPLEHALVEDBIT
period ds 2
volume ds 1
tempcommand ds 1 ;ticks left until retrigger, note cut or delayed note
toneportatarget ds 2 ;0 = no slide
pitchbendspeed ds 1
vibratocommand ds 1
vibratotableposition ds 1
tremolocommand ds 1
tremolotableposition ds 1
wavecontrol ds 1 ;low half for vibrato, high half for tremolo: bits 0-1 = waveform, bit 2 = notes don't restart it
patternloopstart ds 1
patternloopcount ds 1
samplefinetune ds 1 ;MODSAMPLEINFO.finetune of samplenumber, E5x changes the low half
	ends

	struct MODINFO
patternaddrs ds MODMAXPATTERNS*4
channelcount ds 1
patterncount ds 1
songlength ds 1
moduletypestr ds 2
samplesizesinkb ds 2
samplecount ds 1
	ends

MODJUMPLOOP = 1 ;continue at loopstep
MODJUMPPOSITION = 2 ;continue at nextpatternstepindex of nextpatterntableindex
	assert MODJUMPLOOP == 1 && MODJUMPPOSITION > MODJUMPLOOP ;modload and .doexteff6 set 1, modreadstepdata compares; use the names there if this changes

	struct MODPLAYER
patterntableindex ds 1
patternstepindex ds 1
nextpatterntableindex ds 1
nextpatternstepindex ds 1
loopstep ds 1
jumptype ds 1 ;MODJUMP* after the current step and its delay, 0 = go on with the next step
arpeggio ds 1
patterndelay ds 1
speed ds 1
speedstep ds 1
channels ds MODCHANNEL*MODMAXCHANNELS
stepdatabuffer ds MODSTEPDATA*MODMAXCHANNELS
	ends

modload
;de = input file name
;out: zf=1 if the file is ready for playing, zf=0 otherwise
	ld (modloadsamples.filename),de
	call memorystreamloadfile
	ret nz
	ld a,(memorystreampages)
	SETPGC000
	ld hl,MODHEADERADDR
	ld de,modheader
	ld bc,MODHEADER
	ld (modloadpatterns.patternsoffset),bc
	ldir
	call modparsetype
	jp nz,memorystreamfree ;sets zf=0
	ld (modinfo.moduletypestr),de
	ld (modinfo.channelcount),a
;E5x of FastTracker has 8 in the middle
	ld hl,fasttrackerstr
	sub hl,de
	ld a,8
	jr z,$+3
	xor a
	ld (modhandlecommandT0.finetunexor),a
	ld a,(modheader.songlength)
	ld (modinfo.songlength),a
	call opl4init
	call modloadpatterns
	jp nz,memorystreamfree ;sets zf=0
	call modloadsamples
	jp nz,memorystreamfree ;sets zf=0
;init player state
	ld hl,modplayer
	ld de,modplayer+1
	ld bc,MODPLAYER-1
	ld (hl),0
	ldir
;init channels
	ld iy,modplayer.channels
	ld bc,MODMAXCHANNELS*256
.initchloop
	ld (iy+MODCHANNEL.index),c
	ld hl,508
	ld (iy+MODCHANNEL.period),hl
	ld a,c
	and 3
	get_array_value a,moddefaultpanning
	call modsetpanning
	ld de,MODCHANNEL
	add iy,de
	inc c
	djnz .initchloop
;init globals
	ld a,125
	call modsetbpm
	ld a,6
	ld (modplayer.speed),a
	ld a,1
	ld (modplayer.speedstep),a
	ld (modplayer.jumptype),a ;MODJUMPLOOP to step 0 of position 0
	xor a
	ret

modparsetype
;output: zf=1 if successful, a = channel count, de = module type string
	ld hl,modtypetable
	ld b,modtypecount
.loop   ld a,(modheader.moduletype+0)
	xor (hl)
	inc hl
	ld c,a
	ld a,(modheader.moduletype+1)
	xor (hl)
	inc hl
	or c
	ld c,a
	ld a,(modheader.moduletype+2)
	xor (hl)
	inc hl
	or c
	ld c,a
	ld a,(modheader.moduletype+3)
	xor (hl)
	inc hl
	or c
	ld a,(hl)
	inc hl
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
	ret z
	djnz .loop
;files with 15 samples have a pattern cell there, it starts with a byte below 16
	ld a,(modheader.moduletype)
	cp 16
	jr nc,.unsupported
	ld hl,MODHEADER.moduletype-MODMISSINGSAMPLESSIZE
	ld (modloadpatterns.patternsoffset),hl
;clear the missing samples and copy what is after them
	ld hl,modheader.songlength-MODMISSINGSAMPLESSIZE
	ld de,modheader.songlength-MODMISSINGSAMPLESSIZE+1
	ld bc,MODMISSINGSAMPLESSIZE-1
	ld (hl),0
	ldir
	ld hl,MODHEADERADDR+MODHEADER.songlength-MODMISSINGSAMPLESSIZE
	ld bc,MODHEADER.moduletype-MODHEADER.songlength
	ldir
;repeat points are in bytes, make them words
	ld ix,modheader.samples
	ld de,MODSAMPLEINFO
	ld b,MODOLDSAMPLECOUNT
.repeatpointloop
	srl (ix+MODSAMPLEINFO.samplerepeatpoint+0)
	rr (ix+MODSAMPLEINFO.samplerepeatpoint+1)
	add ix,de
	djnz .repeatpointloop
	ld de,soundtrackerstr
	ld a,4
	cp a ;sets zf=1
	ret
.unsupported
	ld hl,modbadsignatureerrorstr
	ld (ERRORSTRINGADDR),hl
	or a ;sets zf=0
	ret

modbadsignatureerrorstr
	db "Unsupported module type!",0

modunload
	call opl4mute
	jp memorystreamfree

modplay
	call modwaittimer
	ld iy,modplayer.channels
	ld a,(modinfo.channelcount)
	ld bc,MODCHANNEL
	call modwritevoices
	ld a,(modperiodlookuppage)
	SETPGC000
	ld a,(modplayer.speedstep)
	dec a
	jp nz,.tn
	ld a,(modplayer.speed)
	ld (modplayer.speedstep),a
	ld a,(modplayer.patterndelay)
	or a
	jr z,.nopatterndelay
	dec a
	ld (modplayer.patterndelay),a
	ret
.nopatterndelay
	call modreadstepdata
	ld ix,modplayer.stepdatabuffer
	ld iy,modplayer.channels
	ld a,(modinfo.channelcount)
.t0loop
	push af
	call modsetsample
	call modhandlecommandT0
	ld d,(ix+MODSTEPDATA.effectcommand)
	ld e,(ix+MODSTEPDATA.extendedcommand)
	ld hl,0x0e0d
	sub hl,de
	jr z,.finalizenote ;modhandlecommandTN will start the note
	call modnewnote
	ld a,(ix+MODSTEPDATA.effectcommand)
	cp 0x0e
	jr nz,.finalizenote
	ld a,(ix+MODSTEPDATA.extendedcommand)
	dec a
	call z,modportaup
	ld a,(ix+MODSTEPDATA.extendedcommand)
	cp 2
	call z,modportadown
.finalizenote
;every step starts with the real pitch and volume, vibrato, arpeggio and tremolo of the previous one end here
	ld hl,(iy+MODCHANNEL.period)
	call modsetfrequency
	ld a,(iy+MODCHANNEL.volume)
	call modsetvolume
	ld de,MODSTEPDATA
	add ix,de
	ld e,MODCHANNEL
	add iy,de
	pop af
	dec a
	jp nz,.t0loop
	ret
.tn	ld (modplayer.speedstep),a
	ld a,(modplayer.arpeggio)
	inc a
	cp 3
	jr c,$+3
	xor a
	ld (modplayer.arpeggio),a
	ld ix,modplayer.stepdatabuffer
	ld iy,modplayer.channels
	ld a,(modinfo.channelcount)
	ld b,a
.tnloop
	push bc
	call modhandlecommandTN
	ld de,MODSTEPDATA
	add ix,de
	ld e,MODCHANNEL
	add iy,de
	pop bc
	djnz .tnloop
	ret

modloadfiledata
	push af,bc,de
	exx
	ex af,af'
	push af,bc,de,hl,ix,iy
	ld de,0x8000
	ld hl,0x4000
	call readstream_file
	pop iy,ix,hl,de,bc,af
	exx
	ex af,af'
	pop de,bc,af
	ld hl,0x8000
	ret

setupsampleloadingprogress
;count non-zero samples for accurate progress bar
	ld bc,MODSAMPLECOUNT*256
	ld de,MODSAMPLEINFO
	ld ix,modheader.samples
.samplecountloop
	ld a,(ix+MODSAMPLEINFO.samplelength)
	or (ix+MODSAMPLEINFO.samplelength+1)
	jr z,$+3
	inc c
	add ix,de
	djnz .samplecountloop
	ld a,c
	jp setprogressdelta

modloadsamples
;input: memory stream at samples data
;output: memory stream position is unchanged, zf=1 if samples are loaded, zf=0 otherwise
	ld (.savedsp),sp
.filename=$+1
	ld de,0
	call openstream_file
	or a
	ret nz
	call setupsampleloadingprogress
	call memorystreamgetpos
	ld a,(filehandle)
	ld b,a
	OS_SEEKHANDLE
	ld a,(modfilebufferpage)
	SETPG8000
	ld hl,0xffff
	ld (.filebufferaddr),hl
;read samples data from file
	ld hl,MODSAMPLEDATASTART%65536
	ld a,MODSAMPLEDATASTART/65536
	ld (.sampleaddresslo),hl
	ld (.sampleaddresshi),a
	ld ix,modheader.samples
	ld iy,modwaveheaderbuffer
	ld bc,MODSAMPLECOUNT*256
.mainloop
	push bc
	ld h,(ix+MODSAMPLEINFO.samplelength+0)
	ld l,(ix+MODSAMPLEINFO.samplelength+1)
	ld a,(ix+MODSAMPLEINFO.finetune)
	and 15
	ld e,a
	ld a,h
	or l
	jr nz,$+4
	set MODSAMPLEEMPTYBIT,e
	bit 7,h ;zf=1 if less than 64KB, stays until the lengths are ready
	jr z,$+4
	set MODSAMPLEHALVEDBIT,e
	ld (ix+MODSAMPLEINFO.finetune),e
	jr nz,$+3
	add hl,hl
	ld (.samplelength),hl
	ld h,(ix+MODSAMPLEINFO.samplerepeatpoint+0)
	ld l,(ix+MODSAMPLEINFO.samplerepeatpoint+1)
	jr nz,$+3
	add hl,hl
	ld bc,hl
	ld h,(ix+MODSAMPLEINFO.samplerepeatlength+0)
	ld l,(ix+MODSAMPLEINFO.samplerepeatlength+1)
	jr nz,$+3
	add hl,hl
	ex de,hl
;de = loop length, make it end with the sample
	ld hl,(.samplelength)
	sub hl,bc
	jr c,.noloop
	sbc hl,de ;cf=0
	jr nc,.looplengthvalid
	add hl,de
	ex de,hl
.looplengthvalid
;a loop needs 2 data samples, at the start of the sample 2 mean no loop
	ld a,e
	and 0xfe
	or d
	jr z,.noloop
	ld a,e
	and 0xfc
	or d
	or b
	or c
	jr z,.noloop
	ex de,hl
	add hl,bc
	dec hl
	ex de,hl
	jr .hasvalidloop
.noloop
	ld de,(.samplelength)
;End-address and loop-address must be at least one data sample apart.
;I'm duplicating the last sample in order to stay within initialized data bounds.
	ld bc,de
	dec bc
.hasvalidloop
	ld hl,0xffff
	sub hl,de
	ld (iy+ 3),b ;loop hi
	ld (iy+ 4),c ;loop lo
	ld (iy+ 5),h ;end hi
	ld (iy+ 6),l ;end lo
	ld (iy+ 7),0x00 ;LFO, VIB
	ld (iy+ 8),0xf0 ;AR, D1R
	ld (iy+ 9),0xff ;DL, D2R
	ld (iy+10),0x0f ;rate correction, RR
	ld (iy+11),0x00 ;AM
.sampleaddresslo=$+1
	ld hl,0
.sampleaddresshi=$+1
	ld d,0
	ld (iy+0),d ;8 bits sample, addr hi
	ld (iy+1),h ;addr mi
	ld (iy+2),l ;addr lo
.samplelength=$+1
	ld bc,0
	ld a,b
	or c
	jr z,.nextsample
;upload sample
	push bc
	push de
	push hl
	call opl4setmemoryaddress
	ld de,0x1102
	call opl4writewave
	opl4_wait
	ld a,6
	out (MOON_WREG),a
	ld a,c
	dec bc
	inc b
	ld c,b
	ld b,a
	xor a
	bit MODSAMPLEHALVEDBIT,(ix+MODSAMPLEINFO.finetune)
	jr z,$+4
	ld a,0x23 ;'inc hl' to upload every other byte
	ld (.skipbyteop),a
.filebufferaddr=$+1
	ld hl,0
.uploadloop
	bit 6,h
	call nz,modloadfiledata
	ld d,(hl)
	inc hl
.skipbyteop
	ds 1
	opl4_wait
	ld a,d
	out (MOON_WDAT),a
	djnz .uploadloop
	dec c
	jr nz,.uploadloop
	ld (.filebufferaddr),hl
;duplicate the last data sample
	opl4_wait
	ld a,d
	out (MOON_WDAT),a
	ld de,0x1002
	call opl4writewave
	pop hl
	pop de
	pop bc
;set next write address
	xor a
	scf ;add +1 to account for duping the last data sample
	adc hl,bc
	ld (.sampleaddresslo),hl
	adc a,d
	ld (.sampleaddresshi),a
;draw progress
	push ix
	push iy
	call drawsampleloadingprogress
	jp nz,.cancelloading
	pop iy
	pop ix
	ld a,1
.nextsample
	ld bc,MODSAMPLEINFO
	add ix,bc
	ld c,MOONWAVEHEADERSIZE
	add iy,bc
	pop bc
	add a,c
	ld c,a
	exx
	call updateprogress
	exx
	dec b
	jp nz,.mainloop
	ld a,c
	ld (modinfo.samplecount),a
	ld hl,(.sampleaddresslo)
	ld a,(.sampleaddresshi)
	ld bc,(1023-MODSAMPLEDATASTART)&0xffff
	add hl,bc
	adc a,((1023-MODSAMPLEDATASTART)>>16)&0xff
	ld l,h
	srl a : rr l
	srl a : rr l
	ld h,a
	ld (modinfo.samplesizesinkb),hl
;switch back to memory steam
	call closestream_file
	ld a,(memorystreamcurrentpage)
	SETPG8000
;write headers
	ld ix,modwaveheaderbuffer
	ld hl,MOONSOUNDROMSIZE%65536
	ld d,MOONSOUNDROMSIZE/65536
	ld bc,MODWAVEHEADERBUFFERSIZE
	call opl4writememory
	xor a
	jp initprogress
.cancelloading
.savedsp=$+1
	ld sp,0
	call closestream_file
	or 1
	ret

modloadpatterns
;output: pattern offsets, memory stream is positioned past patterns data
;output: zf=1 if okay, zf=0 if memory stream out of bounds
	ld hl,modheader.patterntable
	ld b,128
	xor a
.maxpatternloop
	cp (hl)
	jr nc,$+3
	ld a,(hl)
	inc hl
	djnz .maxpatternloop
	inc a
	ld (modinfo.patterncount),a
	ld de,MODSTEPDATASIZE*MODPATTERNSTEPCOUNT
	ld hl,0
	ld a,(modinfo.channelcount)
	ld b,a
.patsizeloop
	add hl,de
	djnz .patsizeloop
	ld bc,hl
	ld de,0
.patternsoffset=$+1
	ld hl,0
	ld ix,modinfo.patternaddrs
	ld a,(modinfo.patterncount)
.patdataloop
	ld (ix+0),l
	ld (ix+1),h
	ld (ix+2),e
	ld (ix+3),d
	add hl,bc
	jr nc,$+3
	inc de
	inc ix
	inc ix
	inc ix
	inc ix
	dec a
	jr nz,.patdataloop
;check for out-of-bounds access
	ld a,e
	ld b,h
	sla b
	rla
	sla b
	rla
	cp MEMORYSTREAMMAXPAGES
	ccf
	sbc a,a
	ret nz
	call memorystreamseek
	xor a
	ret

modgetpatternpos
;a = pattern index
;out: dehl = file stream position
	ld e,a
	ld d,0
	ld hl,modheader.patterntable
	add hl,de
	ld e,(hl)
	ld hl,modinfo.patternaddrs
	add hl,de
	add hl,de
	add hl,de
	add hl,de
	ld c,(hl)
	inc hl
	ld b,(hl)
	inc hl
	ld e,(hl)
	inc hl
	ld d,(hl)
	ld hl,bc
	ret

modseekstep
;a = step index
;output: memory stream at this step of patterntableindex
	push af
	ld a,(modplayer.patterntableindex)
	call modgetpatternpos
	pop af
	ld b,0
	add a,a
	rl b
	add a,a
	rl b
	ld c,a
	ld a,(modinfo.channelcount)
.loop	add hl,bc
	jr nc,$+3
	inc de
	dec a
	jr nz,.loop
	jp memorystreamseek

modreadstepdata
;input: memory stream
;output: filled stepdatabuffer, memory stream at next pattern step
	ld a,(modplayer.jumptype)
	cp MODJUMPLOOP
	ld a,(modplayer.loopstep)
	jr z,.seek
	jr nc,.nextposition
	ld a,(modplayer.patternstepindex)
	inc a
	cp MODPATTERNSTEPCOUNT
	jr c,.nextpatternstep
.nextposition
	ld a,(modplayer.nextpatterntableindex)
	ld hl,modheader.songlength
	cp (hl)
	jr c,$+3
	xor a
	ld (modplayer.patterntableindex),a
	ld a,(modplayer.nextpatternstepindex)
.seek
	push af
	call modseekstep
	pop af
.nextpatternstep
	ld (modplayer.patternstepindex),a
;the new step has no jump yet
	ld a,(modplayer.patterntableindex)
	inc a
	ld (modplayer.nextpatterntableindex),a
	xor a
	ld (modplayer.nextpatternstepindex),a
	ld (modplayer.jumptype),a
;read step data
	ld ix,modplayer.stepdatabuffer
	ld hl,(memorystreamcurrentaddr)
	ld a,(modinfo.channelcount)
	ld b,a
.loop	memory_stream_read_byte c
	memory_stream_read_byte d
	memory_stream_read_byte e
	ld a,c
	and 15
	ld (ix+MODSTEPDATA.period+0),d
	ld (ix+MODSTEPDATA.period+1),a
	ld a,e
	rrca
	rrca
	rrca
	rrca
	xor c
	and 15
	xor c
	ld (ix+MODSTEPDATA.samplenumber),a
	memory_stream_read_byte c
	ld a,e
	and 15
	ld (ix+MODSTEPDATA.effectcommand),a
	cp 14
	ld a,c
	jr nz,.notextended
	srl c
	srl c
	srl c
	srl c
	ld (ix+MODSTEPDATA.extendedcommand),c
	and 15
.notextended
	ld (ix+MODSTEPDATA.effectdata),a
	ld de,MODSTEPDATA
	add ix,de
	djnz .loop
	ld (memorystreamcurrentaddr),hl
	ret

modhandlecommandT0
;ix = step data
;iy = channel data
	ld a,(ix+MODSTEPDATA.effectcommand)
	ld b,a
	add a,a
	add a,b
	ld (.effectcommandtable),a
.effectcommandtable=$+1
	jr $
	jp .doeffect0 ; 0 [Arpeggio]
	ret : ds 2    ; 1 [Porta Up]
	ret : ds 2    ; 2 [Porta Down]
	ret : ds 2    ; 3 [Porta To Note]
	jp .doeffect4 ; 4 [Vibrato]
	ret : ds 2    ; 5 [Porta + Volume Slide]
	ret : ds 2    ; 6 [Vibrato + Volume Slide]
	jp .doeffect7 ; 7 [Tremolo]
	jp .doeffect8 ; 8 [Pan]
	ret : ds 2    ; 9 [Sample Offset]
	ret : ds 2    ; A [Volume Slide]
	jp .doeffectB ; B [Jump To Pattern]
	jp .doeffectC ; C [Set Volume]
	jp .doeffectD ; D [Pattern Break]
	jp .doeffectE ; E [Effect]
	;;;;;;;;;;;;;;; F [Set Speed]
	ld a,(ix+MODSTEPDATA.effectdata)
	cp 32
	jp nc,modsetbpm
	ld (modplayer.speed),a
	ld (modplayer.speedstep),a
	ret
.doeffect0
	xor a
	ld (modplayer.arpeggio),a
	ret
.doeffect4
	ld b,(ix+MODSTEPDATA.effectdata)
	ld c,(iy+MODCHANNEL.vibratocommand)
	ld a,b
	and 0xf0
	jr z,.skipvibratohi
	xor c
	and 0xf0
	xor c
	ld c,a
.skipvibratohi
	ld a,b
	and 15
	jr z,.skipvibratolo
	xor c
	and 15
	xor c
	ld c,a
.skipvibratolo
	ld (iy+MODCHANNEL.vibratocommand),c
	ret
.doeffect7
	ld b,(ix+MODSTEPDATA.effectdata)
	ld c,(iy+MODCHANNEL.tremolocommand)
	ld a,b
	and 0xf0
	jr z,.skiptremolohi
	xor c
	and 0xf0
	xor c
	ld c,a
.skiptremolohi
	ld a,b
	and 15
	jr z,.skiptremololo
	xor c
	and 15
	xor c
	ld c,a
.skiptremololo
	ld (iy+MODCHANNEL.tremolocommand),c
	ret
.doeffect8
	ld a,(ix+MODSTEPDATA.effectdata)
	rrca
	rrca
	rrca
	rrca
	and 15
	jp modsetpanning
.doeffectB
	ld a,(ix+MODSTEPDATA.effectdata)
	ld (modplayer.nextpatterntableindex),a
	xor a
	jr .setnextposition
.doeffectC
	ld a,(ix+MODSTEPDATA.effectdata)
	clamp_volume_in_a
	ld (iy+MODCHANNEL.volume),a
	jp modsetvolume
.doeffectD
	ld a,(ix+MODSTEPDATA.effectdata)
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
	cp MODPATTERNSTEPCOUNT
	jr c,$+3
	xor a
.setnextposition
	ld (modplayer.nextpatternstepindex),a
	ld a,MODJUMPPOSITION
	ld (modplayer.jumptype),a
	ret
.doeffectE
	ld a,(ix+MODSTEPDATA.extendedcommand)
	ld b,a
	add a,a
	add a,b
	ld (.exteffcommandtable),a
.exteffcommandtable=$+1
	jr $
	ret : ds 2    ; 0 [Set Filter]
	ret : ds 2    ; 1 [Fine Portamento Up]
	ret : ds 2    ; 2 [Fine Portamento Down]
	ret : ds 2    ; 3 [Glissando Control]
	jp .doexteff4 ; 4 [Set Vibrato Waveform]
	jp .doexteff5 ; 5 [Set Finetune]
	jp .doexteff6 ; 6 [Pattern Loop]
	jp .doexteff7 ; 7 [Set Tremolo WaveForm]
	jp .doexteff8 ; 8 [16 position panning]
	jp .doexteff9 ; 9 [Retrig Note]
	jp .doexteffA ; A [Fine Volume Slide Up]
	jp .doexteffB ; B [Fine Volume Slide Down]
	jp .doexteffC ; C [Cut Note]
	jp .doexteffD ; D [Delay Note]
	jp .doexteffE ; E [Pattern Delay]
	ret           ; F
.doexteff4
	ld a,(iy+MODCHANNEL.wavecontrol)
	and 0xf0
	or (ix+MODSTEPDATA.effectdata)
	ld (iy+MODCHANNEL.wavecontrol),a
	ret
.doexteff5
	ld a,(ix+MODSTEPDATA.effectdata)
.finetunexor=$+1
	xor 0
	ld b,a
	ld a,(iy+MODCHANNEL.samplefinetune)
	and 0xf0
	or b
	ld (iy+MODCHANNEL.samplefinetune),a
	ret
.doexteff6
	ld a,(ix+MODSTEPDATA.effectdata)
	or a
	jr nz,.checkloopcount
	ld a,(modplayer.patternstepindex)
	ld (iy+MODCHANNEL.patternloopstart),a
	ret
.checkloopcount
	ld b,(iy+MODCHANNEL.patternloopcount)
	inc b
	cp b
	jr nc,.setloopcount
	ld (iy+MODCHANNEL.patternloopcount),0
	ret
.setloopcount
	ld (iy+MODCHANNEL.patternloopcount),b
	ld a,(iy+MODCHANNEL.patternloopstart)
	ld (modplayer.loopstep),a
	ld a,(modplayer.jumptype)
	or a
	ret nz ;Bxx and Dxx are stronger
	inc a ;MODJUMPLOOP
	ld (modplayer.jumptype),a
	ret
.doexteff7
	ld a,(ix+MODSTEPDATA.effectdata)
	rrca
	rrca
	rrca
	rrca
	ld b,a
	ld a,(iy+MODCHANNEL.wavecontrol)
	and 15
	or b
	ld (iy+MODCHANNEL.wavecontrol),a
	ret
.doexteff8
	ld a,(ix+MODSTEPDATA.effectdata)
	jp modsetpanning
.doexteff9
	ld a,(ix+MODSTEPDATA.effectdata)
	ld (iy+MODCHANNEL.tempcommand),a
	or a
	ret z
	ld a,(ix+MODSTEPDATA.period)
	or (ix+MODSTEPDATA.period+1)
	ret nz ;modnewnote starts it
	jp modretriggernote
.doexteffA
	ld a,(iy+MODCHANNEL.volume)
	add a,(ix+MODSTEPDATA.effectdata)
	clamp_volume_in_a
	ld (iy+MODCHANNEL.volume),a
	jp modsetvolume
.doexteffB
	ld a,(iy+MODCHANNEL.volume)
	sub (ix+MODSTEPDATA.effectdata)
	jr nc,$+3
	xor a
	ld (iy+MODCHANNEL.volume),a
	jp modsetvolume
.doexteffC
	ld a,(ix+MODSTEPDATA.effectdata)
	ld (iy+MODCHANNEL.tempcommand),a
	or a
	ret nz
	ld (iy+MODCHANNEL.volume),a
	jp modsetvolume
.doexteffD
	ld a,(ix+MODSTEPDATA.effectdata)
	ld (iy+MODCHANNEL.tempcommand),a
	or a
	ret nz
	ld (ix+MODSTEPDATA.extendedcommand),a ;ED0 is no delay
	ret
.doexteffE
	ld a,(ix+MODSTEPDATA.effectdata)
	ld (modplayer.patterndelay),a
	ret

modhandlecommandTN
; ix = step data
; iy = channel data
	ld a,(ix+MODSTEPDATA.effectcommand)
	ld b,a
	add a,a
	add a,b
	ld (.effectcommandtable),a
.effectcommandtable=$+1
	jr $
	jp .doeffect0   ; 0 [Arpeggio]
	jp modportaup   ; 1 [Porta Up]
	jp modportadown ; 2 [Porta Down]
	jp modtoneporta ; 3 [Porta To Note]
	jp modvibrato   ; 4 [Vibrato]
	jp .doeffect5   ; 5 [Porta + Volume Slide]
	jp .doeffect6   ; 6 [Vibrato + Volume Slide]
	jp modtremolo   ; 7 [Tremolo]
	ret : ds 2      ; 8 [Pan]
	ret : ds 2      ; 9 [Sample Offset]
	jp modvolumeslide ; A [Volume Slide]
	ret : ds 2      ; B [Jump To Pattern]
	ret : ds 2      ; C [Set Volume]
	ret : ds 2      ; D [Pattern Break]
	jp .doeffectE   ; E [Effect]
	ret             ; F [Set Speed]
.doeffect0
	ld a,(ix+MODSTEPDATA.effectdata)
	or a
	ret z
	ld hl,(modplayer.arpeggio)
	dec l
	jr z,.datahi
	inc l
	jr nz,.datalo
	ld hl,(iy+MODCHANNEL.period)
	jp modsetfrequency
.datahi	rrca
	rrca
	rrca
	rrca
.datalo	and 15
	push af
;find the note of the current pitch without its finetune, the period may come from a slide
	ld a,(iy+MODCHANNEL.samplefinetune)
	neg
	and 15
	cp 8 ;-8 has no opposite, 7 is close enough
	jr nz,$+3
	dec a
	ld hl,(iy+MODCHANNEL.period)
	call modfinetuneperiod
	call modfindnotenumber
	pop bc
	add a,b
	cp ft2periodstablesize
	jr c,$+4
	ld a,ft2periodstablesize-1
	ld e,a
	ld d,0
	ld hl,ft2periods
	add hl,de
	add hl,de
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	call modtuneperiod
	jp modsetfrequency
.doeffect5
	call modtoneporta
	jp modvolumeslide
.doeffect6
	call modvibrato
	jp modvolumeslide
.doeffectE
	ld a,(ix+MODSTEPDATA.extendedcommand)
	ld b,a
	add a,a
	add a,b
	ld (.exteffcommandtable),a
.exteffcommandtable=$+1
	jr $
	ret : ds 2    ; 0 [Set Filter]
	ret : ds 2    ; 1 [Fine Portamento Up]
	ret : ds 2    ; 2 [Fine Portamento Down]
	ret : ds 2    ; 3 [Glissando Control]
	ret : ds 2    ; 4 [Set Vibrato Waveform]
	ret : ds 2    ; 5 [Set Finetune]
	ret : ds 2    ; 6 [Pattern Loop]
	ret : ds 2    ; 7 [Set Tremolo WaveForm]
	ret : ds 2    ; 8 [16 position panning]
	jp .doexteff9 ; 9 [Retrig Note]
	ret : ds 2    ; A [Fine Volume Slide Up]
	ret : ds 2    ; B [Fine Volume Slide Down]
	jp .doexteffC ; C [Cut Note]
	jp .doexteffD ; D [Delay Note]
	ret : ds 2    ; E [Pattern Delay]
	ret           ; F
.doexteff9
	ld a,(iy+MODCHANNEL.tempcommand)
	or a
	ret z
	dec a
	ld (iy+MODCHANNEL.tempcommand),a
	ret nz
	ld a,(ix+MODSTEPDATA.effectdata)
	ld (iy+MODCHANNEL.tempcommand),a
	jp modretriggernote
.doexteffC
	ld a,(iy+MODCHANNEL.tempcommand)
	or a
	ret z
	dec a
	ld (iy+MODCHANNEL.tempcommand),a
	ret nz
	ld (iy+MODCHANNEL.volume),a
	jp modsetvolume
.doexteffD
	ld a,(iy+MODCHANNEL.tempcommand)
	or a
	ret z
	dec a
	ld (iy+MODCHANNEL.tempcommand),a
	ret nz
	call modnewnote
	ld hl,(iy+MODCHANNEL.period)
	jp modsetfrequency

modsetsample
;ix = step data
;iy = channel data
	ld a,(ix+MODSTEPDATA.samplenumber)
	or a
	ret z
	cp MODSAMPLECOUNT+1
	ret nc
	ld (iy+MODCHANNEL.samplenumber),a
	dec a
	add a,a
	ld e,a
	ld d,0
	add a,a
	add a,a
	ld l,a
	ld h,d
	add hl,hl
	add hl,hl
	sbc hl,de ;samplenumber*MODSAMPLEINFO
	ld de,modheader.samples+MODSAMPLEINFO.volume
	add hl,de
	ld a,(hl)
	ld (iy+MODCHANNEL.volume),a
	ld de,MODSAMPLEINFO.finetune-MODSAMPLEINFO.volume
	add hl,de
	ld a,(hl)
	ld (iy+MODCHANNEL.samplefinetune),a
	ret

modnewnote
;ix = step data
;iy = channel data
;the caller has to call modsetfrequency
	ld a,(iy+MODCHANNEL.samplenumber)
	or a
	ret z
	ld a,(ix+MODSTEPDATA.effectcommand)
	cp 0x03
	jr z,.effect3
	cp 0x05
	jr z,.effect5
	ld hl,(ix+MODSTEPDATA.period)
	ld a,h
	or l
	ret z
	call modtuneperiod
	ld (iy+MODCHANNEL.period),hl
	ld a,(iy+MODCHANNEL.wavecontrol)
	bit 2,a
	jr nz,$+6
	ld (iy+MODCHANNEL.vibratotableposition),0
	bit 6,a
	jr nz,$+6
	ld (iy+MODCHANNEL.tremolotableposition),0
	jp modtriggernote
.effect3
	ld a,(ix+MODSTEPDATA.effectdata)
	or a
	jr z,.effect5
	ld (iy+MODCHANNEL.pitchbendspeed),a
.effect5
	ld hl,(ix+MODSTEPDATA.period)
	ld a,h
	or l
	ret z
	call modtuneperiod
	ld (iy+MODCHANNEL.toneportatarget),hl
	ret

modretriggernote
;iy = channel data
	ld a,(iy+MODCHANNEL.oldsamplenumber)
	or a
	ret z ;no note yet
modtriggernote
;iy = channel data
;starts samplenumber, the caller has to call modsetfrequency if that isn't the sample that plays
	bit MODSAMPLEEMPTYBIT,(iy+MODCHANNEL.samplefinetune)
	jr z,.hasdata
	ld (iy+MODCHANNEL.voice.trigger),MODTRIGGERKEYOFF
	ret
.hasdata
	ld (iy+MODCHANNEL.voice.trigger),MODTRIGGERNOTE
	set VISUALIZEREVENTBIT,(iy+MODCHANNEL.voice.visualizerlevel)
	set VISUALIZERNOTEBIT,(iy+MODCHANNEL.voice.visualizerlevel)
	ld a,(iy+MODCHANNEL.samplenumber)
	cp (iy+MODCHANNEL.oldsamplenumber)
	ret z
	ld (iy+MODCHANNEL.oldsamplenumber),a
	ld b,(iy+MODCHANNEL.samplefinetune)
	ld (iy+MODCHANNEL.playingfinetune),b
	jp modsetsamplenumber

modtuneperiod
;iy = channel data
;hl = period
;out: hl = period
	ld a,(iy+MODCHANNEL.samplefinetune)
modfinetuneperiod
;a = finetune in the low half
;hl = period
;out: hl = period
	and 15
	ret z
	ex de,hl
	add a,a
	get_array_value c,modfinetunefactors-2
	inc hl
	ld b,(hl)
	sla de
	call uintmul16
	bit 7,h
	jr z,$+3
	inc de
	ex de,hl
	ret

modportaup
;ix = step data
;iy = channel data
	ld hl,(iy+MODCHANNEL.period)
	ld bc,MODMINPERIOD
	ld a,(modinfo.channelcount)
	cp 4
	jr nz,.haslimit
	ld de,MODMINPROTRACKERPERIOD
	call .isbelow
	jr c,.haslimit ;the note is outside ProTracker's range already
	ld bc,de
.haslimit
	ld e,(ix+MODSTEPDATA.effectdata)
	ld d,0
	sub hl,de
	jr c,.clamp
	ld de,bc
	call .isbelow
	jr nc,$+4
.clamp	ld hl,bc
	ld (iy+MODCHANNEL.period),hl
	jp modsetfrequency
.isbelow
;out: cf=1 if hl < de
	sub hl,de
	add hl,de
	ret

modportadown
;ix = step data
;iy = channel data
	ld hl,(iy+MODCHANNEL.period)
	ld bc,MODMAXPERIOD
	ld a,(modinfo.channelcount)
	cp 4
	jr nz,.haslimit
	ld de,MODMAXPROTRACKERPERIOD+1
	sub hl,de
	add hl,de
	jr nc,.haslimit ;the note is outside ProTracker's range already
	ld bc,MODMAXPROTRACKERPERIOD
.haslimit
	ld e,(ix+MODSTEPDATA.effectdata)
	ld d,0
	add hl,de
	sbc hl,bc ;cf=0
	add hl,bc
	jr c,$+4
	ld hl,bc
	ld (iy+MODCHANNEL.period),hl
	jp modsetfrequency

modtoneporta
;iy = channel data
	ld bc,(iy+MODCHANNEL.toneportatarget)
	ld a,b
	or c
	ret z
	ld hl,(iy+MODCHANNEL.period)
	ld e,(iy+MODCHANNEL.pitchbendspeed)
	ld d,0
	sub hl,bc
	add hl,bc
	jr c,.periodup ;period < target
	sbc hl,de ;cf=0
	jr c,.reached
	sbc hl,bc ;cf=0
	add hl,bc
	jr c,.reached
	jr z,.reached ;add keeps zf
	jr .finalize
.periodup
	add hl,de
	sbc hl,bc ;cf=0
	add hl,bc
	jr c,.finalize
.reached
	ld hl,bc
	ld (iy+MODCHANNEL.toneportatarget),0
	ld (iy+MODCHANNEL.toneportatarget+1),0
.finalize
	ld (iy+MODCHANNEL.period),hl
	jp modsetfrequency

modgetwaveform
;a = table position, bit 7 = second half of the wave
;b = 0 sine, 1 ramp, 2 and 3 square, other bits are ignored
;out: e = distance from the middle, 0..255
	ld e,0xff
	bit 1,b
	ret nz
	bit 0,b
	jr z,.sine
	add a,a
	ld e,a
	sbc a,a
	xor e ;up from 0, in the second half back from 255
	ld e,a
	ret
.sine	rrca
	rrca
	and 0x1f
	get_array_value e,modvibratotable
	ret

modvibrato
;iy = channel data
	ld a,(iy+MODCHANNEL.vibratotableposition)
	ld b,(iy+MODCHANNEL.wavecontrol)
	call modgetwaveform
	ld hl,0
	ld a,(iy+MODCHANNEL.vibratocommand)
	and 15
	call nz,mul8x8
	sla l
	rl h
	ld e,h
	ld d,0
	ld hl,(iy+MODCHANNEL.period)
	bit 7,(iy+MODCHANNEL.vibratotableposition)
	jr z,.periodup
	sub hl,de
	jr .finalize
.periodup
	add hl,de
.finalize
	call modsetfrequency
	ld a,(iy+MODCHANNEL.vibratocommand)
	rrca
	rrca
	and 0x3c
	add a,(iy+MODCHANNEL.vibratotableposition)
	ld (iy+MODCHANNEL.vibratotableposition),a
	ret

modtremolo
;iy = channel data
	ld a,(iy+MODCHANNEL.wavecontrol)
	rrca
	rrca
	rrca
	rrca
	ld b,a
	ld a,(iy+MODCHANNEL.tremolotableposition)
	call modgetwaveform
	ld hl,0
	ld a,(iy+MODCHANNEL.tremolocommand)
	and 15
	call nz,mul8x8
	ld a,h
	sla l
	rla
	sla l
	rla
	bit 7,(iy+MODCHANNEL.tremolotableposition)
	jr z,.volumeup
	ld b,a
	ld a,(iy+MODCHANNEL.volume)
	sub b
	jr nc,.finalize
	xor a
	jr .finalize
.volumeup
	add a,(iy+MODCHANNEL.volume)
	clamp_volume_in_a
.finalize
	call modsetvolume
	ld a,(iy+MODCHANNEL.tremolocommand)
	rrca
	rrca
	and 0x3c
	add a,(iy+MODCHANNEL.tremolotableposition)
	ld (iy+MODCHANNEL.tremolotableposition),a
	ret

modvolumeslide
;ix = step data
;iy = channel data
	ld a,(ix+MODSTEPDATA.effectdata)
	cp 0x10
	jr nc,.volumeup
	ld b,a
	ld a,(iy+MODCHANNEL.volume)
	sub b
	jr nc,.finalize
	xor a
	jr .finalize
.volumeup
	rrca
	rrca
	rrca
	rrca
	and 15
	add a,(iy+MODCHANNEL.volume)
	clamp_volume_in_a
.finalize
	ld (iy+MODCHANNEL.volume),a
	jp modsetvolume

modsetsamplenumber
;iy = channel data
;a = sample number
	add a,0x7f
	ld (iy+MODCHANNEL.voice.wave),a
	ret

modsetfrequency
;iy = channel data
;hl = period
;the period lookup page has to be at 0xc000
	bit MODSAMPLEHALVEDBIT,(iy+MODCHANNEL.playingfinetune)
	jr z,$+3
	add hl,hl
	ld a,h
	cp 0x04
	jp c,.firsthalf
;((hl*4-4096)/8+4096)*2 = hl+7168
	add a,0x1c
	ld h,a
	res 0,l
	jr .sampletable
.firsthalf
	add hl,hl
	add hl,hl
	add hl,hl
.sampletable
	ld de,0xc000-2
	add hl,de
	ld d,(hl)
	inc hl
	ld l,(hl)
	ld (iy+MODCHANNEL.voice.frequency),d
	ld (iy+MODCHANNEL.voice.frequency+1),l
	ret

modsetvolume
;iy = channel data
;a = volume
	get_array_value a,modvolumetable
	sll a
	cp (iy+MODCHANNEL.voice.totallevel)
	ret z
	ld (iy+MODCHANNEL.voice.totallevel),a
	set VISUALIZEREVENTBIT,(iy+MODCHANNEL.voice.visualizerlevel)
	ret

modsetpanning
;iy = channel data
;a = panning
	get_array_value a,modpantable
	ld (iy+MODCHANNEL.voice.pan),a
	ret

visualizergetlimit
;hl = address of the channel's visualizerlevel
;out: c = level for its volume, 4 less for every 3 dB, that is 16 in the total level
;keeps b, de, hl
	dec hl
	ld a,(hl)
	inc hl
	rrca
	rrca
	and 0x3c
	sub VISUALIZERMAXLEVEL
	jr c,$+3
	xor a
	neg
	ld c,a
	ret

modwritevoices
;iy = channel data (MOD or S3M)
;a = channel count
;bc = channel data size
;write the registers that changed and start triggered notes, right after the timer: every write lands at the
;same time in the tick
.voiceloop
	push af
	ld a,(iy+MODCHANNEL.voice.trigger)
	or a
	jr nz,.trigger
	bit 7,(iy+MODCHANNEL.voice.pankeyon)
	jr z,.nextvoice
	ld hl,(iy+MODCHANNEL.voice.frequency)
	ld de,(iy+MODCHANNEL.voice.writtenfrequency)
	sbc hl,de ;cf=0 after or a
	call nz,.writefrequency
	ld a,(iy+MODCHANNEL.voice.totallevel)
	cp (iy+MODCHANNEL.voice.writtentotallevel)
	call nz,.writetotallevel
;a pan change clicks on a sounding voice, so it waits for a note start or a quiet voice
	ld a,(iy+MODCHANNEL.voice.pan)
	xor (iy+MODCHANNEL.voice.pankeyon)
	and 15
	call nz,.pendingpan
.nextvoice
	add iy,bc
	pop af
	dec a
	jr nz,.voiceloop
	ret
;silence, key off, then for a note pitch, wave if changed, volume and key on
.trigger
	ld a,0xff
	call .writetotallevel
	ld a,(iy+MODCHANNEL.voice.pan)
	ld (iy+MODCHANNEL.voice.pankeyon),a
	call .writepankeyon
	ld a,(iy+MODCHANNEL.voice.trigger)
	ld (iy+MODCHANNEL.voice.trigger),0
	dec a
	jr z,.nextvoice ;MODTRIGGERKEYOFF
	call .writefrequency
	ld a,(iy+MODCHANNEL.voice.wave)
	or a
	call nz,.writewave
	ld a,(iy+MODCHANNEL.voice.totallevel)
	call .writetotallevel
	set 7,(iy+MODCHANNEL.voice.pankeyon)
	call .writepankeyon
	jr .nextvoice
.pendingpan
	ld a,(iy+MODCHANNEL.voice.totallevel)
	cp MODQUIETTOTALLEVEL
	ret c
	ld a,(iy+MODCHANNEL.voice.pan)
	or 0x80
	ld (iy+MODCHANNEL.voice.pankeyon),a
.writepankeyon
	ld d,(iy+MODCHANNEL.voice.pankeyon)
	ld a,(iy+MODCHANNEL.index)
	add a,0x68
	ld e,a
	jp opl4writewave
.writefrequency
	ld hl,(iy+MODCHANNEL.voice.frequency)
	ld (iy+MODCHANNEL.voice.writtenfrequency),hl
	ld d,l
	ld a,(iy+MODCHANNEL.index)
	add a,0x38
	ld e,a
	call opl4writewave
	ld d,h
	ld a,e
	sub 0x18
	ld e,a
	jp opl4writewave
.writetotallevel
;a = total level
	ld (iy+MODCHANNEL.voice.writtentotallevel),a
	ld d,a
	ld a,(iy+MODCHANNEL.index)
	add a,0x50
	ld e,a
	jp opl4writewave
.writewave
;a = wave number
	ld (iy+MODCHANNEL.voice.wave),0
	ld d,a
	ld a,(iy+MODCHANNEL.index)
	add a,0x08
	ld e,a
	call opl4writewave
;wait for the header to load
	in a,(MOON_STAT)
	and 3
	jr nz,$-4
	ret

moddefaultpanning
	db 5,10,10,5

modfinetunefactors
	; 2^( -FineTune / 12 / 8 ) as 1.15 fixed point
	dw 0x7f14,0x7e2a,0x7d41,0x7c5b,0x7b76,0x7a92,0x79b0,0x879c
	dw 0x86a2,0x85aa,0x84b4,0x83c0,0x82cd,0x81dc,0x80ed

modtypetable
	db "M.K.", 4 : dw protrackerstr
	db "M!K!", 4 : dw protrackerstr
	db "FLT4", 4 : dw startrekkerstr
	db "OCTA", 8 : dw octalyzerstr
	db "2CHN", 2 : dw fasttrackerstr
	db "4CHN", 4 : dw fasttrackerstr
	db "6CHN", 6 : dw fasttrackerstr
	db "8CHN", 8 : dw fasttrackerstr
	db "10CH",10 : dw fasttrackerstr
	db "12CH",12 : dw fasttrackerstr
	db "14CH",14 : dw fasttrackerstr
	db "16CH",16 : dw fasttrackerstr
	db "18CH",18 : dw fasttrackerstr
	db "20CH",20 : dw fasttrackerstr
	db "22CH",22 : dw fasttrackerstr
	db "24CH",24 : dw fasttrackerstr
modtypecount = ($-modtypetable)/7

soundtrackerstr db "SoundTracker",0
protrackerstr db "ProTracker",0
startrekkerstr db "StarTrekker",0
fasttrackerstr db "FastTracker",0
octalyzerstr db "Octalyzer",0

modfindnotenumber
;hl = period
;out: a = note number
;bc = -hl - 1
	ex de,hl
	ld hl,-3
	sub hl,de
	ld bc,hl
	ld hl,ft2periods
	xor a
.loop	ld e,(hl)
	inc hl
	ld d,(hl)
	ex de,hl
	add hl,bc
	ret nc
	ex de,hl
	inc hl
	inc a
	cp ft2periodstablesize
	jr nz,.loop
	dec a
	ret

ft2periods
	;    C     C#    D     D#    E     F     F#    G     G#    A     A#    B
	dw 6848, 6464, 6096, 5760, 5424, 5120, 4832, 4560, 4304, 4064, 3840, 3624 ;0
	dw 3424, 3232, 3048, 2880, 2712, 2560, 2416, 2280, 2152, 2032, 1920, 1812 ;1
	dw 1712, 1616, 1524, 1440, 1356, 1280, 1208, 1140, 1076, 1016,  960,  906 ;2
	dw  856,  808,  762,  720,  678,  640,  604,  570,  538,  508,  480,  453 ;3
	dw  428,  404,  381,  360,  339,  320,  302,  285,  269,  254,  240,  226 ;4
	dw  214,  202,  190,  180,  170,  160,  151,  143,  135,  127,  120,  113 ;5
	dw  107,  101,   95,   90,   85,   80,   75,   71,   67,   63,   60,   56 ;6
	dw   53,   50,   47,   45,   42,   40,   37,   35,   33,   31,   30,   28 ;7
ft2periodstablesize=($-ft2periods)/2
