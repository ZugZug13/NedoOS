# fmp: PC-98 FMP player (OPI, OVI, OZI) for YM2608 and MoonSound

LLM-generated code: written by Claude Opus (Anthropic) in Claude Code. Playback behaviour follows FMP, a music driver of the
PC-98. The format was learned from 98fmplayer (see the header of `driver.asm`), "the reference" below is that program with
corrections taken from recordings of the real driver. Read this file before changing anything in this folder.

## Files

- `../fmp.asm` - GP player shell: player interface, `playerinit` (device check), the order of loading and of one tick, texts,
  windows, variables behind `end`.
- `driver.asm` - the song: header, title, channels, commands, LFOs, all register writes. Defines `FMPLOADER`, `FMPCHANNEL`
  and `FMPPLAYER`.
- `samples.asm` - finds and opens the PVI files, uploads the one for the ADPCM channel to the RAM of the YM2608. Defines
  `FMPPVI`.
- `samplesopl4.asm` - PPZ8 on the MoonSound: decoder, waves, notes. Defines `FMPPPZ8`.
- `length.asm` - the scan for the length of the song and the samples of PPZ8, the progress bar. Defines `FMPLENGTH`.
- `visualizer.asm` - the three bar windows, turns the start of a note into the level of a bar. Defines `FMPBAR`.
- Shared with the MDX player: `../mdx/romanize.asm`. Changes there affect MDX.
- `../common/opl4.asm` is shared with all players for the MoonSound.
- Built into `gp4.plr`.

## The songs

- **Format 1** (version below 0x2a): 3 FM and 3 SSG channels, for the YM2203. All such files are .opi.
- **Formats 2 and 3**: 6 FM, 3 SSG, ADPCM and rhythm, for the YM2608. Format 3 adds three channels for single operators of FM3.
- The extension says nothing certain, everything depends on the version behind the signature "FMC". Files with "ELF" there
  (PLAY6) are refused.
- Samples are always in a PVI file. The song has its name, padded with spaces, in front of the signature, and often a table
  of samples of its own that points into that file.
- PVI data is raw ADPCM of the YM2608 for 1-bit mode. Addresses are in units of 32 bytes, the end is included.
- **PPZ8** is a PCM driver that mixes samples in software for a PC-9801-86. FMP has no channels for it: a song turns off tone
  and noise of an SSG channel, then the notes of this channel go to PPZ8 and the SSG is silent. The sample is the number of
  the last envelope command (7C). Such songs can name a second PVI file, 18 bytes in front of the signature, if bit 1 of the
  flags in the header is set.
- A PC-98 had a Speak Board (ADPCM channel) or a PC-9801-86 (PPZ8, it plays the ADPCM channel, too), not both. So without a
  MoonSound GP plays what a Speak Board would: PPZ8 is silent. With one it plays everything, the ADPCM channel always on the
  YM2608.

## Loading (`musicload`)

1. `fmpcheckheader`, `fmpsettitle` (the first line of the comment, ESC sequences removed), `fmpsetboardname`.
2. `fmpsecurefileend`: damaged songs can point anywhere in 64 KB, so the missing pages are mapped to the first one.
3. `fmpgetsonglength` goes from event to event through all channels until the song ends, with the driver's own code for
   everything that changes the time. It also notes which samples PPZ8 plays. Meanwhile `opnawritefm1` and
   `opnawritefm2` are a `ret`, and the first 16 KB of the song
   are a copy, because the counters of the loops are in the song. It calls `checkesccallback`, so "LOADING..." stays until
   the samples have a progress to show.
4. `fmpinitchannels` clears `FMPPLAYER` as a whole. What must survive that belongs into the other structs.
5. `fmploadppz8samples`, only with a MoonSound (`moonsoundstatus` = 2): decodes the samples that the song plays. Up to
   65,472 values keep their rate and get 12 bits, longer ones 8 bits and a half or a quarter of the rate.
6. `fmploadsamples`, after it because both use `fmppvi.header`. Of a file over 256 KB the first 256 KB are used.
   **A missing or damaged PVI is an error, the song isn't loaded.**
7. `fmpstartvisualizer`, `fmpshowlength`, then the start values of the chip.

A song without a known length (a channel waits forever, or it is damaged) shows an empty length and progress bar.

## One tick (`musicplay`)

1. `visualizerdraw` uses the time until timer B fires, then `fmpwaittimer`. `fmpwritetempo` resets the flag of the timer.
2. `fmpcounttick` moves the progress bar.
3. `fmpupdatechannels`: each channel reads its events (`fmpupdatechannel`), then writes its registers (`fmpwritechannel`,
   `fmpwritessgchannel`, `fmpwriteadpcmchannel`), in the order of `fmpchannelsetups`. The rhythm channel has its own reader.

- Channels wait for each other (70, 6F), any of them can change the tempo. The song loops when all channels have, it ends
  after `FMPPASSES` passes or when nothing but waiting channels is left.
- All software LFOs move once per tick.

## Invariants the code relies on

- Commands get ix = `FMPCHANNEL` and may spoil everything else. The read address is in `memorystreamcurrentaddr`.
- Commands return to the event reader. One that ends the event drops that address (`pop de`), as `fmpcmdwait` does.
- All fields of `FMPCHANNEL` are within ix+127.
- `writtenpitch` and `writtenvolume` decide what is written to the chip. Songs also write registers themselves (6E), and that
  stays until the value changes. Don't write "to be safe".
- `isvisualizertimeup` looks only at timer B, as `fmpwaittimer` does.
- Nothing touches the MoonSound while `fmpppz8.devicemask` is 0.

## Volume bars

- `FMPPLAYER.bars` has the levels in the order of the window. They aren't in `FMPCHANNEL`, because the rhythm channel has six
  bars. In the window for the YM2608 one entry between two groups is never used, that makes the gap.
- A bar rises when a note starts: FM at a key on after a key off (`FMPFLAG_KEYDOWN`, so not at ties), SSG when the envelope
  starts again, ADPCM and drums when they are started. A note that can't be heard has no bar.
- Heights are in steps of 1.5 dB of the volume that the note starts with. FM uses the loudest carrier, SSG the volume without
  the envelope. Songs with samples on the MoonSound have a window with 3 more bars, "PCM", for the notes of PPZ8. The channels of the FM3 operators share the bar of
  FM3, the loudest note of a tick counts.

## FMP behaviour mirrored on purpose (don't "fix")

- A sample goes on until the next note, only the gate stops it. The detune of the ADPCM channel has its bytes swapped.
- The end of the gate time only mutes a sample of PPZ8. It goes on silently, and a volume command makes the rest audible.
- The pitch of a sample of PPZ8 is set at the start of the note, LFOs and pitch bends don't change it.
- A tempo command writes register 0x26 a second time inside the tick.
- The loop counters are bytes of the song: `fmpcmdloopend` counts in the file.
- In songs before `FMPVOICELEVELSVERSION` the volume replaces the levels of the carriers.

## Differences from the reference on purpose

- 6E can't write 0x27 and 0x110: a damaged song could stop the timer and hang GP.
- The volume of the SSG is written when it changes. FMP repeats or skips such writes because of an error of its own.
- A sample that starts behind the loaded data doesn't play, the RAM still has the samples of another song there. One that
  ends behind it stops at the end of the data.
- Envelopes that a song asks for behind the end of the file are ignored.
- Notes for PPZ8 in the lowest octave have their pitch, FMP keeps the one of the previous note (12 notes in 2 songs).
- Samples of PPZ8 behind a gap in the table of the PVI are played, the reference leaves them out (28 songs).
- Songs that never end in the reference (11 of the collection) end by the rule of the MDX player.

## Known gaps

- The LFO of the chip (7C 01) is skipped, 84 songs use it. No recording of the real driver has it, and the reference is
  probably wrong there.
- PDZF, a driver that plays more channels with PPZ8, isn't supported. 30 songs miss these channels.
- 64 songs switch channels to PPZ8, but name no file for it. These channels are silent.
- An envelope that starts less than 6 bytes in front of the end of the file is read past the end (CHA_WIN.OZI).
- The balance between MoonSound and YM2608 (`FMPPPZ8BOOST`) was set by ear. With it the volumes 10 to 15 are equally loud.
- The fade-out of the song (7E) is ignored.
- Six jingles (DIG2_11 to DIG2_16) have ticks of about 1 ms and are too fast for an ATM2. 15 songs need more than 4 MHz.

## How to verify a change

The tools are outside of this repository, in the pc98 and xm2vgm projects.

- `gpz80` runs the real `fmp.bin` on an emulated Z80 with NedoOS paging and file calls. It logs every port write.
- `fmpcompare.ps1` compares every tick of a song with the reference. All 12,459 songs take about 6 minutes: 12,342 equal,
  43 different (chip LFO), 11 endless, 63 refused because their PVI is missing. It also compares the notes of PPZ8, the
  waves, pitches and levels on the MoonSound; the .ozi songs are in a list of their own.
- In `tests\fmp`: `waves.ps1` (samples in the RAM of the MoonSound), `ppz8files.ps1` (missing and damaged files, ESC),
  `run.ps1` (header, titles), `collection.ps1` (all files load), `pvi.ps1`, `length.ps1`, `bar.ps1` (progress),
  `bars.ps1` (volume bars, calculated again from the register writes), `barcost.ps1`, `damaged.ps1`.
- With `--chip-timer 1` the timer has always fired: right for comparing sound, but no bars are drawn.

## Traps

- Emulators show neither the clicks of the YM2608 nor the speed of an ATM2.
- `romanize` writes one byte in front of its buffer, and behind it the rest of a reading that doesn't fit, up to 10 bytes.
- Uploads to the RAM of the YM2608 run with turbo off and a fixed delay per byte, see "Traps" in `../mdx/mdx.md`.
- Tests that copy a song need its PVI next to it, or a stub (`pvistubs.ps1`).
