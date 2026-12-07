`timescale 1ns / 1ps

`include "common.vh"

// Chameleon c64cart: hires fetch from video RAM in SDRAM (replaces
// hires_addressgen when VRAM_SDRAM is defined).
//
// The video RAM is read through the second SDRAM access of a slot (see
// sdram.v). The data of a half phi cycle is fetched during the half cycle
// before it, with the counters (vc, fvc) predicted the way hires_matrix will
// move them, and handed over at the same phase starts as hires_addressgen
// ([4] colour / first byte, [8] pixels / second byte).
//
// Slots (tick = fpga64 cycle tick, 4 ticks per slot, phi low on ticks 0-15):
//   low half : op A in slot 1, op B in slot 2, op C in slot 3
//   high half: op A in slot 5, op B in slot 6, op C in slot 7
// op A: colour (text, 16k colour bitmap) or first byte (32k bitmaps)
// op B: character pointer (text)
// op C: character pixels (address from op A and op B data), or bitmap byte
// A slot's address must be valid from its tick 2; its data is valid on
// vram_q from tick 5 (op B data is used by op C directly from vram_q).
// Nothing is fetched while the top/bottom border is on (its flag only changes
// on cycle 63, outside the fetch window), which leaves those lines' slots to
// the CPU side (fill, copy, blitter).
module hires_fetch_sdram(
           input clk_dot4x,
           input clk_phi,
           input [15:0] phi_phase_start,
           input [6:0] cycle_num,
           input [4:0] tick,
           input hires_enabled,
           input vborder,        // top/bottom border: nothing fetched is shown
           input [2:0] char_pixel_base,
           input [3:0] matrix_base,
           input [3:0] color_base,
           input [2:0] rc,
           input [10:0] vc,
           input [14:0] fvc,
           input vc_idle,        // hires_matrix will not move vc
           input fvc_run,        // hires_matrix moves fvc
           input char_case,
           input [2:0] hires_mode,
           // video RAM access (display part)
           output reg disp_req,  // the current slot is a display read
           output claim_next,    // on tick 3 of a slot: the next slot will be one
           output [15:0] disp_addr,
           input [7:0] vram_q,
           input vram_ok,        // the slot's access was carried out
           output reg ref_inhibit, // no refresh in this phi (slot 1 is ours)
           output reg [7:0] hires_pixel_data,
           output reg [7:0] hires_color_data
       );

function win(input [6:0] c, input ph);
    win = (c == 7'd14 && ph) || (c > 7'd14 && c < 7'd54) || (c == 7'd54 && !ph);
endfunction
function inc(input [6:0] c);
    inc = (c > 7'd14 && c < 7'd55);
endfunction

// parameters of the half cycle being fetched (decided on tick 3 / 19)
reg pf = 1'b0;               // this half fetches for the next one
reg [2:0] pf_mode;
reg [15:0] addr_a, addr_b, addr_c;
reg [2:0] pf_cpb, pf_rc;
reg pf_case;
reg [1:0] op = 2'd0;         // op of the current slot: 1 = A, 2 = B, 3 = C
reg [7:0] st_color = 8'd0, st_pixel = 8'd0;
reg [7:0] col_a = 8'd0;

wire [6:0] nh_c  = clk_phi ? cycle_num + 7'd1 : cycle_num;   // next half
wire       nh_ph = ~clk_phi;
wire [10:0] vc_n  = vc  + {10'd0, inc(nh_c) && !vc_idle};
wire [14:0] fvc_n = fvc + ((inc(nh_c) && fvc_run) ? 15'd2 : 15'd0);

// op C of text mode uses the character pointer straight from vram_q
assign disp_addr = (op == 2'd1) ? addr_a :
                   (op == 2'd2) ? addr_b :
                   (pf_mode == 3'b000) ?
                       {1'b0, pf_cpb, pf_case | col_a[`HIRES_ALTC_BIT], vram_q, pf_rc} :
                       addr_c;

wire [2:0] nslot = tick[4:2] + 3'd1;   // slot starting after this tick (on tick 3)

// display claim for the slot starting after this tick (used on tick 3 of a
// slot; pf is updated on the same tick for slots 1 and 5, so those use the
// new value directly)
wire [1:0] op_next =
    (nslot == 3'd1 || nslot == 3'd5) ?
        ((hires_enabled && !vborder && win(nh_c, nh_ph) && hires_mode != 3'b100 &&
          (nslot == 3'd5 || ref_inhibit)) ? 2'd1 : 2'd0) :
    (nslot == 3'd2 || nslot == 3'd6) ? ((pf && pf_mode == 3'b000) ? 2'd2 : 2'd0) :
    (nslot == 3'd3 || nslot == 3'd7) ? (pf ? 2'd3 : 2'd0) : 2'd0;
assign claim_next = (op_next != 2'd0);

always @(posedge clk_dot4x) begin
    // refresh decision for the next phi (its slot 1 carries op A); made on
    // tick 27 so the scheduler knows it when it plans slot 0
    if (tick == 5'd27)
        ref_inhibit <= hires_enabled && !vborder && win(cycle_num + 7'd1, 1'b1) &&
                       hires_mode != 3'b100;

    if (tick == 5'd3 || tick == 5'd19) begin
        pf <= hires_enabled && !vborder && win(nh_c, nh_ph);
        pf_mode <= hires_mode;
        pf_cpb <= char_pixel_base;
        pf_rc <= rc;
        pf_case <= char_case;
        case (hires_mode)
        3'b000, 3'b001: addr_a <= {1'b0, color_base, vc_n};
        default:        addr_a <= {matrix_base[0], fvc_n};
        endcase
        addr_b <= {1'b0, matrix_base, vc_n};
        case (hires_mode)
        3'b001, 3'b100: addr_c <= {matrix_base[1:0], fvc_n[14:1]};
        default:        addr_c <= {matrix_base[0], fvc_n | 15'd1};
        endcase
    end

    // display claim for the slot starting after this tick
    if (tick[1:0] == 2'd3) begin
        disp_req <= claim_next;
        op <= op_next;
    end

    // results (data of a slot starting on tick T is on vram_q from T+5)
    if (pf && vram_ok) begin
        if (tick == 5'd9 || tick == 5'd25)        // op A of slot 1 / 5
            col_a <= vram_q;
        if (tick == 5'd17 || tick == 5'd1)        // op C of slot 3 / 7
            st_pixel <= vram_q;
    end
    if (tick == 5'd10 || tick == 5'd26)
        st_color <= col_a;

    // hand over at the usual phase starts
    if (win(cycle_num, clk_phi)) begin
        if (phi_phase_start[4])
            hires_color_data <= st_color;
        if (phi_phase_start[8])
            hires_pixel_data <= st_pixel;
    end
end

endmodule
