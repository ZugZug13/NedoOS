# mdx: Sharp X68000 MDX player for YM2151, YM2608 and MoonSound

LLM-generated code: written by Claude Opus (Anthropic) in Claude Code. Playback behaviour follows MXDRV, the
driver of the X68000 (called "MXDRV" in code comments; checked against its C port mxdrvg). This file is for
whoever maintains the code next, human or LLM: read it before changing anything in this folder.

## Files

- `../mdx.asm` - GP player shell: player interface, `playerinit` (device check), the order of loading and of one
  tick, texts, info window, variables behind `end`.
- `mxdrv.asm` - the song: header check, channels, commands, effects, YM2151 writes, tempo, end of the song.
  Defines `MDXCHANNEL` and `MDXPLAYER`.
- `samples.asm` - the prescan (used samples, length, tempo), PDX loading, MSM6258 decoder, start of a sample on
  an ADPCM channel. Defines `MDXLOADER` and `MDXSAMPLE`.
- `samplesopna.asm` - samples on the YM2608: conversion to its ADPCM, upload, choice of the one that is heard.
- `samplesopl4.asm` - samples on the MoonSound: 12-bit waves, one voice per ADPCM channel.
- `visualizer.asm` - the two bar windows (8+1 and 8+8) and what `common/barvisualizer.asm` needs to know.
- `romanize.asm` - Shift-JIS titles and PDX names in Latin letters. `kanjireadings.asm` is its table, generated
  with a script that isn't in this repository.
- Shared with the VGM player: `../vgm/opna.asm` (`opnawaittimer`, `opnachecktimer`), `../vgm/opl4.asm`,
  `common/timestring.asm`. Changes there affect VGM.
- Built into `gp3.plr`, player id 7.

## Devices

- YM2151 and YM2608 are both required, on the prototype card described in `gp_en.txt`. FM uses the first YM2151,
  which needs a 4 MHz clock.
- The tick comes from a YM2608 timer, because the clock of the YM2151 on the card is adjustable: timer A from
  tempo `MDXMINTIMERATEMPO` on, timer B for slower songs. A tick has (256-tempo)*256 microseconds.
- Samples: songs without PCM8 have one ADPCM channel. It plays on the YM2608 even if there is a MoonSound, whose
  voices hold only 32 KB at full quality. PCM8 songs (command E8) have 8 ADPCM channels, they play on an OPL4
  MoonSound (`moonsoundstatus` = 2) if there is one, otherwise on the single ADPCM channel of the YM2608.
- The choice is made for each song, because the player stays loaded between two MDX songs: `mdxloadsongsamples`
  copies one of the jump tables `mdxopnahandlers`, `mdxopl4handlers` over `mdxsamplehandlers`. Both must have
  the same order.
- `musicload` returns the YM2151, and a sample chip only if a sample was loaded into it. The YM2608 as the timer
  doesn't count.

## Memory

- Player page 0x4000-0x7FFF: code, `MDXLOADER`, `MDXPLAYER` (16 x `MDXCHANNEL`, 128 x `MDXSAMPLE`, voice
  positions). `assert $ <= PLAYEREND` guards it.
- **The page is nearly full**: 179 bytes were free on 2026-12-30. The kanji table is what can shrink most easily,
  any entry can be left out. Only the order matters: the first one that fits is used.
- The song stays in the memory stream (at most 4 pages, offsets have 16 bits). A position is the offset in the
  file, `mdxseek` maps it at 0x8000.
- While loading samples both shared pages are used: the sample buffer at 0x8000, the decoder and encoder tables at
  0xC000. Nothing in them is needed while playing.
- `mdxinitchannels` clears `MDXPLAYER` as a whole. What must survive that belongs into `MDXLOADER`.

## Loading (`musicload`)

1. `mdxcheckheader`: title, PDX name (behind the last 0x1A before the 0, titles can contain one), offsets. Files
   whose offsets point behind their end and files packed with LZX are refused.
2. `mdxsettitle`, `mdxsetpdxname`, `mdxinitchannels`, `mdxinitvoices` (the first voice with a number wins).
3. `mdxsecurefileend`: damaged songs can point anywhere in 64 KB, so the missing pages are mapped to the first one.
4. `mdxscansong` runs every channel alone, song loop included, until it has been played `MDXPASSES` times:
   - puts the samples of all notes on ADPCM channels into `MDXPLAYER.samples`
   - the longest channel is the length of the song, the first channel with tempo commands gives the time
   - repeats are run with the player's commands. After `MDXMAXSCANEVENTS` events of all channels together the scan
     goes on without repeating anything
5. `mdxopenpdx` looks for the PDX in the folder of the song. If it is missing or packed, the song plays without
   samples and the window says why.
6. `mdxreadpdxentries` replaces the sample numbers by offset and length, `mdxloadsample` then turns each
   `MDXSAMPLESOURCE` into an `MDXSAMPLE` in the same place.
7. `channelcount` goes back to `MDXBASECHANNELS`: the song switches PCM8 on once more while playing.

## One tick (`musicplay`)

1. `visualizerdraw` uses the time until the timer fires, then `opnawaittimer`. Bars must not
   delay a tick.
2. `mdxcounttick` (progress bar), `mdxupdatefade`.
3. For each channel: `mdxupdateeffects` (portamento, LFOs), `mdxupdatechannel` (key off, next events),
   `mdxwritechannel` (only the registers that changed).
4. `mdxopnastartsample`: on the YM2608 the sample is started when all channels are done, because only then the
   loudest of this tick is known.

- Pitch is in 1/64 of a semitone, the offsets of portamento and LFO have 8 more fractional bits.
- Volume is an attenuation: volume table or direct value, plus `fade`, plus the high byte of the volume LFO.
- The song ends when all channels have ended or wait, after `MDXPASSES` passes, after a fade-out, or after
  `MDXMAXSTUCKJUMPS` jumps back while only waiting channels are missing.

## Invariants the code relies on

- Commands get ix = `MDXCHANNEL` and may spoil everything else. The read address is in
  `memorystreamcurrentaddr` between functions, never in a register.
- Commands are called with `mdxreadevent` as the return address. A command that ends the event drops it
  (`pop de`), as `mdxcmdend`, `mdxcmdwait` and `mdxcmdextended.rest` do. The scan calls the commands of the
  repeats in the same way.
- The counter of a repeat is in the song itself, in the byte behind its number of repeats.
- `writtenvolume`, `writtenpitch` and the flags decide what is written to the chip. Songs also write registers
  themselves (command FE), and that stays until the value changes. Don't write "to be safe".
- `visualizerlevel` must be right behind `writtenvolume` (`visualizergetlimit`), all fields within ix+127.
- The low nibble of a chip byte is the first MSM6258 value, on the YM2608 it's the other way round.
- `isvisualizertimeup` is an alias of `opnachecktimer`, so that must keep bc, de and hl.
- A voice of the MoonSound has a loop of silence behind the sample, it doesn't end by itself.
- Left and right of the YM2151 (and of the MDX pan command) are the other way round than on the YM2608.

## MXDRV behaviour mirrored on purpose (don't "fix")

- 5 is added to every pitch. The pitch LFO's first period of a triangle or sawtooth is half as long.
- EF can wake a channel before it waits. The wait is skipped then.
- Each E8 makes the song wait for all PCM8 channels again. Those that have ended end once more.
- The chip LFO command on an ADPCM channel writes the registers from 0xB8 on.
- Without PCM8 a sample has at most 0xFF00 bytes, the volume of its note has no effect, and none starts any more
  when a fade-out has reached 0x0B.
- F9 with a direct attenuation must not reload the voice. The C port does that, it is an error of the port.

## The YM2608 clicks

Found by listening to the real chip, emulators don't have it. The details are in the header of `samplesopna.asm`.
In short: a reset of a playing sample clicks even at level 0, L and R off around it hides it. Keep the order in
`mdxopnastopsample` and `mdxopnastartsample`. The fade-out before it costs about 5,400 T per stop, it is the first
thing to drop if an ATM2 is too slow.

## Known, accepted differences from MXDRV

- YM2608 with PCM8: one sample at a time, the loudest of a tick, then the newest. "Only the newest" was tried and
  loses far more. Its memory holds 256 KB of samples.
- MoonSound: samples of 32 KB and more get 8 bits and half the rate, what is behind 64 KB is cut off.
- At most `MDXMAXSAMPLES` samples per song. PCM formats of PCM8 (sample rates 5-7) are silent.
- Two songs of the collection play wrong because GP leaves something out for them: GLORY (E7 03 on ADPCM channels)
  and DT2_TST (its waiting channels are woken after more than `MDXMAXSTUCKJUMPS` jumps).
- The scan leaves changed repeat counters in the song. 20 of the 26,103 songs of the collection read them later and
  play differently, most of them with wrong notes: YS2_20B, YS_BEAT, YS_CHASE, SSD061C, laputa6, SNOW, stf2_02 and
  others. Loading the file once more after `mdxscansong` was rejected, it is not worth it for so few songs.
- A voice that is missing in the file is ignored, MXDRV plays whatever is in the memory there. PCM8 songs with
  only 9 channels in the header can't play right in either.
- The shown length was within 2 s for 406 of 418 songs. It can be wrong with fade-outs, waiting channels and tempo
  changes in several channels. Songs of hours show 99:59.

## How to verify a change

The tools are outside of this repository, in the mdx and xm2vgm projects.

- `gpz80` runs the real `mdx.bin` on an emulated Z80 with NedoOS paging, file calls and the three chips. It logs
  every port write and reports T-states per tick, leaked pages and the stack.
- `checkplay.ps1` compares every tick with MXDRV: YM2151 registers, key order, tempo, length, YM2608 samples.
  `checkmoon.ps1` does it for every voice of the MoonSound and the waves in its RAM.
- `compareports.ps1` compares all port writes of two builds. A change that isn't meant to be heard must leave them
  identical, also for songs that differ from MXDRV.
- `checkbad.ps1` (damaged songs), `checkdrumload.ps1` (ESC, damaged PDX), `checkbars.ps1`, `checkbarcost.ps1`,
  `checktime.ps1`, `checkbar.ps1`, `checkwindow.ps1`, `checkromaji.ps1`.
- **Run the full song lists after every change of the loader or the scan.** The short lists missed the songs
  with changed repeat counters, see above. All 25,455 runs take more than an hour.
- With `--chip-timer 1` the timer has always fired: right for comparing sound, but no bars are drawn. Use a real
  value for them, 200704 T is tempo 200 at 14 MHz.
- False alarms: "channel starts, it should not" in the last tick and "Input string was not in a correct format"
  usually mean that the log of the reference was cut off. DETA01M changes the sample bank inside a repeat, the
  reference of `checkplay.ps1` misses that sample, GP and `checkmoon.ps1` have it.

## Traps

- Emulators show neither the clicks of the YM2608 nor the speed of an ATM2.
- Uploads to the RAM of the YM2608 run with turbo off and a fixed delay per byte. This is a choice, not a limit of
  the chip: waiting for its ready flag works with turbo on, too, but reading the flag for every byte makes the
  whole loop slower at 7 MHz and below, and the ATM2 is the low end that counts.
- In the 1-bit mode used here each 32 KB of that RAM are on a data line of their own. If samples click only in
  songs with a lot of them, one bad line of the card can be the reason: test the RAM first.
- `common/opl4.asm` and `../vgm/opl4.asm`, `common/opna.asm` and `../vgm/opna.asm` are different files, all four
  are included.
- `romanize` writes one byte in front of its buffer and up to 3 behind it.

## Open items

- The length of 325 songs shows only the total and not "first pass + second pass", because the channel that sets
  the tempo doesn't loop, or none sets it.
- The scan counts E7 04 and E7 05 wrong. No song of the collection has them.
- Not confirmed on hardware: the speed on an ATM2.
- MoonSound: PCM8 volumes above 8 are as loud as 8, the recorded level. 14% of the notes have them.
