; MoonBlaster Wave modules player
; LLM-generated code: visualizer written by Claude Opus (Anthropic) in Claude Code

	DEVICE ZXSPECTRUM128
	include "../_sdk/sys_h.asm"
	include "playerdefs.asm"

	org PLAYERSTART

begin   PLAYERHEADER playerwindowloading

TITLELENGTH = 50
WAVEKITNAMELENGTH = 8
INSTRUMENTSLOTS = 48
INSTRUMENTMASK = 63 ;keeps wrong numbers in damaged songs inside instrumentsused
	assert INSTRUMENTSLOTS <= INSTRUMENTMASK
PATTERNSTEPS = 16
MBWAVE_CODE_ADDR = 0xc000
MWMNOTEOFF = 97 ;events of a pattern step, smaller ones are notes
MWMINSTRUMENT = 98 ;the first of INSTRUMENTSLOTS events
MWMVOLUME = 146
MWMSTEREO = 178 ;the first one after the volumes
MWMENDPATTERN = 24 ;in the command column
SAMPLESADDR = 0x200300 ;load_mwktones puts the samples of the wavekit there

	struct MWMCHANNEL
volume ds 1 ;as in the volume register, total level*2
visualizerlevel ds 1 ;level of the bar and its events, see barvisualizer.asm; right after volume for visualizergetlimit
	ends
	assert MWMCHANNEL == 2 ;mwmupdatevisualizer steps with inc ix

isfilesupported
;cde = file extension
;out: zf=1 if this player can handle the file and the sound hardware is available, zf=0 otherwise
	ld a,c
	cp 'm'
	ret nz
	ld hl,'wm'
	sbc hl,de
	ret

cleanupvars
;out: zf=0 so this function can be used as error handler
	call visualizerstop
	ld hl,playerwindowloading
	ld (CUSTOMUIADDR),hl
	ld hl,SAMPLESADDR/256
	ld (sample_address+1),hl ;no samples if the song doesn't need a wavekit
	xor a
	ld (titlestr),a
	inc a
	jp initprogress

playerinit
;ix = GPSETTINGS
;a = player page
;out: zf=1 if init is successful, hl=init message
	ld a,(ix+GPSETTINGS.moonsoundstatus)
	cp 2
	ld hl,nodevicestr
	ret nz
	call visualizerinit
	push ix
	OS_NEWPAGE
	pop ix
	or a
	ld hl,outofmemorystr
	ret nz
	ld a,e
	ld (mbwavepage),a
	SETPGC000
;move mbwave to its own page
	ld hl,mbwavecode
	ld de,MBWAVE_CODE_ADDR
	ld bc,mbwavecodesize
	ldir
	ld a,(ix+GPSETTINGS.sharedpages+0) : ld (songdata_bank1+0),a
	ld a,(ix+GPSETTINGS.sharedpages+1) : ld (songdata_bank1+1),a
	ld a,(ix+GPSETTINGS.sharedpages+2) : ld (songdata_bank1+2),a
	call cleanupvars
	xor a
	ld hl,initokstr
	ret

playerdeinit
mbwavepage=$+1
	ld e,0
	OS_DELPAGE
	ret

musicload
;cde = file extension
;hl = input file name
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
;
;First try loading wavekit with the same filename as input file.
;This allows overriding wavekit specified in MWM header without
;having the file edited.
	ld a,(mbwavepage)
	SETPGC000
	ld de,wavekiterrorstr
	ld (ERRORSTRINGADDR),de
	ld (filenameaddr),hl
	ld c,'.'
	call findlastchar ;out: de = after last dot or start
	ld hl,2
	add hl,de
	ld (hl),'k'
filenameaddr=$+1
	ld de,0
	push hl
	call openstream_file
	pop hl
	ld (hl),'m'
	or a
	jr nz,nowavekitoverride
	ld hl,(filenameaddr)
	ld c,'/'
	call findlastchar ;out: de = after last slash or start
	ex de,hl
	call setwavekitname
	jr loadmwkdata
nowavekitoverride
;didn't find wavekit, so now have to load and parse module header
	ld de,(filenameaddr)
	call openstream_file
	or a
	jp nz,cleanupvars
	ld a,(songdata_bank1)
	SETPG8000
	ld de,0x8000
	ld hl,284
	call readstream_file
	call closestream_file
;check if this is a valid MWM file
	ld de,0x8000
	ld a,8 ;file type 8 = wave user song
	call check_header
	jp nz,cleanupvars
	ld hl,0x8114
	call setwavekitname
;check if wavekit is needed
	ld hl,0x8114
	ld de,mwknone
	ld b,8
	call chk_headerlus
	jr z,loadmwm
;build filename
	ld hl,(filenameaddr)
	ld de,0x8000
	call strcopy_hltode
	ld hl,0x8000
	ld c,'/'
	call findlastchar ;out: de = after last slash or start
	ld hl,0x8114
	ld b,8
filenamecopyloop
	ld a,(hl)
	cp ' '
	jr z,donefilenamecopy
	ld (de),a
	inc hl
	inc de
	djnz filenamecopyloop
donefilenamecopy
	ex de,hl
	ld (hl),'.'
	inc hl
	ld (hl),'m'
	inc hl
	ld (hl),'w'
	inc hl
	ld (hl),'k'
	inc hl
	ld (hl),0
;load wavekit
	ld de,0x8000
	call openstream_file
	or a
	jp nz,cleanupvars
loadmwkdata
	call mwkload
	push af
	call closestream_file
	pop af
	jp nz,cleanupvars
loadmwm
	ld hl,moduleerrorstr
	ld (ERRORSTRINGADDR),hl
	ld de,(filenameaddr)
	call openstream_file
	or a
	jp nz,cleanupvars
	call mwmload
	push af
	call closestream_file
	pop af
	jp nz,cleanupvars
	call start_music
;set music length
	ld a,(xloop)
	ld c,a
	ld b,0
	cp 255
	ld a,(xleng)
	jr nc,noloopinmusic
;the loop is played one additional time
	ld l,a
	ld h,b
	add hl,hl
	sbc hl,bc
	ld a,l
	srl h
noloopinmusic
	rra
	adc a,b
	call setprogressdelta
	call mwmprintinfo
	ld hl,mwmchannels
	ld de,mwmchannels+1
	ld bc,OPL4MAXWAVECHANNELS*MWMCHANNEL-1
	ld (hl),0
	ldir
	ld a,OPL4MAXWAVECHANNELS
	ld hl,mwmchannels+MWMCHANNEL.visualizerlevel
	ld de,MWMCHANNEL
	call visualizerstart
;set title
	ld hl,0x80dc
	ld de,titlestr
	ld bc,TITLELENGTH
	ldir
	xor a
	ld (de),a
;init progress vars
	ld (lastplaypos),a
	ld (lastplaystep),a
	ld (loopcounter),a
	ld hl,0
	ld (playposacc),hl
	ld (ERRORSTRINGADDR),hl
	ld hl,playerwindowui
	ld (CUSTOMUIADDR),hl
	ld hl,DEVICE_MOONSOUND_MASK
	ret

musicunload
	call cleanupvars
	jp stop_music

musicplay
;out: zf=0 if still playing, zf=1 otherwise
	call visualizerdraw ;uses the time that would be spent waiting for the timer
	ld a,(play_busy)
	or a
	ret z
	in a,(MOON_STAT)
	rlca
	jr nc,$-3
	call play_int
	ld a,(play_timercnt)
	or a
	call z,mwmupdatevisualizer
;update progress when the steps start again, play_pos doesn't change if a single position is looped
	ld a,(play_step)
lastplaystep=$+1
	cp 0
	ld (lastplaystep),a
	jr nc,playposunchanged
lastplaypos=$+1
	ld b,0
	ld a,(play_pos)
	ld (lastplaypos),a
	sub b
	jr z,loopwasencountered
	jr nc,loopwasnotencountered
loopwasencountered
	ld hl,xleng
	add a,(hl)
	ld hl,xloop
	sub (hl)
	ld hl,loopcounter
	inc (hl)
loopwasnotencountered
playposacc=$+1
	ld hl,0
	ld c,a
	ld b,0
	add hl,bc
	ld (playposacc),hl
	ld a,l
	srl h
	rra
	call updateprogress
playposunchanged
	ld a,(play_busy)
	or a
	ret z
loopcounter=$+1
	ld a,0
	cp 2 ;repeat the loop once
	sbc a,a
	ret

mwmupdatevisualizer
;reports the notes and volumes of the step that has just been played, step_buffer keeps it until the next one is unpacked
;note off isn't reported: the sample fades out, so the bar just goes on falling
	ld hl,step_buffer
	ld de,PTW_SIZE
	ld ix,mwmchannels
	ld iy,play_table_wav
	ld b,OPL4MAXWAVECHANNELS
.channelloop
	ld a,(hl)
	inc hl
	or a
	jr z,.nextchannel
	ld c,(1<<VISUALIZEREVENTBIT)|(1<<VISUALIZERNOTEBIT)
	cp MWMNOTEOFF
	jr c,.report
	ld c,1<<VISUALIZEREVENTBIT
	cp MWMVOLUME
	jr c,.nextchannel
	cp MWMSTEREO
	jr nc,.nextchannel
.report
	ld a,(iy+15)
	ld (ix+MWMCHANNEL.volume),a
	ld a,(ix+MWMCHANNEL.visualizerlevel)
	or c
	ld (ix+MWMCHANNEL.visualizerlevel),a
.nextchannel
	add iy,de
	inc ix
	inc ix
	djnz .channelloop
	ret

visualizergetlimit
;hl = address of the channel's visualizerlevel
;out: c = level for its volume, 4 less for every 3 dB, that is 16 in the volume register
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
;keeps bc, de, hl
	in a,(MOON_STAT)
	rla
	ret

strcopy_hltode
	ld a,(hl)
	ld (de),a
	or a
	ret z
	inc hl
	inc de
	jr strcopy_hltode

;c = character
;hl = poi to filename in string
;out: de = after last dot or start
findlastchar
	ld d,h
	ld e,l ;de = after last char
findlastchar0
	ld a,(hl)
	inc hl
	or a
	ret z
	cp c
	jr nz,findlastchar0
	jr findlastchar

setwavekitname
;hl = file name, ends with a dot or after WAVEKITNAMELENGTH characters
	ld de,wavekitnamestr
	ld b,WAVEKITNAMELENGTH
.copyloop
	ld a,(hl)
	cp '.'
	jr z,.done
	ld (de),a
	inc hl
	inc de
	djnz .copyloop
.done
	xor a
	ld (de),a
	ret

mwmcountinstruments
;out: a = number of instruments that play notes
;goes through all positions like the replayer, leaves songdata_bank1 at 0x8000
	ld hl,instrumentsused
	ld de,instrumentsused+1
	ld bc,INSTRUMENTMASK
	ld (hl),0
	ldir
	ld hl,xbegwav
	ld de,channelinstruments
	ld bc,OPL4MAXWAVECHANNELS
	ldir
	ld a,(xleng)
	inc a
	ld b,a
.positionloop
	push bc
	call .scanposition
	ld a,(songdata_bank1)
	SETPG8000
	pop bc
	inc c
	djnz .positionloop
	ld hl,instrumentsused+1
	ld b,INSTRUMENTSLOTS
	xor a
.countloop
	add a,(hl)
	inc hl
	djnz .countloop
	ret
.scanposition
;c = position
	ld hl,(pos_address)
	ld b,0
	add hl,bc
	ld c,(hl)
	ld hl,(pat_address)
	add hl,bc
	add hl,bc
	ld a,(hl)
	inc hl
	ld h,(hl)
	ld l,a
;bits 14-15 = number of the page
	ld a,h
	rlca
	rlca
	and 3
	ld c,a
	set 7,h
	res 6,h
	ex de,hl
	ld hl,songdata_bank1
	add hl,bc
	ld a,(hl)
	SETPG8000
	ex de,hl
	ld b,PATTERNSTEPS
.steploop
;the event of the first channel or 255 for an empty step, 24 bits for the other channels and the command, their events
	ld a,(hl)
	inc hl
	cp 255
	jr z,.nextstep
	push bc
	ld de,hl
	inc hl
	inc hl
	inc hl
	ld ix,channelinstruments
	call .processevent
	ld bc,(OPL4MAXWAVECHANNELS-1)*256+0x80 ;c = bits, a 1 behind the last one
.channelloop
	sla c
	jr nz,.hasbit
	ld a,(de)
	inc de
	rla
	ld c,a
.hasbit
	inc ix
	jr nc,.nextchannel
	ld a,(hl)
	inc hl
	call .processevent
.nextchannel
	djnz .channelloop
	sla c
	pop bc
	jr nc,.nextstep
	ld a,(hl)
	inc hl
	cp MWMENDPATTERN
	ret z
.nextstep
	djnz .steploop
	ret
.processevent
;a = event
;ix = address of the channel's instrument
	or a
	ret z
	cp MWMNOTEOFF
	jr c,.note
	sub MWMINSTRUMENT-1
	ret z
	cp INSTRUMENTSLOTS+1
	ret nc
	ld (ix),a
	ret
.note
	push hl
	ld a,(ix)
	and INSTRUMENTMASK
	add a,instrumentsused%256
	ld l,a
	adc a,instrumentsused/256
	sub l
	ld h,a
	ld (hl),1
	pop hl
	ret

mwmprintinfo
	call mwmcountinstruments
	ld de,instnumstr
	call atodecimalstring
	ld hl,(sample_address+1)
	ld de,-SAMPLESADDR/256
	add hl,de
	srl h
	rr l
	srl h
	rr l
	ld de,samplesizestr
	call hltodecimalstring
	ld hl,kbytestr
	jp strcopy_hltode

load_file
	push de
	push ix
	call readstream_file
	pop ix
	pop de
	ret

selbank_FE
	SETPG8000
	ret

	include "../_sdk/file.asm"
	include "common/opl4.asm"
	include "common/barvisualizer.asm"
	include "progress.asm"
	include "common/decimal.asm"

visualizerlabelstr
	db "Channels",0
initokstr
	db "OK\r\n",0
nodevicestr
	db "no device!\r\n",0
outofmemorystr
	db "Out of memory!",0
mwknone
	db "NONE    "
playernamestr
	db "MBWave",0
wavekiterrorstr
	db "Unable to load wavekit!",0
moduleerrorstr
	db "Failed to load the module!",0
trackertextstr
	db "Tracker: MoonBlaster Wave",0
wavekittextstr
	db "Wavekit: "
wavekitnamestr
	ds WAVEKITNAMELENGTH+1
instnumtextstr
	db "Instruments: "
instnumstr
	ds 3
samplesizetextstr
	db "Custom samples: "
samplesizestr
	ds 7
kbytestr
	db "KB",0
playerwindowloading
	PROGRESSIVEPLAYERWINDOWTEMPLATE titlestr,musicprogress+1
playerwindowui
	INFOWINDOWTEMPLATE titlestr,musicprogress+1
	CUSTOMUIPRINTTEXT ,9,14,trackertextstr
	CUSTOMUIPRINTTEXT ,9,15,wavekittextstr
	CUSTOMUIPRINTTEXT ,49,14,instnumtextstr
	CUSTOMUIPRINTTEXT ,46,15,samplesizetextstr
	CUSTOMUIDRAWEND
titlestr
	ds TITLELENGTH+1
mwmchannels
	ds OPL4MAXWAVECHANNELS*MWMCHANNEL
channelinstruments
	ds OPL4MAXWAVECHANNELS
instrumentsused
	ds INSTRUMENTMASK+1

	assert $ <= PLAYEREND ;ensure everything is within the player page

mbwavecode
	disp MBWAVE_CODE_ADDR
	include "mbwave/basic.asm"
	assert $ <= 0x10000
	ent
mbwavecodesize=$-mbwavecode
end

	savebin "mwm.bin",begin,end-begin
