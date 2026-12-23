# moonxm: XM player for MoonSound (YMF278B wave part)

LLM-generated code: written by Claude Opus (Anthropic) in Claude Code, milestones M0-M6. Playback behaviour
follows the JUDAS Sound System XM player (JUDASXM.C, called "the reference" in code comments). This file is 
for whoever maintains the code next, human or LLM: read it before changing xm.asm.

## Files

- `../moonxm.asm` - GP player shell: player interface, `playerinit` (device check, then moves the two period
  tables into their own pages), info window, memory layout and the loader overlay.
- `xm.asm` - everything XM: loader, player, chip writes.
- `common.asm` - code shared with moonmod (S3M/MOD): `mul8x8`, `modsetbpm`, `modwaittimer`, volume, pan,
  vibrato and timer tables, `MODMAXVOLUME`. Changes here affect moonmod.
- `xmperiodlookup.bin` - XM linear period -> [reg38, reg20], 8192 entries. `periodlookup.bin` - Amiga/S3M
  periods. Both are written by `generateperiodlookup.asm` (a NedoOS program).
- Built into `gp3.plr`, player id 6.

## Memory

- The binary loads at 0x4000 and spills into both shared pages; `playerinit` moves the period tables out first.
- Player page 0x4000-0x7FFF: code, `XMINFO` (order table, pattern positions/rows, instrument pointers),
  `XMPLAYER` (24 x `XMCHANNEL`, two step data buffers). `assert $ <= PLAYEREND` guards it.
- Loader buffers (wave header buffer, instrument header, sample headers, `xmloaderchannel`) overlay `XMPLAYER`,
  which is cleared after loading.
- Patterns stay packed in the memory stream (up to 20 pages). Instrument records (`XMINSTRUMENT` + n x
  `XMSAMPLE`) live in up to 3 instrument pages mapped at 0xC000. Period tables have their own pages.
- Below `end` (over the incbin tables) never use a plain `ds`: in device mode it writes zeros into the saved
  binary. Use struct instances or `label = $`.

## Loader

- `xmloadpatterns`: positions (3 bytes, high byte 0xFF = empty pattern) and rows-1 into `XMINFO`.
- `xmloadinstruments`: records, envelopes converted to points + signed 8.8 slope per segment (D3), plus a
  start state per envelope (`starthold`, `startcountdown`) computed by running the real `xmenvelopeevent` on
  `xmloaderchannel`.
- `xmloadsample`: delta decode, 8/16 bit, 1:N crop with averaging so a wave fits 65535 frames, ping-pong loops
  unrolled (mirror buffer). Wave number = 0x80+n (reg 0x08 low byte), at most 128 waves, 0 = no wave.
  A sample that doesn't fit the 2 MB wave RAM is dropped but keeps its (zeroed) header slot, as xm2vgm does.

## One tick (`xmplay`)

1. `modwaittimer`, then `xmwritevoices` (pass 2) writes the values the previous tick computed ("write first":
   every tick writes at the same moment after the timer, one tick of constant latency).
2. Row tick: take the step data (read on the previous tick if possible), per voice `xmnewnote`,
   `xmsetinstrument`, volume column and effects (T0 tables); channels beyond 24 run only the global effects
   (B, D, F, G, H, E6x, EEx); `xmsetnextrow` computes and seeks the next row.
3. Other ticks: volume column and effects (TN tables); H in channels beyond 24; on the row's last tick the
   next row is read into the other buffer.
4. `xmupdatevoices` (pass 1): fadeout, volume envelope, total level, pan envelope, auto-vibrato.

- Total level (D4): `modvolumetable[outputvolume] + modvolumetable[envelope] + globaltotallevel +
  fadeouttotallevel`, clamped to 0x7F.
- Smart pan: `targetpan` (a modpantable value) is written at a note start, or on a sounding voice only while
  it is quiet (TL >= `XMQUIETTOTALLEVEL`): pan changes click on hardware.
- Pitch: linear period = 7680-note*64-finetune/2, or the reference's Amiga periods. Pass 2's per-mode index
  routine clamps to the reference's limits, adds the crop compensation and looks up the table.
- F00 ends the song through the SMC `xmplay.playing`.

## Invariants the code relies on

- Pass 2 runs first in a tick, pass 1 last. `XMCHANNEL.trigger` is cleared by pass 2, so on a row tick it is
  set only by this row's notes.
- Envelopes are event driven (`XMENVELOPESTATE`): `pos` is the position at the next event, this tick's position
  is `pos-countdown`. An event happens when `countdown` is 0 (at most 255 ticks apart; an intermediate
  event takes nothing). `nextpoint` high byte 0 = seek from point 0 at the next update (Lxx, instrument change).
- `xmmapinstrumentpage` caches the page at 0xC000; `xmwritevoices` resets the cache to the period page every
  tick. Anything else that maps 0xC000 during playback must update `xmmapinstrumentpage.mapped`.
- Caches with their invalidation: `pointedinstrument` (instrument number of `instrumentpage/addr`, set by
  `xmnewnote`), `panenvelopevalue` (`xmsetpanning` stores 65 = invalid).
- Step data: two buffers swapped through SMC (`xmplay.stepdata`, `xmreadstepdata.buffer`), `xmplay.prefetched`
  reset at load. An empty cell has `extendedcommand` 0xFF (only read after effect 14/33); the tick loops skip it.
- A voice keyed off with fadeout 0 is silent until a restart: pass 1 skips its volume envelope.
- iy+d must reach every `XMCHANNEL` field (`assert XMCHANNEL <= 128`). Layout asserts sit next to the struct,
  constant or table they check, with a comment naming the code that relies on them.

## Reference behaviour mirrored on purpose (don't "fix")

- Sustain and loop ticks are stored as bytes (tick & 255); envelope x is capped at 324; segments with dx <= 0
  have no ticks; a loop with equal start and end ticks is off.
- Envelopes, fadeout and auto-vibrato restart only on an instrument number (not with a key-off note), E9x and
  EDx. A note without an instrument number keeps the envelope position.
- Fadeout drops before the volume is computed. Kxx acts at tick 0. Lxx has no range check.
- E1x/E2x change only the base period; X1/X2 change both. Tone porta keeps its flag when the period already
  equals the target, and is set even without a sample. E5x applies with any note, key-off included.
- The vibrato phase resets on tone porta notes too. Auto-vibrato and tremolo index the reference's
  vibratotable directly (type & 3); E7x goes through vibratotypetable (E70 = inverted sine, no retrigger).
- Pxy clamps are swapped as in the reference (negative values wrap). E90 at tick 0 starts the last note
  without a restart. Rxy also acts at tick 0. The E9x count continues through a pattern delay.
- Channels start on instrument 1. An invalid instrument or keymap entry leaves the playing note alone
  (`hassample` = 0, the reference's NULL sample pointer). Note >= 97 is a key-off; without a volume envelope
  it sets volume 0.

## Known, accepted differences from the reference

- D3: envelope steps use trunc(dy*256/dx), so values can be 1 low between points (exact at points).
- D4: total level is a sum of table lookups, which differs from the reference's product at low volumes.
- Volume is clamped to 64; the reference's signed char wraps on Rxy x2 at volume 64 and Cxx >= 0x80.
- Fadeout > 32767 is unsigned here. A zero-length sample keys off (the reference keeps the old note).
  1-point envelopes hold y0 (the reference reads uninitialised memory).
- 9xx (sample offset) is not supported. The reference stops inside the song's last tick; moonxm plays the
  restart row's tick 0 first.

## How to verify a change

The harness tools live in the separate xm2vgm project (not in this repo).

- `gpz80` runs the real `moonxm.bin` on an emulated Z80 with NedoOS paging, BDOS file calls and a MoonSound;
  it writes a VGM and a wave RAM image, checks page leaks and SP balance, and reports T-states per tick
  (`--slow T`, `--profile N`, `--profile 0` for the loader, `--statediff a.vgm b.vgm`).
- `xm2vgm` renders the reference to VGM; `--volume d4` applies moonxm's volume and pan law to the reference
  state, `--ram` writes its wave RAM image, `--crop average` matches moonxm's cropping.
- Rules: a change meant to be speed-only must leave gpz80's VGMs byte-identical to the previous build on all
  test XMs (`vgmsame.ps1`). Anything else must stay exact against `xm2vgm --volume d4` (state diff, TL
  tolerance 0, gpz80 one tick later: `--skip-a 2`). Loader changes: wave RAM byte-identical to
  `xm2vgm --ram --crop average`, pages balanced over `--cycles 2 --loads 2`.
- Test files: TUNE1, TUNE2, worship, external (Amiga), DEADLOCK, aws_aq16 (32 channels), elw-sick, j-kgdsky,
  their stripped per-milestone copies, patched DEADLOCK copies, `oob/` (must keep failing with
  "XM patterns too large!"), and the M6 set: aws with global effects in channels 25-32, 160 samples,
  2.3 MB of samples.
- Timer-paced playback has small "note cut" glitches only in the nedoos/us emulator; check sound problems on
  real hardware first.

## Traps

- The scratch build script doesn't stop on assembler errors: grep its output for "error".
- Don't run `build.bat` to test: it writes the disk image and starts the emulator.
- `SETPGxxxx` destroys A and BC. `memory_stream_read_byte` may switch pages (keeps af, bc, de).
- `jr`/`djnz` ranges break as loops grow; `$+n`/`$-n` targets only for n <= 8, check them in the listing.
- GP sources use CRLF; `main.asm`, `startup.asm`, `gp.ini` and the .txt docs are cp866.

## Open items

- Per-tick time: 24-voice row ticks still exceed the average-tick budget at 3.5 MHz (fine from about 5 MHz).
  Dxx/E6x into deep rows skips rows cell by cell (no row index).
- Load time: the 16-bit and cropped sample paths still test the file buffer per byte; the per-byte OPL4 busy
  wait could go after a hardware test.
- Optional: show wave RAM overflow in the sample memory summary.
