; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code
; Playback behaviour follows the JUDAS Sound System XM player
; by Lasse Oorni (Cadaver) & Olli Niemitalo (Yehar)
; https://github.com/volkertb/JUDAS/blob/master/JUDASXM.C

XMMAXCHANNELS = 32
XMMAXVOICES = OPL4MAXWAVECHANNELS
XMMAXINSTRUMENTS = 128
XMMAXPATTERNS = 256
XMVERSION = 0x0104
XMHEADERADDR = 0xc000
XMDEFAULTBPM = 125
XMDEFAULTPATTERNROWS = 64
XMMAXSAMPLES = MOONRAMWAVETABLESIZE
XMINSTRUMENTSAMPLES = 16
XMMAXINSTRUMENTPAGES = 3
XMENVELOPEPOINTS = 12
XMENVELOPEMAXTICK = 324
XMENVELOPEMAXVALUE = 64
XMMAXCROPSTEP = 32
XMMAXSOURCEFRAMES = 0x200000
XMADPCMPACKING = 0xad
XMLOOPMASK = 3
XMSAMPLE16BITBIT = 4
XMSAMPLESTEREOBIT = 5
XMFIRSTRAMWAVE = 0x80
XMWAVEHEADERBUFFERSIZE = XMMAXSAMPLES*MOONWAVEHEADERSIZE
XMSAMPLEDATASTART = MOONSOUNDROMSIZE+XMWAVEHEADERBUFFERSIZE
XMSAMPLEDATAEND = 2*MOONSOUNDROMSIZE
XMMIRRORBUFFERSIZE = 0x4000
XMSTOREFRAMEOPS = 0x1312 ;ld (de),a : inc de
XMKEYOFFNOTE = 97
XMMAXREALNOTE = 118
XMLINEARBASEPERIOD = 7680
XMLINEARMINPERIOD = 64
XMLINEARMAXPERIOD = 7743
XMAMIGAMINPERIOD = 28
XMAMIGAMAXPERIOD = 29024
XMOUTPUTPERIODMARGIN = 15
XMLINEARTABLEPERIODS = 8192
XMENVELOPEONBIT = 0
XMENVELOPESUSTAINBIT = 1
XMENVELOPELOOPBIT = 2
XMENVELOPEHOLDBIT = 0
XMENVELOPEENDBIT = 1
XMENVELOPEENDTICK = 0xffff
XMFADEOUTSTART = 0x8000
XMVIBRATONORETRIGBIT = 2
XMQUIETTOTALLEVEL = 0x40 ;modvolumetable[4], the voice volume at which a pan change is written without clicking
	assert XMFADEOUTSTART%256 == 0 && XMFADEOUTSTART>>9 == MODMAXVOLUME ;xmsetinstrument stores the high byte only and a zero fadeout total level
	assert XMLINEARTABLEPERIODS*2 == 0x4000 ;xmlinearperiodindex maps the page with or 0xc0
	assert XMMAXCROPSTEP < 64 ;xmamigaperiodindex multiplies by the crop step's low 6 bits
	assert XMLINEARMAXPERIOD+XMOUTPUTPERIODMARGIN >= 0x200 && XMAMIGAMAXPERIOD+XMOUTPUTPERIODMARGIN >= 0x200 ;the period index routines' high byte test

	struct XMHEADER
idtext ds 17
modulename ds 20
byte1a ds 1
trackername ds 20
version ds 2
headersize ds 4
songlength ds 2
restartposition ds 2
channelnum ds 2
patternnum ds 2
instrumentnum ds 2
flags ds 2
defaulttempo ds 2
defaultbpm ds 2
patternordertable ds 256
	ends

	struct XMPATTERNHEADER
headerlength ds 4
packingtype ds 1
rownum ds 2
packedsize ds 2
	ends

	struct XMINSTRUMENTHEADER
size ds 4
name ds 22
type ds 1
samplenum ds 2
sampleheadersize ds 4
keymap ds 96
volenvelope ds XMENVELOPEPOINTS*4
panenvelope ds XMENVELOPEPOINTS*4
volpointnum ds 1
panpointnum ds 1
volsustainpoint ds 1
volloopstartpoint ds 1
volloopendpoint ds 1
pansustainpoint ds 1
panloopstartpoint ds 1
panloopendpoint ds 1
voltype ds 1
pantype ds 1
vibratotype ds 1
vibratosweep ds 1
vibratodepth ds 1
vibratorate ds 1
volfadeout ds 2
	ends

	struct XMSAMPLEHEADER
length ds 4
loopstart ds 4
looplength ds 4
volume ds 1
finetune ds 1
type ds 1
panning ds 1
relativenote ds 1
packing ds 1
	ends
	assert XMSAMPLEHEADER.loopstart == 4 && XMSAMPLEHEADER.looplength == 8 ;xmloadsample shifts the three fields in one loop

	struct XMENVELOPEPOINT
tick ds 2
value ds 1
slope ds 2
	ends

;the reference keeps the sustain and loop ticks in a byte
	struct XMENVELOPE
flags ds 1
sustaintick ds 1
loopstarttick ds 1
loopendtick ds 1
loopstartpoint ds 2
points ds XMENVELOPEPOINT*XMENVELOPEPOINTS
endtick ds 2
starthold ds 1
startcountdown ds 1
	ends
;the tick after the last point is XMENVELOPEENDTICK
	assert XMENVELOPE.endtick == XMENVELOPE.points+XMENVELOPEPOINT*XMENVELOPEPOINTS && XMENVELOPEPOINT.tick == 0 ;xmconvertenvelope stores it after the last point
	assert XMENVELOPEENDTICK > XMENVELOPEMAXTICK ;xmenvelopeevent never takes the end tick, and it stops the envelope
	assert XMENVELOPE.flags == 0 ;xmsetinstrumentparams reads the flags at the envelope address
	assert XMENVELOPE.loopstarttick+1 == XMENVELOPE.loopendtick && XMENVELOPE.loopstartpoint == XMENVELOPE.loopendtick+1 ;xmenvelopeevent steps through them
	assert XMENVELOPE.startcountdown == XMENVELOPE.starthold+1 && XMENVELOPEPOINT.slope == XMENVELOPEPOINT.value+1 ;xmstartenvelope copies them in this order

	struct XMSAMPLE
wavenumber ds 1
volume ds 1
panning ds 1
relativenote ds 1
finetune ds 1
cropstep ds 1
cropperiodoffset ds 2
	ends
	assert XMSAMPLE == 8 ;xmloadinstruments multiplies by shifts

	struct XMINSTRUMENT
samplenum ds 1
keymap ds 96
volenvelope XMENVELOPE
panenvelope XMENVELOPE
vibratotype ds 1
vibratosweep ds 1
vibratodepth ds 1
vibratorate ds 1
fadeout ds 2
vibratosweepstep ds 2
	ends
;followed by samplenum*XMSAMPLE, records never cross a page
	assert XMINSTRUMENT.keymap == 1
	assert XMINSTRUMENT.samplenum == 0 && XMINSTRUMENT < 256 ;xmnewnote reads samplenum at the record start and adds XMINSTRUMENT with d = 0
	assert XMINSTRUMENT.panenvelope == XMINSTRUMENT.volenvelope+XMENVELOPE
	assert XMINSTRUMENT.vibratotype == XMINSTRUMENT.panenvelope+XMENVELOPE
	assert XMINSTRUMENT.vibratosweepstep-XMINSTRUMENT.vibratotype == XMINSTRUMENTHEADER-XMINSTRUMENTHEADER.vibratotype ;copied with one ldir
XMMAXINSTRUMENTRECORD = XMINSTRUMENT+XMINSTRUMENTSAMPLES*XMSAMPLE
	assert XMMAXINSTRUMENTS*XMMAXINSTRUMENTRECORD <= XMMAXINSTRUMENTPAGES*(0x3fff-XMMAXINSTRUMENTRECORD+1) ;a page wastes less than a record

	struct XMINFO
patternordertable ds 256
patternpositions ds XMMAXPATTERNS*3
patternrows ds XMMAXPATTERNS
instrumentpointers ds XMMAXINSTRUMENTS*3
songlength ds 1
restartposition ds 1
channelnum ds 1
voicenum ds 1
instrumentnum ds 1
samplenum ds 1
samplesizesinkb ds 2
instrumentpagenum ds 1
instrumentpages ds XMMAXINSTRUMENTPAGES
	ends
	assert XMINFO.patternrows == XMINFO.patternpositions+XMMAXPATTERNS*3 ;xmloadpatterns fills both with one pointer
	assert XMINFO.instrumentpages == XMINFO.instrumentpagenum+1

	struct XMSTEPDATA
note ds 1
instrument ds 1
volume ds 1
effectcommand ds 1
effectdata ds 1
extendedcommand ds 1
	ends
	assert XMSTEPDATA == 6 ;xmload multiplies by shifts
	assert XMSTEPDATA.instrument == 1 && XMSTEPDATA.volume == 2 && XMSTEPDATA.effectcommand == 3 && XMSTEPDATA.effectdata == 4 && XMSTEPDATA.extendedcommand == 5 ;xmreadstepdata writes the fields in order

;pos is the position at the next event, the position of this tick is pos-countdown
	struct XMENVELOPESTATE
flags ds 1
hold ds 1
countdown ds 1
envelope ds 2
pos ds 2
value ds 2
slope ds 2
nextpoint ds 2
	ends
	assert XMENVELOPESTATE.flags == 0 && XMENVELOPESTATE.hold == 1 && XMENVELOPESTATE.countdown == 2 && XMENVELOPESTATE.envelope == 3 ;xmstartenvelope walks the fields
	assert XMENVELOPESTATE.pos == 5 && XMENVELOPESTATE.value == 7 && XMENVELOPESTATE.slope == 9 && XMENVELOPESTATE.nextpoint == 11 ;xmstartenvelope walks the fields

	struct XMCHANNEL
index ds 1
instrument ds 1
pointedinstrument ds 1
instrumentpage ds 1
instrumentaddr ds 2
hassample ds 1
sample XMSAMPLE
note ds 1
finetune ds 1
period ds 2
targetperiod ds 2
effectperiod ds 2
toneporta ds 1
toneportaspeed ds 1
portaupspeed ds 1
portadownspeed ds 1
vibrato ds 1
vibratophase ds 1
vibratotype ds 1
tremolo ds 1
tremolophase ds 1
tremolotype ds 1
tremor ds 1
tremorcount ds 1
tremorstatus ds 1
multiretrig ds 1
multiretrigcount ds 1
retrigcount ds 1
lastnote ds 1
volume ds 1
panning ds 1
panslide ds 1
keyon ds 1
volumeslide ds 1
patternloopstart ds 1
patternloopcount ds 1
outputvolume ds 1
outputperiod ds 2
trigger ds 1
totallevel ds 1
visualizerlevel ds 1 ;level of the bar and its events, see barvisualizer.asm; right after totallevel for visualizergetlimit
targetpan ds 1
pankeyon ds 1
writtenwave ds 1
writtentotallevel ds 1
writtenperiod ds 2
autovibratotype ds 1
autovibratosweep ds 1
autovibratodepth ds 1
autovibratorate ds 1
fadeoutspeed ds 2
autovibratostep ds 2
fadeout ds 2
fadeouttotallevel ds 1
autovibratophase ds 1
autovibratoamount ds 2
panenvelopevalue ds 1
volenvelope XMENVELOPESTATE
panenvelope XMENVELOPESTATE
	ends
	assert XMCHANNEL < 256 ;xmplay steps iy with d = 0
	assert XMCHANNEL <= 128 ;iy+d reaches every field
	assert XMCHANNEL.patternloopcount == XMCHANNEL.patternloopstart+1 ;xmplay keeps the pattern loops of the channels without a voice as these two fields
	assert XMCHANNEL.autovibratostep+2-XMCHANNEL.autovibratotype == XMINSTRUMENT.vibratosweepstep+2-XMINSTRUMENT.vibratotype ;xmsetinstrumentparams copies the record tail as one block

	struct XMPLAYER
patternstepindex ds 1
patterntableindex ds 1
nextstepindex ds 1
nexttableindex ds 1
patterndelay ds 1
speed ds 1
speedstep ds 1
tick ds 1
globalvolume ds 1
globaltotallevel ds 1
globalvolumeslide ds 1
extrapatternloops ds (XMCHANNEL.patternloopcount+1-XMCHANNEL.patternloopstart)*(XMMAXCHANNELS-XMMAXVOICES)
channels ds XMCHANNEL*XMMAXVOICES
stepdatabuffer ds XMSTEPDATA*XMMAXCHANNELS
nextstepdatabuffer ds XMSTEPDATA*XMMAXCHANNELS
	ends
	assert XMPLAYER.patterntableindex == XMPLAYER.patternstepindex+1 && XMPLAYER.nexttableindex == XMPLAYER.nextstepindex+1 ;copied as words

xmload
;de = input file name
;out: zf=1 if the file is ready for playing, zf=0 otherwise
	ld (xmloadinstruments.filename),de
	xor a
	ld (xminfo.instrumentpagenum),a
	call memorystreamloadfile
	ret nz
;map header to XMHEADERADDR
	ld a,(memorystreampages)
	SETPGC000
	call xmcheckheader
	jp nz,memorystreamfree ;sets zf=0
	ld hl,xmheader.patternordertable
	ld de,xminfo.patternordertable
	ld bc,256
	ldir
	ld a,(xmheader.songlength)
	ld (xminfo.songlength),a
;a restart position past the order list restarts at 0
	ld hl,(xmheader.restartposition)
	dec a
	cp l
	jr c,.badrestart
	inc h
	dec h
	jr z,$+4
.badrestart
	ld l,0
	ld a,l
	ld (xminfo.restartposition),a
	ld a,(xmheader.instrumentnum)
	ld (xminfo.instrumentnum),a
	ld a,(xmheader.channelnum)
	ld (xminfo.channelnum),a
	cp XMMAXVOICES+1
	jr c,$+4
	ld a,XMMAXVOICES
	ld (xminfo.voicenum),a
	ld b,a
	ld a,(xminfo.channelnum)
	sub b
	ld (xmplay.extrachannels),a
	ld (xmplay.extratnchannels),a
	ld hl,0
	ld (xminfo.samplesizesinkb),hl
	ld a,(xmheader.flags)
	rrca
	ld a,(xmamigaperiodlookuppage)
	ld hl,xmamigaperiodsettings
	jr nc,.setperiodmode
	ld a,(xmlinearperiodlookuppage)
	ld hl,xmlinearperiodsettings
.setperiodmode
	ld (xmwritevoices.periodpage),a
	ld bc,XMPERIODSETTINGS*2
.periodsettingloop
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
	ldi
	ldi
	jp pe,.periodsettingloop
	call opl4init
	call xmloadpatterns
	jp nz,memorystreamfree ;sets zf=0
	call xmloadinstruments
	jp nz,xmfree ;sets zf=0
;init player state
	ld hl,xmplayer
	ld de,xmplayer+1
	ld bc,XMPLAYER-1
	ld (hl),0
	ldir
	xor a
	ld (xmplay.prefetched),a
	ld a,(xmheader.defaulttempo)
	ld (xmplayer.speed),a
	ld hl,(xmheader.defaultbpm)
	ld a,h
	or a
	ld a,255
	jr nz,.setbpm
	ld a,l
	cp 32
	jr nc,.setbpm
	ld a,XMDEFAULTBPM
.setbpm
	call modsetbpm
	ld a,1
	ld (xmplayer.speedstep),a
	ld (xmplay.playing),a
	ld a,MODMAXVOLUME
	ld (xmplayer.globalvolume),a
;the reference starts every channel on instrument 1
	ld a,(xminfo.instrumentnum)
	or a
	ld hl,0
	jr z,.setstartinstrument
	ld a,(xminfo.instrumentpointers)
	SETPGC000
	ld hl,(xminfo.instrumentpointers+1)
.setstartinstrument
	ld a,(xminfo.instrumentpointers)
	ld c,a
	ld iy,xmplayer.channels
	ld b,XMMAXVOICES
	xor a
.initchannelloop
	ld (iy+XMCHANNEL.index),a
	ld (iy+XMCHANNEL.instrument),1
	ld (iy+XMCHANNEL.lastnote),1
	ld (iy+XMCHANNEL.instrumentpage),c
	ld (iy+XMCHANNEL.instrumentaddr),hl
	push af
	push bc
	push hl
	ld a,h
	or a
	jr z,.nostartinstrument
	ld (iy+XMCHANNEL.pointedinstrument),1
	call xmsetinstrumentparams
	call xmpanningalone
.nostartinstrument
	pop hl
	pop bc
	pop af
	ld de,XMCHANNEL
	add iy,de
	inc a
	djnz .initchannelloop
;musicload reads the header from the first memory stream page
	ld a,(memorystreampages)
	SETPGC000
	xor a
	ld c,a
	call xmsetnextstep
	xor a
	ret

xmloadpatterns
;out: zf=1 if okay, zf=0 if the patterns are out of bounds, dehl = instruments file offset
;patterns past patternnum can be in the order table, they stay empty with the default row count
	ld hl,xminfo.patternpositions
	ld de,xminfo.patternpositions+1
	ld bc,XMMAXPATTERNS*3-1
	ld (hl),0xff
	ldir
	ld a,XMDEFAULTPATTERNROWS-1
	ld (de),a
	ld hl,de
	inc de
	ld bc,XMMAXPATTERNS-1
	ldir
	ld ix,xminfo.patternpositions
	ld iy,xminfo.patternrows
	ld hl,(xmheader.headersize)
	ld de,(xmheader.headersize+2)
	ld bc,XMHEADER.headersize
	add hl,bc
	jr nc,$+3
	inc de
	ld bc,(xmheader.patternnum)
.patternloop
	ld a,b
	or c
	jr z,.checkbounds
	dec bc
	ld (.patterncount),bc
	ld (.headeroffsetlow),hl
	ld (.headeroffsethigh),de
	call memorystreamseek
	call memorystreamread4
	ld e,d
	ld d,a
.headeroffsetlow=$+1
	ld hl,0
	add hl,bc
	ex de,hl
.headeroffsethigh=$+1
	ld bc,0
	adc hl,bc
	ex de,hl
	ld (ix+0),l
	ld (ix+1),h
	ld (ix+2),e
	ld (.dataoffsetlow),hl
	ld (.dataoffsethigh),de
	call memorystreamread3
;rows outside 1..256 don't fit the byte
	dec de
	ld a,d
	or a
	ld a,e
	jr z,$+4
	ld a,XMDEFAULTPATTERNROWS-1
	ld (iy),a
	call memorystreamread2
	ld a,d
	or e
	jr nz,$+6
	ld (ix+2),0xff
.dataoffsetlow=$+1
	ld hl,0
	add hl,de
.dataoffsethigh=$+1
	ld de,0
	jr nc,$+3
	inc de
	ld bc,3
	add ix,bc
	inc iy
.patterncount=$+1
	ld bc,0
	jr .patternloop
.checkbounds
	ld a,d
	or a
	jr nz,.outofbounds
	ld a,e
	cp MEMORYSTREAMMAXPAGES/4
	jr nc,.outofbounds
	xor a
	ret
.outofbounds
	ld hl,xmoutofboundserrorstr
	jp xmseterror
	assert MEMORYSTREAMMAXPAGES%4 == 0 ;the bounds check compares the offset bits 16..23

xmloadinstruments
;dehl = instruments file offset
;out: zf=1 if instruments and samples are loaded, zf=0 otherwise
	ld (.savedsp),sp
	ld (.offsetlow),hl
	ld (.offsethigh),de
.filename=$+1
	ld de,0
	call openstream_file
	or a
	ret nz
	ld a,(xmfilebufferpage)
	SETPG8000
.offsetlow=$+1
	ld hl,0
.offsethigh=$+1
	ld de,0
	call xmseek
	ld a,(xminfo.instrumentnum)
	ld (.instrumentsleft),a
	call setprogressdelta
	ld hl,xmwaveheaderbuffer
	ld de,xmwaveheaderbuffer+1
	ld bc,XMWAVEHEADERBUFFERSIZE-1
	ld (hl),0
	ldir
	xor a
	ld (xminfo.samplenum),a
	ld (.instrumentindex),a
	ld hl,XMSAMPLEDATASTART%65536
	ld (xmloadsample.addresslow),hl
	ld a,XMSAMPLEDATASTART/65536
	ld (xmloadsample.addresshigh),a
	ld hl,0xffff
	ld (.recordend),hl
	ld hl,xminfo.instrumentpointers
	ld (.pointer),hl
	ld a,(.instrumentsleft)
	or a
	jp z,.done
.instrumentloop
	ld hl,xminstrumentheader
	ld de,xminstrumentheader+1
	ld bc,XMINSTRUMENTHEADER-1
	ld (hl),0
	ldir
	ld de,xminstrumentheader
	ld bc,XMINSTRUMENTHEADER.name
	call xmreadbytes
;the header size counts its own size field
	ld hl,(xminstrumentheader.size)
	ld de,(xminstrumentheader.size+2)
	ld bc,XMINSTRUMENTHEADER.name
	or a
	sbc hl,bc
	jr nc,$+3
	dec de
	bit 7,d
	jr z,$+7
	ld hl,0
	ld de,hl
	ld bc,XMINSTRUMENTHEADER-XMINSTRUMENTHEADER.name
	ld iy,xminstrumentheader+XMINSTRUMENTHEADER.name
	call xmreadclamped
	ld a,(xminstrumentheader.samplenum+1)
	or a
	jp nz,.unsupported
	ld a,(xminstrumentheader.samplenum)
	cp XMINSTRUMENTSAMPLES+1
	jp nc,.unsupported
	ld (.samplecount),a
;reserve the record, a new page if it doesn't fit
	ld l,a
	ld h,0
	add hl,hl
	add hl,hl
	add hl,hl
	ld bc,XMINSTRUMENT
	add hl,bc
	ex de,hl
.recordend=$+1
	ld hl,0
	add hl,de
	jr nc,.recordfits
	ld (.recordsize),de
	OS_NEWPAGE
	or a
	jp nz,.outofmemory
	ld a,e
	ld (.page),a
	ld hl,xminfo.instrumentpagenum
	ld c,(hl)
	inc (hl)
	inc hl
	ld b,0
	add hl,bc
	ld (hl),a
.recordsize=$+1
	ld de,0
	ld hl,0xc000
	add hl,de
.recordfits
	ld (.recordend),hl
	sbc hl,de
	ex de,hl
.pointer=$+1
	ld hl,0
	ld a,(.page)
	ld (hl),a
	inc hl
	ld (hl),e
	inc hl
	ld (hl),d
	inc hl
	ld (.pointer),hl
	ld hl,XMINSTRUMENT
	add hl,de
	ld (.samplerecord),hl
	ld ix,de
	ld a,(.page)
	SETPGC000
;fill the record
	ld a,(.samplecount)
	ld (ix+XMINSTRUMENT.samplenum),a
	ld de,ix
	inc de
	ld hl,xminstrumentheader.keymap
	ld bc,XMINSTRUMENTHEADER.volenvelope-XMINSTRUMENTHEADER.keymap
	ldir
	ld de,XMINSTRUMENT.volenvelope
	add ix,de
	ld hl,(xminstrumentheader.volsustainpoint)
	ld (xmconvertenvelope.sustainloopstart),hl
	ld a,(xminstrumentheader.volloopendpoint)
	ld (xmconvertenvelope.loopendpoint),a
	ld a,(xminstrumentheader.voltype)
	ld (ix+XMENVELOPE.flags),a
	ld a,(xminstrumentheader.volpointnum)
	ld hl,xminstrumentheader.volenvelope
	call xmconvertenvelope
	call xmsetenvelopestart
	ld de,XMENVELOPE
	add ix,de
	ld hl,(xminstrumentheader.pansustainpoint)
	ld (xmconvertenvelope.sustainloopstart),hl
	ld a,(xminstrumentheader.panloopendpoint)
	ld (xmconvertenvelope.loopendpoint),a
	ld a,(xminstrumentheader.pantype)
	ld (ix+XMENVELOPE.flags),a
	ld a,(xminstrumentheader.panpointnum)
	ld hl,xminstrumentheader.panenvelope
	call xmconvertenvelope
	call xmsetenvelopestart
	ld de,XMENVELOPE
	add ix,de
	ld de,ix
	ld hl,xminstrumentheader.vibratotype
	ld bc,XMINSTRUMENTHEADER-XMINSTRUMENTHEADER.vibratotype
	ldir
;the auto vibrato: the reference's table index, no rate without depth, sweep step = depth*256/sweep or 0 without a sweep
	ld a,(ix+XMINSTRUMENT.vibratotype-XMINSTRUMENT.vibratotype)
	and 3
	ld (ix+XMINSTRUMENT.vibratotype-XMINSTRUMENT.vibratotype),a
	ld a,(ix+XMINSTRUMENT.vibratodepth-XMINSTRUMENT.vibratotype)
	or a
	jr nz,$+5
	ld (ix+XMINSTRUMENT.vibratorate-XMINSTRUMENT.vibratotype),a
	ld hl,0
	ld a,(ix+XMINSTRUMENT.vibratosweep-XMINSTRUMENT.vibratotype)
	or a
	jr z,.setsweepstep
	ld e,a
	ld d,l
	ld h,(ix+XMINSTRUMENT.vibratodepth-XMINSTRUMENT.vibratotype)
	call xmdivide16
.setsweepstep
	ld (ix+XMINSTRUMENT.vibratosweepstep-XMINSTRUMENT.vibratotype),l
	ld (ix+XMINSTRUMENT.vibratosweepstep+1-XMINSTRUMENT.vibratotype),h
;sample headers come first, then the data of each sample
.samplecount=$+1
	ld a,0
	or a
	jp z,.nextinstrument
	ld (.headersleft),a
	ld (.samplesleft),a
	ld hl,xmsampleheaders
	ld (.sampleheader),hl
	ld de,xmsampleheaders+1
	ld bc,XMSAMPLEHEADER*XMINSTRUMENTSAMPLES-1
	ld (hl),0
	ldir
	ld iy,xmsampleheaders
.headerloop
	ld hl,(xminstrumentheader.sampleheadersize)
	ld de,(xminstrumentheader.sampleheadersize+2)
	ld bc,XMSAMPLEHEADER
	call xmreadclamped
	ld bc,XMSAMPLEHEADER
	add iy,bc
.headersleft=$+1
	ld a,0
	dec a
	ld (.headersleft),a
	jr nz,.headerloop
.sampleloop
.page=$+1
	ld a,0
	SETPGC000
.sampleheader=$+2
	ld iy,0
.samplerecord=$+2
	ld ix,0
	call xmloadsample
	ld hl,(.sampleheader)
	ld bc,XMSAMPLEHEADER
	add hl,bc
	ld (.sampleheader),hl
	ld hl,(.samplerecord)
	ld bc,XMSAMPLE
	add hl,bc
	ld (.samplerecord),hl
.samplesleft=$+1
	ld a,0
	dec a
	ld (.samplesleft),a
	jr nz,.sampleloop
.nextinstrument
	call drawsampleloadingprogress
	jp nz,.cancelloading
.instrumentindex=$+1
	ld a,0
	inc a
	ld (.instrumentindex),a
	call updateprogress
.instrumentsleft=$+1
	ld a,0
	dec a
	ld (.instrumentsleft),a
	jp nz,.instrumentloop
.done
	call closestream_file
	ld ix,xmwaveheaderbuffer
	ld hl,MOONSOUNDROMSIZE%65536
	ld d,MOONSOUNDROMSIZE/65536
	ld bc,XMWAVEHEADERBUFFERSIZE
	call opl4writememory
	ld hl,(xmloadsample.addresslow)
	ld a,(xmloadsample.addresshigh)
	ld bc,(1023-XMSAMPLEDATASTART)&0xffff
	add hl,bc
	adc a,((1023-XMSAMPLEDATASTART)>>16)&0xff
	ld l,h
	srl a
	rr l
	srl a
	rr l
	ld h,a
	ld (xminfo.samplesizesinkb),hl
;musicload reads the header from the first memory stream page
	ld a,(memorystreampages)
	SETPGC000
	ld a,(memorystreamcurrentpage)
	SETPG8000
	xor a
	jp initprogress
.unsupported
	ld hl,xmunsupportederrorstr
	jr .error
.outofmemory
	ld hl,outofmemorystr
.error
	ld (ERRORSTRINGADDR),hl
.cancelloading
.savedsp=$+1
	ld sp,0
	call closestream_file
	or 1
	ret

xmconvertenvelope
;a = number of points from the file
;hl = envelope points from the file
;ix = envelope with flags from the file
;.sustainloopstart and .loopendpoint = point indices from the file
	cp XMENVELOPEPOINTS+1
	jr c,$+4
	ld a,XMENVELOPEPOINTS
	ld (.pointnum),a
	or a
	jr nz,.haspoints
	ld (ix+XMENVELOPE.flags),a
	ret
.haspoints
	ld b,a
	ld de,ix
	ld a,e
	add a,XMENVELOPE.points
	ld e,a
	jr nc,$+3
	inc d
;ticks are capped as the reference does
.pointloop
	ld c,(hl)
	inc hl
	ld a,(hl)
	inc hl
	cp XMENVELOPEMAXTICK/256
	jr c,.settick
	jr nz,.maxtick
	ld a,c
	cp XMENVELOPEMAXTICK%256+1
	ld a,XMENVELOPEMAXTICK/256
	jr c,.settick
.maxtick
	ld c,XMENVELOPEMAXTICK%256
	ld a,XMENVELOPEMAXTICK/256
.settick
	ex de,hl
	ld (hl),c
	inc hl
	ld (hl),a
	inc hl
	ex de,hl
	ld c,(hl)
	inc hl
	ld a,(hl)
	inc hl
	or a
	ld a,c
	jr nz,.maxvalue
	cp XMENVELOPEMAXVALUE+1
	jr c,.setvalue
.maxvalue
	ld a,XMENVELOPEMAXVALUE
.setvalue
	ld (de),a
	inc de
	inc de
	inc de
	djnz .pointloop
	ld a,XMENVELOPEENDTICK%256
	ld (de),a
	inc de
	ld a,XMENVELOPEENDTICK/256
	ld (de),a
;sustain and loop as byte ticks, dropped when their points don't exist, and a loop of zero length as the reference does
.pointnum=$+1
	ld b,0
.sustainloopstart=$+1
	ld de,0
	ld a,e
	cp b
	jr nc,.nosustain
	call .pointaddress
	ld a,(hl)
	ld (ix+XMENVELOPE.sustaintick),a
	jr .loop
.nosustain
	res XMENVELOPESUSTAINBIT,(ix+XMENVELOPE.flags)
.loop
	ld a,d
	cp b
	jr nc,.noloop
	call .pointaddress
	ld a,(hl)
	ld (ix+XMENVELOPE.loopstarttick),a
	inc hl
	ld a,(hl)
	dec hl
	or a
	jr z,.setloopstartpoint
;a loop start past tick 255 is seeked from the first point
	xor a
	call .pointaddress
.setloopstartpoint
	ld (ix+XMENVELOPE.loopstartpoint),l
	ld (ix+XMENVELOPE.loopstartpoint+1),h
.loopendpoint=$+1
	ld a,0
	cp b
	jr nc,.noloop
	call .pointaddress
	ld a,(hl)
	ld (ix+XMENVELOPE.loopendtick),a
	cp (ix+XMENVELOPE.loopstarttick)
	jr nz,.slopes
.noloop
	res XMENVELOPELOOPBIT,(ix+XMENVELOPE.flags)
.slopes
	push ix
	pop iy
	ld de,XMENVELOPE.points
	add iy,de
	dec b
	jr z,.lastslope
.slopeloop
	push bc
	ld l,(iy+XMENVELOPEPOINT+XMENVELOPEPOINT.tick)
	ld h,(iy+XMENVELOPEPOINT+XMENVELOPEPOINT.tick+1)
	ld e,(iy+XMENVELOPEPOINT.tick)
	ld d,(iy+XMENVELOPEPOINT.tick+1)
	or a
	sbc hl,de
	ld de,hl
	ld hl,0
	jr z,.setslope
	jr c,.setslope
;slope = (dy*256)/dx, truncated towards zero
	ld a,(iy+XMENVELOPEPOINT+XMENVELOPEPOINT.value)
	sub (iy+XMENVELOPEPOINT.value)
	jr nc,$+4
	neg
	ld h,a
	ld l,0
	ex af,af'
	call xmdivide16
	ex af,af'
	jr nc,.setslope
	xor a
	sub l
	ld l,a
	sbc a,a
	sub h
	ld h,a
.setslope
	ld (iy+XMENVELOPEPOINT.slope),l
	ld (iy+XMENVELOPEPOINT.slope+1),h
	ld de,XMENVELOPEPOINT
	add iy,de
	pop bc
	djnz .slopeloop
.lastslope
	xor a
	ld (iy+XMENVELOPEPOINT.slope),a
	ld (iy+XMENVELOPEPOINT.slope+1),a
	ret
.pointaddress
;a = point index
;out: hl = point
	ld l,a
	add a,a
	add a,a
	add a,l
	add a,XMENVELOPE.points
	push ix
	pop hl
	add a,l
	ld l,a
	ret nc
	inc h
	ret

xmsetenvelopestart
;ix = envelope, its page at 0xc000
;out: countdown and hold of an envelope event at position 0 with the key on, a countdown of 0 makes a restart seek
	xor a
	ld (ix+XMENVELOPE.startcountdown),a
	bit XMENVELOPEONBIT,(ix+XMENVELOPE.flags)
	ret z
	ld (xmloaderchannel.volenvelope+XMENVELOPESTATE.pos),a
	ld (xmloaderchannel.volenvelope+XMENVELOPESTATE.pos+1),a
	ld (xmloaderchannel.volenvelope+XMENVELOPESTATE.nextpoint+1),a
	ld (xmloaderchannel.volenvelope+XMENVELOPESTATE.hold),a
	inc a
	ld (xmloaderchannel.keyon),a
	ld a,(ix+XMENVELOPE.flags)
	ld (xmloaderchannel.volenvelope+XMENVELOPESTATE.flags),a
	ld hl,ix
	ld (xmloaderchannel.volenvelope+XMENVELOPESTATE.envelope),hl
	push ix
	ld ix,xmloaderchannel.volenvelope
	ld iy,xmloaderchannel
	call xmenvelopeevent.mapped
	pop ix
;xmstartenvelope takes the first point only
	ld hl,ix
	ld de,XMENVELOPE.points+XMENVELOPEPOINT
	add hl,de
	ld de,(xmloaderchannel.volenvelope+XMENVELOPESTATE.nextpoint)
	or a
	sbc hl,de
	ret nz
	ld a,(xmloaderchannel.volenvelope+XMENVELOPESTATE.hold)
	ld (ix+XMENVELOPE.starthold),a
	ld a,(xmloaderchannel.volenvelope+XMENVELOPESTATE.countdown)
	ld (ix+XMENVELOPE.startcountdown),a
	ret

xmdivide16
;hl = dividend
;de = divisor
;out: hl = quotient
	ld a,h
	ld c,l
	ld hl,0
	ld b,16
.loop
	sla c
	rla
	adc hl,hl
	sbc hl,de
	jr nc,$+5
	add hl,de
	jr $+3
	inc c
	djnz .loop
	ld h,a
	ld l,c
	ret

xmdivide24
;chl = dividend
;b = divisor
;out: chl = quotient, a = remainder
	xor a
	ld e,24
.loop
	add hl,hl
	rl c
	rla
	cp b
	jr c,$+4
	sub b
	inc l
	dec e
	jr nz,.loop
	ret

xmloadfiledata
;out: hl = 0x8000 with the next 16 KB of the file
	push af,bc,de
	exx
	ex af,af'
	push af,bc,de,hl,ix,iy
;file offset of address 0 of the buffer window
.baselow=$+1
	ld hl,0
.basehigh=$+1
	ld de,0
	ld bc,0x4000
	add hl,bc
	jr nc,$+3
	inc de
	ld (.baselow),hl
	ld (.basehigh),de
	ld de,0x8000
	ld hl,0x4000
	call readstream_file
	pop iy,ix,hl,de,bc,af
	exx
	ex af,af'
	pop de,bc,af
	ld hl,0x8000
	ret

xmreadbytes
;de = destination
;bc = byte count > 0
.address=$+1
	ld hl,0
	bit 6,h
	call nz,xmloadfiledata
	ldi
	jp pe,$-7
	ld (.address),hl
	ret

xmreadclamped
;dehl = byte count in the file
;bc = destination size
;iy = destination
;reads what fits, skips the rest
	ld a,d
	or e
	jr nz,.large
	sbc hl,bc
	jr nc,.read
	add hl,bc
	ld bc,hl
	ld hl,0
	jr .read
.large
	sbc hl,bc
	jr nc,.read
	dec de
.read
	ld (.skiplow),hl
	ld (.skiphigh),de
	ld a,b
	or c
	jr z,.skip
	ld de,iy
	call xmreadbytes
.skip
.skiplow=$+1
	ld hl,0
.skiphigh=$+1
	ld de,0

xmskipbytes
;dehl = byte count
	ld bc,(xmreadbytes.address)
	add hl,bc
	jr nc,$+3
	inc de
	ld a,d
	or e
	jr nz,.seek
	ld a,h
	cp 0xc0
	jr c,.inbuffer
	jr nz,.seek
	ld a,l
	or a
	jr nz,.seek
.inbuffer
	ld (xmreadbytes.address),hl
	ret
.seek
	ld bc,(xmloadfiledata.baselow)
	add hl,bc
	ex de,hl
	ld bc,(xmloadfiledata.basehigh)
	adc hl,bc
	ex de,hl

xmseek
;dehl = file offset
	push ix
	push iy
	push de
	push hl
;the next xmloadfiledata reads from here into 0x8000
	ld bc,0x4000
	add hl,bc
	ld (xmloadfiledata.baselow),hl
	ex de,hl
	ld bc,0xffff
	adc hl,bc
	ld (xmloadfiledata.basehigh),hl
	pop hl
	pop de
	ld a,(filehandle)
	ld b,a
	OS_SEEKHANDLE
	ld hl,0xc000
	ld (xmreadbytes.address),hl
	pop iy
	pop ix
	ret

xmloadsample
;iy = sample header
;ix = sample record, its instrument page is at 0xc000
	ld a,(iy+XMSAMPLEHEADER.volume)
	ld (ix+XMSAMPLE.volume),a
	ld a,(iy+XMSAMPLEHEADER.panning)
	ld (ix+XMSAMPLE.panning),a
	ld a,(iy+XMSAMPLEHEADER.relativenote)
	ld (ix+XMSAMPLE.relativenote),a
	ld a,(iy+XMSAMPLEHEADER.finetune)
	ld (ix+XMSAMPLE.finetune),a
	xor a
	ld (ix+XMSAMPLE.wavenumber),a
	ld (ix+XMSAMPLE.cropperiodoffset),a
	ld (ix+XMSAMPLE.cropperiodoffset+1),a
	ld h,a
	ld l,a
	ld (.consumedlow),hl
	ld (.consumedhigh),a
	inc a
	ld (ix+XMSAMPLE.cropstep),a
;file data size, ModPlug ADPCM has a 16-byte table and 4 bits per frame
	ld hl,(iy+XMSAMPLEHEADER.length)
	ld de,(iy+XMSAMPLEHEADER.length+2)
	ld a,(iy+XMSAMPLEHEADER.packing)
	cp XMADPCMPACKING
	jr nz,.setdatasize
	ld bc,1
	add hl,bc
	jr nc,$+3
	inc de
	srl d
	rr e
	rr h
	rr l
	ld bc,16
	add hl,bc
	jr nc,$+3
	inc de
	ld (.datasizelow),hl
	ld (.datasizehigh),de
	jp .skipdata
.setdatasize
	ld (.datasizelow),hl
	ld (.datasizehigh),de
	ld a,h
	or l
	or d
	or e
	ret z
	bit XMSAMPLESTEREOBIT,(iy+XMSAMPLEHEADER.type)
	jp nz,.skipdata
	ld a,(xminfo.samplenum)
	cp XMMAXSAMPLES
	jp nc,.skipdata
	inc a
	ld (xminfo.samplenum),a
	add a,XMFIRSTRAMWAVE-1
	ld (.wavenumber),a
	ld a,d
	or a
	jp nz,.skipdata
;clamp the loop to the sample
	ld a,(iy+XMSAMPLEHEADER.type)
	and XMLOOPMASK
	jr z,.width
	ld hl,(iy+XMSAMPLEHEADER.loopstart)
	ld de,(iy+XMSAMPLEHEADER.loopstart+2)
	call .clamptolength
	ld (iy+XMSAMPLEHEADER.loopstart),hl
	ld (iy+XMSAMPLEHEADER.loopstart+2),de
	ld a,l
	add a,(iy+XMSAMPLEHEADER.looplength)
	ld l,a
	ld a,h
	adc a,(iy+XMSAMPLEHEADER.looplength+1)
	ld h,a
	ld a,e
	adc a,(iy+XMSAMPLEHEADER.looplength+2)
	ld e,a
	ld a,d
	adc a,(iy+XMSAMPLEHEADER.looplength+3)
	ld d,a
	call c,.loadlength
	call nc,.clamptolength
;from here on looplength holds the loop end
	ld (iy+XMSAMPLEHEADER.looplength),hl
	ld (iy+XMSAMPLEHEADER.looplength+2),de
.width
	ld a,0xc9 ;ret
	ld hl,xmflushmirror.reverse8
	ld de,XMMIRRORBUFFERSIZE
	bit XMSAMPLE16BITBIT,(iy+XMSAMPLEHEADER.type)
	jr z,.setwidth
	xor a ;nop
	ld hl,xmflushmirror.reverse16
	ld d,XMMIRRORBUFFERSIZE/2/256
.setwidth
	ld (.tobytesop),a
	ld (xmwritelastframe.second),a
	ld (xmflushmirror.reverse),hl
	ld (.chunkframes),de
	or a
	jr nz,.inframes
;bytes to frames, the top bytes are 0 now
	push iy
	pop hl
	inc hl
	inc hl
	ld b,3
.frameshiftloop
	srl (hl)
	dec hl
	rr (hl)
	dec hl
	rr (hl)
	ld de,XMSAMPLEHEADER.loopstart+2
	add hl,de
	djnz .frameshiftloop
.inframes
	ld hl,.uploadstraight
	ld (.uploadmode),hl
	ld a,(iy+XMSAMPLEHEADER.type)
	and XMLOOPMASK
	jr z,.oneshot
	ld b,a
	ld a,(iy+XMSAMPLEHEADER.loopstart)
	sub (iy+XMSAMPLEHEADER.looplength)
	ld a,(iy+XMSAMPLEHEADER.loopstart+1)
	sbc a,(iy+XMSAMPLEHEADER.looplength+1)
	ld a,(iy+XMSAMPLEHEADER.loopstart+2)
	sbc a,(iy+XMSAMPLEHEADER.looplength+2)
	jr nc,.oneshot
	ld l,(iy+XMSAMPLEHEADER.looplength)
	ld h,(iy+XMSAMPLEHEADER.looplength+1)
	ld c,(iy+XMSAMPLEHEADER.looplength+2)
	djnz .pingpong
	ld de,.forwardframes
	ld (.framesmode),de
	jr .straight
.oneshot
	ld de,.oneshotframes
	ld (.framesmode),de
	ld l,(iy+XMSAMPLEHEADER.length)
	ld h,(iy+XMSAMPLEHEADER.length+1)
	ld c,(iy+XMSAMPLEHEADER.length+2)
.straight
	ld de,hl
	ld b,c
	jr .setsourceframes
.pingpong
	ld de,.pingpongframes
	ld (.framesmode),de
	ld de,.uploadpingpong
	ld (.uploadmode),de
;unrolled = 2*loop end-loop start
	ld de,hl
	ld b,c
	ex de,hl
	add hl,hl
	rl b
	ld a,l
	sub (iy+XMSAMPLEHEADER.loopstart)
	ld l,a
	ld a,h
	sbc a,(iy+XMSAMPLEHEADER.loopstart+1)
	ld h,a
	ld a,b
	sbc a,(iy+XMSAMPLEHEADER.loopstart+2)
	ld b,a
	ex de,hl
.setsourceframes
;chl = frames read from the file, bde = unrolled frames
	ld a,c
	cp XMMAXSOURCEFRAMES/65536
	jp nc,.skipdata
	or h
	or l
	jp z,.skipdata
	ld (.sourcelow),hl
	ld a,c
	ld (.sourcehigh),a
;crop step: the unrolled frames must fit 65535 frames
	ex de,hl
	ld c,b
	ld b,1
.steploop
	ld a,c
	or a
	jr z,.computeframes
	inc b
	inc hl
	ld a,h
	or l
	jr z,.steploop
	dec c
	jr .steploop
.computeframes
;b = crop step
	ld a,b
	cp XMMAXCROPSTEP+1
	jp nc,.skipdata
.sourcelow=$+1
	ld hl,0
.sourcehigh=$+1
	ld c,0
	call xmdivide24
	ld (xmwritecroppedframes.groupsleft),hl
	ld (.groupremainder),a
	or a
	jr z,$+3
	inc hl
	ld (.framecount),hl
.framesmode=$+1
	jp 0
.oneshotframes
	ld de,hl
	dec hl
	jr .setframes
.forwardframes
	call .loopstartframe
	ld de,(.framecount)
	dec de
	ld a,e
	cp l
	jr nz,.setframes
	ld a,d
	cp h
	jr nz,.setframes
;loop and end must differ, the last frame is duplicated
	inc de
	jr .setframes
.pingpongframes
	call .loopstartframe
	ex de,hl
	ld hl,(.framecount)
	add hl,hl
	ld a,0
	adc a,a
	or a
	sbc hl,de
	sbc a,0
	jr z,$+5
	inc b
	jr .computeframes
	dec hl
	ex de,hl
.setframes
;hl = loop frame, de = end frame
	ld (.loopframe),hl
	ld (.endframe),de
;the next sample starts at an even address
	ex de,hl
	ld c,0
	inc hl
	ld a,h
	or l
	jr nz,$+3
	inc c
	call .tobytes
.addresslow=$+1
	ld de,0
	add hl,de
.addresshigh=$+1
	ld a,0
	adc a,c
	ld c,a
	cp XMSAMPLEDATAEND/65536
	jr c,.fits
	jp nz,.skipdata
	ld a,h
	or l
	jp nz,.skipdata
.fits
	bit 0,l
	jr z,$+8
	inc hl
	ld a,h
	or l
	jr nz,$+3
	inc c
	ld (.nextaddresslow),hl
	ld a,c
	ld (.nextaddresshigh),a
;the sample stays
	ld (ix+XMSAMPLE.cropstep),b
	ld l,b
	ld h,0
	add hl,hl
	ld de,xmcropperiodoffsets-2
	add hl,de
	ld a,(hl)
	ld (ix+XMSAMPLE.cropperiodoffset),a
	inc hl
	ld a,(hl)
	ld (ix+XMSAMPLE.cropperiodoffset+1),a
	ld a,b
	dec a
	jr nz,.cropped
	ld hl,xmwriteframes8
	ld de,hl
	bit XMSAMPLE16BITBIT,(iy+XMSAMPLEHEADER.type)
	jr z,.setengine
	ld hl,xmwriteframes16
	ld de,xmwritebufferedframes16
	jr .setengine
.cropped
.groupremainder=$+1
	ld c,0
	call xmsetcropstep
	ld hl,xmwritecroppedframes
	ld de,hl
.setengine
	ld (xmwriteframes.engine),hl
	ld (xmwritebufferedframes.engine),de
.wavenumber=$+1
	ld a,0
	ld (ix+XMSAMPLE.wavenumber),a
	sub XMFIRSTRAMWAVE
	ld l,a
	ld h,0
	add hl,hl
	add hl,hl
	ld de,hl
	add hl,hl
	add hl,de
	ld de,xmwaveheaderbuffer
	add hl,de
	ld a,(.addresshigh)
	bit XMSAMPLE16BITBIT,(iy+XMSAMPLEHEADER.type)
	jr z,$+4
	or 0x80
	ld (hl),a
	inc hl
	ld a,(.addresslow+1)
	ld (hl),a
	inc hl
	ld a,(.addresslow)
	ld (hl),a
	inc hl
	ld de,(.loopframe)
	ld (hl),d
	inc hl
	ld (hl),e
	inc hl
	ld de,(.endframe)
	ld a,d
	cpl
	ld (hl),a
	inc hl
	ld a,e
	cpl
	ld (hl),a
	inc hl
	ex de,hl
	ld hl,xmwaveheadertail
	ld bc,MOONWAVEHEADERSIZE-7
	ldir
	ld hl,(.sourcelow)

	ld a,(.sourcehigh)
	ld c,a
	call .tobytes
	ld (.consumedlow),hl
	ld a,c
	ld (.consumedhigh),a
	ld hl,(.addresslow)
	ld a,(.addresshigh)
	ld d,a
	call xmsetwaveaddress
	xor a
	ex af,af'
	ld ix,0
	ld iy,0x8000
.uploadmode=$+1
	jp 0
.uploadstraight
	ld hl,0
	call xmsetbufferstore
	ld hl,(xmreadbytes.address)
.framecount=$+1
	ld bc,0
	call xmwriteframes
	ld (xmreadbytes.address),hl
.endframe=$+1
	ld hl,0
	ld de,(.framecount)
	or a
	sbc hl,de
	call z,xmwritelastframe
	jr .uploaddone
.uploadpingpong
;the loop is written forward and kept in the buffer, each chunk is then written mirrored after the loop
	ld hl,(.loopframe)
	ld c,0
	call .tobytes
	ld (xmflushmirror.positionlow),hl
	ld a,c
	ld (xmflushmirror.positionhigh),a
	ld hl,(.framecount)
	ld c,0
	add hl,hl
	rl c
	call .tobytes
	ld de,(.addresslow)
	add hl,de
	ld a,(.addresshigh)
	adc a,c
	ld (xmflushmirror.mirrorendlow),hl
	ld (xmflushmirror.mirrorendhigh),a
	ld hl,0
	call xmsetbufferstore
.loopframe=$+1
	ld bc,0
	ld hl,(xmreadbytes.address)
	ld a,b
	or c
	call nz,xmwriteframes
	ld (xmreadbytes.address),hl
	ld hl,XMSTOREFRAMEOPS
	call xmsetbufferstore
	ld a,(xmmirrorbufferpage)
	SETPGC000
	ld hl,(.framecount)
	ld de,(.loopframe)
	or a
	sbc hl,de
.chunkloop
.chunkframes=$+1
	ld bc,0
	or a
	sbc hl,bc
	jr nc,$+8
	add hl,bc
	ld bc,hl
	ld hl,0
	ld (.framesleft),hl
	ld hl,(xmreadbytes.address)
	ld de,0xc000
	call xmwritebufferedframes
	call xmflushmirror
	ld (xmreadbytes.address),hl
.framesleft=$+1
	ld hl,0
	ld a,h
	or l
	jr nz,.chunkloop
.uploaddone
	ld de,0x1002
	call opl4writewave
.nextaddresslow=$+1
	ld hl,0
	ld (.addresslow),hl
.nextaddresshigh=$+1
	ld a,0
	ld (.addresshigh),a
;skip the file data the upload didn't read
.skipdata
.datasizelow=$+1
	ld hl,0
.datasizehigh=$+1
	ld de,0
.consumedlow=$+1
	ld bc,0
	or a
	sbc hl,bc
	ex de,hl
.consumedhigh=$+1
	ld bc,0
	sbc hl,bc
	ex de,hl
	jp xmskipbytes
.clamptolength
;dehl = byte offset
;out: dehl = min(offset, sample length)
	ld a,l
	sub (iy+XMSAMPLEHEADER.length)
	ld a,h
	sbc a,(iy+XMSAMPLEHEADER.length+1)
	ld a,e
	sbc a,(iy+XMSAMPLEHEADER.length+2)
	ld a,d
	sbc a,(iy+XMSAMPLEHEADER.length+3)
	ret c
.loadlength
	ld hl,(iy+XMSAMPLEHEADER.length)
	ld de,(iy+XMSAMPLEHEADER.length+2)
	ret
.loopstartframe
;b = crop step
;out: hl = loop start frame after cropping
	ld l,(iy+XMSAMPLEHEADER.loopstart)
	ld h,(iy+XMSAMPLEHEADER.loopstart+1)
	ld c,(iy+XMSAMPLEHEADER.loopstart+2)
	jp xmdivide24
.tobytes
;chl = frame count
;out: chl = byte count
.tobytesop
	ret
	add hl,hl
	rl c
	ret

xmsetcropstep
;b = crop step > 1
;c = source frames in the last group, 0 if every group is full
;iy = sample header
	ld a,b
	ld (xmwritecroppedframes.step),a
	ld (xmcropdivide.divisor),a
	ld (xmcropdivide.divisor2),a
	sub c
	ld (xmaveragelastgroup.padding),a
	ld a,c
	ld (xmaveragelastgroup.remainder),a
	xor a
	ld (xmaveragegroup.padding),a
	ld hl,xmreadframe8
	ld a,xmwritecroppedframes.lowbyteend-xmwritecroppedframes.lowbyte
	bit XMSAMPLE16BITBIT,(iy+XMSAMPLEHEADER.type)
	jr z,.setwidth
	ld hl,xmreadframe16
	xor a
.setwidth
	ld (xmaverage2frames.readfirst),hl
	ld (xmaverage2frames.readsecond),hl
	ld (xmaveragegroup.reader),hl
	ld (xmwritecroppedframes.width),a
	ld hl,xmaveragegroup
	ld a,b
	cp 2
	jr nz,$+5
	ld hl,xmaverage2frames
	ld (xmwritecroppedframes.average),hl
	ld a,b
	ld hl,xmcropdivide.longdivision
	dec a
	and b
	jr nz,.setmethod
	ld a,b
	ld c,-1
	inc c
	rra
	jr nc,$-2
	ld a,c
	ld (xmcropdivide.shiftcount),a
	ld hl,xmcropdivide.shift
.setmethod
	ld (xmcropdivide.method),hl
	ret

xmsetbufferstore
;hl = XMSTOREFRAMEOPS to keep the written frames in the mirror buffer, 0 not to
	ld (xmwriteframes8.store),hl
	ld (xmwritecroppedframes.storehigh),hl
	ld (xmwritecroppedframes.storelow),hl
	ret

xmsetwaveaddress
;dhl = wave memory address
;out: the data register is selected for writing
	ld b,d
	ld de,0x1002
	call opl4writewave
	ld d,b
	call opl4setmemoryaddress
	ld de,0x1102
	call opl4writewave
	opl4_wait
	ld a,6
	out (MOON_WREG),a
	ret

xmwriteframes
;bc = frame count > 0
;hl = file data address
;out: hl advanced
.engine=$+1
	jp 0

xmwritebufferedframes
;bc = frame count > 0
;hl = file data address
;de = mirror buffer address
;out: hl and de advanced
.engine=$+1
	jp 0

xmwriteframes8
;a' = delta accumulator
	ld (.framesleft),bc
;the frames up to the end of the file buffer go without a buffer test each
.chunk
	bit 6,h
	call nz,xmloadfiledata
	xor a
	sub l
	ld c,a
	ld a,0xc0
	sbc a,h
	ld b,a
	push hl
.framesleft=$+1
	ld hl,0
	or a
	sbc hl,bc
	jr nc,.setframesleft
	add hl,bc
	ld bc,hl
	ld hl,0
.setframesleft
	ld (.framesleft),hl
	pop hl
	ld a,c
	dec bc
	inc b
	ld c,b
	ld b,a
.loop
	opl4_wait
	ex af,af'
	add a,(hl)
	inc hl
	out (MOON_WDAT),a
.store
	ld (de),a
	inc de
	ex af,af'
	djnz .loop
	dec c
	jr nz,.loop
	ld a,(.framesleft)
	ld c,a
	ld a,(.framesleft+1)
	or c
	jr nz,.chunk
	ex af,af'
	ld (xmwritelastframe.frame+1),a
	ex af,af'
	ret

xmwriteframes16
;ix = delta accumulator
	ld de,ix
	ld a,c
	dec bc
	inc b
	ld c,b
	ld b,a
.loop
	bit 6,h
	call nz,xmloadfiledata
	ld a,e
	add a,(hl)
	ld e,a
	inc hl
	bit 6,h
	call nz,xmloadfiledata
	ld a,d
	adc a,(hl)
	ld d,a
	inc hl
	opl4_wait
	ld a,d
	out (MOON_WDAT),a
	opl4_wait
	ld a,e
	out (MOON_WDAT),a
	djnz .loop
	dec c
	jr nz,.loop
	ld ix,de
	ld (xmwritelastframe.frame),de
	ret

xmwritebufferedframes16
;ix = delta accumulator
	ld a,c
	dec bc
	inc b
	ld c,b
	ld b,a
.loop
	bit 6,h
	call nz,xmloadfiledata
	ld a,ixl
	add a,(hl)
	ld ixl,a
	inc hl
	bit 6,h
	call nz,xmloadfiledata
	ld a,ixh
	adc a,(hl)
	ld ixh,a
	inc hl
	opl4_wait
	ld a,ixh
	out (MOON_WDAT),a
	ld (de),a
	inc de
	opl4_wait
	ld a,ixl
	out (MOON_WDAT),a
	ld (de),a
	inc de
	djnz .loop
	dec c
	jr nz,.loop
	ld (xmwritelastframe.frame),ix
	ret

xmwritecroppedframes
;bc = frame count > 0
;hl = file data address
;de = mirror buffer address
;iy = delta accumulator plus 0x8000, 8-bit frames in its high byte
;out: hl and de advanced
;frames come from full groups while they last, then from the partial last group
	push bc
	push de
	exx
	pop de
	pop bc
.groupsleft=$+1
	ld hl,0
	or a
	sbc hl,bc
	jr nc,.setgroupsleft
	add hl,bc
	ld bc,hl
	ld hl,.lastframe
	ld (.afterframes),hl
	ld hl,0
.setgroupsleft
	ld (.groupsleft),hl
	exx
	ld de,iy
	exx
;frame count and buffer address are in bc' and de', the accumulator in de
	ld a,b
	or c
	jr z,.checklast
.frames
	ld a,c
	dec bc
	inc b
	ld c,b
	ld b,a
.frameloop
	exx
.step=$+1
	ld b,0
.average=$+1
	call 0
	ld a,b
	xor 0x80
	ld b,a
	opl4_wait
	ld a,b
	out (MOON_WDAT),a
	exx
.storehigh
	ld (de),a
	inc de
	exx
.width=$+1
	jr .lowbyte ;to .lowbyteend for 8-bit samples
.lowbyte
	opl4_wait
	ld a,c
	out (MOON_WDAT),a
	exx
.storelow
	ld (de),a
	inc de
	exx
.lowbyteend
	exx
	djnz .frameloop
	dec c
	jr nz,.frameloop
.checklast
.afterframes=$+1
	jp .done
.lastframe
	ld hl,.done
	ld (.afterframes),hl
	ld hl,xmaveragelastgroup
	ld (.average),hl
	ld bc,1
	jr .frames
.done
	exx
	ld iy,de
	ld (xmwritelastframe.frame),bc
	exx
	push de
	exx
	pop de
	ret

xmaverage2frames
;de = delta accumulator
;out: bc = mean of the next two source frames plus 0x8000
.readfirst=$+1
	call 0
	ld b,d
	ld c,e
.readsecond=$+1
	call 0
	ld a,c
	add a,e
	ld c,a
	ld a,b
	adc a,d
	rra
	ld b,a
	rr c
	ret

xmaveragelastgroup
;de = delta accumulator
;out: bc = mean of the remaining source frames, the last one repeated to fill the group
.remainder=$+1
	ld b,0
.padding=$+1
	ld a,0
	ld (xmaveragegroup.padding),a

xmaveragegroup
;b = source frames to read
;de = delta accumulator
;out: bc = floor of the mean of the crop step frames plus 0x8000
	ld ix,0
	ld c,0
.readloop
.reader=$+1
	call 0
	add ix,de
	jr nc,$+3
	inc c
	djnz .readloop
.padding=$+1
	ld b,0
	inc b
	jr .padtest
.padloop
	add ix,de
	jr nc,$+3
	inc c
.padtest
	djnz .padloop
	ld (.filedata),hl
	push ix
	pop hl
	ld a,c
	call xmcropdivide
	ld b,h
	ld c,l
.filedata=$+1
	ld hl,0
	ret

xmreadframe8
;d = delta accumulator plus 0x80
;out: d = next source frame plus 0x80
	bit 6,h
	call nz,xmloadfiledata
	ld a,d
	add a,(hl)
	ld d,a
	inc hl
	ret

xmreadframe16
;de = delta accumulator plus 0x8000
;out: de = next source frame plus 0x8000
	bit 6,h
	call nz,xmloadfiledata
	ld a,e
	add a,(hl)
	ld e,a
	inc hl
	bit 6,h
	call nz,xmloadfiledata
	ld a,d
	adc a,(hl)
	ld d,a
	inc hl
	ret

xmcropdivide
;ahl = sum of crop step frames
;out: hl = sum/crop step
.method=$+1
	jp 0
.longdivision
	ld b,16
.divisionloop
	add hl,hl
	rla
.divisor=$+1
	cp 0
	jr c,$+5
.divisor2=$+1
	sub 0
	inc l
	djnz .divisionloop
	ret
.shift
.shiftcount=$+1
	ld b,0
	srl a
	rr h
	rr l
	djnz $-6
	ret
xmwritelastframe
;h = the first byte of the frame, l = the second byte of a 16-bit frame
.frame=$+1
	ld hl,0
	opl4_wait
	ld a,h
	out (MOON_WDAT),a
.second
	ret
	opl4_wait
	ld a,l
	out (MOON_WDAT),a
	ret

xmflushmirror
;de = mirror buffer end
;hl = file data address, kept
;writes the buffer last frame first at its mirrored position, then continues after the buffered frames
	ld (.filedata),hl
	ld hl,0x10000-0xc000
	add hl,de
	ld (.bytecount),hl
.positionlow=$+1
	ld de,0
	add hl,de
.positionhigh=$+1
	ld a,0
	adc a,0
	ld (.positionlow),hl
	ld (.positionhigh),a
	ld c,a
	ex de,hl
.mirrorendlow=$+1
	ld hl,0
	or a
	sbc hl,de
.mirrorendhigh=$+1
	ld a,0
	sbc a,c
	ld d,a
	call xmsetwaveaddress
.bytecount=$+1
	ld bc,0
	ld hl,0xc000
	add hl,bc
.reverse=$+1
	jp 0
.reverse8
	ld a,c
	dec bc
	inc b
	ld c,b
	ld b,a
.reverse8loop
	dec hl
	opl4_wait
	ld a,(hl)
	out (MOON_WDAT),a
	djnz .reverse8loop
	dec c
	jr nz,.reverse8loop
	jr .forward
.reverse16
	srl b
	rr c
	ld a,c
	dec bc
	inc b
	ld c,b
	ld b,a
.reverse16loop
	dec hl
	dec hl
	opl4_wait
	ld a,(hl)
	out (MOON_WDAT),a
	inc hl
	opl4_wait
	ld a,(hl)
	out (MOON_WDAT),a
	dec hl
	djnz .reverse16loop
	dec c
	jr nz,.reverse16loop
.forward
	ld de,(.positionlow)
	ld hl,(xmloadsample.addresslow)
	add hl,de
	ld a,(.positionhigh)
	ld e,a
	ld a,(xmloadsample.addresshigh)
	adc a,e
	ld d,a
	call xmsetwaveaddress
.filedata=$+1
	ld hl,0
	ret

xmwaveheadertail
	db 0x00 ;LFO, VIB
	db 0xf0 ;AR, D1R
	db 0xff ;DL, D2R
	db 0x0f ;rate correction, RR
	db 0x00 ;AM
	assert $-xmwaveheadertail == MOONWAVEHEADERSIZE-7

xmcropperiodoffsets
;round(768*log2(crop step))
	dw 0,768,1217,1536,1783,1985,2156,2304,2435,2551,2657,2753,2842,2924,3000,3072
	dw 3139,3203,3262,3319,3373,3425,3474,3521,3566,3610,3652,3692,3731,3768,3805,3840
	assert ($-xmcropperiodoffsets)/2 == XMMAXCROPSTEP

xmamigaperiods
;the reference's Amiga period table
	dw 907,900,894,887,881,875,868,862,856,850,844,838,832,826,820,814
	dw 808,802,796,791,785,779,774,768,762,757,752,746,741,736,730,725
	dw 720,715,709,704,699,694,689,684,678,675,670,665,660,655,651,646
	dw 640,636,632,628,623,619,614,610,604,601,597,592,588,584,580,575
	dw 570,567,563,559,555,551,547,543,538,535,532,528,524,520,516,513
	dw 508,505,502,498,494,491,487,484,480,477,474,470,467,463,460,457
	dw 453,450,447,443,440,437,434,431,428
	assert $-xmamigaperiods == 105*2

;the period mode's code addresses and limits, as (address, value) pairs copied by xmload
xmlinearperiodsettings
	dw xmwritevoices.periodindex,xmlinearperiodindex
	dw xmrealnoteperiod.calc,xmlinearnoteperiod
	dw xmarpeggio.calc,xmlineararpeggioperiod
	dw xmclampperiodmin.min,XMLINEARMINPERIOD
	dw xmclampperiodmax.max,XMLINEARMAXPERIOD
XMPERIODSETTINGS = ($-xmlinearperiodsettings)/4
xmamigaperiodsettings
	dw xmwritevoices.periodindex,xmamigaperiodindex
	dw xmrealnoteperiod.calc,xmamiganoteperiod
	dw xmarpeggio.calc,xmamigaarpeggioperiod
	dw xmclampperiodmin.min,XMAMIGAMINPERIOD
	dw xmclampperiodmax.max,XMAMIGAMAXPERIOD
	assert $-xmamigaperiodsettings == XMPERIODSETTINGS*4 ;xmload copies either table with one count

xmvibratosine
;the reference's sine from 0 to 90 degrees, 128 steps per half wave
	db 0,2,3,5,6,8,9,11,12,14,16,17,19,20,22,23
	db 24,26,27,29,30,32,33,34,36,37,38,39,41,42,43,44
	db 45,46,47,48,49,50,51,52,53,54,55,56,56,57,58,59
	db 59,60,60,61,61,62,62,62,63,63,63,64,64,64,64,64
	db 64
	assert $-xmvibratosine == 65 ;xmvibrato mirrors the phase around entry 64, the entries times 15 fit in 10 bits

;the reference's volume steps of the multi retrigger, 6, 7, 14 and 15 multiply instead
xmretrigsteps
	db 0,-1,-2,-4,-8,-16,0,0,0,1,2,4,8,16,0,0

xmcheckheader
;out: zf=1 if the header is supported, zf=0 otherwise
	ld hl,xmheader.idtext
	ld de,xmidtextstr
	ld b,XMHEADER.modulename
.idloop
	ld a,(de)
	cp (hl)
	jr nz,.unsupported
	inc de
	inc hl
	djnz .idloop
	ld hl,(xmheader.version)
	ld de,XMVERSION
	sub hl,de
	jr nz,.unsupported
	ld a,(xmheader.channelnum+1)
	ld hl,xmheader.instrumentnum+1
	or (hl)
	jr nz,.unsupported
	ld a,(xmheader.channelnum)
	dec a
	cp XMMAXCHANNELS
	jr nc,.unsupported
	ld a,(xmheader.instrumentnum)
	cp XMMAXINSTRUMENTS+1
	jr nc,.unsupported
	ld hl,(xmheader.patternnum)
	ld de,XMMAXPATTERNS+1
	sub hl,de
	jr nc,.unsupported
	xor a
	ret
.unsupported
	ld hl,xmunsupportederrorstr
xmseterror
;hl = error string
;out: zf=0
	ld (ERRORSTRINGADDR),hl
	or 1
	ret

xmunload
	call opl4mute
xmfree
;out: zf=0
	ld hl,xminfo.instrumentpagenum
	ld a,(hl)
	ld (hl),0
	or a
	jp z,memorystreamfree
	ld b,a
.pagefreeloop
	inc hl
	ld e,(hl)
	push bc
	push hl
	OS_DELPAGE
	pop hl
	pop bc
	djnz .pagefreeloop
	jp memorystreamfree

xmplay
;out: zf=1 if the song has ended
	call modwaittimer
;the previous tick's values go out right after the timer, so every tick writes at the same moment
	call xmwritevoices
	ld hl,xmplayer.speedstep
	dec (hl)
	jp nz,.tn
	ld a,(xmplayer.patterndelay)
	or a
	jr z,.readrow
	dec a
	ld (xmplayer.patterndelay),a
	jp .setspeedstep
.readrow
	ld hl,(xmplayer.nextstepindex)
	ld (xmplayer.patternstepindex),hl
.prefetched=$+1
	ld a,0
	or a
	call z,xmreadstepdata
	xor a
	ld (.prefetched),a
;the buffer just read holds the row, the other one takes the next row
	ld de,(xmreadstepdata.buffer)
	ld hl,(.stepdata)
	ld (xmreadstepdata.buffer),hl
	ld (.stepdata),de
	ld ix,de
	ld a,(xmplayer.patterntableindex)
	inc a
	ld (xmsetnextrow.position),a
	xor a
	ld (xmsetnextrow.row),a
	ld iy,xmplayer.channels
	ld a,(xminfo.voicenum)
.t0loop
	push af
	ld a,(ix+XMSTEPDATA.extendedcommand)
	inc a
	jr nz,.cell
;an empty cell only resets the output volume and the effect period
	ld a,(iy+XMCHANNEL.volume)
	ld (iy+XMCHANNEL.outputvolume),a
	ld hl,(iy+XMCHANNEL.period)
	ld (iy+XMCHANNEL.effectperiod),hl
	jr .nextvoice
.cell
	ld a,(ix+XMSTEPDATA.effectcommand)
	cp 14
	jr nz,.startnote
	call xmnotedelayed
	jr z,.delayed
.startnote
	ld a,(ix+XMSTEPDATA.note)
	or a
	call nz,xmnewnote
	ld a,(ix+XMSTEPDATA.instrument)
	or a
	call nz,xmsetinstrument
	jr .started
;the note and the instrument start at the delay's tick, which retriggers the last note without one
.delayed
	ld a,(ix+XMSTEPDATA.note)
	or a
	jr z,.started
	ld (iy+XMCHANNEL.lastnote),a
.started
;tremolo and tremor keep the output volume of the last tick
	ld a,(ix+XMSTEPDATA.effectcommand)
	cp 7
	jr z,.keepvolume
	cp 29
	jr z,.keepvolume
	ld a,(iy+XMCHANNEL.volume)
	ld (iy+XMCHANNEL.outputvolume),a
.keepvolume
;a started note has set the effect period, vibrato and tone porta (effects 3-6, volume column B and F) keep it
	ld a,(iy+XMCHANNEL.trigger)
	or a
	jr nz,.keepperiod
	ld a,(ix+XMSTEPDATA.effectcommand)
	sub 3
	cp 4
	jr c,.keepperiod
	ld a,(ix+XMSTEPDATA.volume)
	and 0xb0
	cp 0xb0
	jr z,.keepperiod
	ld hl,(iy+XMCHANNEL.period)
	ld (iy+XMCHANNEL.effectperiod),hl
.keepperiod
	call xmhandlevolumecolumnT0
	call xmhandlecommandT0
.nextvoice
	ld de,XMSTEPDATA
	add ix,de
	ld e,XMCHANNEL
	add iy,de
	pop af
	dec a
	jp nz,.t0loop
;the channels without a voice play only the effects that act on the whole song
.extrachannels=$+1
	ld a,0
	or a
	jr z,.extradone
	ld iy,xmplayer.extrapatternloops-XMCHANNEL.patternloopstart
.extraloop
	push af
	call xmglobaleffectT0
	ld de,XMSTEPDATA
	add ix,de
	ld e,XMCHANNEL.patternloopcount+1-XMCHANNEL.patternloopstart
	add iy,de
	pop af
	dec a
	jr nz,.extraloop
.extradone
	call xmsetnextrow
;a speed set on this row already applies to it
.setspeedstep
	xor a
	ld (xmarpeggio.tick),a
	ld (xmplayer.tick),a
	ld a,(xmplayer.speed)
	ld (xmplayer.speedstep),a
	jr .updatevoices
.tn
	ld hl,xmplayer.tick
	inc (hl)
	ld hl,xmarpeggio.tick
	ld a,(hl)
	inc a
	cp 3
	jr c,$+3
	xor a
	ld (hl),a
.stepdata=$+2
	ld ix,xmplayer.stepdatabuffer
	ld iy,xmplayer.channels
	ld a,(xminfo.voicenum)
.tnloop
	push af
	ld a,(ix+XMSTEPDATA.extendedcommand)
	inc a
	jr z,.nexttnvoice
	call xmhandlevolumecolumnTN
	call xmhandlecommandTN
.nexttnvoice
	ld de,XMSTEPDATA
	add ix,de
	ld e,XMCHANNEL
	add iy,de
	pop af
	dec a
	jr nz,.tnloop
.extratnchannels=$+1
	ld a,0
	or a
	jr z,.extratndone
.extratnloop
	push af
	ld a,(ix+XMSTEPDATA.effectcommand)
	cp 17
	call z,xmhandlecommandTN
	ld de,XMSTEPDATA
	add ix,de
	pop af
	dec a
	jr nz,.extratnloop
.extratndone
;the next row is read on the last tick of this one, the row and its pattern delay are known by then
	ld a,(xmplayer.speedstep)
	dec a
	jr nz,.updatevoices
	ld a,(xmplayer.patterndelay)
	or a
	jr nz,.updatevoices
	call xmreadstepdata
	ld a,1
	ld (.prefetched),a
.updatevoices
	call xmupdatevoices
.playing=$+1
	ld a,1
	or a
	ret

xmreadstepdata
;out: the step data buffer that isn't the row's filled, memory stream at the next row
	ld a,(memorystreamcurrentpage)
	SETPG8000
.cellcount=$+1
	ld b,0
	inc b
	dec b
	jp z,.empty
.buffer=$+1
	ld de,xmplayer.nextstepdatabuffer
	ld hl,(memorystreamcurrentaddr)
;every field is written, a missing one as 0
.cellloop
	memory_stream_read_byte a
	or a
	jp m,.packed
	ld c,%00011110
	jr .setnote
.packed
	ld c,a
	rrca
	ld a,0
	jr nc,.setnote
	memory_stream_read_byte a
.setnote
	ld (de),a
	inc de
	xor a
	bit 1,c
	jr z,.setinstrument
	memory_stream_read_byte a
.setinstrument
	ld (de),a
	inc de
	xor a
	bit 2,c
	jr z,.setvolume
	memory_stream_read_byte a
.setvolume
	ld (de),a
	inc de
	xor a
	bit 3,c
	jr z,.seteffect
	memory_stream_read_byte a
.seteffect
	ld (de),a
	inc de
	bit 4,c
	jr z,.nodata
	memory_stream_read_byte c
	cp 14
	jr z,.extended
	cp 33
	jr z,.extended
	ld a,c
	ld (de),a
	inc de
	xor a
	ld (de),a
	inc de
	djnz .cellloop
	jr .done
.extended
	ld a,c
	and 15
	ld (de),a
	inc de
	ld a,c
	rrca
	rrca
	rrca
	rrca
	and 15
	ld (de),a
	inc de
	djnz .cellloop
	jr .done
.nodata
	xor a
	ld (de),a
	inc de
;the extended command of an empty cell is 0xff, it is read only after effect 14 or 33
	ld a,c
	and 0x1f
	sub 1
	sbc a,a
	ld (de),a
	inc de
	dec b
	jp nz,.cellloop
.done
	ld (memorystreamcurrentaddr),hl
	ret
;the rows of an empty pattern have no data
.empty
	ld hl,(.buffer)
	ld de,hl
	inc de
	ld bc,XMSTEPDATA*XMMAXCHANNELS-1
	ld (hl),0
	ldir
	ret

xmsetnextrow
;out: memory stream and next step indices at the row that follows the current one
.jump=$+1
	ld a,0
	or a
	jr nz,.setstep
	ld a,(xmplayer.patternstepindex)
.lastrow=$+1
	cp 0
	jr z,.setstep
	inc a
	ld (xmplayer.nextstepindex),a
	ret
.setstep
	xor a
	ld (.jump),a
.position=$+1
	ld a,0
.row=$+1
	ld c,0
xmsetnextstep
;a = order position
;c = row
;out: memory stream at the row, next step indices set
	ld b,a
	ld a,(xminfo.songlength)
	dec a
	cp b
	ld a,b
	jr nc,$+5
	ld a,(xminfo.restartposition)
	ld (xmplayer.nexttableindex),a
	get_array_value a,xminfo.patternordertable
	ld e,a
	get_array_value a,xminfo.patternrows
	ld (xmsetnextrow.lastrow),a
;a row past the end of the pattern becomes row 0
	cp c
	jr nc,$+4
	ld c,0
	ld a,c
	ld (xmplayer.nextstepindex),a
	ld l,e
	ld h,0
	ld d,h
	add hl,hl
	add hl,de
	ld de,xminfo.patternpositions
	add hl,de
	ld a,(hl)
	inc hl
	ld b,(hl)
	inc hl
	ld e,(hl)
	ld l,a
	ld h,b
	ld a,e
	inc a
	jr z,.emptypattern
	ld a,(xminfo.channelnum)
	ld (xmreadstepdata.cellcount),a
	push bc
	call memorystreamseek
	pop bc
	ld a,c
	or a
	ret z
;skip rows from the pattern start
	ld b,a
.rowloop
	ld a,(xminfo.channelnum)
	ld c,a
.cellloop
	memory_stream_read_byte a
	cp 0x80
	jr z,.nextcell
	ld e,4
	or a
	jp p,.skipbytes
	and 0x1f
	add a,xmpackedcellsizes%256
	ld e,a
	adc a,xmpackedcellsizes/256
	sub e
	ld d,a
	ld a,(de)
	ld e,a
.skipbytes
	ld d,0
	add hl,de
;past the page end the stream goes on in the next page
	bit 6,h
	jr z,.nextcell
	ld de,hl
	call memorystreamnextpage
	ex de,hl
	res 6,h
.nextcell
	dec c
	jr nz,.cellloop
	djnz .rowloop
	ld (memorystreamcurrentaddr),hl
	ret
.emptypattern
	xor a
	ld (xmreadstepdata.cellcount),a
	ret

xmpackedcellsizes
;the bytes after the first one of a packed cell, one per flag in bits 0-4
	db 0,1,1,2,1,2,2,3,1,2,2,3,2,3,3,4,1,2,2,3,2,3,3,4,2,3,3,4,3,4,4,5

xmnotedelayed
;ix = step data
;out: zf=1 if a note delay holds the row's note back
	ld a,(ix+XMSTEPDATA.effectcommand)
	cp 14
	ret nz
	ld a,(ix+XMSTEPDATA.extendedcommand)
	cp 13
	ret nz
	ld a,(ix+XMSTEPDATA.effectdata)
	cp 1
	sbc a,a
	ret

xmnewnote
;ix = step data
;iy = channel data
;a = note
	ld (iy+XMCHANNEL.lastnote),a
	ld c,a
	ld a,(ix+XMSTEPDATA.instrument)
	or a
	jr z,$+5
	ld (iy+XMCHANNEL.instrument),a
	ld a,c
	cp XMKEYOFFNOTE
	jp nc,xmkeyoff
	ld (.note),a
	ld a,(ix+XMSTEPDATA.effectcommand)
	cp 3
	jp z,.toneporta
	cp 5
	jp z,.toneporta
	ld a,(ix+XMSTEPDATA.volume)
	and 0xf0
	cp 0xf0
	jp z,.toneporta
	ld (iy+XMCHANNEL.toneporta),0
;an instrument or keymap entry without a sample leaves the playing note alone, as in the reference
	ld a,(iy+XMCHANNEL.instrument)
	cp (iy+XMCHANNEL.pointedinstrument)
	jr nz,.newinstrument
	ld a,(iy+XMCHANNEL.instrumentpage)
	ld l,(iy+XMCHANNEL.instrumentaddr)
	ld h,(iy+XMCHANNEL.instrumentaddr+1)
	jr .mapinstrument
.newinstrument
	dec a
	ld hl,xminfo.instrumentnum
	cp (hl)
	jp nc,.nosample
	ld e,a
	inc a
	ld (iy+XMCHANNEL.pointedinstrument),a
	ld d,0
	ld hl,xminfo.instrumentpointers
	add hl,de
	add hl,de
	add hl,de
	ld a,(hl)
	inc hl
	ld e,(hl)
	inc hl
	ld d,(hl)
	call xmsetinstrumentpointer
	ex de,hl
.mapinstrument
	call xmmapinstrumentpage
.note=$+1
	ld de,0
	add hl,de
	ld a,(hl)
	sbc hl,de
	cp (hl)
	jr nc,.nosample
	ld de,XMINSTRUMENT
	add hl,de
	add a,a
	add a,a
	add a,a
	ld e,a
	add hl,de
	push hl
	push iy
	pop hl
	ld de,XMCHANNEL.sample
	add hl,de
	ex de,hl
	pop hl
	dup XMSAMPLE
	ldi
	edup
	ld (iy+XMCHANNEL.hassample),1
	ld a,(.note)
	call xmnoteperiod
	ld (iy+XMCHANNEL.period),hl
	ld (iy+XMCHANNEL.effectperiod),hl
	ld (iy+XMCHANNEL.trigger),1
;a dropped sample only stops the last note, its bar goes on falling
	ld a,(iy+XMCHANNEL.sample+XMSAMPLE.wavenumber)
	or a
	jr z,.resetvibrato
	set VISUALIZEREVENTBIT,(iy+XMCHANNEL.visualizerlevel)
	set VISUALIZERNOTEBIT,(iy+XMCHANNEL.visualizerlevel)
.resetvibrato
	ld (iy+XMCHANNEL.multiretrigcount),1
	xor a
	ld (iy+XMCHANNEL.tremorcount),a
	ld (iy+XMCHANNEL.tremorstatus),a
	bit XMVIBRATONORETRIGBIT,(iy+XMCHANNEL.tremolotype)
	jr nz,$+5
	ld (iy+XMCHANNEL.tremolophase),a
	bit XMVIBRATONORETRIGBIT,(iy+XMCHANNEL.vibratotype)
	ret nz
	ld (iy+XMCHANNEL.vibratophase),a
	ret
;the reference slides even without a sample, towards the last target
.toneporta
	ld (iy+XMCHANNEL.toneporta),1
	ld a,(iy+XMCHANNEL.hassample)
	or a
	ret z
	ld a,(.note)
	call xmnoteperiod
	ld (iy+XMCHANNEL.targetperiod),hl
	jr .resetvibrato
.nosample
	ld (iy+XMCHANNEL.hassample),0
	ret

xmnoteperiod
;iy = channel data
;a = note, 1..96
;out: hl = period
	dec a
	ld b,(iy+XMCHANNEL.sample+XMSAMPLE.relativenote)
	add a,b
	bit 7,b
	jr z,.clampnote
	jr c,.clampnote
	xor a
.clampnote
	cp XMMAXREALNOTE+1
	jr c,$+4
	ld a,XMMAXREALNOTE
	ld (iy+XMCHANNEL.note),a
	ld b,(iy+XMCHANNEL.sample+XMSAMPLE.finetune)
	ld (iy+XMCHANNEL.finetune),b
xmrealnoteperiod
;a = real note, 0..118
;b = finetune
;out: hl = period
.calc=$+1
	jp 0

xmlinearnoteperiod
;a = note
;b = finetune
;out: hl = 7680-note*64-finetune/2, the division truncated as in C
	ld h,a
	ld l,0
	srl h
	rr l
	srl h
	rr l
	ex de,hl
	ld a,b
	bit 7,a
	jr z,$+3
	inc a
	sra a
	ld l,a
	add a,a
	sbc a,a
	ld h,a
	add hl,de
	ex de,hl
	ld hl,XMLINEARBASEPERIOD
	sub hl,de
	ret

xmamiganoteperiod
;a = note
;b = finetune
;out: hl = Amiga period as in the reference, (p0*(16-fine)+p1*fine)*2>>octave = (p0*16-(p0-p1)*fine)*2>>octave
	ld c,-1
.octaveloop
	inc c
	sub 12
	jr nc,.octaveloop
	add a,12
	add a,a
	add a,a
	add a,a
	add a,8
	ld e,a
	ld a,b
	sra a
	sra a
	sra a
	sra a
	add a,e
	add a,a
	add a,xmamigaperiods%256
	ld l,a
	adc a,xmamigaperiods/256
	sub l
	ld h,a
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc hl
;neighbouring entries differ by less than 256
	ld a,e
	sub (hl)
	ld l,a
	ld a,b
	and 15
	ld b,a
	xor a
	inc b
	jr .mulnext
.mulloop
	add a,l
.mulnext
	djnz .mulloop
	ex de,hl
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,hl
	ld e,a
	ld d,0
	sub hl,de
	add hl,hl
	ld b,c
	inc b
	jr .shiftnext
.shiftloop
	srl h
	rr l
.shiftnext
	djnz .shiftloop
	ret

xmsetinstrument
;ix = step data
;iy = channel data
;a = instrument
	ld (iy+XMCHANNEL.instrument),a
	ld a,(iy+XMCHANNEL.hassample)
	or a
	jr nz,.sample
	call xmpanningalone
	jr .keyon
.sample
	ld a,(iy+XMCHANNEL.sample+XMSAMPLE.panning)
	call xmsetpanning
	ld a,(iy+XMCHANNEL.sample+XMSAMPLE.volume)
	clamp_volume_in_a
	ld (iy+XMCHANNEL.volume),a
;a key-off note keeps the envelopes released
.keyon
	ld a,(ix+XMSTEPDATA.note)
	cp XMKEYOFFNOTE
	ret nc
xmrestart
;iy = channel data
;out: key on, the fadeout, the auto vibrato and both envelopes start again
	ld (iy+XMCHANNEL.keyon),1
	xor a
	ld (iy+XMCHANNEL.fadeout),a
	ld (iy+XMCHANNEL.fadeout+1),XMFADEOUTSTART/256
	ld (iy+XMCHANNEL.fadeouttotallevel),a
	ld (iy+XMCHANNEL.autovibratophase),a
	ld (iy+XMCHANNEL.autovibratoamount),a
	ld (iy+XMCHANNEL.autovibratoamount+1),a
	ld de,XMCHANNEL.volenvelope
	call xmstartenvelope
	ld de,XMCHANNEL.panenvelope
xmstartenvelope
;iy = channel data
;de = envelope state in the channel data
;out: the state of an event at position 0 with the key on, taken from the instrument, or a seek from the first point
	push iy
	pop hl
	add hl,de
	bit XMENVELOPEONBIT,(hl)
	jr z,.off
	inc hl
	ex de,hl
;de = hold, the fields from there on are written in order
	ld hl,XMENVELOPESTATE.envelope-XMENVELOPESTATE.hold
	add hl,de
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	ld a,(iy+XMCHANNEL.instrumentpage)
	call xmmapinstrumentpage
	ld bc,XMENVELOPE.startcountdown
	add hl,bc
	ld a,(hl)
	or a
	jr z,.seek
	dec hl
	ldi
	ldi
	inc de
	inc de
	ex de,hl
	ld (hl),a
	inc hl
	ld (hl),0
	inc hl
	ld (hl),0
	inc hl
	ex de,hl
	ld bc,XMENVELOPE.points+XMENVELOPEPOINT.value-XMENVELOPE.startcountdown-1
	add hl,bc
	ldi
	ldi
	ldi
	ex de,hl
	ld (hl),e
	inc hl
	ld (hl),d
	ret
;an envelope that is off keeps only the position, an instrument change seeks from it
.off
	xor a
	inc hl
	inc hl
	jr .clearposition
.seek
	ex de,hl
	ld (hl),a
	ld bc,XMENVELOPESTATE.nextpoint+1-XMENVELOPESTATE.hold
	add hl,bc
	ld (hl),a
	ld bc,XMENVELOPESTATE.countdown-XMENVELOPESTATE.nextpoint-1
	add hl,bc
.clearposition
;hl = countdown
	ld (hl),a
	inc hl
	inc hl
	inc hl
	ld (hl),a
	inc hl
	ld (hl),a
	ret

xmmapinstrumentpage
;a = instrument page
;out: the page at 0xc000, xmwritevoices sets .mapped to the period page at the start of each tick
.mapped=$+1
	cp 0
	ret z
	ld (.mapped),a
	SETPGC000
	ret

xmsetinstrumentpointer
;iy = channel data
;a = instrument page
;de = instrument record
;out: a and de kept
	ld (iy+XMCHANNEL.instrumentpage),a
	ld (iy+XMCHANNEL.instrumentaddr),de
	push af
	push de
	call xmmapinstrumentpage
	ex de,hl
	call xmsetinstrumentparams
;with an instrument number xmsetinstrument and a restart follow the note
	ld a,(ix+XMSTEPDATA.instrument)
	or a
	jr nz,.restartfollows
	call xmpanningalone
	call xmreseekenvelopes
.restartfollows
	pop de
	pop af
	ret

xmpanningalone
;iy = channel data
;out: after an instrument change, the target pan of a channel that has no pan envelope comes from the panning alone
	ld a,(iy+XMCHANNEL.panning)
	jp xmsetpanning

xmsetinstrumentparams
;iy = channel data
;hl = instrument record, mapped
;out: the instrument values pass 1 reads copied
	push hl
	ld de,XMINSTRUMENT.volenvelope
	add hl,de
	ld (iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.envelope),hl
	ld a,(hl)
	ld (iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.flags),a
	ld de,XMENVELOPE
	add hl,de
	ld (iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.envelope),hl
	ld a,(hl)
	ld (iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.flags),a
	ld de,XMCHANNEL.autovibratotype
	push iy
	pop hl
	add hl,de
	ex de,hl
	pop hl
	ld bc,XMINSTRUMENT.vibratotype
	add hl,bc
	dup XMINSTRUMENT.vibratosweepstep+2-XMINSTRUMENT.vibratotype
	ldi
	edup
	ret

xmreseekenvelopes
;iy = channel data
;out: pass 1 seeks both envelopes from the position of this tick
	ld a,(iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.pos)
	sub (iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.countdown)
	ld (iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.pos),a
	jr nc,$+5
	dec (iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.pos+1)
	ld a,(iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.pos)
	sub (iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.countdown)
	ld (iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.pos),a
	jr nc,$+5
	dec (iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.pos+1)
	xor a
xmseekenvelopes
;iy = channel data
;a = 0
;out: pass 1 seeks both envelope positions from the first point
	ld (iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.hold),a
	ld (iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.countdown),a
	ld (iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.nextpoint+1),a
	ld (iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.hold),a
	ld (iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.countdown),a
	ld (iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.nextpoint+1),a
	ret

xmvolumeup
;iy = channel data
;a = step
;out: a = volume+step, clamped
	add a,(iy+XMCHANNEL.volume)
	clamp_volume_in_a
	ret

xmvolumedown
;iy = channel data
;a = step
;out: a = volume-step, clamped
	ld b,a
	ld a,(iy+XMCHANNEL.volume)
	sub b
	ret nc
	xor a
	ret

xmkeyoff
;iy = channel data
;without a volume envelope a key-off silences the channel
	xor a
	ld (iy+XMCHANNEL.keyon),a
	res XMENVELOPEHOLDBIT,(iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.hold)
	res XMENVELOPEHOLDBIT,(iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.hold)
	bit XMENVELOPEONBIT,(iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.flags)
	ret nz
xmsetvolume
;iy = channel data
;a = volume
	ld (iy+XMCHANNEL.volume),a
	ld (iy+XMCHANNEL.outputvolume),a
	ret

xmhandlevolumecolumnT0
;ix = step data
;iy = channel data
	ld a,(ix+XMSTEPDATA.volume)
	rrca
	rrca
	rrca
	rrca
	and 15
	ld b,a
	add a,a
	add a,b
	ld (.volumecommandtable),a
.volumecommandtable=$+1
	jr $
	ret : ds 2       ;  0 -
	jp .setvolume    ;  1 [Set volume]
	jp .setvolume    ;  2 [Set volume]
	jp .setvolume    ;  3 [Set volume]
	jp .setvolume    ;  4 [Set volume]
	jp .setvolume    ;  5 [Set volume]
	ret : ds 2       ;  6 [Volume slide down]
	ret : ds 2       ;  7 [Volume slide up]
	jp .finedown     ;  8 [Fine volume slide down]
	jp .fineup       ;  9 [Fine volume slide up]
	jp .vibratospeed ; 10 [Vibrato speed]
	jp .vibratodepth ; 11 [Vibrato]
	jp .setpanning   ; 12 [Set panning]
	ret : ds 2       ; 13 [Panning slide left]
	ret : ds 2       ; 14 [Panning slide right]
;;;;;;;;;;;;;;;;;;;;;;;; 15 [Tone porta]
	ld a,(ix+XMSTEPDATA.volume)
	rlca
	rlca
	rlca
	rlca
	and 0xf0
	ret z
	ld (iy+XMCHANNEL.toneportaspeed),a
	ret
.vibratospeed
	ld a,(ix+XMSTEPDATA.volume)
	rlca
	rlca
	rlca
	rlca
	and 0xf0
	jp xmsetvibrato
.vibratodepth
	ld a,(ix+XMSTEPDATA.volume)
	and 15
	jp xmsetvibrato
.fineup
	ld a,(ix+XMSTEPDATA.volume)
	and 15
	call xmvolumeup
	jp xmsetvolume
.finedown
	ld a,(ix+XMSTEPDATA.volume)
	and 15
	call xmvolumedown
	jp xmsetvolume
;a note delay sets the volume and the panning at its tick
.setvolume
	call xmnotedelayed
	ret z
	ld a,(ix+XMSTEPDATA.volume)
	sub 0x10
	clamp_volume_in_a
	jp xmsetvolume
.setpanning
	call xmnotedelayed
	ret z
xmvolumecolumnpanning
;ix = step data
;iy = channel data
	ld a,(ix+XMSTEPDATA.volume)
	and 15
	ld b,a
	rlca
	rlca
	rlca
	rlca
	or b
	jp xmsetpanning

xmhandlevolumecolumnTN
;ix = step data
;iy = channel data
	ld a,(ix+XMSTEPDATA.volume)
	rrca
	rrca
	rrca
	rrca
	and 15
	ld b,a
	add a,a
	add a,b
	ld (.volumecommandtable),a
.volumecommandtable=$+1
	jr $
	ret : ds 2       ;  0 -
	ret : ds 2       ;  1 [Set volume]
	ret : ds 2       ;  2 [Set volume]
	ret : ds 2       ;  3 [Set volume]
	ret : ds 2       ;  4 [Set volume]
	ret : ds 2       ;  5 [Set volume]
	jp .slidedown    ;  6 [Volume slide down]
	jp .slideup      ;  7 [Volume slide up]
	ret : ds 2       ;  8 [Fine volume slide down]
	ret : ds 2       ;  9 [Fine volume slide up]
	ret : ds 2       ; 10 [Vibrato speed]
	jp xmvibrato     ; 11 [Vibrato]
	ret : ds 2       ; 12 [Set panning]
	jp .panleft      ; 13 [Panning slide left]
	jp .panright     ; 14 [Panning slide right]
	jp xmtoneporta   ; 15 [Tone porta]
.panleft
	ld a,(ix+XMSTEPDATA.volume)
	and 15
	ld b,a
	ld a,(iy+XMCHANNEL.panning)
	sub b
	jr nc,$+3
	xor a
	jp xmsetpanning
.panright
	ld a,(ix+XMSTEPDATA.volume)
	and 15
	add a,(iy+XMCHANNEL.panning)
	jr nc,$+4
	ld a,255
	jp xmsetpanning
.slideup
	ld a,(ix+XMSTEPDATA.volume)
	and 15
	call xmvolumeup
	jp xmsetvolume
.slidedown
	ld a,(ix+XMSTEPDATA.volume)
	and 15
	call xmvolumedown
	jp xmsetvolume

xmglobaleffectT0
;ix = step data
;iy = channel data of a channel without a voice, only its pattern loop fields exist
;out: position jump, pattern break, speed, global volume and its slide, pattern loop and pattern delay done
	ld a,(ix+XMSTEPDATA.effectcommand)
	cp 14
	jr z,.extended
	cp 11
	ret c
	cp 18
	ret nc
	cp 12
	jp nz,xmhandlecommandT0
	ret
.extended
	ld a,(ix+XMSTEPDATA.extendedcommand)
	cp 6
	jp z,xmhandlecommandT0
	cp 14
	ret nz
	jp xmhandlecommandT0

xmhandlecommandT0
;ix = step data
;iy = channel data
	ld a,(ix+XMSTEPDATA.effectcommand)
	cp 34
	ret nc
	ld b,a
	add a,a
	add a,b
	ld (.effectcommandtable),a
.effectcommandtable=$+1
	jr $
	ret : ds 2         ;  0 [Arpeggio]
	jp .effect1        ;  1 [Porta up]
	jp .effect2        ;  2 [Porta down]
	jp .effect3        ;  3 [Tone porta]
	jp .effect4        ;  4 [Vibrato]
	jp xmvolumeslideT0 ;  5 [Tone porta + volume slide]
	jp xmvolumeslideT0 ;  6 [Vibrato + volume slide]
	jp .effect7        ;  7 [Tremolo]
	jp .effect8        ;  8 [Set panning]
	ret : ds 2         ;  9 [Sample offset]
	jp xmvolumeslideT0 ; 10 [Volume slide]
	jp .effectB        ; 11 [Position jump]
	jp .effectC        ; 12 [Set volume]
	jp .effectD        ; 13 [Pattern break]
	jp .effectE        ; 14 [Extended command]
	jp .effectF        ; 15 [Set speed/BPM]
	jp .effectG        ; 16 [Set global volume]
	jp .effectH        ; 17 [Global volume slide]
	ret : ds 2         ; 18 -
	ret : ds 2         ; 19 -
	jp xmkeyoff        ; 20 [Key off]
	jp .effectL        ; 21 [Set envelope position]
	ret : ds 2         ; 22 -
	ret : ds 2         ; 23 -
	ret : ds 2         ; 24 -
	jp .effectP        ; 25 [Panning slide]
	ret : ds 2         ; 26 -
	jp .effectR        ; 27 [Multi retrig]
	ret : ds 2         ; 28 -
	jp .effectT        ; 29 [Tremor]
	ret : ds 2         ; 30 -
	ret : ds 2         ; 31 -
	ret : ds 2         ; 32 -
;;;;;;;;;;;;;;;;;;;;;;;;;; 33 [Extra fine porta]
	ld a,(ix+XMSTEPDATA.extendedcommand)
	dec a
	jr z,.extrafineup
	dec a
	ret nz
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	jr nz,$+5
	ld a,(iy+XMCHANNEL.portadownspeed)
	ld (iy+XMCHANNEL.portadownspeed),a
	ld e,a
	ld d,0
	jp xmslidedown
.extrafineup
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	jr nz,$+5
	ld a,(iy+XMCHANNEL.portaupspeed)
	ld (iy+XMCHANNEL.portaupspeed),a
	ld e,a
	ld d,0
	jp xmslideup
.effect1
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	ret z
	ld (iy+XMCHANNEL.portaupspeed),a
	ret
.effect2
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	ret z
	ld (iy+XMCHANNEL.portadownspeed),a
	ret
.effect3
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	ret z
	ld (iy+XMCHANNEL.toneportaspeed),a
	ret
.effect4
	ld a,(ix+XMSTEPDATA.effectdata)
	jp xmsetvibrato
.effect7
	ld c,(iy+XMCHANNEL.tremolo)
	ld a,(ix+XMSTEPDATA.effectdata)
	call xmmergenibbles
	ld (iy+XMCHANNEL.tremolo),c
	ret
.effect8
	ld a,(ix+XMSTEPDATA.effectdata)
	jp xmsetpanning
.effectP
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	ret z
	ld (iy+XMCHANNEL.panslide),a
	ret
.effectR
	ld c,(iy+XMCHANNEL.multiretrig)
	ld a,(ix+XMSTEPDATA.effectdata)
	call xmmergenibbles
	ld (iy+XMCHANNEL.multiretrig),c
	jp xmmultiretrig
.effectT
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	ret z
	ld (iy+XMCHANNEL.tremor),a
	ret
.effectF
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	jr z,.stop
	cp 32
	jp nc,modsetbpm
	ld (xmplayer.speed),a
	ret
.stop
	ld (xmplay.playing),a
	ret
.effectB
	ld a,(ix+XMSTEPDATA.effectdata)
	ld (xmsetnextrow.position),a
	xor a
	ld (xmsetnextrow.row),a
.setjump
	ld a,1
	ld (xmsetnextrow.jump),a
	ret
.effectC
	ld a,(ix+XMSTEPDATA.effectdata)
	clamp_volume_in_a
	jp xmsetvolume
.effectG
	ld a,(ix+XMSTEPDATA.effectdata)
	clamp_volume_in_a
	jp xmsetglobalvolume
.effectH
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	ret z
	ld (xmplayer.globalvolumeslide),a
	ret
;the reference doesn't check the position
.effectL
	ld a,(ix+XMSTEPDATA.effectdata)
	ld (iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.pos),a
	ld (iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.pos),a
	xor a
	ld (iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.pos+1),a
	ld (iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.pos+1),a
	jp xmseekenvelopes
.effectD
;the row is decimal
	ld a,(ix+XMSTEPDATA.effectdata)
	ld b,a
	and 0xf0
	rrca
	ld c,a
	rrca
	rrca
	add a,c
	ld c,a
	ld a,b
	and 15
	add a,c
	ld (xmsetnextrow.row),a
	jr .setjump
.effectE
	ld a,(ix+XMSTEPDATA.extendedcommand)
	ld b,a
	add a,a
	add a,b
	ld (.exteffcommandtable),a
.exteffcommandtable=$+1
	jr $
	ret : ds 2    ;  0 [Set filter]
	jp .doexteff1 ;  1 [Fine porta up]
	jp .doexteff2 ;  2 [Fine porta down]
	ret : ds 2    ;  3 [Glissando]
	jp .doexteff4 ;  4 [Vibrato waveform]
	jp .doexteff5 ;  5 [Set finetune]
	jp .doexteff6 ;  6 [Pattern loop]
	jp .doexteff7 ;  7 [Tremolo waveform]
	ret : ds 2    ;  8 -
	jp .doexteff9 ;  9 [Retrigger]
	jp .doexteffA ; 10 [Fine volume slide up]
	jp .doexteffB ; 11 [Fine volume slide down]
	jp .doexteffC ; 12 [Note cut]
	ret : ds 2    ; 13 [Note delay]
	jp .doexteffE ; 14 [Pattern delay]
	ret           ; 15 -
;fine porta changes the period only, the effect period follows on the next row
.doexteff1
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	jr nz,$+5
	ld a,(iy+XMCHANNEL.portaupspeed)
	ld (iy+XMCHANNEL.portaupspeed),a
	rlca
	rlca
	ld d,a
	and 0xfc
	ld e,a
	xor d
	ld d,a
	jp xmslideperiodup
.doexteff2
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	jr nz,$+5
	ld a,(iy+XMCHANNEL.portadownspeed)
	ld (iy+XMCHANNEL.portadownspeed),a
	rlca
	rlca
	ld d,a
	and 0xfc
	ld e,a
	xor d
	ld d,a
	jp xmslideperioddown
.doexteff4
	ld a,(ix+XMSTEPDATA.effectdata)
	and 7
	ld (iy+XMCHANNEL.vibratotype),a
	ret
;any note, a key-off too, takes the finetune
.doexteff5
	ld a,(ix+XMSTEPDATA.note)
	or a
	ret z
	ld a,(ix+XMSTEPDATA.effectdata)
	rrca
	rrca
	rrca
	rrca
	xor 0x80
	ld b,a
	ld (iy+XMCHANNEL.finetune),a
	ld a,(iy+XMCHANNEL.note)
	call xmrealnoteperiod
	ld (iy+XMCHANNEL.period),hl
	ld (iy+XMCHANNEL.effectperiod),hl
	ret
.doexteff6
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	jr nz,.loop
	ld a,(xmplayer.patternstepindex)
	ld (iy+XMCHANNEL.patternloopstart),a
	ret
.loop
	ld b,(iy+XMCHANNEL.patternloopcount)
	inc b
	dec b
	jr z,.startloop
	dec b
	ld (iy+XMCHANNEL.patternloopcount),b
	ret z
	jr .jumptoloopstart
.startloop
	ld (iy+XMCHANNEL.patternloopcount),a
.jumptoloopstart
	ld a,(xmplayer.patterntableindex)
	ld (xmsetnextrow.position),a
	ld a,(iy+XMCHANNEL.patternloopstart)
	ld (xmsetnextrow.row),a
	jp .setjump
;the reference converts the waveform as for its vibrato, so 0 runs its inverted sine without retriggering
.doexteff7
	ld a,(ix+XMSTEPDATA.effectdata)
	ld c,a
	and 3
	ld b,4
	jr z,.settremolotype
	cpl
	add a,4
	ld b,a
.settremolotype
	ld a,c
	and 4
	or b
	ld (iy+XMCHANNEL.tremolotype),a
	ret
;E90 starts the last note again without restarting its envelopes, others retrigger on later ticks
.doexteff9
	ld (iy+XMCHANNEL.retrigcount),1
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	ret nz
	ld a,(iy+XMCHANNEL.lastnote)
	jp xmnewnote
.doexteffC
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	ret nz
	jp xmsetvolume
;fine volume slides change the note volume only, the output follows on the next row
.doexteffA
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	jr z,.fineup
	rlca
	rlca
	rlca
	rlca
	xor (iy+XMCHANNEL.volumeslide)
	and 0xf0
	xor (iy+XMCHANNEL.volumeslide)
	ld (iy+XMCHANNEL.volumeslide),a
.fineup
	ld a,(iy+XMCHANNEL.volumeslide)
	rrca
	rrca
	rrca
	rrca
	and 15
	call xmvolumeup
	ld (iy+XMCHANNEL.volume),a
	ret
.doexteffB
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	jr z,.finedown
	ld b,a
	ld a,(iy+XMCHANNEL.volumeslide)
	and 0xf0
	or b
	ld (iy+XMCHANNEL.volumeslide),a
.finedown
	ld a,(iy+XMCHANNEL.volumeslide)
	and 15
	call xmvolumedown
	ld (iy+XMCHANNEL.volume),a
	ret
.doexteffE
	ld a,(ix+XMSTEPDATA.effectdata)
	ld (xmplayer.patterndelay),a
	ret

xmvolumeslideT0
;ix = step data
;iy = channel data
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	ret z
	ld (iy+XMCHANNEL.volumeslide),a
	ret

xmhandlecommandTN
;ix = step data
;iy = channel data
	ld a,(ix+XMSTEPDATA.effectcommand)
	cp 30
	ret nc
	ld b,a
	add a,a
	add a,b
	ld (.effectcommandtable),a
.effectcommandtable=$+1
	jr $
	jp xmarpeggio      ;  0 [Arpeggio]
	jp xmportaup       ;  1 [Porta up]
	jp xmportadown     ;  2 [Porta down]
	jp xmtoneporta     ;  3 [Tone porta]
	jp xmvibrato       ;  4 [Vibrato]
	jp .effect5        ;  5 [Tone porta + volume slide]
	jp .effect6        ;  6 [Vibrato + volume slide]
	jp xmtremolo       ;  7 [Tremolo]
	ret : ds 2         ;  8 [Set panning]
	ret : ds 2         ;  9 [Sample offset]
	jp xmvolumeslideTN ; 10 [Volume slide]
	ret : ds 2         ; 11 [Position jump]
	ret : ds 2         ; 12 [Set volume]
	ret : ds 2         ; 13 [Pattern break]
	jp .effectE        ; 14 [Extended command]
	ret : ds 2         ; 15 [Set speed/BPM]
	ret : ds 2         ; 16 [Set global volume]
	jp .effectH        ; 17 [Global volume slide]
	ret : ds 2         ; 18 -
	ret : ds 2         ; 19 -
	ret : ds 2         ; 20 [Key off]
	ret : ds 2         ; 21 [Set envelope position]
	ret : ds 2         ; 22 -
	ret : ds 2         ; 23 -
	ret : ds 2         ; 24 -
	jp .effectP        ; 25 [Panning slide]
	ret : ds 2         ; 26 -
	jp xmmultiretrig   ; 27 [Multi retrig]
	ret : ds 2         ; 28 -
	jp xmtremor        ; 29 [Tremor]
.effectE
	ld a,(ix+XMSTEPDATA.extendedcommand)
	ld b,a
	add a,a
	add a,b
	ld (.exteffcommandtable),a
.exteffcommandtable=$+1
	jr $
	ret : ds 2    ;  0 [Set filter]
	ret : ds 2    ;  1 [Fine porta up]
	ret : ds 2    ;  2 [Fine porta down]
	ret : ds 2    ;  3 [Glissando]
	ret : ds 2    ;  4 [Vibrato waveform]
	ret : ds 2    ;  5 [Set finetune]
	ret : ds 2    ;  6 [Pattern loop]
	ret : ds 2    ;  7 [Tremolo waveform]
	ret : ds 2    ;  8 -
	jp .doexteff9 ;  9 [Retrigger]
	ret : ds 2    ; 10 [Fine volume slide up]
	ret : ds 2    ; 11 [Fine volume slide down]
	jp .doexteffC ; 12 [Note cut]
	jp .doexteffD ; 13 [Note delay]
	ret : ds 2    ; 14 [Pattern delay]
	ret           ; 15 -
;the count runs from the row start, a retrigger restarts it, so the note starts again every x ticks
.doexteff9
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	ret z
	ld b,a
	ld a,(iy+XMCHANNEL.retrigcount)
	inc (iy+XMCHANNEL.retrigcount)
	cp b
	ret c
	ld (iy+XMCHANNEL.retrigcount),1
	ld a,(iy+XMCHANNEL.lastnote)
	call xmnewnote
	jp xmrestart
.doexteffC
	ld a,(xmplayer.tick)
	cp (ix+XMSTEPDATA.effectdata)
	ret nz
	xor a
	jp xmsetvolume
;the delayed note, the instrument, then the volume column's volume or panning, as tick 0 would have them
.doexteffD
	ld a,(xmplayer.tick)
	cp (ix+XMSTEPDATA.effectdata)
	ret nz
	ld a,(iy+XMCHANNEL.lastnote)
	call xmnewnote
	ld a,(ix+XMSTEPDATA.instrument)
	or a
	jr z,.restart
	call xmsetinstrument
	ld a,(iy+XMCHANNEL.volume)
	ld (iy+XMCHANNEL.outputvolume),a
	jr .volume
.restart
	call xmrestart
.volume
	ld a,(ix+XMSTEPDATA.volume)
	sub 0x10
	cp MODMAXVOLUME+1
	jp c,xmsetvolume
	ld a,(ix+XMSTEPDATA.volume)
	and 0xf0
	cp 0xc0
	ret nz
	jp xmvolumecolumnpanning
;the reference clamps the sum below 0 and the difference above 255, so a negative pan wraps
.effectP
	ld a,(iy+XMCHANNEL.panslide)
	ld c,a
	rrca
	rrca
	rrca
	rrca
	and 15
	ld e,a
	ld d,0
	ld l,(iy+XMCHANNEL.panning)
	ld h,d
	add hl,de
	ld a,c
	and 15
	ld e,a
	sbc hl,de
	ld a,l
	dec h
	jp nz,xmsetpanning
	ld a,255
	jp xmsetpanning
.effectH
	ld a,(xmplayer.globalvolumeslide)
	cp 0x10
	jr c,.globalslidedown
	rrca
	rrca
	rrca
	rrca
	and 15
	ld hl,xmplayer.globalvolume
	add a,(hl)
	clamp_volume_in_a
	jr xmsetglobalvolume
.globalslidedown
	ld b,a
	ld a,(xmplayer.globalvolume)
	sub b
	jr nc,xmsetglobalvolume
	xor a
	jr xmsetglobalvolume
.effect5
	call xmtoneporta
	jp xmvolumeslideTN
.effect6
	call xmvibrato
xmvolumeslideTN
;iy = channel data
	ld a,(iy+XMCHANNEL.volumeslide)
	cp 0x10
	jr c,.slidedown
	rrca
	rrca
	rrca
	rrca
	and 15
	call xmvolumeup
	jp xmsetvolume
.slidedown
	call xmvolumedown
	jp xmsetvolume

xmsetglobalvolume
;a = global volume
	ld (xmplayer.globalvolume),a
	get_array_value a,modvolumetable
	ld (xmplayer.globaltotallevel),a
	ret

xmsetvibrato
;iy = channel data
;a = speed in the high nibble and depth in the low one, a zero nibble keeps the previous value
	ld c,(iy+XMCHANNEL.vibrato)
	call xmmergenibbles
	ld (iy+XMCHANNEL.vibrato),c
	ret

xmmergenibbles
;a = new nibbles
;c = old nibbles
;out: c = the nibbles of a that aren't zero, the others kept
	ld b,a
	and 0xf0
	jr z,.keephigh
	xor c
	and 0xf0
	xor c
	ld c,a
.keephigh
	ld a,b
	and 15
	ret z
	xor c
	and 15
	xor c
	ld c,a
	ret

xmmultiretrig
;ix = step data
;iy = channel data
	ld a,(iy+XMCHANNEL.multiretrig)
	and 15
	ld b,a
	ld a,(iy+XMCHANNEL.multiretrigcount)
	cp b
	jr nc,.retrig
	inc (iy+XMCHANNEL.multiretrigcount)
	ret
.retrig
	ld a,(iy+XMCHANNEL.lastnote)
	call xmnewnote
	ld (iy+XMCHANNEL.multiretrigcount),1
;the reference multiplies the volume by 11/16, 8/16, 24/16 or 32/16 for 6, 7, 14 and 15, otherwise it adds a step
	ld a,(iy+XMCHANNEL.multiretrig)
	rrca
	rrca
	rrca
	rrca
	and 15
	ld e,(iy+XMCHANNEL.volume)
	cp 6
	jr z,.elevensixteenths
	cp 7
	jr z,.half
	cp 14
	jr z,.threehalves
	cp 15
	jr z,.double
	get_array_value a,xmretrigsteps
	add a,e
	jp p,.clamp
	xor a
	jp xmsetvolume
.elevensixteenths
	ld l,e
	ld h,0
	ld de,hl
	add hl,hl
	add hl,hl
	add hl,de
	add hl,hl
	add hl,de
	ld a,l
	srl h
	rra
	srl h
	rra
	srl h
	rra
	srl h
	rra
	jp xmsetvolume
.half
	ld a,e
	srl a
	jp xmsetvolume
.threehalves
	ld a,e
	srl a
	add a,e
	jr .clamp
.double
	ld a,e
	add a,a
.clamp
	clamp_volume_in_a
	jp xmsetvolume

xmtremolo
;iy = channel data
	ld a,(iy+XMCHANNEL.tremolo)
	rrca
	rrca
	and 0x3c
	add a,(iy+XMCHANNEL.tremolophase)
	ld (iy+XMCHANNEL.tremolophase),a
	ld c,a
	ld a,(iy+XMCHANNEL.tremolotype)
	and 3
	call xmwaveform
	ld c,b
	ld e,a
	ld hl,0
	ld a,(iy+XMCHANNEL.tremolo)
	and 15
	call nz,mul8x8
;the reference shifts the signed product right, which rounds a negative one down
	bit 7,c
	jr z,.shift
	ld de,15
	add hl,de
.shift
	ld a,l
	srl h
	rra
	srl h
	rra
	srl h
	rra
	srl h
	rra
	ld e,a
	ld a,(iy+XMCHANNEL.volume)
	bit 7,c
	jr nz,.down
	add a,e
	clamp_volume_in_a
	ld (iy+XMCHANNEL.outputvolume),a
	ret
.down
	sub e
	jr nc,$+3
	xor a
	ld (iy+XMCHANNEL.outputvolume),a
	ret

xmtremor
;iy = channel data
;the phase switches when the count runs out, the on phase plays the note volume
	ld a,(iy+XMCHANNEL.tremorcount)
	or a
	jr nz,.count
	ld a,(iy+XMCHANNEL.tremorstatus)
	xor 1
	ld (iy+XMCHANNEL.tremorstatus),a
	ld a,(iy+XMCHANNEL.tremor)
	jr z,.offtime
	rrca
	rrca
	rrca
	rrca
.offtime
	and 15
	inc a
.count
	dec a
	ld (iy+XMCHANNEL.tremorcount),a
	ld a,(iy+XMCHANNEL.tremorstatus)
	or a
	jr z,$+5
	ld a,(iy+XMCHANNEL.volume)
	ld (iy+XMCHANNEL.outputvolume),a
	ret

xmportaup
;iy = channel data
	ld a,(iy+XMCHANNEL.portaupspeed)
	rlca
	rlca
	ld d,a
	and 0xfc
	ld e,a
	xor d
	ld d,a
xmslideup
;iy = channel data
;de = period step
	call xmslideperiodup
	ld (iy+XMCHANNEL.effectperiod),hl
	ret

xmslideperiodup
;iy = channel data
;de = period step
;out: hl = new period
	ld hl,(iy+XMCHANNEL.period)
	sub hl,de
	call xmclampperiodmin
	ld (iy+XMCHANNEL.period),hl
	ret

xmportadown
;iy = channel data
	ld a,(iy+XMCHANNEL.portadownspeed)
	rlca
	rlca
	ld d,a
	and 0xfc
	ld e,a
	xor d
	ld d,a
xmslidedown
;iy = channel data
;de = period step
	call xmslideperioddown
	ld (iy+XMCHANNEL.effectperiod),hl
	ret

xmslideperioddown
;iy = channel data
;de = period step
;out: hl = new period
	ld hl,(iy+XMCHANNEL.period)
	add hl,de
	call xmclampperiodmax
	ld (iy+XMCHANNEL.period),hl
	ret

xmclampperiodmin
;hl = period, signed
;out: hl = period, at least the mode's minimum
.min=$+1
	ld de,0
	bit 7,h
	jr nz,.clamp
	sub hl,de
	add hl,de
	ret nc
.clamp
	ex de,hl
	ret

xmclampperiodmax
;hl = period >= 0
;out: hl = period, at most the mode's maximum
.max=$+1
	ld de,0
	sub hl,de
	add hl,de
	ret c
	ex de,hl
	ret

xmtoneporta
;iy = channel data
	ld a,(iy+XMCHANNEL.toneporta)
	or a
	ret z
	ld a,(iy+XMCHANNEL.toneportaspeed)
	rlca
	rlca
	ld d,a
	and 0xfc
	ld e,a
	xor d
	ld d,a
	ld bc,(iy+XMCHANNEL.targetperiod)
	ld hl,(iy+XMCHANNEL.period)
	sub hl,bc
	jr c,.slidedown
	jr z,.setperiod
	sbc hl,de
	jr c,.reached
	jr nz,.setperiod
	jr .reached
.slidedown
	add hl,de
	jr nc,.setperiod
;the slide stops at the target, a period equal from the start keeps it going
.reached
	ld (iy+XMCHANNEL.toneporta),0
	ld hl,0
.setperiod
	add hl,bc
	ld (iy+XMCHANNEL.period),hl
	ld (iy+XMCHANNEL.effectperiod),hl
	ret

xmvibrato
;iy = channel data
	ld a,(iy+XMCHANNEL.vibrato)
	rrca
	rrca
	and 0x3c
	add a,(iy+XMCHANNEL.vibratophase)
	ld (iy+XMCHANNEL.vibratophase),a
	ld c,a
;the waveform's magnitude for the phase, its sign is the phase's bit 7
	ld a,(iy+XMCHANNEL.vibratotype)
	and 3
	jr z,.sine
	dec a
	jr z,.ramp
	dec a
	ld a,64
	jr z,.magnitude
;the reference's waveform 3 is the sine inverted
	ld a,c
	xor 0x80
	ld c,a
.sine
	ld a,c
	and 0x7f
	cp 65
	jr c,.quarter
	neg
	add a,0x80
.quarter
	get_array_value a,xmvibratosine
	jr .magnitude
.ramp
	ld a,c
	sra a
	jp p,.magnitude
	neg
.magnitude
	ld e,a
	ld hl,0
	ld a,(iy+XMCHANNEL.vibrato)
	and 15
	call nz,mul8x8
;the reference shifts the signed product right, which rounds a negative one down
	bit 7,c
	jr z,.shift
	ld de,7
	add hl,de
.shift
	ld a,l
	srl h
	rra
	srl h
	rra
	srl h
	rra
	ld e,a
	ld d,0
	ld hl,(iy+XMCHANNEL.period)
	bit 7,c
	jr z,.add
	or a
	jr z,.add
	sub hl,de
	call xmclampperiodmin
	ld (iy+XMCHANNEL.effectperiod),hl
	ret
.add
	add hl,de
	call xmclampperiodmax
	ld (iy+XMCHANNEL.effectperiod),hl
	ret

xmarpeggio
;ix = step data
;iy = channel data
	ld a,(ix+XMSTEPDATA.effectdata)
	or a
	ret z
	ld c,a
.tick=$+1
	ld a,0
	or a
	jr z,.base
	dec a
	ld a,c
	jr nz,.second
	rrca
	rrca
	rrca
	rrca
.second
	and 15
.calc=$+1
	call 0
	call xmclampperiodmin
	ld (iy+XMCHANNEL.effectperiod),hl
	ret
.base
	ld hl,(iy+XMCHANNEL.period)
	ld (iy+XMCHANNEL.effectperiod),hl
	ret

xmlineararpeggioperiod
;iy = channel data
;a = semitones
;out: hl = period-semitones*64, signed
	rrca
	rrca
	ld d,a
	and 0xc0
	ld e,a
	xor d
	ld d,a
	ld hl,(iy+XMCHANNEL.period)
	sub hl,de
	ret

xmamigaarpeggioperiod
;iy = channel data
;a = semitones
;out: hl = period of the real note plus the semitones
	add a,(iy+XMCHANNEL.note)
	ld b,(iy+XMCHANNEL.finetune)
	jp xmamiganoteperiod

xmupdatevoices
;pass 1: output values of each voice
	ld iy,xmplayer.channels
	ld ix,xmplayer.channels+XMCHANNEL.volenvelope
	ld a,(xminfo.voicenum)
.voiceloop
	push af
;after key-off the fadeout drops before the volume is computed, at 0 the voice is silent until a restart
	ld a,(iy+XMCHANNEL.keyon)
	or a
	jr nz,.envelope
	ld hl,(iy+XMCHANNEL.fadeout)
	ld a,h
	or l
	jr z,.silent
	ld de,(iy+XMCHANNEL.fadeoutspeed)
	ld a,d
	or e
	jr z,.envelope
	sbc hl,de
	jr nc,$+5
	ld hl,0
	ld (iy+XMCHANNEL.fadeout),hl
	ld a,h
	srl a
	get_array_value a,modvolumetable
	ld (iy+XMCHANNEL.fadeouttotallevel),a
.envelope
	ld c,0
	bit XMENVELOPEONBIT,(iy+XMCHANNEL.volenvelope+XMENVELOPESTATE.flags)
	jr z,.totallevel
	call xmupdateenvelope
	get_array_value c,modvolumetable
;the sum of the volume, envelope, global volume and fadeout attenuations
.totallevel
	ld a,(iy+XMCHANNEL.outputvolume)
	get_array_value b,modvolumetable
	ld a,(xmplayer.globaltotallevel)
	add a,b
	cp 0x7f
	jr nc,.silent
	add a,c
	cp 0x7f
	jr nc,.silent
	add a,(iy+XMCHANNEL.fadeouttotallevel)
	cp 0x7f
	jr c,$+4
.silent
	ld a,0x7f
	cp (iy+XMCHANNEL.totallevel)
	jr z,.samelevel
;envelopes change the volume often, but the bar only with bits 3-6, see visualizergetlimit
	ld c,a
	xor (iy+XMCHANNEL.totallevel)
	ld (iy+XMCHANNEL.totallevel),c
	and 0x78
	jr z,.samelevel
	set VISUALIZEREVENTBIT,(iy+XMCHANNEL.visualizerlevel)
.samelevel
	bit XMENVELOPEONBIT,(iy+XMCHANNEL.panenvelope+XMENVELOPESTATE.flags)
	jr z,.period
	ld de,XMCHANNEL.panenvelope-XMCHANNEL.volenvelope
	add ix,de
	call xmenvelopepan
	ld de,XMCHANNEL.volenvelope-XMCHANNEL.panenvelope
	add ix,de
.period
	ld hl,(iy+XMCHANNEL.effectperiod)
	ld a,(iy+XMCHANNEL.autovibratorate)
	or a
	call nz,xmautovibrato
	ld (iy+XMCHANNEL.outputperiod),hl
	ld de,XMCHANNEL
	add iy,de
	add ix,de
	pop af
	dec a
	jp nz,.voiceloop
	ret

xmenvelopepan
;iy = channel data
;ix = pan envelope state
;out: target pan of panning+(envelope-32)*(128-|panning-128|)/32, clamped, the division truncated as in C
	call xmupdateenvelope
;the target pan stays while the envelope value and the panning do
	cp (iy+XMCHANNEL.panenvelopevalue)
	ret z
	ld (iy+XMCHANNEL.panenvelopevalue),a
	sub 32
	ld c,a
	jr nc,$+4
	neg
;the magnitude has at most 6 bits, its bit 5 goes to bit 7
	add a,a
	add a,a
	ld b,a
	ld a,(iy+XMCHANNEL.panning)
	or a
	jp p,$+5
	neg
	ld e,a
	ld d,0
	ld hl,0
	ld a,b
	ld b,6
.mulloop
	add hl,hl
	add a,a
	jr nc,$+3
	add hl,de
	djnz .mulloop
;h = product/32, the product is at most 32*128
	add hl,hl
	add hl,hl
	add hl,hl
	ld a,(iy+XMCHANNEL.panning)
	bit 7,c
	jr nz,.left
	add a,h
	jr nc,xmsettargetpan
	ld a,255
	jr xmsettargetpan
.left
	sub h
	jr nc,xmsettargetpan
	xor a
	jr xmsettargetpan

xmsetpanning
;iy = channel data
;a = panning
;out: the target pan follows it, pass 1 overrides that for a channel with a pan envelope
	ld (iy+XMCHANNEL.panning),a
	ld (iy+XMCHANNEL.panenvelopevalue),XMENVELOPEMAXVALUE+1
xmsettargetpan
;iy = channel data
;a = final panning
	rrca
	rrca
	rrca
	rrca
	and 15
	get_array_value a,modpantable
	ld (iy+XMCHANNEL.targetpan),a
	ret

xmupdateenvelope
;iy = channel data
;ix = envelope state
;out: a = envelope value of this tick, the position moves on unless held
	ld a,(ix+XMENVELOPESTATE.hold)
	or a
	jr nz,.held
	or (ix+XMENVELOPESTATE.countdown)
	jr nz,.advance
	call xmenvelopeevent
	ld a,(ix+XMENVELOPESTATE.hold)
	or a
	jr nz,.held
.advance
	dec (ix+XMENVELOPESTATE.countdown)
	ld a,(ix+XMENVELOPESTATE.value)
	add a,(ix+XMENVELOPESTATE.slope)
	ld (ix+XMENVELOPESTATE.value),a
	ld a,(ix+XMENVELOPESTATE.value+1)
	ld c,a
	adc a,(ix+XMENVELOPESTATE.slope+1)
	ld (ix+XMENVELOPESTATE.value+1),a
	ld a,c
	ret
.held
	ld a,(ix+XMENVELOPESTATE.value+1)
	ret

xmenvelopeevent
;iy = channel data
;ix = envelope state
;out: value, slope, next point, countdown and hold for the position
	ld a,(iy+XMCHANNEL.instrumentpage)
	call xmmapinstrumentpage
.mapped
	ld e,(ix+XMENVELOPESTATE.nextpoint)
	ld d,(ix+XMENVELOPESTATE.nextpoint+1)
	ld a,d
	or a
	jr z,.fromstart
	bit XMENVELOPELOOPBIT,(ix+XMENVELOPESTATE.flags)
	jr z,.walk
;at the loop end the position jumps to the loop start
	ld hl,(ix+XMENVELOPESTATE.envelope)
	ld bc,XMENVELOPE.loopendtick
	add hl,bc
	ld a,(ix+XMENVELOPESTATE.pos+1)
	or a
	jr nz,.loopjump
	ld a,(ix+XMENVELOPESTATE.pos)
	cp (hl)
	jr c,.walk
.loopjump
	dec hl
	ld a,(hl)
	ld (ix+XMENVELOPESTATE.pos),a
	xor a
	ld (ix+XMENVELOPESTATE.pos+1),a
	inc hl
	inc hl
	ld e,(hl)
	inc hl
	ld d,(hl)
;take the points from de on that are at or before the position
.walk
	ex de,hl
.walkloop
	ld e,(hl)
	inc hl
	ld d,(hl)
	dec hl
	push hl
	ld hl,(ix+XMENVELOPESTATE.pos)
	sub hl,de
	pop hl
	jr c,.settled
.takepoint
	ld c,(hl)
	inc hl
	ld b,(hl)
	inc hl
	ld a,(hl)
	inc hl
	ld (ix+XMENVELOPESTATE.value+1),a
	xor a
	ld (ix+XMENVELOPESTATE.value),a
	ld a,(hl)
	inc hl
	ld (ix+XMENVELOPESTATE.slope),a
	ld a,(hl)
	inc hl
	ld (ix+XMENVELOPESTATE.slope+1),a
;inside a segment (after Lxx or a new instrument) the value is interpolated as stepping would give it
	push hl
	ld hl,(ix+XMENVELOPESTATE.pos)
	sub hl,bc
	jr c,$+5
	call nz,.interpolate
	pop hl
	jr .walkloop
.fromstart
	ld hl,(ix+XMENVELOPESTATE.envelope)
	ld de,XMENVELOPE.points
	add hl,de
	jr .takepoint
;the next event is the next point, the loop end or the sustain point, whichever comes first
.settled
	ld (ix+XMENVELOPESTATE.nextpoint),hl
	xor a
	ld (ix+XMENVELOPESTATE.hold),a
	ld hl,(ix+XMENVELOPESTATE.envelope)
	inc hl
	bit XMENVELOPELOOPBIT,(ix+XMENVELOPESTATE.flags)
	jr z,.sustain
	inc hl
	inc hl
	ld a,(hl)
	call .mintick
	dec hl
	dec hl
.sustain
	ld a,(iy+XMCHANNEL.keyon)
	or a
	jr z,.setthreshold
	bit XMENVELOPESUSTAINBIT,(ix+XMENVELOPESTATE.flags)
	jr z,.setthreshold
	ld a,(ix+XMENVELOPESTATE.pos+1)
	or a
	jr nz,.setthreshold
	ld a,(ix+XMENVELOPESTATE.pos)
	cp (hl)
	jr nc,.holdtest
	ld a,(hl)
	call .mintick
	jr .setthreshold
.holdtest
	jr nz,.setthreshold
	set XMENVELOPEHOLDBIT,(ix+XMENVELOPESTATE.hold)
.setthreshold
;nothing follows the last point
	ld a,d
	and e
	inc a
	jr nz,$+6
	set XMENVELOPEENDBIT,(ix+XMENVELOPESTATE.hold)
;the next event comes after one tick at least and after 255 ticks at most, it may take nothing then
	ex de,hl
	ld e,(ix+XMENVELOPESTATE.pos)
	ld d,(ix+XMENVELOPESTATE.pos+1)
	or a
	sbc hl,de
	jr z,.nexttick
	jr c,.nexttick
	inc h
	dec h
	jr z,.setcountdown
	ld l,255
	jr .setcountdown
.nexttick
	ld l,1
.setcountdown
	ld (ix+XMENVELOPESTATE.countdown),l
	ld h,0
	add hl,de
	ld (ix+XMENVELOPESTATE.pos),l
	ld (ix+XMENVELOPESTATE.pos+1),h
	ret
.mintick
;a = tick
;out: de = the lower of de and a
	inc d
	dec d
	jr nz,$+4
	cp e
	ret nc
	ld e,a
	ld d,0
	ret
.interpolate
;hl = ticks into the segment
;out: value += ticks*slope
	ld c,l
	ld b,h
	ld e,(ix+XMENVELOPESTATE.slope)
	ld d,(ix+XMENVELOPESTATE.slope+1)
	ld hl,0
.mulloop
	srl b
	rr c
	jr nc,$+3
	add hl,de
	sla e
	rl d
	ld a,b
	or c
	jr nz,.mulloop
	ld a,(ix+XMENVELOPESTATE.value+1)
	add a,h
	ld (ix+XMENVELOPESTATE.value),l
	ld (ix+XMENVELOPESTATE.value+1),a
	ret
xmwaveform
;a = the reference's table index: negative sine, square, ramp, negative ramp
;c = phase
;out: a = magnitude, b bit 7 = sign
	cp 2
	jr nc,.ramp
	ld b,c
	or a
	ld a,64
	ret nz
	ld a,c
	xor 0x80
	ld b,a
	and 0x7f
	cp 65
	jr c,.quarter
	neg
	add a,0x80
.quarter
	get_array_value a,xmvibratosine
	ret
.ramp
	rrca
	xor c
	ld b,a
	ld a,c
	sra a
	ret p
	neg
	ret

xmautovibrato
;iy = channel data
;hl = period
;out: hl = period plus the instrument vibrato
	push hl
;the depth grows by the sweep step while the key is on, without a sweep it is full at once
	ld b,(iy+XMCHANNEL.autovibratodepth)
	ld c,0
	ld e,(iy+XMCHANNEL.autovibratostep)
	ld d,(iy+XMCHANNEL.autovibratostep+1)
	ld a,d
	or e
	jr z,.setamount
	ld a,(iy+XMCHANNEL.keyon)
	or a
	jr z,.phase
	ld hl,(iy+XMCHANNEL.autovibratoamount)
	add hl,de
	sub hl,bc
	add hl,bc
	jr c,.setamounthl
.setamount
	ld hl,bc
.setamounthl
	ld (iy+XMCHANNEL.autovibratoamount),hl
.phase
	ld a,(iy+XMCHANNEL.autovibratophase)
	add a,(iy+XMCHANNEL.autovibratorate)
	ld (iy+XMCHANNEL.autovibratophase),a
	ld c,a
	ld a,(iy+XMCHANNEL.autovibratotype)
	call xmwaveform
;c:hl = magnitude*depth, the magnitude has 7 bits
	push bc
	ld e,(iy+XMCHANNEL.autovibratoamount)
	ld d,(iy+XMCHANNEL.autovibratoamount+1)
	ld hl,0
	ld c,l
	ld b,7
	add a,a
.mulloop
	add hl,hl
	rl c
	add a,a
	jr nc,.mulnext
	add hl,de
	jr nc,.mulnext
	inc c
.mulnext
	djnz .mulloop
	pop de
;the reference shifts the signed product right by 14, which rounds a negative one down
	bit 7,d
	jr z,.shift
	ld a,l
	add a,0xff
	ld a,h
	adc a,0x3f
	ld h,a
	jr nc,.shift
	inc c
.shift
	ld a,h
	rla
	rl c
	rla
	rl c
	ld e,c
	pop hl
	bit 7,d
	ld d,0
	jr nz,.subtract
	add hl,de
	ret
.subtract
	sub hl,de
	ret

visualizergetlimit
;hl = address of the channel's visualizerlevel
;out: c = level for its volume, 4 less for every 3 dB, that is 8 in the total level
;keeps b, de, hl
	dec hl
	ld a,(hl)
	inc hl
	rrca
	and 0x3c
	sub VISUALIZERMAXLEVEL
	jr c,$+3
	xor a
	neg
	ld c,a
	ret

xmwritevoices
;pass 2: write the registers that changed, start triggered notes
.periodpage=$+1
	ld a,0
	ld (xmmapinstrumentpage.mapped),a
	SETPGC000
	ld iy,xmplayer.channels
	ld a,(xminfo.voicenum)
.voiceloop
	push af
	ld a,(iy+XMCHANNEL.trigger)
	or a
	jr nz,.trigger
	bit 7,(iy+XMCHANNEL.pankeyon)
	jr z,.nextvoice
	ld hl,(iy+XMCHANNEL.outputperiod)
	ld de,(iy+XMCHANNEL.writtenperiod)
	sub hl,de
	add hl,de
	call nz,.writeperiod
	ld a,(iy+XMCHANNEL.totallevel)
	cp (iy+XMCHANNEL.writtentotallevel)
	call nz,.writetotallevel
;a pan change clicks on a sounding voice, so it waits for a note start or a quiet voice
	ld a,(iy+XMCHANNEL.targetpan)
	xor (iy+XMCHANNEL.pankeyon)
	and 15
	call nz,.pendingpan
.nextvoice
	ld de,XMCHANNEL
	add iy,de
	pop af
	dec a
	jr nz,.voiceloop
	ret
;silence, key off, pitch, wave if changed, then volume and key on
.trigger
	ld (iy+XMCHANNEL.trigger),0
	ld a,0x7f
	call .writetotallevel
	ld a,(iy+XMCHANNEL.targetpan)
	ld (iy+XMCHANNEL.pankeyon),a
	call .writepankeyon
;a dropped sample stays keyed off
	ld a,(iy+XMCHANNEL.sample+XMSAMPLE.wavenumber)
	or a
	jr z,.nextvoice
	ld hl,(iy+XMCHANNEL.outputperiod)
	call .writeperiod
	ld a,(iy+XMCHANNEL.sample+XMSAMPLE.wavenumber)
	cp (iy+XMCHANNEL.writtenwave)
	call nz,.writewave
	ld a,(iy+XMCHANNEL.totallevel)
	call .writetotallevel
	set 7,(iy+XMCHANNEL.pankeyon)
	call .writepankeyon
	jr .nextvoice
.pendingpan
	ld a,(iy+XMCHANNEL.totallevel)
	cp XMQUIETTOTALLEVEL
	ret c
	ld a,(iy+XMCHANNEL.targetpan)
	or 0x80
	ld (iy+XMCHANNEL.pankeyon),a
	jr .writepankeyon
.writeperiod
;hl = period
	ld (iy+XMCHANNEL.writtenperiod),hl
.periodindex=$+1
	call 0
	ld d,(hl)
	inc hl
	ld a,b
	or a
	jr z,.writepitch
;lower the octave, the signed high nibble, by b and stop at -7
	rlca
	rlca
	rlca
	rlca
	ld c,a
	ld a,d
	xor 0x80
	sub c
	jr c,.lowestoctave
	cp 0x10
	jr nc,.setoctave
.lowestoctave
	and 15
	or 0x10
.setoctave
	xor 0x80
	ld d,a
.writepitch
	ld a,(iy+XMCHANNEL.index)
	add a,0x38
	ld e,a
	call opl4writewave
	ld d,(hl)
	ld a,e
	sub 0x18
	ld e,a
	jp opl4writewave
.writetotallevel
;a = total level
	ld (iy+XMCHANNEL.writtentotallevel),a
	add a,a
	inc a
	ld d,a
	ld a,(iy+XMCHANNEL.index)
	add a,0x50
	ld e,a
	jp opl4writewave
.writewave
;a = wave number
	ld (iy+XMCHANNEL.writtenwave),a
	ld d,a
	ld a,(iy+XMCHANNEL.index)
	add a,0x08
	ld e,a
	call opl4writewave
;wait for the header to load
	in a,(MOON_STAT)
	and 3
	jr nz,$-4
	ret
.writepankeyon
	ld d,(iy+XMCHANNEL.pankeyon)
	ld a,(iy+XMCHANNEL.index)
	add a,0x68
	ld e,a
	jp opl4writewave

xmlinearperiodindex
;iy = channel data
;hl = period, signed
;out: hl = lookup entry address, b = octaves to lower the pitch by
;the reference's output limits, periods with the high byte from 1 to the maximum's high byte-1 are within
	ld a,h
	dec a
	cp (XMLINEARMAXPERIOD+XMOUTPUTPERIODMARGIN)/256-1
	jr c,.crop
	ld de,XMLINEARMINPERIOD-XMOUTPUTPERIODMARGIN
	bit 7,h
	jr nz,.clamp
	sub hl,de
	add hl,de
	jr c,.clamp
	ld de,XMLINEARMAXPERIOD+XMOUTPUTPERIODMARGIN
	sub hl,de
	add hl,de
	jr c,.crop
.clamp
	ex de,hl
;a 1:n cropped sample adds 768*log2(n), past the table end the pitch drops by octaves
.crop
	ld de,(iy+XMCHANNEL.sample+XMSAMPLE.cropperiodoffset)
	add hl,de
	ld b,0
.wrap
	ld a,h
	cp XMLINEARTABLEPERIODS/256
	jr c,.index
	ld de,-768
	add hl,de
	inc b
	jr .wrap
.index
	add hl,hl
	ld a,h
	or 0xc0
	ld h,a
	ret

xmamigaperiodindex
;iy = channel data
;hl = period, signed
;out: hl = lookup entry address, b = octaves to lower the pitch by
;the reference's output limits, periods with the high byte from 1 to the maximum's high byte-1 are within
	ld a,h
	dec a
	cp (XMAMIGAMAXPERIOD+XMOUTPUTPERIODMARGIN)/256-1
	jr c,.crop
	ld de,XMAMIGAMINPERIOD-XMOUTPUTPERIODMARGIN
	bit 7,h
	jr nz,.clamp
	sub hl,de
	add hl,de
	jr c,.clamp
	ld de,XMAMIGAMAXPERIOD+XMOUTPUTPERIODMARGIN
	sub hl,de
	add hl,de
	jr c,.crop
.clamp
	ex de,hl
;a 1:n cropped sample multiplies the period by n, past the table end the pitch drops by octaves
.crop
	ld b,0
	ld a,(iy+XMCHANNEL.sample+XMSAMPLE.cropstep)
	dec a
	jr z,.index
	inc a
	add a,a
	add a,a
	ex de,hl
	ld hl,0
	ld c,l
	ld b,6
.mulloop
	add hl,hl
	rl c
	add a,a
	jr nc,.mulnext
	add hl,de
	jr nc,.mulnext
	inc c
.mulnext
	djnz .mulloop
.halve
	ld a,c
	or a
	jr nz,.shift
	bit 7,h
	jr z,.index
.shift
	srl c
	rr h
	rr l
	inc b
	jr .halve
.index
	ld a,h
	sub 0x10
	jr c,.firsthalf
;(hl-4096)/8+4096
	srl a : rr l
	srl a : rr l
	srl a : rr l
	add a,0x10
	ld h,a
.firsthalf
	add hl,hl
	ld de,0xc000-2
	add hl,de
	ret

xmidtextstr
	db "Extended Module: "
xmunsupportederrorstr
	db "Unsupported XM file!",0
xmoutofboundserrorstr
	db "XM patterns too large!",0
