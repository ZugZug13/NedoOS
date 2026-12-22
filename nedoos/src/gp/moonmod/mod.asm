; Derived from RoboPlay Amiga MOD player
; Copyright 2023 RoboSoft Inc.
; https://gitlab.com/torihino/roboplay/-/blob/master/players/src/mod.c

MODSAMPLECOUNT = 31
MODWAVEHEADERBUFFERSIZE = MODSAMPLECOUNT*MOONWAVEHEADERSIZE
MODSAMPLEDATASTART = MOONRAMWAVETABLESIZE*MOONWAVEHEADERSIZE+MOONSOUNDROMSIZE
MODPATTERNSTEPCOUNT = 64
MODSTEPDATASIZE = 4
MODMAXPATTERNS = 128
MODMAXCHANNELS = 24
MODHEADERADDR = 0xc000

	struct MODSAMPLEINFO
samplename ds 22
samplelength ds 2
finetune ds 1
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
oldsamplenumber ds 1
notenumberperiod ds 2
period ds 2
volume ds 1
tempcommand ds 2
pitchbendspeed ds 1
vibratocommand ds 1
vibratotableposition ds 1
tremolocommand ds 1
tremolotableposition ds 1
wavecontrol ds 1
patternloopstart ds 1
patternloopcount ds 1
samplefinetune ds 1
finetuneoverride ds 1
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

	struct MODPLAYER
patterntableindex ds 1
patternstepindex ds 1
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
;map header to MODHEADERADDR
	ld a,(memorystreampages)
	SETPGC000
	call modparsetype
	jp nz,memorystreamfree ;sets zf=0
	ld (modinfo.moduletypestr),de
	ld (modinfo.channelcount),a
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
	ld (iy+MODCHANNEL.notenumberperiod),hl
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
	xor a
	call modsetnextstep
	ld a,6
	ld (modplayer.speed),a
	ld a,1
	ld (modplayer.speedstep),a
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
	ld hl,modbadsignatureerrorstr
	ld (ERRORSTRINGADDR),hl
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
	ld (iy+MODCHANNEL.finetuneoverride),0
	call modsetsample
	call modhandlecommandT0
	ld d,(ix+MODSTEPDATA.effectcommand)
	ld e,(ix+MODSTEPDATA.extendedcommand)
	ld hl,0x0e0d
	sub hl,de
	jr z,.finalizenote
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
	bit 7,h
	jr z,.lessthan64k
;set the bit indicating that sample's data is halved to fit 64KB OPL4 limit
	set 4,(ix+MODSAMPLEINFO.finetune)
.lessthan64k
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
	ld hl,-5
	add hl,de
	sbc a,a
	ex de,hl
	add hl,bc
	dec hl
	ex de,hl
	or b
	or c
	jr nz,.hasvalidloop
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
	bit 4,(ix+MODSAMPLEINFO.finetune)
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
	ld hl,MODHEADER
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

modgetnextpatternindex
;output: a = pattern index
	ld a,(modplayer.patterntableindex)
	inc a
	ld hl,modheader.songlength
	cp (hl)
	jr c,$+3
	xor a
	ld (modplayer.patterntableindex),a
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

modsetnextstep
;a = step index
;output: memory stream at patterntableindex/patternstepindex
	dec a ;save decremented patternstepindex to cancel out its increment in T0
	ld (modplayer.patternstepindex),a
	ld a,(modplayer.patterntableindex)
	call modgetpatternpos
	ld a,(modplayer.patternstepindex)
	inc a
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
	ld a,(modplayer.patternstepindex)
	inc a
	cp MODPATTERNSTEPCOUNT
	jr c,.nextpatternstep
	call modgetnextpatternindex
	call modgetpatternpos
	call memorystreamseek
	xor a
.nextpatternstep
	ld (modplayer.patternstepindex),a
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
	ret : ds 2    ; B [Jump To Pattern]
	jp .doeffectC ; C [Set Volume]
	ret : ds 2    ; D [Pattern Break]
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
	ld hl,(iy+MODCHANNEL.period)
	jp modsetfrequency
.doeffect4
	ld bc,(iy+MODCHANNEL.period)
	ld (iy+MODCHANNEL.tempcommand),bc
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
.doeffectC
	ld a,(ix+MODSTEPDATA.effectdata)
	clamp_volume_in_a
	ld (iy+MODCHANNEL.volume),a
	jp modsetvolume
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
	ret : ds 2    ; 6 [Pattern Loop]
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
	ld b,(ix+MODSTEPDATA.effectdata)
	and 0xfc
	or b
	ld (iy+MODCHANNEL.wavecontrol),a
	ld (iy+MODCHANNEL.vibratotableposition),0
	ret
.doexteff5
	ld a,(ix+MODSTEPDATA.effectdata)
	or 16
	ld (iy+MODCHANNEL.finetuneoverride),a
	ret
.doexteff7
	ld a,(iy+MODCHANNEL.wavecontrol)
	ld b,(ix+MODSTEPDATA.effectdata)
	sla b
	sla b
	and 0xf3
	or b
	ld (iy+MODCHANNEL.wavecontrol),a
	ld (iy+MODCHANNEL.tremolotableposition),0
	ret
.doexteff8
	ld a,(ix+MODSTEPDATA.effectdata)
	jp modsetpanning
.doexteff9
	ld a,(ix+MODSTEPDATA.effectdata)
	ld (iy+MODCHANNEL.tempcommand),a
	ret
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
	or a
	jr z,.channeloff
	ld (iy+MODCHANNEL.tempcommand),a
	ret
.channeloff
	ld (iy+MODCHANNEL.volume),a
	jp modsetvolume
.doexteffD
	ld a,(ix+MODSTEPDATA.effectdata)
	or a
	ret z
	ld (iy+MODCHANNEL.tempcommand),a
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
	jp .doeffectB   ; B [Jump To Pattern]
	ret : ds 2      ; C [Set Volume]
	jp .doeffectD   ; D [Pattern Break]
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
	ld hl,(iy+MODCHANNEL.notenumberperiod)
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
.doeffectB
	ld a,(modplayer.speedstep)
	dec a
	ret nz
	ld a,(ix+MODSTEPDATA.effectdata)
	ld (modplayer.patterntableindex),a
	xor a
	jp modsetnextstep
.doeffectD
	ld a,(modplayer.speedstep)
	dec a
	ret nz
	call modgetnextpatternindex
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
	jp modsetnextstep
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
	jp .doexteff6 ; 6 [Pattern Loop]
	ret : ds 2    ; 7 [Set Tremolo WaveForm]
	ret : ds 2    ; 8 [16 position panning]
	jp modnewnote ; 9 [Retrig Note]
	ret : ds 2    ; A [Fine Volume Slide Up]
	ret : ds 2    ; B [Fine Volume Slide Down]
	jp .doexteffC ; C [Cut Note]
	jp .doexteffD ; D [Delay Note]
	ret : ds 2    ; E [Pattern Delay]
	ret           ; F
.doexteff6
	ld a,(modplayer.speedstep)
	dec a
	ret nz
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
	jr c,.restartloop
	ld (iy+MODCHANNEL.patternloopcount),b
	ld a,(iy+MODCHANNEL.patternloopstart)
	jp modsetnextstep
.restartloop
	ld (iy+MODCHANNEL.patternloopcount),0
	ret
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
	jp modnewnote

modsetsample
;ix = step data
;iy = channel data
	ld a,(ix+MODSTEPDATA.samplenumber)
	or a
	ret z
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
	ld (iy+MODCHANNEL.vibratotableposition),0
	ret

modnewnote
;ix = step data
;iy = channel data
	ld a,(iy+MODCHANNEL.samplenumber)
	or a
	ret z
	ld a,(ix+MODSTEPDATA.effectcommand)
	cp 0x03
	jr z,.effect3
	cp 0x05
	jr z,.effect5
	ld a,(ix+MODSTEPDATA.period)
	or (ix+MODSTEPDATA.period+1)
	ret z
	ld (iy+MODCHANNEL.voice.trigger),MODTRIGGERNOTE
	set VISUALIZEREVENTBIT,(iy+MODCHANNEL.voice.visualizerlevel)
	set VISUALIZERNOTEBIT,(iy+MODCHANNEL.voice.visualizerlevel)
	ld hl,(ix+MODSTEPDATA.period)
	ld (iy+MODCHANNEL.notenumberperiod),hl
	call modtuneperiod
	ld (iy+MODCHANNEL.period),hl
	call modsetfrequency
	ld a,(iy+MODCHANNEL.samplenumber)
	cp (iy+MODCHANNEL.oldsamplenumber)
	ret z
	ld (iy+MODCHANNEL.oldsamplenumber),a
	jp modsetsamplenumber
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
	ld (iy+MODCHANNEL.notenumberperiod),hl
	call modtuneperiod
	ld (iy+MODCHANNEL.tempcommand),hl
	ret

modtuneperiod
;iy = channel data
;hl = period
;out: hl = period
	ld a,(iy+MODCHANNEL.finetuneoverride)
	or a
	jr nz,$+5
	ld a,(iy+MODCHANNEL.samplefinetune)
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
	ld e,(ix+MODSTEPDATA.effectdata)
	ld d,0
	sub hl,de
	jr c,.clamp
	jr nz,$+5
.clamp	ld hl,1
	ld (iy+MODCHANNEL.period),hl
	jp modsetfrequency

modportadown
;ix = step data
;iy = channel data
	ld hl,(iy+MODCHANNEL.period)
	ld e,(ix+MODSTEPDATA.effectdata)
	ld d,0
	add hl,de
	ex de,hl
	ld hl,-7000
	add hl,de
	ex de,hl
	jr nc,$+5
	ld hl,6999
	ld (iy+MODCHANNEL.period),hl
	jp modsetfrequency

modtoneporta
;iy = channel data
	ld hl,(iy+MODCHANNEL.period)
	ld bc,(iy+MODCHANNEL.tempcommand)
	ld de,hl
	sub hl,bc
	ex de,hl
	jp z,modsetfrequency ;period == tempcommand
	ld e,(iy+MODCHANNEL.pitchbendspeed)
	ld d,0
	jr c,.pospitchbend ;period < tempcommand
	sub hl,de
	jr nc,$+5
	ld hl,0
	ld de,hl
	sub hl,bc
	ex de,hl
	jr nc,.finalize ;period >= tempcommand
	ld hl,bc
	jr .finalize
.pospitchbend
	add hl,de
	ld de,hl
	sub hl,bc
	ex de,hl
	jr c,$+4 ;period < tempcommand
	ld hl,bc
.finalize
	ld (iy+MODCHANNEL.period),hl
	jp modsetfrequency

modvibrato
;iy = channel data
	ld a,(iy+MODCHANNEL.vibratotableposition)
	rrca
	rrca
	and 0x1f
	get_array_value e,modvibratotable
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
	ld (iy+MODCHANNEL.tempcommand),hl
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
	ld a,(iy+MODCHANNEL.tremolotableposition)
	rrca
	rrca
	and 0x1f
	get_array_value e,modvibratotable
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
	bit 4,(iy+MODCHANNEL.samplefinetune)
	jr z,$+3
	add hl,hl
	ld a,(modperiodlookuppage)
	SETPGC000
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
	ld de,MODHEADERADDR-2
	add hl,de
	ld d,(hl)
	inc hl
	ld l,(hl)
	ld a,(memorystreampages)
	SETPGC000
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

isvisualizertimeup
;out: cf=1 if the timer has fired
	in a,(MOON_STAT)
	rla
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
modtypecount = ($-modtypetable)/5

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
