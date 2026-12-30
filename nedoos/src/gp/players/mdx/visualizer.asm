; Volume bars for MDX songs: the two windows and what common/barvisualizer.asm needs to know about the channels
; LLM-generated code: written by Claude Opus (Anthropic) in Claude Code

PCM1WINDOW_X = 22 ;8 FM channels and the ADPCM channel, 4 columns per bar
PCM1BARS_X = PCM1WINDOW_X+2
PCM1SAMPLEBAR_X = PCM1BARS_X+8*4+2
PCM1COLUMNS = 37
PCM8WINDOW_X = 24 ;8 FM channels and the 8 channels of PCM8, 2 columns per bar
PCM8BARS_X = PCM8WINDOW_X+2
PCM8SAMPLEBARS_X = PCM8BARS_X+8*2+2
PCM8COLUMNS = 33

	assert PCM1BARS_X%2 == 0 && PCM8BARS_X%2 == 0 ;drawverticalbar needs even columns
	assert MDXCHANNELS <= VISUALIZERMAXCHANNELS
	assert MDXCHANNEL.visualizerlevel == MDXCHANNEL.writtenvolume+1

mdxstartvisualizer
	ld a,(mdxplayer.channelcount)
	ld ix,pcm8visualizerui
	ld bc,(MDXCHANNELS-MDXFIRSTSAMPLECHANNEL)*256+PCM8SAMPLEBARS_X+8*2
	cp MDXCHANNELS
	jr z,.haslayout
	ld ix,pcm1visualizerui
	ld bc,(MDXBASECHANNELS-MDXFIRSTSAMPLECHANNEL)*256+PCM1SAMPLEBAR_X+4
.haslayout
	ld hl,mdxplayer.channels+MDXCHANNEL.visualizerlevel
	ld de,MDXCHANNEL
	jp visualizerstart

mdxreportnote
;ix = MDXCHANNEL
	set VISUALIZEREVENTBIT,(ix+MDXCHANNEL.visualizerlevel)
	set VISUALIZERNOTEBIT,(ix+MDXCHANNEL.visualizerlevel)
	ret

visualizergetlimit
;hl = address of the channel's visualizerlevel
;out: c = level for its volume, 4 less for every 3 dB, that is 4 in the attenuation
;keeps b, de, hl
	dec hl
	ld a,(hl)
	inc hl
	sub VISUALIZERMAXLEVEL
	jr c,$+3
	xor a
	neg
	ld c,a
	ret

isvisualizertimeup = opnachecktimer

fmgroupstr db "FM",0
pcmgroupstr db "PCM",0

	macro MDXVISUALIZERWINDOW windowx,columns,linex,fmlabelx,samplelabelx
	CUSTOMUISETCOLOR ,COLOR_PANEL
	CUSTOMUIDRAWWINDOW ,windowx,VISUALIZER_WINDOW_Y,columns+2,VISUALIZER_ROWS
	CUSTOMUIVERTICALLINE ,linex,VISUALIZER_WINDOW_Y,1,209
	CUSTOMUIVERTICALLINE ,linex,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,1,207
	CUSTOMUIPRINTTEXT ,fmlabelx,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,fmgroupstr
	CUSTOMUIPRINTTEXT ,samplelabelx,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+1,pcmgroupstr
	CUSTOMUISETCOLOR ,0x4a ;red
	CUSTOMUISEPARATOR ,windowx+1,VISUALIZER_WINDOW_Y+1,columns,' ',' ',' '
	CUSTOMUISETCOLOR ,0x4e ;yellow
	CUSTOMUISEPARATOR ,windowx+1,VISUALIZER_WINDOW_Y+2,columns,' ',' ',' '
	CUSTOMUISETCOLOR ,0x4c ;green
	CUSTOMUISEPARATOR ,windowx+1,VISUALIZER_WINDOW_Y+3,columns,' ',' ',' '
	CUSTOMUISEPARATOR ,windowx+1,VISUALIZER_WINDOW_Y+4,columns,' ',' ',' '
	CUSTOMUISETCOLOR ,15
	CUSTOMUIVERTICALLINE ,linex,VISUALIZER_WINDOW_Y+1,VISUALIZER_ROWS
	CUSTOMUISETCOLOR
	CUSTOMUISEPARATOR ,windowx+1,VISUALIZER_WINDOW_Y+VISUALIZER_ROWS+2,columns+2,196,196,196
	CUSTOMUIVERTICALLINE ,windowx+columns+4,VISUALIZER_WINDOW_Y+1,VISUALIZER_ROWS+1
	CUSTOMUIDRAWEND
	endm

pcm1visualizerui
	MDXVISUALIZERWINDOW PCM1WINDOW_X,PCM1COLUMNS,PCM1SAMPLEBAR_X-2,PCM1BARS_X+14,PCM1SAMPLEBAR_X
pcm8visualizerui
	MDXVISUALIZERWINDOW PCM8WINDOW_X,PCM8COLUMNS,PCM8SAMPLEBARS_X-2,PCM8BARS_X+6,PCM8SAMPLEBARS_X+6
