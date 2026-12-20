; XM player for MoonSound
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

	DEVICE ZXSPECTRUM128
	include "../_sdk/sys_h.asm"
	include "playerdefs.asm"

TITLELENGTH = 64
TRACKERNAMELENGTH = 20
MEMORYSTREAMMAXPAGES = 20
MEMORYSTREAMERRORMASK = 0

	org PLAYERSTART

begin   PLAYERHEADER 0

isfilesupported
;cde = file extension
;out: zf=1 if this player can handle the file and the sound hardware is available, zf=0 otherwise
	ld a,'x'
	cp c
	ret nz
	ld hl,'m'*256
	sbc hl,de
	ret

cleanupvars
;out: zf=0 so this function can be used as error handler
	ld hl,playerwindowloading
	ld (CUSTOMUIADDR),hl
	xor a
	ld (titlestr),a
	ld (currentposition),a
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
	ld (.settingsaddr),ix
	ld (.settingsaddr2),ix
	ld hl,(ix+GPSETTINGS.drawprogresscallback)
	ld (drawsampleloadingprogress.callback),hl
	OS_NEWPAGE
	or a
	ld hl,outofmemorystr
	ret nz
	ld a,e
	ld (xmlinearperiodlookuppage),a
	SETPGC000
	ld hl,xmperiodlookup
	ld de,0xc000
	ld bc,0x4000
	ldir
.settingsaddr=$+2
	ld ix,0
	ld a,(ix+GPSETTINGS.sharedpages)
	SETPGC000
;the amiga table tail is in the shared page at 0xc000, move it below 0xc000 first
	ld hl,periodlookup
	ld de,xmperiodlookup
	ld bc,0x4000
	ldir
	OS_NEWPAGE
	or a
	jr nz,.outofmemory
	ld a,e
	ld (xmamigaperiodlookuppage),a
	SETPGC000
	ld hl,xmperiodlookup
	ld de,0xc000
	ld bc,0x4000
	ldir
;start initing vars after the tables were copied
.settingsaddr2=$+2
	ld ix,0
	ld a,(ix+GPSETTINGS.sharedpages)
	ld (xmfilebufferpage),a
	ld a,(ix+GPSETTINGS.sharedpages+2)
	ld (xmmirrorbufferpage),a
	call cleanupvars
	xor a
	ld hl,initokstr
	ret
.outofmemory
	ld a,(xmlinearperiodlookuppage)
	ld e,a
	OS_DELPAGE
	ld hl,outofmemorystr
	or 1
	ret

playerdeinit
xmlinearperiodlookuppage=$+1
	ld e,0
	OS_DELPAGE
xmamigaperiodlookuppage=$+1
	ld e,0
	OS_DELPAGE
	ret

musicload
;cde = file extension
;hl = input file name
;out: hl = device mask, zf=1 if the file is ready for playing, zf=0 otherwise
	ex de,hl
	call xmload
	jp nz,cleanupvars ;sets zf=0
	call xmprintinfo
	ld a,(xminfo.songlength)
	call setprogressdelta
	ld hl,xmheader.trackername
	ld de,trackerstr
	ld bc,TRACKERNAMELENGTH
	ldir
	xor a
	ld (de),a
	ld hl,xmheader.modulename
	ld de,titlestr
	ld bc,XMHEADER.byte1a-XMHEADER.modulename
	ldir
;drop trailing spaces and zeroes, an empty title shows the file name
	ld b,XMHEADER.byte1a-XMHEADER.modulename
.trimtitleloop
	dec de
	ld a,(de)
	cp ' '+1
	jr nc,.filltitle
	djnz .trimtitleloop
	xor a
	ld (de),a
	jr .notitle
.filltitle
	inc de
	ld a,TITLELENGTH
	sub b
	ld b,a
	ld a,' '
.filltitleloop
	ld (de),a
	inc de
	djnz .filltitleloop
	xor a
	ld (de),a
.notitle
	ld hl,playerwindowui
	ld (CUSTOMUIADDR),hl
	xor a
	ld hl,DEVICE_MOONSOUND_MASK
	ret

musicunload
	call cleanupvars
	jp xmunload

musicplay
;out: zf=0 if still playing, zf=1 otherwise
	call xmplay
	ret z
	ld a,(xmplayer.patterntableindex)
	call updateprogress
	ld a,(xmplayer.patterntableindex)
;check if the position is increasing monotonically
	ld hl,currentposition
	cp (hl)
	ld (hl),a
	ccf
	sbc a
	ret

	include "../_sdk/file.asm"
	include "common/memorystream.asm"
	include "common/opl4.asm"
	include "moonmod/common.asm"
	include "moonmod/xm.asm"
	include "progress.asm"

atodecimalstring
;a = number
;de = string buffer
	ld l,a
	ld h,0
hltodecimalstring
;hl = number
;de = string buffer
	ld ixl,e
	ld bc,-10000
	inc ixl
	call .writedigit
	ld bc,-1000
	call .writedigit
	ld bc,-100
	call .writedigit
	ld bc,-10
	call .writedigit
	ld bc,-1
	dec ixl ;ensure the last zero is printed
	call .writedigit
	xor a
	ld (de),a
	ret
.writedigit
	ld a,'0'-1
	inc a
	add hl,bc
	jr c,$-2
	sbc hl,bc
	ld (de),a
	inc de
	cp '0'
	ret nz
;remove leading zeroes
	ld a,e
	cp ixl
	ret nz
	dec de
	ret

strcopy_hltode
	ld a,(hl)
	ld (de),a
	or a
	ret z
	inc hl
	inc de
	jr strcopy_hltode

xmprintinfo
	ld de,chnumstr
	ld a,(xminfo.channelnum)
	call atodecimalstring
	ld de,instnumstr
	ld a,(xminfo.instrumentnum)
	call atodecimalstring
	ld hl,(xminfo.samplesizesinkb)
	ld de,samplesizestr
	call hltodecimalstring
	ld hl,kbytestr
	jp strcopy_hltode

drawsampleloadingprogress
.callback=$+1
	jp 0

trackertextstr db "Tracker: ",0
chnumtextstr db "Channels: "
chnumstr ds 4
instnumtextstr db "Instruments: "
instnumstr ds 4
samplesizetextstr db "Samples: "
samplesizestr ds 10
kbytestr db "KB",0

playernamestr
	db "MoonSound XM",0
outofmemorystr
	db "Out of memory!",0
initokstr
	db "OK\r\n",0
nodevicestr
	db "no device!\r\n",0
loadingtitlestr
	db "Loading tracker module...",0
playerwindowloading
	PROGRESSIVELOADINGWINDOWTEMPLATE loadingtitlestr,musicprogress+1

playerwindowui
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,6,8,66,7
	CUSTOMUISETCOLOR ,15
	CUSTOMUISEPARATOR ,7,13,64,196,196,196
	CUSTOMUIPLAYERWINDOWTITLE ,8,8
	CUSTOMUISONGTITLE ,8,10,titlestr
	CUSTOMUIPLAYPROGRESS ,8,11,musicprogress+1
	CUSTOMUIPLAYTIME ,67,8
	CUSTOMUISETCOLOR ,COLOR_PANEL_FILE
	CUSTOMUIPRINTTEXT ,9,14,trackertextstr
	CUSTOMUIPRINTTEXT ,18,14,trackerstr
	CUSTOMUIPRINTTEXT ,8,15,chnumtextstr
	CUSTOMUIPRINTTEXT ,49,14,instnumtextstr
	CUSTOMUIPRINTTEXT ,53,15,samplesizetextstr
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,7,17,66,196,196,196
	CUSTOMUIVERTICALLINE ,74,9,8
	CUSTOMUIDRAWEND

tempmemorystart = $
xmperiodlookup
	incbin "moonmod/xmperiodlookup.bin"
periodlookup
	incbin "moonmod/periodlookup.bin"
end
	assert end <= 0x10000 ;loaded at once into the player page and both shared pages

titlestr equ tempmemorystart
trackerstr equ titlestr+TITLELENGTH+1
currentposition equ trackerstr+TRACKERNAMELENGTH+1
xmfilebufferpage equ currentposition+1
xmmirrorbufferpage equ xmfilebufferpage+1
xmtempmemory equ xmmirrorbufferpage+1

	org xmtempmemory
xminfo XMINFO
xmwaveheaderbuffer
xmplayer XMPLAYER

	assert $ <= PLAYEREND ;ensure everything is within the player page

;loader buffers overlay the player state
	org xmwaveheaderbuffer+XMWAVEHEADERBUFFERSIZE
xminstrumentheader XMINSTRUMENTHEADER
xmsampleheaders = $ ;a ds here would overwrite the period table in the saved binary
	org xmsampleheaders+XMSAMPLEHEADER*XMINSTRUMENTSAMPLES
xmloaderchannel XMCHANNEL ;xmsetenvelopestart runs an envelope event on it

	assert $ <= PLAYEREND

	org XMHEADERADDR
xmheader XMHEADER

	savebin "moonxm.bin",begin,end-begin
