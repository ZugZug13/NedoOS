;print directly to the screen memory instead of OS calls, much faster, see main/textscreen.asm
;relies on kernel internals: if the kernel is ever drastically refactored, update textscreen.asm or turn this off
	define DIRECT_PRINTING

;compiles in real-time visualizers, e.g. channel volumes or spectrum during playback
	define ENABLE_VISUALIZER
