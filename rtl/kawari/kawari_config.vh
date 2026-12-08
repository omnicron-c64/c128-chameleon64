// Chameleon build switches for the VIC-II Kawari (included by common.vh)
`ifndef kawari_config_vh_
`define kawari_config_vh_
`define CHAMELEON_NATIVE 1
`define RAS_CAS_CUSTOM 1
`define RAS_CAS_IGNORE_NEGEDGE 1
`define PAL_RAS_RISE_P 15
`define PAL_CAS_RISE_P 15
`define PAL_RAS_FALL_P 3
`define PAL_MUX_COL 4
`define PAL_CAS_FALL_P 5
`define PAL_RAS_RISE_N 0
`define PAL_CAS_RISE_N 0
`define PAL_RAS_FALL_N 0
`define PAL_CAS_FALL_N 0
`define NTSC_RAS_RISE_P 15
`define NTSC_CAS_RISE_P 15
`define NTSC_RAS_FALL_P 3
`define NTSC_MUX_COL 4
`define NTSC_CAS_FALL_P 5
`define NTSC_RAS_RISE_N 0
`define NTSC_CAS_RISE_N 0
`define NTSC_RAS_FALL_N 0
`define NTSC_CAS_FALL_N 0
`define CAS_GLITCH 9
`define MUX_ROW 2
// Kawari extensions: extra registers, 4K video RAM (block RAM), hires modes
// (80 column text etc.) and a programmable palette. The hires/palette output goes
// through the core's own video path (nat_* ports), not the Kawari's RGB/DVI modules.
// C128 off: define WITH_EXTENSIONS 1
// C128 off: define WITH_RAM 1
// 64K video RAM, as on a real Kawari. 64K does not fit in block RAM, so it is in
// SDRAM (bank 3), reached through the second access of each SDRAM slot (sdram.v,
// hires_fetch_sdram.v, registers.v VRAM_SDRAM part, scheduler in kawari_c64.v).
// C128 off: define WITH_64K 1
// C128 off: define VRAM_SDRAM 1
// C128 off: define HIRES_MODES 1
// hardware blitter (registers.v; waits for the SDRAM video RAM via blit_hold)
// C128 off: define WITH_BLITTER 1
// 1.20 6502 co-processor (overlay regs $20-$2B), runs from the SDRAM video RAM
// C128 off: define WITH_CPU_COPROC 1
// C128 off: define HIRES_RESET 1
// C128 off: define CONFIGURABLE_RGB 1
// multiply/divide registers ($D02F-$D033)
// C128 off: define WITH_MATH 1
// identity reported in the extension registers: "CHAM". The Kawari utilities take a
// 4-character name with no suffix as a known board (the original "MAIN" layout).
// Version 1.20: 1.19 sources plus the 1.20 6502 co-processor (WITH_CPU_COPROC).
`define VERSION_MAJOR 8'd1
`define VERSION_MINOR 8'd20
`define VARIANT_NAME1 8'h43
`define VARIANT_NAME2 8'h48
`define VARIANT_NAME3 8'h41
`define VARIANT_NAME4 8'h4D
`define VARIANT_SUFFIX_1 8'h0
`define VARIANT_SUFFIX_2 8'h0
`define VARIANT_SUFFIX_3 8'h0
`define VARIANT_SUFFIX_4 8'h0
`define VARIANT_SUFFIX_5 8'h0
`define VARIANT_SUFFIX_6 8'h0
`define VARIANT_SUFFIX_7 8'h0
`define VARIANT_SUFFIX_8 8'h0
`endif
