// VDC 8563/8568 (C128_MiSTer, optimised) for the Chameleon cartridge core.
//
// - CPU side: cs/rs/we/d are the C64 bus at $D600/$D601; bus_en is a one-clock
//   pulse when the CPU completes its cycle (fpga64 enableCpu).
// - Video RAM: the B accesses of sdram.v (bank 3), shared with the Kawari.
//   The VDC makes one request per character column (8 pixels = 16 clocks): a
//   1-clock rd/we pulse at newCol, address/data held until the next newCol,
//   read data used at endCol, 14 clocks later. A slot is 4 clocks; the grant
//   is decided at the end of its tick 1 (sdram.v samples the B request in tick 2)
//   and the read data arrives at the end of tick 1 of the next slot, so a
//   request is served within 8 clocks, or 12 if one slot is dropped (refresh).
//   The VDC wins a slot over the Kawari unless a Kawari hires mode is on (then
//   its display fetches must not be disturbed); the Kawari sees a stolen slot
//   as dropped (ok = 0) and retries, as it does for refresh slots.
//   The VDC's 64K lives at SDRAM word address 0x610000 (vram_sel = 1), next to
//   the Kawari's 64K at 0x600000.
// - Video: RGBI through a CGA-style palette, with the VDC's own sync and its
//   display window as blanking, for the scandoubler (15.75 MHz pixel rate).
module vdc_c64 (
	input             clk,         // clk_c64 (31.5 MHz PAL)
	input             reset,
	input             ena,         // OSD: VDC mapped at $D600 and shown on VGA
	input       [4:0] tick,        // 32-tick C64 cycle; 4-tick SDRAM slots

	input             cs,
	input             rs,
	input             we,
	input       [7:0] d,
	input             bus_en,
	output      [7:0] q,

	// Kawari side of the B port
	input             kv_req,
	input             kv_we,
	input      [15:0] kv_addr,
	input       [7:0] kv_din,
	input             kv_pair,
	input       [7:0] kv_din2,
	input             kv_hires,
	output            kv_ok,

	// to/from sdram.v
	output            vram_req,
	output            vram_we,
	output     [15:0] vram_addr,
	output      [7:0] vram_din,
	output            vram_pair,
	output      [7:0] vram_din2,
	output            vram_sel,
	input             vram_ok,
	input       [7:0] vram_q,

	output            hsync,
	output            vsync,
	output reg        hblank = 1'b1,
	output reg        vblank = 1'b1,
	output reg  [7:0] r = 8'd0,
	output reg  [7:0] g = 8'd0,
	output reg  [7:0] b = 8'd0,

	output     [31:0] dbg
);

wire        ram_rd, ram_we;
wire [15:0] ram_addr;
wire  [7:0] ram_di;
reg   [7:0] ram_do = 8'd0;
wire        active_h, active_v;
wire  [3:0] rgbi;

vdc_top #(
	.RAM_ADDR_BITS(16)
) vdc (
	.version(1'b1),      // 8568
	.ram64k(1'b1),
	.initRam(1'b0),      // an erase needs a write every clock; SDRAM cannot do that
	.debug(1'b0),
	.clk(clk),
	.enableBus(bus_en),
	.reset(reset),
	.init(1'b0),
	.cs(cs),
	.rs(rs),
	.we(we),
	.db_in(d),
	.db_out(q),
	.lp_n(1'b1),
	.vsync(vsync),
	.hsync(hsync),
	.pixel_ce(),
	.active_h(active_h),
	.active_v(active_v),
	.rgbi(rgbi),
	.vram_rd(ram_rd),
	.vram_we(ram_we),
	.vram_addr(ram_addr),
	.vram_di(ram_di),
	.vram_do(ram_do)
);

// ---------------------------------------------------------------- B port
wire newreq = ram_rd | ram_we;
reg  pend = 1'b0, pwe = 1'b0;
reg  [15:0] paddr = 16'd0;    // latched at the request: the VDC's address mapping (R28)
reg   [7:0] pdi = 8'd0;       // can change before the slot comes
reg  grant = 1'b0;           // this slot's B access is the VDC's (ticks 2-3)
reg  res = 1'b0, res_ok = 1'b0, res_we = 1'b0;
reg  [7:0] n_req = 8'd0, n_late = 8'd0, n_drop = 8'd0;
reg  [3:0] age = 4'd0;       // clocks since the request (for the late counter)

always @(posedge clk) begin
	if (newreq) begin
		pend <= 1'b1;
		pwe  <= ram_we;
		paddr <= ram_addr;
		pdi  <= ram_di;
		age  <= 4'd0;
		if (ena) n_req <= n_req + 8'd1;
	end else if (pend && age != 4'hF)
		age <= age + 4'd1;

	if (tick[1:0] == 2'd1)
		grant <= ena && (pend || newreq) && (!kv_req || !kv_hires);
	else if (tick[1:0] == 2'd3) begin
		grant  <= 1'b0;
		res    <= grant;
		res_ok <= vram_ok;
		res_we <= pwe;
		if (grant && vram_ok && !newreq) pend <= 1'b0;
		// a write shows the written byte on the RAM output, like the block RAM
		// (read-during-write = new data); the VDC latches ram_do every column
		if (grant && vram_ok && pwe) ram_do <= pdi;
		if (grant && !vram_ok) n_drop <= n_drop + 8'd1;
	end

	if (tick[1:0] == 2'd1 && res) begin
		res <= 1'b0;
		if (res_ok && !res_we) ram_do <= vram_q;
		if (res_ok && age > 4'd12) n_late <= n_late + 8'd1;
	end

	if (!ena) pend <= 1'b0;
end

assign vram_req  = kv_req | grant;
assign vram_we   = grant ? pwe      : kv_we;
assign vram_addr = grant ? paddr    : kv_addr;
assign vram_din  = grant ? pdi      : kv_din;
assign vram_pair = grant ? 1'b0     : kv_pair;
assign vram_din2 = kv_din2;
assign vram_sel  = grant;
assign kv_ok     = vram_ok & ~grant;

assign dbg = {n_late, n_drop, n_req, 4'd0, pend, grant, active_h, active_v};

// ---------------------------------------------------------------- video
// RGBI: bit 3 R, 2 G, 1 B, 0 I (C128 colour numbers); colour 12 is brown.
wire [7:0] hi = rgbi[0] ? 8'hFF : 8'hAA;
wire [7:0] lo = rgbi[0] ? 8'h55 : 8'h00;
always @(posedge clk) begin
	r <= rgbi[3] ? hi : lo;
	g <= (rgbi == 4'b1100) ? 8'h55 : (rgbi[2] ? hi : lo);
	b <= rgbi[1] ? hi : lo;
	hblank <= ~active_h;
	vblank <= ~active_v;
end

endmodule
