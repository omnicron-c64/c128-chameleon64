// Kawari 1.20 6502 co-processor for the Chameleon cartridge core, where the
// 64K video RAM is in SDRAM (registers.v, VRAM_SDRAM).
//
// The Arlet 6502 core (cpu6502.v, from vicii-kawari 1.20) expects the data for
// the address it presented on the bus cycle before, as from a synchronous RAM.
// It runs with RDY: a bus cycle ends on a clock with rdy high, where the core
// takes DI and moves on; that address (with WE and DO) is latched here and the
// access for it is made while rdy is low (AB stays stable meanwhile).
//
// Video RAM is reached through a 4K direct-mapped cache (block RAM) of 8-byte
// lines over the whole 64K:
// - a read hit takes no extra time, so a bus cycle is CPU_SPEED's 2, 3, 5 or 9
//   clocks, as upstream from block RAM;
// - a read miss fills the line from the video RAM port of registers.v
//   (several reads in flight, the wanted byte first); the core goes on as soon
//   as its byte is in;
// - writes go into a one-entry buffer and on to the port's write queue
//   (write-through: a cached copy is updated, a miss is not allocated); the
//   core waits only when the buffer is still full or a line is being filled;
// - every other video RAM write (6510 ports, copy/fill/DMA/blitter) is checked
//   against a second copy of the tags and invalidates the line it hits;
// - reads whose data the core does not use (DUMMY) take no extra time;
// - $FFFC/$FFFD read CPU_START (the reset vector shadow, as upstream).
// HOLD stops the core between bus cycles. While a copy/fill/DMA/blit runs
// (stall) the port is not used; cache hits go on.
`timescale 1ns / 1ps

module coproc_sdram (
    input  wire        clk,
    input  wire        rst,
    input  wire [15:0] start,       // reset vector
    input  wire        reset,       // 1 = held in reset
    input  wire        hold,        // 1 = pause
    input  wire        irq,
    input  wire        nmi,
    input  wire [1:0]  speed,
    input  wire        stall,       // copy/fill/DMA/blit running

    // video RAM port (registers.v)
    output wire        rreq,        // read raddr (offer it when possible)
    output wire [15:0] raddr,
    input  wire        racc,        // one clock: raddr was offered (next one please)
    input  wire        rdone,       // one clock: rdata is the byte at {line, rlo}
    input  wire [2:0]  rlo,
    input  wire [7:0]  rdata,
    input  wire [1:0]  rvoid,       // reads that came back without data (count)
    output wire        wreq,        // write wdata to waddr (level, until wdone)
    output reg  [15:0] waddr = 16'd0,
    output reg  [7:0]  wdata = 8'd0,
    input  wire        wdone,       // one clock: the write was queued

    // other video RAM writes (6510, engines): invalidate cached copies
    input  wire        ext_we,
    input  wire [15:0] ext_addr,

    // state read-back
    output wire [7:0]  a,
    output wire [7:0]  x,
    output wire [7:0]  y,
    output wire [7:0]  sp,
    output wire [7:0]  p,
    output wire [15:0] pc,
    output wire        stalled
);

wire        core_reset = rst | reset;
wire [15:0] ab;
wire [7:0]  dout;
wire        we;
wire        dummy;                  // the core will not use this read's data
reg  [7:0]  di_r = 8'd0;
reg         rdy = 1'b0;

cpu6502 core (
    .clk(clk), .reset(core_reset),
    .AB(ab), .DI(di_r), .DO(dout), .WE(we),
    .IRQ(irq), .NMI(nmi), .RDY(rdy), .DUMMY(dummy),
    .A_out(a), .X_out(x), .Y_out(y), .S_out(sp), .P_out(p), .PC_out(pc)
);

// ---------------------------------------------------------------- bus cycle
reg        busy = 1'b0;     // a bus cycle is under way for addr
reg        have = 1'b0;     // ... and its access is done
reg [15:0] addr = 16'd0;
reg        we_r = 1'b0;
reg        dum_r = 1'b0;
reg  [7:0] dout_r = 8'd0;
reg        first = 1'b1;    // after reset: latch the first address
reg  [3:0] cnt = 4'd0;      // clocks since the bus cycle's address was latched
reg        wfull = 1'b0;    // write buffer (waddr/wdata) holds a write
wire       adv = rdy || first;                       // latch ab this clock

// ---------------------------------------------------------------- cache
// data: 4K, index addr[11:0]; tags: 512 lines {valid, addr[15:12]}, in two
// copies with the same writes: one looked up by the core, one by ext_*
reg  [7:0]  cdata [0:4095];
reg  [4:0]  ctag  [0:511];
reg  [4:0]  stag  [0:511];
wire [11:0] c_rd = adv ? ab[11:0] : addr[11:0];     // the bus cycle's address
reg  [7:0]  c_q;
reg  [4:0]  t_q;
reg  [4:0]  s_q;
reg         d_we = 1'b0;                             // data write (comb.)
reg  [11:0] d_wa;
reg  [7:0]  d_wd;
reg         t_we;                                    // tag write (comb.)
reg  [8:0]  t_wa;
reg  [4:0]  t_wd;
always @(posedge clk) begin
    if (d_we) cdata[d_wa] <= d_wd;
    c_q <= cdata[c_rd];
end
always @(posedge clk) begin
    if (t_we) ctag[t_wa] <= t_wd;
    t_q <= ctag[c_rd[11:3]];
end
always @(posedge clk) begin
    if (t_we) stag[t_wa] <= t_wd;
    s_q <= stag[ext_addr[11:3]];
end

// line fill
reg        f_act = 1'b0;    // a fill is under way for f_line
reg        f_new = 1'b0;    // ... its tag (invalid) is not written yet
reg [12:0] f_line = 13'd0;  // addr[15:3]
reg  [2:0] f_first = 3'd0;
reg  [3:0] f_iss = 4'd0;    // reads offered
reg  [2:0] f_out = 3'd0;    // reads offered, result not back yet
reg  [7:0] f_got = 8'd0;    // bytes written into the line
reg  [7:0] f_gotd = 8'd0;   // ... one clock later (readable)
reg        f_bad = 1'b0;    // a read came back void, or the line was written
reg  [7:0] f_stl = 8'd0;    // bytes written elsewhere since the fill started
reg  [1:0] settle = 2'd0;   // clocks after a fill ends (tag reads settle)

// writes from elsewhere: look up the second tag copy, invalidate on a hit
reg        s_v = 1'b0;
reg [15:0] s_a = 16'd0;
wire       inval = s_v && s_q[4] && s_q[3:0] == s_a[15:12];
wire       ext_fline = ext_we && ext_addr[15:3] == f_line;

wire       port = !stall && !hold;
wire       f_end = f_act && !f_new && f_iss == 4'd8 && f_out == 3'd0;
assign rreq  = f_act && !f_new && f_iss != 4'd8 && !wfull && !stall;
assign raddr = {f_line, f_first + f_iss[2:0]};
assign wreq  = wfull && !stall;
assign stalled = stall;

wire [3:0] min_clk = (speed == 2'd0) ? 4'd0 : (speed == 2'd1) ? 4'd1 :
                     (speed == 2'd2) ? 4'd3 : 4'd7;  // bus cycle of 2/3/5/9 clocks
wire       vec   = (addr[15:1] == 15'h7FFE);        // reset vector shadow
wire       wfree = !wfull || wdone;                 // buffer free for a write
wire       in_fl = f_act && addr[15:3] == f_line;   // addr is in the line being filled
wire       t_hit = t_q[4] && t_q[3:0] == addr[15:12] && !in_fl;
wire       hit   = t_hit || (in_fl && !f_new && f_gotd[addr[2:0]] && !f_stl[addr[2:0]]);
// a read miss starts a fill (not while one runs, nor just after: tags settle)
wire       go_fill = busy && !have && !we_r && !dum_r && !vec && !hit &&
                     !f_act && settle == 2'd0 && port;
// a write is taken when the buffer is free and no fill runs, nor just ended: the
// tag read in the clock the fill validates its line is stale, and a write taken
// then would miss the line and leave the old byte in it
wire       go_wr = busy && !have && we_r && wfree && !f_act && settle == 2'd0;

// tag and data write ports
always @* begin
    t_we = 1'b0; t_wa = 9'd0; t_wd = 5'd0;
    if (inval) begin
        t_we = 1'b1; t_wa = s_a[11:3]; t_wd = 5'd0;
    end else if (f_act && f_new) begin
        t_we = 1'b1; t_wa = f_line[8:0]; t_wd = {1'b0, f_line[12:9]};
    end else if (f_end && !f_bad && !ext_fline) begin
        t_we = 1'b1; t_wa = f_line[8:0]; t_wd = {1'b1, f_line[12:9]};
    end
    d_we = 1'b0; d_wa = 12'd0; d_wd = 8'd0;
    if (rdone && f_act) begin
        d_we = 1'b1; d_wa = {f_line[8:0], rlo}; d_wd = rdata;
    end else if (go_wr && t_hit) begin
        d_we = 1'b1; d_wa = addr[11:0]; d_wd = dout_r;     // write-through
    end
end

// fill engine and invalidation (not reset with the core: results may be due)
always @(posedge clk) begin
    s_v <= ext_we;
    s_a <= ext_addr;
    f_gotd <= f_got;
    if (settle != 2'd0) settle <= settle - 2'd1;
    if (f_act) begin
        if (f_new && !inval) f_new <= 1'b0;
        f_iss <= f_iss + {3'd0, racc};
        f_out <= f_out + {2'd0, racc} - {2'd0, rdone} - {1'b0, rvoid};
        if (rdone) f_got[rlo] <= 1'b1;
        if (rvoid != 2'd0 || ext_fline) f_bad <= 1'b1;
        if (ext_fline) f_stl[ext_addr[2:0]] <= 1'b1;
        if (f_end) begin f_act <= 1'b0; settle <= 2'd2; end
    end else if (go_fill) begin
        f_act <= 1'b1; f_new <= 1'b1;
        f_line <= addr[15:3]; f_first <= addr[2:0];
        f_iss <= 4'd0; f_out <= 3'd0; f_got <= 8'd0; f_gotd <= 8'd0; f_bad <= 1'b0; f_stl <= 8'd0;
    end
end

// bus cycles
always @(posedge clk) begin
    if (wdone) wfull <= 1'b0;
    if (core_reset) begin
        busy <= 1'b0; have <= 1'b0; rdy <= 1'b0; first <= 1'b1; cnt <= 4'd0;
        we_r <= 1'b0; dum_r <= 1'b0;
    end else if (adv) begin
        addr   <= ab;
        we_r   <= we;
        dum_r  <= dummy && !we;
        dout_r <= dout;
        busy   <= 1'b1;
        have   <= 1'b0;
        first  <= 1'b0;
        cnt    <= 4'd0;
        rdy    <= 1'b0;
    end else if (busy) begin
        if (cnt != 4'hf) cnt <= cnt + 4'd1;
        if (!have) begin
            if (we_r) begin
                if (go_wr) begin
                    waddr <= addr; wdata <= dout_r; wfull <= 1'b1; have <= 1'b1;
                end
            end else if (dum_r) begin
                have <= 1'b1;
            end else if (vec) begin
                di_r <= addr[0] ? start[15:8] : start[7:0]; have <= 1'b1;
            end else if (hit) begin
                di_r <= c_q; have <= 1'b1;
            end
        end
        if ((have || go_wr || (!we_r && (dum_r || vec || hit))) && cnt >= min_clk && !hold)
            rdy <= 1'b1;
    end
end

endmodule
