; Registers of the codec and the clock of NeoGS, for the programs that run on the card (gscode.asm, midicode.asm)

XTALI_FREQ = 14000000 ;14mhz on NGS
CLOCKF_VS1011 = 0x8000|((XTALI_FREQ+1000)/2000) ;28mhz
CLOCKF_VS1033 = ((XTALI_FREQ-8000000+2000)/4000)|SC_MULT_03_35X|SC_ADD_03_00X ;49mhz
CLOCKF_VS1053 = ((XTALI_FREQ-8000000+2000)/4000)|SC_MULT_53_40X|SC_ADD_53_00X ;56mhz

vssoftreset
	ld l,SCI_VOL
	ld de,SV_SILENCE
	call vswriteregister                  ;set volume to minimum
	ld l,SCI_MODE
	call vsreadregister
	ld a,e
	xor SM_RESET
	ld e,a
	ld a,d
	and ~(SM_SDINEW>>8)                   ;NGS implements compatibility mode only
	ld d,a
	call vswriteregister                  ;reset
	ld a,e
	xor SM_RESET
	ld e,a
	call vswriteregister                  ;clear reset
volumevalue=$+1
	ld de,0
	ld l,SCI_VOL
	call vswriteregister                  ;restore volume
	call vsclockvalue
	ld l,SCI_CLOCKF
	call vswriteregister                  ;set internal clock
vsversion=$+1
	ld a,255
	cp SS_VER_VS1001
	ret nz
	ld l,0x02                             ;Force the clock-doubler on by writing 0x8008 to SCI_INT_FCTLH.
	ld de,0x8008                          ;The datasheet states that you should never write to this register.
	jr vswriteregister                    ;This is, however, an exception.

;l = register
;de = value
vswriteregister
	WDD
	WDC
	ld a,M_MCNCS
	out (SCTRL),a                         ;SCI start
	WDC
	ld bc,MC_SEND
	ld a,2
	out (c),a                             ;write op
	WDC
	out (c),l                             ;which register
	WDC
	out (c),d                             ;high byte
	WDC
	out (c),e                             ;low byte
	WDC
	ld a,M_MCNCS|M_SETNCLR
	out (SCTRL),a                         ;SCI end
	WDC
	ret

;l = register
;out: de = value
vsreadregister
	WDD
	WDC
	ld a,M_MCNCS
	out (SCTRL),a                         ;SCI start
	WDC
	ld bc,MC_SEND
	ld a,3
	out (c),a                             ;read op
	WDC
	out (c),l                             ;which register
	WDC
	ld a,0xff
	out (c),a
	WDC
	ld bc,MC_READ
	in d,(c)                              ;high byte
	WDC
	ld a,0xff
	out (MC_SEND),a
	WDC
	in e,(c)                              ;low byte
	WDC
	ld a,M_MCNCS|M_SETNCLR
	out (SCTRL),a                         ;SCI end
	WDC
	ret

vsclockvalue
;out: de = CLOCKF value
	ld a,(vsversion)
	ld de,CLOCKF_VS1011
	cp SS_VER_VS1001
	ret z
	cp SS_VER_VS1002
	ret z
	cp SS_VER_VS1011
	ret z
	ld de,CLOCKF_VS1033
	cp SS_VER_VS1003
	ret z
	cp SS_VER_VS1033
	ret z
	ld de,CLOCKF_VS1053
	ret

ngssetfreq
;d = frequency constant
;goes through 10mhz to change one clock bit at a time: straight from 12mhz to 20mhz there could be a few clocks of 24mhz,
;too fast for the CPU
	in a,(GSCFG0)
	or C_10MHZ
	out (GSCFG0),a
	and %11001111
	or d
	out (GSCFG0),a
	ret
