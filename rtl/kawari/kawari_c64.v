// Chameleon cartridge-bus C64: the VIC-II Kawari (randyrossi/vicii-kawari, GPL-3)
// as the video chip of fpga64.
//
// clk is the C64 dot clock x4 (the Kawari's clk_dot4x), and fpga64 runs one
// 32-tick cycle per real phi2 on the same clock. tick is fpga64's cycle position
// (0 = CYCLE_IDLE0, phi2 low 0-15, high 16-31). The Kawari makes its own phi from
// its reset point, so it is locked once: its reset is released at tick rel, and if
// its phi then rises anywhere but tick 16, rel is corrected and it is reset again.
//
// Bus mapping (Kawari timing, DATA_DAV = 0):
//  - fetch address: vaddr, valid from tick 3 (phi2 low) / 19 (phi2 high)
//  - fetch data: fpga64's VIC slots end on tick 15 / 31, latched there; the Kawari
//    samples it at the end of tick 16 / 0
//  - register access: the CPU's chip select, r/w, address and data are held from
//    tick 18 to tick 2, so the Kawari latches the address in phi2 high and commits
//    a write on tick 0, as on a real bus where they stay valid past phi2 fall
`include "common.vh"

module kawari_c64(
    input             clk,
    input             enable,      // 0 = hold the Kawari in reset (no locked bus yet)
    input       [4:0] tick,
    input             pal,         // 1 = 6569 (PAL), 0 = 6567R8 (NTSC)

    input             cs,          // CPU/DMA access to $D000-$D3FF (buslogic cs_vic)
    input             we,
    input       [5:0] a,
    input       [7:0] d,
    output      [7:0] q,

    input      [11:0] mdata,       // {colour nibble, data} of the VIC fetch
    output     [13:0] vaddr,
    output            vwe,         // VIC-cycle write of q to RAM at vaddr (DMA VMEM->DRAM)

    output            aec,
    output            ba,
    output            irq_n,
    input             lp_n,

    input             cpu_rst,     // C64 reset: leaves the hires modes (the palette is kept)
    input             full_rst,    // full reset: also extensions off and default palette
    output      [3:0] color,
    output     [17:0] rgb,         // Kawari palette RGB (6:6:6) of color, 1 clock later
    output reg        kpal = 1'b0, // 1 = a program has set the Kawari palette: use rgb
    output            hires,       // a hires mode is on (2 pixels per dot on color)
    output reg        hsync,
    output reg        vsync,
    output reg        hblank,
    output reg        vblank,

    output reg        locked,
    output reg  [6:0] relocks,
    // (ports kept without VRAM_SDRAM: tied off at the end, C128 build)
    // video RAM in SDRAM: the second access of each slot (sdram.v B port).
    // vram_req/we/din are valid for the whole slot, vram_addr from tick 2 of
    // it; vram_ok from tick 3; vram_q from tick 5 (= tick 1 of the next slot)
    output            vram_req,
    output            vram_we,
    output     [15:0] vram_addr,
    output reg  [7:0] vram_din = 8'd0,
    output            vram_pair,         // write vram_din2 to vram_addr+1 too
    output reg  [7:0] vram_din2 = 8'd0,
    input       [7:0] vram_q,
    input             vram_ok,
    output            vram_ref_inhibit,  // no SDRAM refresh in this phi
    output     [31:0] dbg
);

// ---------------------------------------------------------------- phase lock
reg       rst_req = 1'b1;
reg [4:0] rel = 5'd3;
reg [1:0] st = 2'd0;
wire      kphi;
reg       kphi_d = 1'b0;
wire      rise = kphi & ~kphi_d;

initial begin
    locked = 1'b0;
    relocks = 7'd0;
end

always @(posedge clk) begin
    kphi_d <= kphi;
    case (st)
    2'd0: begin
        rst_req <= 1'b1;
        locked <= 1'b0;
        if (enable && tick == rel) begin
            rst_req <= 1'b0;
            st <= 2'd1;
        end
    end
    default: if (rise) begin
        if (tick == 5'd16) begin
            locked <= 1'b1;
            st <= 2'd2;
        end else begin
            // first rise after a release: the release tick is wrong. While
            // running: fpga64 was re-aligned, the release tick still holds.
            if (st == 2'd1)
                rel <= rel + 5'd16 - tick;
            rst_req <= 1'b1;
            locked <= 1'b0;
            relocks <= relocks + 7'd1;
            st <= 2'd0;
        end
    end
    endcase
    if (!enable) begin
        st <= 2'd0;
        rst_req <= 1'b1;
        locked <= 1'b0;
    end
end

// ---------------------------------------------------------------- bus
reg        ce_h = 1'b1;
reg        rw_h = 1'b1;
reg  [5:0] adi_h = 6'd0;
reg  [7:0] wd_h = 8'hff;
reg [11:0] md_r = 12'hfff;

always @(posedge clk) begin
    if (tick == 5'd18) begin
        ce_h <= ~cs;
        rw_h <= ~we;
        adi_h <= a;
        wd_h <= d;
    end else if (tick == 5'd2) begin
        ce_h <= 1'b1;
    end
    if (tick == 5'd15 || tick == 5'd31)
        md_r <= mdata;
end

wire [11:0] dbi = (!ce_h && !rw_h) ? {md_r[11:8], wd_h} : md_r;


wire        irq;
wire        aec_k;
wire  [9:0] xpos;
wire  [8:0] ry;

assign aec = aec_k;
assign irq_n = ~irq;

wire pal_wr;
`ifdef VRAM_SDRAM
wire        disp_req, claim_next;
wire [15:0] disp_addr;
wire        pa_req, pa_we;
wire [15:0] pa_addr;
wire  [7:0] pa_din, pa_din2;
wire        pa_pair;
wire        disp_ri;            // the display uses slot 1 of the next phi
reg         pa_ack = 1'b0;
reg         pa_take = 1'b0, pa_ok = 1'b0;
reg   [7:0] pa_q = 8'd0;
`endif
// A real VIC-II has no reset pin, so an edited Kawari palette survives a C64 reset;
// only a full reset (or a core restart) brings back the menu palette.
always @(posedge clk) begin
    if (full_rst)
        kpal <= 1'b0;
    else if (pal_wr)
        kpal <= 1'b1;
end

vicii vic_inst (
    .full_rst(full_rst),
`ifdef HIRES_RESET
    .cpu_reset_i(~cpu_rst),
`elsif CHAMELEON_NATIVE
    .cpu_reset_i(~cpu_rst),
`endif
    .standard_sw(pal),
    .rst(),
    .rst_req(rst_req),
    .clk_dot4x(clk),
    .stall(1'b0),
    .clk_phi(kphi),
    .phi2_l(),
    .phi2_p(),
    .phi2_h(),
    .phi2_n(),
    .clk_col16x(1'b0),
    .ado(),
    .adi(adi_h),
    .dbo(q),
    .dbi(dbi),
    .ce(ce_h),
    .rw(rw_h),
    .irq(irq),
    .lp(lp_n),
    .aec(aec_k),
    .ba_d2(ba),
    .ras(),
    .cas(),
    .cas_glitch(),
    .cas_glitch_disable(1'b1),
    .ls245_data_dir(),
    .ls245_addr_dir(),
    .vic_write_db(),
    .vic_write_ab(),
    .rw_ctl(vwe),
`ifdef WITH_EXTENSIONS
    .spi_lock(1'b0),
    .extensions_lock(1'b0),      // extensions can be unlocked by software
    .persistence_lock(1'b0),
`endif
    .nat_color(color),
    .nat_xpos(xpos),
    .nat_raster_y(ry),
    .nat_vaddr(vaddr),
    .nat_rgb(rgb),
    .nat_pal_wr(pal_wr),
    .nat_hires(hires),
`ifdef VRAM_SDRAM
    .vram_tick(tick),
    .vram_disp_req(disp_req),
    .vram_claim_next(claim_next),
    .vram_disp_addr(disp_addr),
    .vram_ref_inhibit(disp_ri),
    .vram_q(vram_q),
    .vram_ok(vram_ok),
    .vram_pa_req(pa_req),
    .vram_pa_we(pa_we),
    .vram_pa_addr(pa_addr),
    .vram_pa_din(pa_din),
    .vram_pa_pair(pa_pair),
    .vram_pa_din2(pa_din2),
    .vram_pa_take(pa_take),
    .vram_pa_ack(pa_ack),
    .vram_pa_ok(pa_ok),
    .vram_pa_q(pa_q),
`endif
    .chip()
);

`ifdef VRAM_SDRAM
// ---------------------------------------------------------------- video RAM slots
// The display (hires_fetch_sdram) claims its slots itself. The CPU side
// (registers.v: port reads/writes, copy, fill, DMA) gets any other slot except
// slot 1 and slot 0 in a phi with a refresh (slot 1 refreshes; the bank would
// still be precharging in slot 0); a slot 1 the display claims stays its own. Pipelined: a request is latched for the
// next slot (pa_take), so registers.v can offer the next one for the slot
// after; every granted slot gives one result (pa_ack, in order) that says
// whether the access was done (pa_ok) or dropped (registers.v retries).
reg        sel_pa = 1'b0;      // current slot: CPU side
reg        res_pa = 1'b0, res_ok = 1'b0;
reg        pa_we_r = 1'b0, pa_pair_r = 1'b0;
reg [15:0] pa_addr_r = 16'd0;
// Refresh borrowing: while the CPU side has work, it may also skip the
// refresh of a phi (slot 1 and slot 0 become usable), as long as refreshes
// keep up an average of one per 4 phi (2x the SDRAM's 7.8 us): racc goes up
// by 1 per phi and down by 4 per refresh, and it must be below 6 to skip.
reg        pa_ri = 1'b0;
reg  [6:0] racc = 7'd0;
assign vram_ref_inhibit = disp_ri | pa_ri;
always @(posedge clk) begin
    if (tick == 5'd8)           // slot 1 of this phi is over
        racc <= vram_ref_inhibit ? (racc == 7'd127 ? racc : racc + 7'd1)
                                 : (racc > 7'd3 ? racc - 7'd3 : 7'd0);
    if (tick == 5'd27)          // for the next phi, as the display decides
        pa_ri <= pa_req && racc < 7'd6 && locked;
end
wire [2:0] pa_nslot = tick[4:2] + 3'd1;
wire       pa_slot_ok = (pa_nslot == 3'd0 || pa_nslot == 3'd1) ? vram_ref_inhibit : 1'b1;
always @(posedge clk) begin
    pa_ack <= 1'b0;
    pa_take <= 1'b0;
    if (tick[1:0] == 2'd3) begin
        res_pa <= sel_pa;
        res_ok <= vram_ok;
        sel_pa <= 1'b0;
        if (pa_req && !claim_next && pa_slot_ok && locked) begin
            sel_pa <= 1'b1;
            pa_take <= 1'b1;
            pa_we_r <= pa_we;
            pa_pair_r <= pa_we && pa_pair;
            pa_addr_r <= pa_addr;
            vram_din <= pa_din;
            vram_din2 <= pa_din2;
        end
    end
    if (tick[1:0] == 2'd1 && res_pa) begin
        res_pa <= 1'b0;
        pa_ack <= 1'b1;
        pa_ok <= res_ok;
        pa_q <= vram_q;
    end
end
assign vram_req  = disp_req | sel_pa;
assign vram_we   = sel_pa & pa_we_r;
assign vram_pair = sel_pa & pa_pair_r;
assign vram_addr = sel_pa ? pa_addr_r : disp_addr;
`else
// C128 build: no Kawari video RAM, the B accesses belong to the VDC alone
assign vram_req = 1'b0;
assign vram_we = 1'b0;
assign vram_pair = 1'b0;
assign vram_addr = 16'd0;
assign vram_ref_inhibit = 1'b0;
`endif

// debug: what the Kawari sees on the tick a register write commits
reg  [7:0] dbg_wcnt = 8'd0;
reg  [7:0] dbg_wa = 8'd0;
reg  [7:0] dbg_wd = 8'd0;
reg  [7:0] dbg_rcnt = 8'd0;
always @(posedge clk) begin
    if (tick == 5'd0 && !ce_h) begin
        if (!rw_h) begin
            dbg_wcnt <= dbg_wcnt + 8'd1;
            dbg_wa <= {aec_k, ba, adi_h};
            dbg_wd <= dbi[7:0];
        end else
            dbg_rcnt <= dbg_rcnt + 8'd1;
    end
end
assign dbg = {dbg_wd, dbg_wa, dbg_wcnt, dbg_rcnt};

// ---------------------------------------------------------------- native sync
// Same positions as the core's previous VIC (its raster X is the sprite X + 7).
always @(posedge clk) begin
    if (xpos == 10'd389) hblank <= 1'b1;
    else if (xpos == 10'd489) hblank <= 1'b0;
    if (xpos == 10'd409) hsync <= 1'b1;
    else if (xpos == 10'd445) hsync <= 1'b0;
    if (pal) begin
        if (ry == 9'd300) vblank <= 1'b1;
        else if (ry == 9'd16) vblank <= 1'b0;
        if (ry == 9'd308) vsync <= 1'b1;
        else if (ry == 9'd1) vsync <= 1'b0;
    end else begin
        if (ry == 9'd13) vblank <= 1'b1;
        else if (ry == 9'd25) vblank <= 1'b0;
        if (ry == 9'd17) vsync <= 1'b1;
        else if (ry == 9'd20) vsync <= 1'b0;
    end
end

endmodule
