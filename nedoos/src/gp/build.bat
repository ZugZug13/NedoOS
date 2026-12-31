if "%settedpath%"=="" call ../_sdk/setpath.bat
if not exist build mkdir build
rem paths in the sources are relative to this folder or to the source file, all outputs go to build
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/mwm.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/pt3.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/ngsdec/ngsstreamer.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/ngsdec/ngsrtmidi.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/ngsdec/gswav.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/mp3.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/vgm.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/moonmod.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/moonmid.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/moonxm.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/mdx.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/fmp.asm
sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild main/main.asm
copy /b build\gp1.plr + build\gp2.plr + build\gp3.plr + build\gp4.plr build\gp.plr > nul
rem sjasmplus --nologo --msg=war --outprefix=build/ -Ibuild players/moonmod/generateperiodlookup.asm

copy /Y build\gp.com "../../release/bin/" > nul
copy /Y build\gp.plr "../../release/bin/gp/" > nul

if "%currentdir%"=="" (
 "../../tools/dmimg.exe" ../../us/hdd_nedo.vhd put build/gp.com /bin/gp.com
 "../../tools/dmimg.exe" ../../us/hdd_nedo.vhd put build/gp.plr /bin/gp/gp.plr


rem "../../tools/dmimg.exe" ../../us/sd_nedo.vhd put build/gp.com /bin/gp.com
rem "../../tools/dmimg.exe" ../../us/sd_nedo.vhd put build/gp.plr /bin/gp/gp.plr


 pause
 if "%makeall%"=="" ..\..\us\emul.exe
)
