//
// sdram.v
//
// sdram controller implementation for the MiST board
// http://code.google.com/p/mist-board/
// 
// Copyright (c) 2013 Till Harbaum <till@harbaum.org> 
// 
// This source file is free software: you can redistribute it and/or modify 
// it under the terms of the GNU General Public License as published 
// by the Free Software Foundation, either version 3 of the License, or 
// (at your option) any later version. 
// 
// This source file is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of 
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the 
// GNU General Public License for more details.
// 
// You should have received a copy of the GNU General Public License 
// along with this program.  If not, see <http://www.gnu.org/licenses/>. 
//

module sdram (

	// interface to the MT48LC16M16 chip
	output reg [12:0] sd_addr,    // 13 bit multiplexed address bus
	inout     [15:0] sd_data,
	output reg [ 1:0] sd_ba,      // two banks
	output            sd_cs,      // a single chip select
	output            sd_we,      // write enable
	output            sd_ras,     // row address select
	output            sd_cas,     // columns address select
	output reg        sd_dqml,
	output reg        sd_dqmh,

	// cpu/chipset interface
	input             init,     // init signal after FPGA config to initialize RAM
	input             clk,      // sdram is accessed at up to 128MHz

	input   [1:0]     bs,         // byte selects
	input  [23:0]     addr,       // 24 bit byte address
	input  [15:0]     din,
	output reg [15:0] dout,

	input             refresh,    // refresh cycle
	input             ce,         // cpu/chipset access
	input             we,         // cpu/chipset requests write

	// Chameleon c64cart: second access per slot ("B access") for the Kawari
	// video RAM. A slot is 8 clocks; every access above starts on its first
	// clock (ACTIVE on clock 0, READ/WRITE on clock 2, read data on clock 5).
	// A B access uses clocks 4-9 in bank 3: ACTIVE on 4, READ/WRITE with auto
	// precharge on 6, read data captured on clock 1 of the next slot. It is
	// dropped (b_ok = 0) when the slot's own access is a refresh, is in bank 3
	// or did not start on clock 0. A paired write (b_pair) issues its first WRITE on
	// clock 6 without auto precharge and a second one (next column, b_din2) with it
	// on clock 7, a command and data bus clock no other access uses; the bank is
	// then precharged one clock later than for a single write (still before the
	// next slot's B access, clock 12).
	input             slot0,      // high during the first clk32 tick of every slot
	input             b_req,      // B access wanted in this slot (held all slot)
	input             b_we,
	input      [15:0] b_addr,     // video RAM byte address (low byte lane)
	input       [7:0] b_din,
	input             b_pair,     // write: also b_din2 to b_addr+1 (same row)
	input       [7:0] b_din2,
	output reg  [7:0] b_dout,     // read data, valid from clock 1 of the next slot
	output reg        b_ok,       // the B access of this slot was carried out
	output reg  [7:0] b_misalign, // count of accesses that started off clock 0
	input             b_sel       // VDC test build: 1 = the VDC's 64K (word address 0x610000)
);

reg [15:0] sd_data_o = 16'hzzzz;
assign sd_data = sd_data_o;

localparam [7:0] VRAM_BASE = 8'h60;  // word address 0x600000: bank 3
wire [23:0] b_full = { VRAM_BASE[7:1], b_sel, b_addr };

// no burst configured
localparam RASCAS_DELAY   = 3'd2;   // tRCD>=20ns -> 2 cycles@64MHz
localparam BURST_LENGTH   = 3'b000; // 000=none, 001=2, 010=4, 011=8
localparam ACCESS_TYPE    = 1'b0;   // 0=sequential, 1=interleaved
localparam CAS_LATENCY    = 3'd2;   // 2/3 allowed
localparam OP_MODE        = 2'b00;  // only 00 (standard operation) allowed
localparam NO_WRITE_BURST = 1'b1;   // 0= write burst enabled, 1=only single access write

localparam MODE = { 3'b000, NO_WRITE_BURST, OP_MODE, CAS_LATENCY, ACCESS_TYPE, BURST_LENGTH}; 

// ---------------------------------------------------------------------
// ------------------------ cycle state machine ------------------------
// ---------------------------------------------------------------------

localparam STATE_IDLE      = 3'd0;   // first state in cycle
localparam STATE_CMD_START = 3'd0;   // state in which a new command can be started
localparam STATE_CMD_CONT  = STATE_CMD_START  + RASCAS_DELAY; // 2 command can be continued
localparam STATE_CMD_DATA  = STATE_CMD_CONT + CAS_LATENCY + 1'd1;
localparam STATE_LAST      = 3'd7;   // last state in cycle

reg [2:0] q /* synthesis noprune */;
reg last_ce, last_refresh;
always @(posedge clk) begin
	last_ce <= ce;
	last_refresh <= refresh;

	// start a new cycle in rising edge of ce or refresh
	if((ce && !last_ce) || (refresh && !last_refresh))
		q <= 3'd1;

	if(q != 0)
		q <= q + 3'd1;

end

// slot phase: p is 0 on the clock a slot's own access starts (as q)
reg [2:0] p = 3'd0;
reg last_slot0 = 1'b0;
reg lg_bank3 = 1'b0, lg_refresh = 1'b0, lg_misaligned = 1'b0;
reg b_go = 1'b0, b_wr = 1'b0, b_rd_pend = 1'b0, b_pr = 1'b0;
initial begin
	b_misalign = 8'd0;
	b_ok = 1'b0;
	b_dout = 8'd0;
end
always @(posedge clk) begin
	last_slot0 <= slot0;
	if(slot0 && !last_slot0)
		p <= 3'd1;
	else
		p <= p + 3'd1;
	// what the slot's own access is
	if(q == 0 && ((ce && !last_ce) || (refresh && !last_refresh))) begin
		lg_bank3 <= (addr[22:21] == 2'b11) && !(refresh && !last_refresh);
		lg_refresh <= refresh && !last_refresh;
		lg_misaligned <= (p != 3'd0);
		if(p != 3'd0 && b_misalign != 8'hff)
			b_misalign <= b_misalign + 8'd1;
	end else if(p == 3'd0) begin
		lg_bank3 <= 1'b0;
		lg_refresh <= 1'b0;
		lg_misaligned <= 1'b0;
	end
end

// ---------------------------------------------------------------------
// --------------------------- startup/reset ---------------------------
// ---------------------------------------------------------------------

// wait 1ms (32 clkref cycles) after FPGA config is done before going
// into normal operation. Initialize the ram in the last 16 reset cycles (cycles 15-0)
reg [4:0] reset;
always @(posedge clk) begin
	if(init)	reset <= 5'h1f;
	else if((q == STATE_LAST) && (reset != 0))
		reset <= reset - 5'd1;
end

// ---------------------------------------------------------------------
// ------------------ generate ram control signals ---------------------
// ---------------------------------------------------------------------

// all possible commands
localparam CMD_INHIBIT         = 4'b1111;
localparam CMD_NOP             = 4'b0111;
localparam CMD_ACTIVE          = 4'b0011;
localparam CMD_READ            = 4'b0101;
localparam CMD_WRITE           = 4'b0100;
localparam CMD_BURST_TERMINATE = 4'b0110;
localparam CMD_PRECHARGE       = 4'b0010;
localparam CMD_AUTO_REFRESH    = 4'b0001;
localparam CMD_LOAD_MODE       = 4'b0000;

reg [3:0] sd_cmd;   // current command sent to sd ram

// drive control signals according to current command
assign sd_cs  = sd_cmd[3];
assign sd_ras = sd_cmd[2];
assign sd_cas = sd_cmd[1];
assign sd_we  = sd_cmd[0];
wire [12:0] reset_addr = (reset == 13)?13'b0010000000000:MODE;
wire [12:0] run_addr = (q == STATE_CMD_START)?addr[20:8]:{ 4'b0010, addr[23], addr[7:0]};

always @(posedge clk) begin
	sd_cmd  <= CMD_INHIBIT;
	sd_addr <= (reset != 0)?reset_addr:run_addr;
	sd_ba   <= addr[22:21];
	sd_data_o <= 16'bZZZZZZZZZZZZZZZZ;
	sd_dqml <= 1;
	sd_dqmh <= 1;

	if(reset != 0) begin
		if(q == STATE_IDLE) begin
			if(reset == 13)  sd_cmd <= CMD_PRECHARGE;
			if(reset ==  2)  sd_cmd <= CMD_LOAD_MODE;
		end
	end else begin
		if(q == STATE_IDLE) begin
			if(ce && !last_ce)           sd_cmd <= CMD_ACTIVE;
			if(refresh && !last_refresh) sd_cmd <= CMD_AUTO_REFRESH;
		end else if((q == STATE_CMD_CONT)&&(!refresh)) begin
			if(we) begin
				sd_cmd <= CMD_WRITE;
				sd_data_o <= din;
				sd_dqml <= ~bs[0];
				sd_dqmh <= ~bs[1];
			end else if(ce) begin
				sd_cmd <= CMD_READ;
				sd_dqml <= 0;
				sd_dqmh <= 0;
			end
		end else if((q == STATE_CMD_DATA) && ce && !we && !refresh) begin
			dout <= sd_data;
		end

		// B access (q is 4 or 6 here when the slot's own access runs, so it
		// issues no command on these clocks)
		if(p == 3'd4) begin
			b_go <= 1'b0;
			b_ok <= 1'b0;
			if(b_req && !lg_bank3 && !lg_refresh && !lg_misaligned &&
			   (q == 3'd4 || (q == 3'd0 && !(ce && !last_ce) && !(refresh && !last_refresh)))) begin
				sd_cmd <= CMD_ACTIVE;
				sd_addr <= b_full[20:8];
				sd_ba <= b_full[22:21];
				b_go <= 1'b1;
				b_ok <= 1'b1;
				b_wr <= b_we;
				b_pr <= b_we && b_pair && b_addr[7:0] != 8'hff;
			end
		end else if(p == 3'd6 && b_go) begin
			sd_addr <= { 2'b00, !b_pr, 1'b0, b_full[23], b_full[7:0] };
			sd_ba <= b_full[22:21];
			if(b_wr) begin
				sd_cmd <= CMD_WRITE;
				sd_data_o <= { 8'h00, b_din };
				sd_dqml <= 1'b0;
				sd_dqmh <= 1'b1;
			end else begin
				sd_cmd <= CMD_READ;
				sd_dqml <= 1'b0;
				sd_dqmh <= 1'b0;
			end
		end else if(p == 3'd7 && b_go && b_pr) begin
			sd_cmd <= CMD_WRITE;
			sd_addr <= { 4'b0010, b_full[23], b_full[7:0] + 8'd1 };
			sd_ba <= b_full[22:21];
			sd_data_o <= { 8'h00, b_din2 };
			sd_dqml <= 1'b0;
			sd_dqmh <= 1'b1;
		end
	end
	// read data of the B access of the previous slot
	if(p == 3'd1 && b_rd_pend)
		b_dout <= sd_data[7:0];
end

always @(posedge clk)
	if(p == 3'd6)
		b_rd_pend <= b_go && !b_wr && (reset == 0);

endmodule
