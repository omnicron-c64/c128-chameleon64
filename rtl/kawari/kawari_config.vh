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
`endif
