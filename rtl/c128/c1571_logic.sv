//-------------------------------------------------------------------------------
//
// 1571 (and 1541) drive logic for the Chameleon C128 core.
//
// Based on c157x_logic from C128_MiSTer:
//   Reworked and adapted to MiSTer by Sorgelig@MiSTer (07.09.2018)
//   Extended with 157x models by Erik Scheffers
//
// Chameleon changes:
//  - byte-level GCR interface (gcr_floppy) instead of the 64H156 head model;
//    the 2 MHz "byte ready stays low until VIA2 is accessed" behaviour is kept
//  - no WD1770: a stub returns busy once after a command, then idle (MFM only)
//  - no optional 8K RAM; ROM bytes come from SDRAM (rom_addr/rom_data), so the
//    ph2 enables must leave time for the fetch (see fpga64_sid_iec drvPh2)
//  - declarations before use (Quartus 13.1)
//
//-------------------------------------------------------------------------------

module c1571_logic
(
	input        clk,
	input        reset,
	input  [1:0] drv_mode,      // 00: 1541, 10: 1571
	input  [1:0] drv_num,       // device number - 8 (VIA1 PB5/PB6 jumpers)

	input  [1:0] ph2_r,         // [0] 1 MHz, [1] 2 MHz
	input  [1:0] ph2_f,

	output       act,           // activity LED

	// serial bus (line levels, 1 = released)
	input        iec_clk_in,
	input        iec_data_in,
	input        iec_atn_in,
	input        iec_fclk_in,
	output       iec_clk_out,
	output       iec_data_out,
	output       iec_fclk_out,

	output[14:0] rom_addr,
	input  [7:0] rom_data,

	// GCR byte interface (gcr_floppy, already synchronised to clk)
	input  [7:0] gcr_din,       // byte read from disk
	output [7:0] gcr_dout,      // byte to write
	input        gcr_sync_n,
	input        gcr_byte_n,    // byte ready pulse

	output       side,          // disk side
	input        wps_n,         // write-protect sense
	output       mode,          // GCR mode (0=write, 1=read)
	output [1:0] stp,           // stepper motor control
	output       mtr,           // drive motor on/off
	output [1:0] freq,          // motor frequency
	input        tr00_sense,    // track 0 sense
	output       mhz2,          // drive CPU at 2 MHz
	output [23:0] dbg           // cpu_a, mhz2, fser_dir, side, mode, mtr, byte_n, sync_n, irq_n
);

// ---- declarations
reg   [2:0] accl;
wire        halt, ena_f, ena_r;
wire [23:0] cpu_a;
wire  [7:0] cpu_do;
wire        cpu_rw;
wire  [7:0] cpu_di;
wire        cpu_irq_n;
wire  [3:0] ls42;
wire        ram_cs, via1_cs, via2_cs, wd_cs, cia_cs, rom_cs;
wire  [7:0] ram_do;
reg   [7:0] wd_do;
reg         wd_busy;
reg         byte_n;
reg         old_bn;
wire  [7:0] via1_do, via1_pa_o, via1_pa_oe, via1_pb_o, via1_pb_oe;
wire        via1_irq, via1_ca2_o, via1_ca2_oe, via1_cb1_o, via1_cb1_oe, via1_cb2_o, via1_cb2_oe;
wire  [7:0] via2_do, via2_pa_o, via2_pa_oe, via2_pb_o, via2_pb_oe;
wire        via2_irq, via2_ca2_o, via2_ca2_oe, via2_cb1_o, via2_cb1_oe, via2_cb2_o, via2_cb2_oe;
wire  [7:0] cia_do, cia_pa_o, cia_pa_oe, cia_pb_o, cia_pb_oe;
wire        cia_irq_n, cia_sp_out, cia_cnt_out;
wire        fser_dir, accl_ctl, soe;

// ---- clock control
always @(posedge clk)
begin
	if (~|drv_mode)
		accl <= 3'b000;
	else if (ph2_r[accl[1]])
		accl <= {accl[1:0],accl_ctl};
end

assign halt  = accl[0]^accl[2];
assign ena_f = ph2_f[accl[1]] & ~halt;
assign ena_r = ph2_r[accl[1]] & ~halt;
assign mhz2  = accl[1];
assign dbg   = {cpu_a[15:0], accl[1], fser_dir, side, mode, mtr, byte_n, gcr_sync_n, cpu_irq_n};

// ---- cpu signal decode (same decoder as on real HW)
assign rom_addr = cpu_a[14:0];

assign ls42    = {cpu_a[15], cpu_a[12:10]};
assign ram_cs  = |drv_mode ? cpu_a[15:12] == 0 || cpu_a[15:13] == 3            : ls42 == 0 || ls42 == 1;
assign via1_cs = |drv_mode ? cpu_a[15:12] == 1 && cpu_a[10] == 0               : ls42 == 6;
assign via2_cs = |drv_mode ? cpu_a[15:12] == 1 && cpu_a[10] == 1               : ls42 == 7;
assign wd_cs   = |drv_mode ? cpu_a[15:13] == 1                                 : 1'b0;
assign cia_cs  = |drv_mode ? cpu_a[15:13] == 2 && (~&drv_mode | cpu_a[4] == 0) : 1'b0;
assign rom_cs  = cpu_a[15];

assign cpu_di =
	!cpu_rw    ? cpu_do :
	 ram_cs    ? ram_do :
	 via1_cs   ? via1_do :
	 via2_cs   ? via2_do :
	 wd_cs     ? wd_do :
	 cia_cs    ? cia_do :
	 rom_cs    ? rom_data :
	 8'hFF;

assign cpu_irq_n = ~(via1_irq | via2_irq) & cia_irq_n;

T65 cpu
(
	.mode(2'b00),
	.bcd_en(1'b1),
	.res_n(~reset),
	.enable(ena_f),
	.clk(clk),
	.rdy(1'b1),
	.abort_n(1'b1),
	.irq_n(cpu_irq_n),
	.nmi_n(1'b1),
	.so_n(byte_n),
	.r_w_n(cpu_rw),
	.sync(),
	.ef(),
	.mf(),
	.xf(),
	.ml_n(),
	.vp_n(),
	.vda(),
	.vpa(),
	.A(cpu_a),
	.DI(cpu_di),
	.DO(cpu_do),
	.regs(),
	.debug(),
	.nmi_ack()
);

// ---- system 2k RAM at $0000-$07FF

iecdrv_mem #(8,11) ram
(
	.clock_a(clk),
	.address_a(cpu_a[10:0]),
	.data_a(cpu_do),
	.wren_a(ena_r & ~cpu_rw & ram_cs),
	.q_a(),

	.clock_b(clk),
	.address_b(cpu_a[10:0]),
	.data_b(8'b0),
	.wren_b(1'b0),
	.q_b(ram_do)
);

// ---- WD1770 stub ($2000-$3FFF, MFM only): status reads busy once after a command

always @(posedge clk) begin
	if (reset) wd_busy <= 1'b0;
	else if (ena_f & wd_cs) begin
		if (~cpu_rw && cpu_a[1:0] == 2'd0) wd_busy <= 1'b1;
		else if (cpu_rw && cpu_a[1:0] == 2'd0) wd_busy <= 1'b0;
	end
	wd_do <= (cpu_a[1:0] == 2'd0) ? {7'd0, wd_busy} : 8'h00;
end

// ---- GCR byte ready, as the 64H156: at 1 MHz a pulse per byte, at 2 MHz it
// stays low until the CPU accesses VIA2 (TED)

assign soe = via2_ca2_o | ~via2_ca2_oe;

always @(posedge clk) begin
	old_bn <= gcr_byte_n;
	if (reset)
		byte_n <= 1'b1;
	else if (old_bn & ~gcr_byte_n & soe)
		byte_n <= 1'b0;
	else if (~soe | (accl[1] ? (via2_cs & ena_f) : gcr_byte_n))
		byte_n <= 1'b1;
end

// ---- VIA1 1571-U9 (6522)

assign     fser_dir     = (via1_pa_o[1] | ~via1_pa_oe[1]) & |drv_mode;
assign     side         = (via1_pa_o[2] | ~via1_pa_oe[2]) &  drv_mode[1];
assign     accl_ctl     = (via1_pa_o[5] | ~via1_pa_oe[5]) & |drv_mode;

assign     iec_data_out = ~(via1_pb_o[1] | ~via1_pb_oe[1]) & ~((via1_pb_o[4] | ~via1_pb_oe[4]) ^ ~iec_atn_in) & (~fser_dir | cia_sp_out);
assign     iec_clk_out  = ~(via1_pb_o[3] | ~via1_pb_oe[3]);

iecdrv_via6522 via1
(
	.clock(clk),
	.rising(ena_r),
	.falling(ena_f),
	.reset(reset),

	.addr(cpu_a[3:0]),
	.wen(~cpu_rw & via1_cs),
	.ren(cpu_rw & via1_cs),
	.data_in(cpu_do),
	.data_out(via1_do),
	.phi2_ref(),

	.port_a_o(via1_pa_o),
	.port_a_t(via1_pa_oe),
	.port_a_i({byte_n | ~|drv_mode, 6'h3F, ~tr00_sense} & (via1_pa_o | ~via1_pa_oe)),

	.port_b_o(via1_pb_o),
	.port_b_t(via1_pb_oe),
	.port_b_i({~iec_atn_in, drv_num, 2'b11, ~iec_clk_in, 1'b1, ~iec_data_in} & (via1_pb_o | ~via1_pb_oe)),

	.ca1_i(~iec_atn_in),

	.ca2_o(via1_ca2_o),
	.ca2_t(via1_ca2_oe),
	.ca2_i(wps_n & (via1_ca2_o | ~via1_ca2_oe)),

	.cb1_o(via1_cb1_o),
	.cb1_t(via1_cb1_oe),
	.cb1_i(via1_cb1_o | ~via1_cb1_oe),

	.cb2_o(via1_cb2_o),
	.cb2_t(via1_cb2_oe),
	.cb2_i(via1_cb2_o | ~via1_cb2_oe),

	.irq(via1_irq)
);

// ---- VIA2 1571-U4 (6522)

assign     gcr_dout = via2_pa_o  | ~via2_pa_oe;

// Chameleon stepping logic (from c1541_logic) expects stp(1)=PB0, stp(0)=PB1
assign     stp    = {via2_pb_o[0] | ~via2_pb_oe[0], via2_pb_o[1] | ~via2_pb_oe[1]};
assign     mtr    = via2_pb_o[2]   | ~via2_pb_oe[2];
assign     act    = via2_pb_o[3]   | ~via2_pb_oe[3];
assign     freq   = via2_pb_o[6:5] | ~via2_pb_oe[6:5];
assign     mode   = via2_cb2_o     | ~via2_cb2_oe;

iecdrv_via6522 via2
(
	.clock(clk),
	.rising(ena_r),
	.falling(ena_f),
	.reset(reset),

	.addr(cpu_a[3:0]),
	.wen(~cpu_rw & via2_cs),
	.ren(cpu_rw & via2_cs),
	.data_in(cpu_do),
	.data_out(via2_do),
	.phi2_ref(),

	.port_a_o(via2_pa_o),
	.port_a_t(via2_pa_oe),
	.port_a_i(gcr_din & gcr_dout),

	.port_b_o(via2_pb_o),
	.port_b_t(via2_pb_oe),
	.port_b_i({gcr_sync_n | ~mode, 2'b11, wps_n, 4'b1111} & (via2_pb_o | ~via2_pb_oe)),

	.ca1_i(byte_n),

	.ca2_o(via2_ca2_o),
	.ca2_t(via2_ca2_oe),
	.ca2_i(via2_ca2_o | ~via2_ca2_oe),

	.cb1_o(via2_cb1_o),
	.cb1_t(via2_cb1_oe),
	.cb1_i(via2_cb1_o | ~via2_cb1_oe),

	.cb2_o(via2_cb2_o),
	.cb2_t(via2_cb2_oe),
	.cb2_i(via2_cb2_o | ~via2_cb2_oe),

	.irq(via2_irq)
);

// ---- CIA 1571-U20 (6526): fast serial

assign     iec_fclk_out = ~fser_dir | cia_cnt_out;

mos6526_8520 cia
(
	.res_n(~reset & |drv_mode),
	.clk(clk),
	.mode(2'b00),
	.phi2_p(ena_f),
	.phi2_n(ena_r),
	.cs_n(~cia_cs),
	.rw(cpu_rw),

	.rs(cpu_a[3:0]),
	.db_in(cpu_do),
	.db_out(cia_do),

	.pa_out(cia_pa_o),
	.pa_oe(cia_pa_oe),
	.pa_in(cia_pa_o | ~cia_pa_oe),

	.pb_out(cia_pb_o),
	.pb_oe(cia_pb_oe),
	.pb_in(cia_pb_o | ~cia_pb_oe),

	.pc_n(),

	.flag_n(1'b1),

	.tod(1'b1),

	.sp_in(fser_dir | iec_data_in),
	.sp_out(cia_sp_out),

	.cnt_in(fser_dir | iec_fclk_in),
	.cnt_out(cia_cnt_out),

	.irq_n(cia_irq_n)
);

endmodule
