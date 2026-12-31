# GP: guide for coding agents

GP is the NedoOS music player: Z80 assembly (sjasmplus) for ATM2, ZX Evolution and compatible computers. Read this before
changing anything here. `gp_en.txt` describes GP for users, `players/moonmod/xm.md` describes the XM player in depth.
Limits are given as labels and asserts: look up their values in the sources or in the `.sym` files, and don't write numbers that change into this file.

## Before you start

- **GP's main memory is practically full.** Measure what is free before you plan anything in the core, a new player or even a new file extension. See "Size limits: the core".
- **VGZ files are unpacked into GP's own memory.** Many changes in the core can break only them. See "VGZ".
- **Text files here are not UTF-8.** `main/main.asm`, `main/startup.asm`, `main/gp.ini` and `gp.txt` are cp866. An edit tool that saves UTF-8
  destroys the Russian text. Use a script that reads and writes bytes (or latin-1 both ways) and check that the diff has only your lines.
- **Don't run `build.bat` to test.** It overwrites `release/bin`, writes the emulator's disk image, waits for a key and starts the emulator.
- **NeoGS DMA can damage hardware.** On some ATM boards it shorts bus signals. Keep it off by default, keep both confirmation dialogs
  and the check of the computer type in `startup.asm`.

## Files

| Path | What |
|---|---|
| `config.asm` | build switches: `DIRECT_PRINTING`, `ENABLE_VISUALIZER` |
| `main/main.asm` | the core: browser, playlist, player loading, UI, tables of players and extensions, memory layout |
| `main/startup.asm`, `startuploader.asm` | settings, device detection, first load of the players. Not resident |
| `main/textscreen.asm` | all drawing on the text screen |
| `players/playerdefs.asm` | the player interface: header, `GPSETTINGS`, custom UI commands, window templates |
| `players/*.asm` | one file per player, its own parts are in the folders next to it |
| `common/` | code that several players use, or the core and players |
| `build/` | all outputs, ignored by git |

Code for one player goes into that player, merged into its structure, not into `common/`. Some file names exist twice
(`common/opl4.asm`, `players/vgm/opl4.asm`), check which one you have open. Don't refactor third-party code: `gunzip.asm`, `ptsplay.asm`,
`mbwave/`, `gsports.asm`, `vs10xx.asm`, the VLSI tables in `ngsdec/patches.asm`.

## Build

In `nedoos/src/gp`, with sjasmplus in the path: run the `sjasmplus` lines of `build.bat` in their order, then its `copy /b` line,
and stop there. Later files `incbin` the outputs of earlier ones. `build.bat` doesn't stop at errors, so check every exit code. No warnings allowed.

- Add `--sym=build/<name>.sym` or `--lst=build/<name>.lst` to look at addresses and jumps.
- `gp.com` and `gp.plr` must come from the same build, GP reports a corrupted `gp.plr` if its size doesn't fit. Both are in git in
  `release/bin`: commit both from one build or none.
- After changes in the core or the visualizer also build with `DIRECT_PRINTING` and with `ENABLE_VISUALIZER` commented out.

## Memory map

| Address | What |
|---|---|
| below `PROGSTART` | system area, `COMMANDLINE` |
| `PROGSTART` to `SYSTEM_MEMORY_END` | start of `gp.com`: only the progress callback, `idlemusichook`, `jumptopage4000` and their data |
| `SYSTEM_MEMORY_END` to the limit assert | the rest of the core, then its variables. Partly borrowed while a VGZ is unpacked |
| above that, up to `STACK_ADDR` | stack |
| `PLAYERSTART` to `PLAYEREND` | the active player, in a page of its own |
| `0x8000-0xBFFF` | shared page `GPSETTINGS.sharedpages+1`, or a page of the player |
| `0xC000-0xFFFF` | shared page `sharedpages+0`, or a page of the player. The core maps the screen here while it prints |

The limit assert is the one right after the last variable in `main.asm`, it reserves the stack.

- `sharedpages+2` is a third page for scratch data.
- The shared pages belong to the player from `musicload` to `musicunload`. The core uses them for reading and sorting folders and for loading
  players, so nothing in them survives a song. Save their numbers in `playerinit` and map them yourself.
- Memory for songs comes from `OS_NEWPAGE`, see `common/memorystream.asm`. Free every page with `OS_DELPAGE`.
- Strings and custom UI sequences given to the core must be below `0xC000`, because the screen is mapped there during printing.

### VGZ

To unpack a VGZ, `vgm.asm` copies the core's memory from `GzipWorkBuffersStart` to `GzipWorkBuffersEnd` to `sharedpages+2`, uses it for gunzip and copies
it back at the end. gunzip runs in a page of its own (`vgm/gunzippage.asm`), it and its handlers in the player page call each other with `jumptopage4000`.
The output buffers (`GzipOutputBuffersStart`, `GzipOutputBuffersEnd`) fill the rest of that page and most of both shared pages. During that time:

- The only core code that may run is `jumptopage4000`, `drawprogresscallback` and `checkesccallback`. They and everything they call must be below `SYSTEM_MEMORY_END`. So the progress bar uses OS
  calls and not `textscreen.asm`.
- Its variables must be outside of the borrowed range. `musicprogress` is safe only because it is one of the last variables of the core. **No assert
  checks this**: if the variables before it get smaller, it moves into the range. After every change of the layout compare it in `main.sym` with
  `GzipWorkBuffersEnd` in `vgm.sym`.
- `idlemusichook` can still be called by the interrupt after an AY song, so it must stay below `SYSTEM_MEMORY_END`, too.
- `GPSETTINGS`, `drawcustomui` and all other callbacks don't exist. Copy what you need in `playerinit`.
- Every way out, errors included, has to go through `restoreappdata` (see `GzipThrowException`).
- `ondataloaded` already parses the header and the first data blocks. It must not write to the shared pages: gunzip copies from its output
  buffer there, it's also the history.

A mistake here crashes only VGZ files, while they load. Load several big ones after every change in the core.

## Loading order

1. The OS loads `gp.com` to `PROGSTART`. `startplayer` copies `startup.asm` to `STARTUP_CODE_ADDR`, `startup` copies `startuploader.asm` to
   `STARTUP_LOADER_ADDR`. The images of both in `gp.com` are overwritten by variables later (`tempmemorystart`).
2. `startup`: save the text screen to `starterscreen` (the rest of the page behind the startup code) and hide from the parent
   (`savescreenandhide`, after one `YIELD`: nvfast draws its cursor again right after the start, a copy without the wait can catch it halfway). If GP is already running, give it the saved screen and the command line and leave
   (`quitifanotherinstanceisrunning`). Otherwise screen on, check the kernel, read `gp/gp.ini`, the settings screen if needed, `copysettings`,
   then detect the CPU speed and the sound devices. The results go to `GPSETTINGS`.
3. `loadplayers`: opens `gp/gp.plr`, checks its size, then for each enabled player in id order: new page at `PLAYERSTART`, read the player, `playerinit`,
   `isfilesupported` for every extension in `extensionmap` that has no player yet. Big players overwrite the startup code.
4. `unloadplayers`: only the extension map stays. Then the playlist, the first folder, `showfirstscreen`, `playloop`.
5. `startplaying`: if another player is needed, `setactiveplayer` calls `playerdeinit` of the loaded one, frees its page, reads the new one from `gp.plr`
   and calls its `playerinit`. Then `isfilesupported`, the player window, `musicload`, `playerredraw`, and `musicplay` in `playloop` until the song ends.

What follows from that:

- If several players accept an extension, the first one in `playerinfotable` gets it. The order there is on purpose, don't change it.
- `playerinit` runs many times, so detect slow devices once and keep the result in `GPSETTINGS` (`gsstatus` in `mp3.asm`).
- One load of a player can play many songs, so `musicload` has to reset every variable, self-modified code included.
- The ini file is gone after step 2. `playerinit` can read only settings with `copysize` > 0.
- No text and no keys work before `turnturboon` in step 2: an app without a screen has no focus.
- The O key (`runoptions`) reads `gp.com` from the disk again and restarts at step 1. GP has the screen then, so `savescreenandhide` does nothing.
- A running GP that gets a command line takes the screen and, if the starting instance left a picture, draws it instead of its panels until
  it knows whether a song starts (`backdropstate`). When nothing plays any more it gives the screen back with `OS_SETGFX` -1. After that
  RShift+Enter doesn't reach GP, the kernel offers no other way to give the screen back. Without `DIRECT_PRINTING` there is no backdrop.
  Tab (`showplayerui`) leaves the backdrop while a song plays: GP draws its panels and keeps the screen when the song ends.
- The backdrop (the commander's screen behind the player window) has a page of its own only while it is in use: `takescreen` allocates it, it stays from song
  to song, `leavebackdrop` frees it. If there is no free page, GP draws its panels.
- The kernel changes the palette only at the frame interrupt after `OS_SETGFX`, and a copy of the picture is slower than the beam. So
  the starting `gp.com` draws the picture into the kernel's second screen while it is hidden (`sendstarterscreen`), with a copy of the colors in the unused part of the
  text page. `takescreen` takes the screen, waits one `YIELD`, shows the second screen with `OS_SETSCREEN`, copies its text page to the backdrop page, draws
  the first screen from there and goes back to it. If GP loses the focus before the copy is complete, the backdrop is garbled until the user leaves it.
- That switch is clean only if GP runs first after the frame interrupt. So a starting `gp.com` whose commander has another palette than GP
  doesn't hide from it (`savescreenandhide`): the commander sleeps, and its redrawing can't delay GP. The `gp.com` waits until GP has
  cleared `COMMANDLINE_PICTURE` (the last byte of the command line, set if there is a picture), at most `PICTURE_WAIT_FRAMES`, and quits. A cold start hides after the search for a
  running GP (`hidefromparent`). With GP's own palette it hides early as before.
- `gp --autoexec` (`cutautoexecswitch`): the startup runs with the screen as always, so the user sees the step at which a device hangs.
  Then `showfirstscreen` gives the screen back and only then hides from the parent: a .bat goes on when GP is ready. No panels (the terminal's
  palette would show them in red until it redraws) and no device window. The option "Resident player" isn't stored in `gp.ini`: `readautoexec`
  ticks it if `autoexec.bat` starts GP, `updateautoexec` adds or removes the line. When `checkinifile` resets the settings, it is on by default.
- The starting instance saves the screen before it hides: nv clears the screen when its child hides. It never takes the screen, and in the
  running GP it writes only the command line: VGZ borrows the rest of that GP's main memory.

## Size limits: players

- **The file must end below `STARTUP_LOADER_ADDR` when it is loaded to `PLAYERSTART`**, because the loader runs there. `main.asm` has an assert for each player.
- **What stays, code and variables, must fit between `PLAYERSTART` and `PLAYEREND`**, one page. Every player has the assert.
- A file bigger than a page continues in both shared pages. `playerinit` has to move that part to pages of its own before it writes any variable that overlays
  it, and before anything else uses the shared pages. Free the pages in `playerdeinit`. Examples: `moonmid.asm` and `mwm.asm` (one page), `moonxm.asm` (two).
- Variables after `end` aren't in the file and hold garbage at the start. Where they overlay data before `end`, a plain `ds` would write zeros into the
  saved binary: use `label = $`, `equ` or a struct instance, and put `savebin` where the other players have it.
- `gp.plr` is made of parts (`plrpart1size` and so on), each less than 64 KB. Put a new player into the last one, or start another part.
- The number of players is limited by `FILE_ATTRIB_INVALID_PLAYER_ID` (assert).

## Size limits: the core

- **Resident code and variables end at the limit assert** after the last variable in `main.asm`. Never raise the limit, the stack needs the rest.
  Free bytes = the limit minus the end of the last variable in `main.sym`.
- This costs resident memory: code in `main.asm`, `textscreen.asm`, `midiuart.asm`, entries of `extensionmap`, `playerinfotable` and `playerpages`, fields of
  `GPSETTINGS`, `copysize` bytes per setting. Code and texts in `startup.asm` cost nothing there, so put one-time work into it.
- `startplayer` must be at or below `SYSTEM_MEMORY_END` (assert), this limits the code and data in front of it.
- `startuploader.asm` must fit between `STARTUP_LOADER_ADDR` and the end of the page (assert on `loadercodesize`).
- `gp.com` as a file: the startup images follow the resident code and must end below the stack, so `mainend` has a limit, too. **No assert checks this.**
- `starterscreen` (4,000 bytes) must fit behind the code of `startup.asm` in its page (assert).

If you need more memory, reduce `BROWSER_PANEL_FILE_COUNT` by as little as you need: each file less frees `FILE_DATA_SIZE` bytes. The assert next
to it gives the minimum. This moves `musicprogress` down, so check that it is still not below `GzipWorkBuffersEnd`, see "VGZ".

## Player interface

`PLAYERHEADER` is the first thing in a player. `mwm.asm` is the smallest player, `moonxm.asm` a complete modern one.

| Entry | Contract |
|---|---|
| `playerinit` | ix = `GPSETTINGS`, a = player page. Out: zf=1 if the device is there, hl = message ending with `\r\n`. If it fails, free what you allocated |
| `playerdeinit` | free everything from `playerinit` |
| `isfilesupported` | cde = extension in lower case, e = 0 if it has two letters. Out: zf=1 if supported. May prepare the window for the format |
| `musicload` | cde = extension, hl = file name. Out: zf=1 and hl = `DEVICE_*_MASK`. If it fails: zf=0, everything freed, `ERRORSTRINGADDR` = text or 0. `musicunload` is not called then |
| `musicplay` | called in the main loop, waits for its own next tick (`YIELD` or a chip timer). Out: zf=1 at the end of the song |
| `musicunload` | silence the device, free the song |
| `playerredraw` | after GP drew the player window, also when the focus returns. A plain `ret` without a visualizer |

- Settings in `GPSETTINGS` are addresses of the text of the value, 0 if the setting is missing.
- Call `drawprogresscallback` while loading. zf=0 means ESC was pressed: free everything and return zf=0. As long as there is
  no progress to show, call `checkesccallback`: it only looks for ESC, and "LOADING..." stays on the screen.
- A song that loops forever must end at some point, or the playlist stops there.
- `progress.asm`: `initprogress`, then `setprogressdelta` with the length and `updateprogress` with the position, both a byte.
- **Only the core draws.** A player never touches the screen pages. It describes its window with `CUSTOMUI*` (templates at the end of `playerdefs.asm`) and
  asks for more through `drawcustomui` and `drawverticalbar`. For bars use `common/barvisualizer.asm`, its header explains how.
  `vgm.asm` has its own `vgm/visualizer.asm`.

## Adding things

File extension: `extensionmap` in `main.asm` (3 characters, padded with 0), `isfilesupported`, `nedoos/src/nv/nv.ext` (padded with spaces, the file
manager starts GP by it), the format lists in `gp.txt` and `gp_en.txt`.

Setting:
1. `gp.ini`, with a Russian comment. Increase `IniFileVersion` there and in `checkinifile`. This resets everyone's settings once, on purpose.
2. `SETTINGSVARDEF` in `startup.asm`: the XOR of all characters of the name (must be unique in the table), the field in `GPSETTINGS`, `copysize`.
3. If users should change it on the settings screen: option, handler and texts in `startup.asm`.

Player:
1. Free main memory, see above.
2. `players/<name>.asm`, and its line in `build.bat` before `main.asm`. This file is only the boilerplate: interface functions, texts, windows,
   includes. Everything about the format goes into files in `players/<name>/`, and each of them defines its state as a struct next to the code that
   uses it: one for playing, cleared as a whole at the start of a song (`MODPLAYER`, `MDXPLAYER`), others for what must survive that, like loading
   (`MDXLOADER`). The main file then needs one line for each of them behind `end`: `mdxplayer MDXPLAYER`. `mdx.asm` is a good example.
3. `use<name> dw 0` in `GPSETTINGS`, behind the fields that the `gpsettings` line in `main.asm` fills in. Then the setting `Use<Name>`,
   but leave `IniFileVersion` as it is: a missing `Use<Name>` counts as 1.
4. `main.asm`: `NUM_PLAYERS`, an assert for the file size, an entry at the end of `playerinfotable`, the extensions, the `incbin` in the last
   part of `gp.plr`. The offset in `playerinfotable` is the size of all parts before it plus `<name>start`.

## NedoOS rules

- Every OS call destroys all registers, ix, iy and the alternate set included. Only `SETPG4000/8000/C000` are milder: they spoil bc, and you
  shouldn't rely on a or the flags after them. Callers save what they need, wrappers don't.
- `OS_SETMUSIC` needs a routine at `0x4000` or higher in a page that stays allocated. `hl=0` doesn't remove a routine: before the player's page is
  freed, set `idlemusichook` with GP's main page, as `musicunload` in `pt3.asm` does.
- GP can lose the focus at any time. The kernel then swaps the screen pages for a dummy page, so read `user_scr0_*` right before each use.
- The interrupt comes `VSYNC_FREQ` times per second. `YIELD` gives the rest of the frame to other apps. Don't put `YIELD` into `modwaittimer`: fast songs lose ticks.

## Speed

The slowest target is a real ATM2, 4-5 MHz effective because of memory waits. Per-tick code has to fit there, and drawing must stop when the
time is up (`isvisualizertimeup`). MIDI UART sends at 31250 baud at any CPU speed, so a busy frame can be over before you draw. Printing with OS calls is slow, see `textscreen.asm`.
The playback path is worth optimizing. Rare cases and cosmetics are not: use the smallest solution and state its size in bytes.

## Coding style

- Names explain the code: first look for a better label or a named constant, only then write a comment. Comments are English and one line if possible:
  register contracts (`;in`, `;out`, `;keeps`) and hardware facts. Don't describe what the next lines do.
- Labels are lower case without separators (`visualizergetlimit`), constants and structs upper case, inner labels local (`.loop`), directives lower case
  (`define`, not `DEFINE`). Instructions are indented with a tab.
- The port addresses in `common/opm.asm`, `opna.asm` and `opn.asm` can be any values and may change. Load each one with `ld bc,NAME`, never calculate
  one port from another (`inc b`).
- Variables inside instructions (`name=$+1`) are normal here. Don't put any other variables between the code, they go to the variables at the end of the file.
  Exception: libraries (`common/`, `_sdk`), where putting them elsewhere is a problem for the files that include them.
- `$+N` and `$-N` only for jumps of up to 8 bytes, labels for everything longer. Check them in the listing.
- `assert` goes next to the struct or constant it checks, never between instructions. Its comment names the code that relies on it and what to change
  when it fails.
- Don't jump into another function's local label to share its ending: it suggests a connection that isn't there.
- Don't make a function of a loop of a few instructions. Count the bytes of both variants, calls and saved registers included.
- Keep `ifdef`s few and simple.
- No git hashes of this project in comments, there are several NedoOS repositories. Use dates.
- Keep license and origin lines. Say in the file header where new code comes from.
- Mark code written by an LLM in the header of the file, not at functions: `; <date>: LLM-generated code: <what> written by <model> in <tool>`.
  This flags code no human has reviewed. Agents always add the line, only a human maintainer removes it, after a proper review of the code.
  If it's gone, don't put it back for the reviewed code, only for what you write after that. Human code that you only move gets no such mark.
- Keep line endings as they are: CRLF on Windows (git stores LF, `core.autocrlf=true`), only CR in `gsports.asm`.
- Texts for users: option names and error windows are English, explanations and warnings Russian, most users speak it. `gp.txt` (Russian) and
  `gp_en.txt` have the same content, at most 79 columns. Change both.

## Testing

There are no automatic tests in this repository. Check in the emulator and, if you can, on hardware:

- a song from start to end, the next one in the playlist, then a song for another player and back
- ESC while loading, a cut off file, a file that needs a missing device. After each of them a good file must still play
- the same songs many times (leaked pages end in "out of memory"), and big VGZ files after any change in the core
- RSHIFT+ENTER to another app and back while playing: the window and the bars must come back
- every other player that uses the code you changed: `common/`, `playerdefs.asm`, `progress.asm`, `moonmod/common.asm`, `moonmid/ui.asm`

The emulator doesn't show ATM2 speed, and its MoonSound cuts notes in songs paced by the chip's timer. Compare on real hardware before you change
a player because of that. In your report say what you tested, on which machine and sound card, and what you couldn't test.

## Deliberate, don't "fix"

- `F00` ends a MOD or XM song. MOD files with more than `MODMAXCHANNELS` channels are refused.
- The option for OPL3-only cards (BomgeMoon) stays: detecting them by the OPL4 status bit was tried and isn't reliable.
- Files that can't be played are skipped silently in the playlist.
- VGZ files are checked by size and by "Vgm " at the start, not by CRC (`GZIPCRC32` is not defined): calculating it took 40% of the loading time.
- VGM commands are skipped unless `initvgmchip` finds their chip in the header. A new chip needs a `VGMCHIP` record with its handlers and an
  `init_vgm_chip` line in `inithardware`. `cmdtable` keeps the skips, don't put handlers there.
- The VGM visualizer copies the registers in handlers of its own, `enablevisualizercommands` puts them into the `VGMCHIP` record. It doesn't use the
  OPL timers, they belong to the song (`opl4settimer`). It asks `checktimer` before every bar and stops
  when the next tick is due. Every timer sets `waittimercallback` and `checktimercallback` together.
- Differences from the original players are listed in the headers (`stplay.asm`, `rcp.asm`) and in `xm.md`. Read them before you report a bug.
