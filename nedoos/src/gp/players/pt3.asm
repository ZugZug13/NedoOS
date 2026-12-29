; ProTracker, Sound Tracker (STC, STP) and ASC Sound Master (ASC) modules player for AY8910/TurboSound
; Player for MIDI UART connected to AY/YM2608 IOA port bit 2 (e.g. ZX MultiSound)
; LLM-generated code: the spectrum visualizer (ayspectrum*) was written by Claude Opus (Anthropic) in Claude Code

	DEVICE ZXSPECTRUM128
	include "../_sdk/sys_h.asm"
	include "playerdefs.asm"

MDLADDR = 0x8000
TITLELENGTH = 64
MEMORYSTREAMMAXPAGES = 210
MEMORYSTREAMERRORMASK = 255
SMFMAXTRACKS = 64
smftitlebuffer equ titlestr
smftitlelength equ TITLELENGTH
MIDCHANNELS = 16

;midsongplay plays one frame per call and never catches up, so drawing must not make a frame late. The UART takes 1 mS for an event
;of 3 bytes at any CPU speed, that is most of the time of a busy frame, so events and bars share a limit
MIDVISUALIZERLIMIT = 8 ;per frame, a bar that has to wait is drawn 1-3 frames later. 16 is too much without DIRECT_PRINTING
	assert MIDVISUALIZERLIMIT <= 127 ;isvisualizertimeup.left is signed

AYSPECTRUMBANDS = 24 ;3 per octave, 27 Hz..7 kHz with an AY clock of 1.75 MHz
AYSPECTRUMSPAREBANDS = 8 ;above the last band, not shown, they take the harmonics so that nothing has to be checked
	assert AYSPECTRUMBANDS <= VISUALIZERMAXCHANNELS

AYSPECTRUMNOISESLOPE = 2 ;levels per band
	assert AYSPECTRUMNOISESLOPE == 2 || AYSPECTRUMNOISESLOPE == 4 ;.noisedownloop has to end at level 0
	assert VISUALIZERMAXLEVEL/AYSPECTRUMNOISESLOPE <= 18 ;.noisedownloop doesn't check for the first band, noise is loudest in band 18 or above

	struct AYSPECTRUMBAND
limit ds 1 ;level calculated from the registers
level ds 1 ;level of the bar and its events, see barvisualizer.asm; right after limit for visualizergetlimit in moonmid/ui.asm
	ends
	assert AYSPECTRUMBAND == 2 ;the code steps through the bands with inc hl and add a,a

AYSPECTRUMUPDATES = 4 ;the songs mostly repeat their sounds after 2, 3 or 4 frames
	assert AYSPECTRUMUPDATES == 4 ;.eventloop divides by 4

AYSPECTRUMHISTORY = AYSPECTRUMBAND*(AYSPECTRUMBANDS+AYSPECTRUMSPAREBANDS) ;offset of the levels of the previous updates, the newest first for each band
AYSPECTRUMBANDSSIZE = AYSPECTRUMHISTORY+AYSPECTRUMBANDS*(AYSPECTRUMUPDATES-1)
	assert AYSPECTRUMBANDSSIZE <= 256 ;ayspectrumstart clears with the high byte of the size

	struct AYSPECTRUMREGS ;in the order of the chip
toneperiods ds 6
noiseperiod ds 1
mixer ds 1
volumes ds 3
envelopeperiod ds 2
envelopeshape ds 1
	ends

	org PLAYERSTART

begin   PLAYERHEADER 0

isfilesupported
;cde = file extension
;out: zf=1 if this player can handle the file and the sound hardware is available, zf=0 otherwise
	call ismidfile
	jr nz,.checkts
	ld hl,midiplayerwindowloading
	ld (CUSTOMUIADDR),hl
	ret
.checkts
	ld a,c
	cp 't'
	jr nz,.checkpt
	ld hl,'s'*256
	sbc hl,de
	jr z,.tsmodule
.checkpt
	ld a,c
	cp 'a'
	jr nz,.checkpt2
	ld hl,'s'*256+'c'
	sbc hl,de
	ret nz
	jr .tsmodule
.checkpt2
	ld a,d
	cp 't'
	ret nz
	ld a,c
	cp 's'
	jr z,.checkst
	cp 'p'
	ret nz
	ld a,e
	cp '2'
	jr nz,.checkpt3
;prepare local variables
	ld hl,pt2playerwindowui
	ld (CUSTOMUIADDR),hl
	ret
.checkst
	ld a,e
	cp 'c'
	jr z,.tsmodule
	cp 'p'
	ret nz
	jr .tsmodule
.checkpt3
	cp '3'
	ret nz
;prepare local variables
.tsmodule
	ld hl,pt3playerwindowui
	ld (CUSTOMUIADDR),hl
	ret

cleanupvars
;out: zf=0 so this function can be used as error handler
	call visualizerstop
	xor a
	ld (titlestr),a
	inc a
	jp initprogress


playerinit
;ix = GPSETTINGS
;a = player page
;out: zf=1 if init is successful, hl=init message
	ld (playerpage),a
	ld a,(ix+GPSETTINGS.sharedpages)
	ld (page8000),a
	ld a,(ix+GPSETTINGS.sharedpages+1)
	ld (pageC000),a
	ld hl,(ix+GPSETTINGS.idlemusichook)
	ld (musicunload.idlemusichook),hl
	ld hl,(ix+GPSETTINGS.drawcustomui)
	ld (drawcustomui.callback),hl
	call visualizerinit
	call initmidi
	call cleanupvars
	ld hl,initokstr
	xor a
	ret

initmidi
;ix = GPSETTINGS
;startup has set up the UART code in gp.com, so only take its entry points and decide on .mid
	ld hl,(ix+GPSETTINGS.midinitport)
	ld (midinitport.systemcode),hl
	ld hl,(ix+GPSETTINGS.midsendbyte)
	ld (midsendbyte.systemcode),hl
	ld de,(ix+GPSETTINGS.mididevice)
	ld a,d
	or e
	ret z
	ld a,(de)
	cp '0'
	ret z
	cp '4'
	ret z
	cp '3'
	ret z
	cp '5'
	ret z
	ld hl,isfilesupported.checkts
	ld (ISFILESUPPORTEDPROCADDR),hl
	ret

playerdeinit
	ret

musicload
;cde = file extension
;hl = input file name
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
	call ismidfile
	jr nz,.ptfile
	call resetandloadmidifile
	jp nz,cleanupvars
	call midprintinfo
	ld hl,velocitylabelstr
	call setvisualizerlabel
	call midstartvisualizer
	ld a,255
	ld (isplayingmidfile),a
	ld hl,DEVICE_MIDI_UART_MASK
	xor a
	ret
.ptfile
	ld a,c
	add a,e
	ld (fileformat),a
	ex de,hl
	call openstream_file
	or a
	jp nz,cleanupvars
page8000=$+1
	ld a,0
	SETPG8000
pageC000=$+1
	ld a,0
	SETPGC000
	ld de,MDLADDR
	ld hl,de
	call readstream_file
	push hl
	call closestream_file
	pop ix
fileformat=$+1 ;first + last letter of the file extension
	ld a,0
	ld hl,stcinit
	cp 's'+'c'
	jr z,.stmodule
	ld hl,stpinit
	cp 's'+'p'
	jr z,.stmodule
	ld hl,ascinit
	cp 'a'+'c'
	jr nz,.ptmodule
.stmodule
	call stinit
	ld hl,stplay
	jr c,.startmusic
	ld hl,loadingerrorstr
	ld (ERRORSTRINGADDR),hl
	jp cleanupvars
.ptmodule
	call getconfig
	ld (SETUP),a
	ld de,MDLADDR
	add hl,de
	ex hl,de
	call INIT
	ld hl,PLAY
.startmusic
playerpage=$+1
	ld a,0
	OS_SETMUSIC
	xor a
	ld (isplayingmidfile),a
	ld hl,spectrumlabelstr
	call setvisualizerlabel
	call ayspectrumstart
	ld a,(is_ts)
	or a
	ld hl,DEVICE_AY_MASK
	jr z,$+5
	ld hl,DEVICE_TURBOSOUND_MASK
	xor a
	ret

musicunload
	call cleanupvars
	ld a,(isplayingmidfile)
	or a
	jp nz,midunload
	OS_GETMAINPAGES
;the player page can be freed after unloading, so switch to the empty hook in gp.com
	ld a,d ;the page of gp.com
.idlemusichook=$+1
	ld hl,0
	OS_SETMUSIC
	jp MUTE

musicplay
;out: zf=0 if still playing, zf=1 otherwise
	ld a,(isplayingmidfile)
	or a
	jp nz,midplay
	YIELD
	ld a,(visualizerdraw.isvisible)
	or a
	jr z,.nospectrum
	ld a,(is_ts)
	call ayspectrumupdate
	ld a,127 ;no limit, the interrupt plays the music
	ld (isvisualizertimeup.left),a
	call visualizerdraw
.nospectrum
	ld a,(SETUP)
	and 2
	ld a,(VARS1+VRS.CurPos)
	call z,updateprogress
	ld a,(SETUP)
	cpl
	and 128
	ret

isvisualizertimeup
;hl = address of the level of the bar to draw
;out: cf=1 if no more bars can be drawn in this frame, otherwise the limit of the bar is cleared for the next notes
;keeps bc, de, hl
.left=$+1 ;bars left, smfchannelevent counts it down too
	ld a,0
	dec a
	ld (.left),a
	rla
	ret c
	dec hl
	ld (hl),0
	inc hl
	ret

setvisualizerlabel
;hl = text for the visualizer window
	ld de,visualizerlabelstr
.copyloop
	ld a,(hl)
	ld (de),a
	inc hl
	inc de
	or a
	jr nz,.copyloop
	ret

ayspectrumstart
	ld hl,ayspectrumbands
	ld de,ayspectrumbands+1
	ld bc,AYSPECTRUMBANDSSIZE-1
	ld (hl),b
	ldir
	ld a,AYSPECTRUMBANDS
	ld hl,ayspectrumbands+AYSPECTRUMBAND.level
	ld de,AYSPECTRUMBAND
	jp visualizerstart

ayspectrumupdate
;calculates the bands from the registers of the AY and sets events for those that are higher than their bars
;most songs switch their channels between several sounds every frame or two, so the bars show the average of a few updates,
;otherwise all these sounds would look loud and continuous
;a = 0 for a single AY, other values for TurboSound
	ld hl,ayspectrumbands+AYSPECTRUMBAND.limit
	ld de,AYSPECTRUMBAND
	ld b,AYSPECTRUMBANDS
	ld (hl),d
	add hl,de
	djnz $-2
	or a
	jr z,.singleay
	ld a,0xfe
	call .addturbosoundchip
	ld a,0xff
	call .addturbosoundchip
	jr .setevents
.addturbosoundchip
	ld bc,0xfffd
	out (c),a
	jr ayspectrumadd
.singleay
	call ayspectrumadd ;doesn't select a chip, the PT3 player doesn't either, so it can be any of the two
.setevents
	ld hl,ayspectrumbands
	ld de,ayspectrumbands+AYSPECTRUMHISTORY
	ld b,AYSPECTRUMBANDS
.eventloop
	push bc
	ld c,(hl)
	ex de,hl
	ld a,c
	ld b,AYSPECTRUMUPDATES-1
.historyloop
;a = sum, c = level that moves into the history
	add a,(hl)
	push af
	ld a,(hl)
	ld (hl),c
	ld c,a
	pop af
	inc hl
	djnz .historyloop
	ex de,hl
;average rounded to a multiple of 4: a held bar falls by up to 2 levels and rises again on every update, its height must stay the same
	add a,8
	rrca
	rrca
	and 0x3c
	ld (hl),a
	ld c,a
	inc hl
	ld a,(hl)
	cp c
	jr nc,.nextband
	or (1<<VISUALIZEREVENTBIT)|(1<<VISUALIZERNOTEBIT)
	ld (hl),a
.nextband
	inc hl
	pop bc
	djnz .eventloop
	ret

ayspectrumadd
;adds the sound of the selected chip to the bands, the loudest source in a band wins:
;- tone: its frequency and the harmonics 3, 5 and 7 of a square wave
;- noise: loudest at half the clock of the noise generator, quieter in the bands below and above
;- envelope: full volume, and a tone too if it repeats fast enough, this is how AY basses are made
;channels without tone and noise are silent, unless they use the envelope
;the interrupt can select another register between the two port accesses, this gives one wrong picture at most and doesn't
;affect the music
	ld hl,ayspectrumregs
	ld bc,0xfffd
	xor a
.readloop
	out (c),a
	in e,(c)
	ld (hl),e
	inc hl
	inc a
	cp AYSPECTRUMREGS
	jr nz,.readloop
;the unused bits can have any value, YM chips return what was written
	ld hl,ayspectrumregs+AYSPECTRUMREGS.toneperiods
	ld de,ayspectrumregs+AYSPECTRUMREGS.volumes
	ld a,(ayspectrumregs+AYSPECTRUMREGS.mixer)
	ld c,a ;bit 0 = tone, bit 3 = noise of the current channel, 0 means on
	ld b,3
	ld ix,0 ;ixh = 1 if a channel uses the envelope, ixl = level of the loudest noise
.channelloop
	ld a,(de)
	inc de
	and 0x1f
	sub 7
	jr c,.nextchannel ;too quiet for a bar
	jr z,.nextchannel
	cp 16-7
	jr c,.hasvolume
	ld ixh,1
	ld a,15-7
.hasvolume
	add a,a ;a volume step is 3 dB, the same as 4 levels
	add a,a
	bit 3,c
	jr nz,.nonoise
	cp ixl
	jr c,.nonoise
	ld ixl,a
.nonoise
	bit 0,c
	jr nz,.nextchannel
	push bc
	push de
	push hl
	ld e,a
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
	add hl,hl ;drops the unused bits
	add hl,hl
	add hl,hl
	add hl,hl
	call ayspectrumaddtone
	pop hl
	pop de
	pop bc
.nextchannel
	inc hl
	inc hl
	rrc c
	djnz .channelloop
;noise
	ld a,ixl
	or a
	jr z,.noisedone
	ld a,(ayspectrumregs+AYSPECTRUMREGS.noiseperiod)
	and 0x1f
	ld l,a
	ld h,0
	add hl,hl ;half the clock of the noise generator
	add hl,hl
	add hl,hl
	add hl,hl
	add hl,hl
	call ayspectrumgetband
	jr c,$+4
	ld a,AYSPECTRUMBANDS-1
	call ayspectrumgetaddress
	push hl
	ld a,ixl
.noisedownloop
	cp (hl)
	jr c,$+3
	ld (hl),a
	dec hl
	dec hl
	sub AYSPECTRUMNOISESLOPE
	jr nz,.noisedownloop
	pop hl
	ld a,ixl
	ld b,AYSPECTRUMSPAREBANDS
.noiseuploop
	inc hl
	inc hl
	sub AYSPECTRUMNOISESLOPE
	jr z,.noisedone
	cp (hl)
	jr c,$+3
	ld (hl),a
	djnz .noiseuploop
.noisedone
;envelope
	dec ixh
	ret nz
	ld a,(ayspectrumregs+AYSPECTRUMREGS.envelopeshape)
	and %1011
	sub %1000
	ret c ;the shapes 0-7 don't repeat
	rra
	ret c ;the odd ones don't either
	ld b,a ;1 = up and down, twice as long as the sawtooth
	ld hl,(ayspectrumregs+AYSPECTRUMREGS.envelopeperiod)
	ld a,h
	or a
	ret nz ;below the first band, it's heard as tremolo
	ld h,l ;a sawtooth is as long as a tone with 16 times the period
	ld l,a
	dec b
	jr nz,.sawtooth
	add hl,hl
	ret c
.sawtooth
	ld e,VISUALIZERMAXLEVEL
	jp ayspectrumaddtone

ayspectrumgetband
;hl = tone period*16
;out: cf=1, a = band. cf=0 if the frequency is above the last band
;keeps de
	ld a,-3
	ld b,AYSPECTRUMBANDS/3
.octaveloop
	add a,3
	add hl,hl
	jr c,.hasoctave
	djnz .octaveloop
	ret
.hasoctave
	ld b,a
	ld a,h ;the period is 1+h/256 times the shortest one of the octave
	cp 151 ;2^(2/3)
	jr nc,.hasband
	inc b
	cp 67 ;2^(1/3)
	jr nc,.hasband
	inc b
.hasband
	ld a,b
	scf
	ret

ayspectrumgetaddress
;a = band
;out: hl = address of its limit
	add a,a
	add a,ayspectrumbands%256
	ld l,a
	adc a,ayspectrumbands/256
	sub l
	ld h,a
	ret

ayspectrumaddtone
;hl = tone period*16
;e = level
	call ayspectrumgetband
	ret nc ;hardly audible, and players use such periods to hear only the envelope
	call ayspectrumgetaddress
	ld a,e
	cp (hl)
	jr c,$+3
	ld (hl),a
	ld bc,5*AYSPECTRUMBAND ;harmonic 3, -9.5 dB
	add hl,bc
	sub 12
	ret c
	cp (hl)
	jr c,$+3
	ld (hl),a
	ld c,2*AYSPECTRUMBAND ;harmonic 5, -14 dB
	add hl,bc
	sub 20-12
	ret c
	cp (hl)
	jr c,$+3
	ld (hl),a
	inc hl ;harmonic 7, -17 dB
	inc hl
	sub 24-20
	ret c
	cp (hl)
	ret c
	ld (hl),a
	ret

findts
;ix = file size
;out: zf = 1 if TS data is found, hl = offset to the second module if available
	ld de,MDLADDR
	add ix,de ;past-the-end address of the data buffer
	ld a,'0'
	cp (ix-4)
	ret nz
	ld a,'2'
	cp (ix-3)
	ret nz
	ld a,'T'
	cp (ix-2)
	ret nz
	ld a,'S'
	cp (ix-1)
	ret nz
	ld hl,(ix-12)
	ret

getconfig
;ix = file size
;out: a = player config bits, hl = offset to the second module if available
	ld a,(MDLADDR)
	cp 'V'
	jr z,.ispt3
	cp 'P'
	jr z,.ispt3
	ld a,%00000011 ;PT2
	ret
.ispt3
	ld a,(MDLADDR+101)
	call setprogressdelta
	ld de,MDLADDR+30
	ld b,68
	call settitle
	call findts
	ld a,%00010001 ;2xPT3
	ret z
	ld a,%00100001 ;PT3
	ret

settitle
;de = text
;b = its length
	push bc
	push de
	ld hl,titlestr
	ld de,titlestr+1
	ld bc,TITLELENGTH-1
	ld (hl),' '
	ldir
	xor a
	ld (de),a
	ld hl,titlestr-1
	pop de
	pop bc
	ld c,TITLELENGTH
.copytitleloop
	ld a,(de)
	inc de
	cp ' '
	jr nz,$+5
	cp (hl)
	jr z,$+7
	inc hl
	ld (hl),a
	dec c
	jr z,$+4
	djnz .copytitleloop
	ld a,c
	cp 60
	ret c
	xor a
	ld (titlestr),a
	ret

	include "../_sdk/file.asm"
	include "ptsplay/ptsplay.asm"
	include "ptsplay/stplay.asm"
	include "ptsplay/ascplay.asm"
	include "common/memorystream.asm"
	include "common/muldiv.asm"
	include "common/turbo.asm"
	include "common/barvisualizer.asm"
	include "progress.asm"
	include "common/smf.asm"
	define RCPSYSEX
	include "common/rcp.asm"
	include "common/decimal.asm"

midinitport
.systemcode=$+1
	jp 0 ;the copy in gp.com (midiuart.asm), set up by startup

smfchannelevent
;b = status, c = data 1, d = data 2 (3-byte events), e = channel
	ld hl,isvisualizertimeup.left
	dec (hl)
	ld a,b
	and 0xf0
	cp 0x90
	call z,midmarknote
	ld h,b
	ld l,c
	ld a,b
	and 0x60
	cp 0x40
	jr z,midsend2 ;program change and channel pressure have one data byte
	ld h,c
	ld l,d
	ld d,b
midsend3
;dhl = data
	call midsendbyte
midsend2
;hl = data
	ld d,h
	call midsendbyte
	ld d,l
smfsysexbyte
midsendbyte
;d = data
.systemcode=$+1
	jp 0 ;the cycle-counted copy in gp.com (midiuart.asm), its bit timing breaks in contended memory

loadingerrorstr
	db "Unable to load the file!",0

resetandloadmidifile
;hl = input file name
;out: zf=1 if loaded, zf=0 otherwise
	push hl
	call midinitport
;reset the reciever
	ld d,255
	call midsendbyte
	pop de
	call memorystreamloadfile
	ld hl,loadingerrorstr
	call z,midsongload
	ret z
	ld (ERRORSTRINGADDR),hl
	call turnturboon
	ld a,(memorystreamerrorcode)
	or a
	ret nz
	jp memorystreamfree ;sets zf=0

midmute
	ld e,0xb0
	ld b,MIDCHANNELS
.loop	push bc
	ld d,e
	ld hl,123*256
	call midsend3 ;notes off
	ld d,e
	ld hl,120*256
	call midsend3 ;sounds off
	ld d,e
	ld hl,121*256
	call midsend3 ;controllers off
	pop bc
	inc e
	djnz .loop
	ret

midunload
	call midmute
	call turnturboon
	jp memorystreamfree

midplay
	YIELD
	ld a,MIDVISUALIZERLIMIT
	ld (isvisualizertimeup.left),a
	call midsongplay
	ret z
	call midupdateui
	call visualizerdraw
	or 1
	ret

	include "moonmid/ui.asm"

initokstr
	db "OK\r\n",0
playernamestr
	db "AY PT/ST/ASC/UART",0
spectrumlabelstr
	db "Spectrum",0
velocitylabelstr
	db "Note Velocity",0
VISUALIZERLABELSIZE = $-velocitylabelstr ;the longest one
pt3playerwindowui
	PROGRESSIVEPLAYERWINDOWTEMPLATE titlestr,musicprogress+1
pt2playerwindowui
	PLAYERWINDOWTEMPLATE 0
end

titlestr ds TITLELENGTH+1
visualizerlabelstr ds VISUALIZERLABELSIZE
isplayingmidfile ds 1
smfinfo SMFINFO
smfplayer SMFPLAYER
rcpplayer RCPPLAYER
ayspectrumregs AYSPECTRUMREGS
ayspectrumbands ds AYSPECTRUMBANDSSIZE
	align 256 ;midui.tempostr must not cross a page, see moonmid/ui.asm
midui MIDUI

	assert $ <= PLAYEREND ;ensure everything is within the player page

	savebin "pt3.bin",begin,end-begin
