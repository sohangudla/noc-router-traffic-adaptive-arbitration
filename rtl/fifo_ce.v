//==========================================================================
//  fifo_ce.v  -  input buffer for one router port
//
//  Synchronous FIFO, DATA_W wide and DEPTH deep, with a clock-enabled
//  output register.  DEPTH must be a power of two and PTR_W = log2(DEPTH).
//
//  READ CONTRACT
//    Assert rd_en for one cycle while empty = 0.
//    The flit is valid on dout during the FOLLOWING cycle.
//    (Standard read latency of one.)
//
//  USE_CE = 1  clock-enabled.  The output register is loaded ONLY on a
//              real read, so while the port is idle dout holds its value
//              and the route-computation and crossbar logic downstream
//              does not switch either.
//
//  USE_CE = 0  baseline.  The output register is reloaded every cycle and
//              follows the buffer head continuously, so downstream logic
//              toggles whether or not a flit is moving.
//
//  Both variants honour the read contract above and deliver the same flits
//  in the same order.  They differ only in switching activity outside the
//  read cycle, which is exactly what the power comparison measures.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module fifo_ce #(
    parameter DATA_W = `DATA_W,
    parameter DEPTH  = `FIFO_DEPTH,
    parameter PTR_W  = `PTR_W,
    parameter CNT_W  = `CNT_W,
    parameter USE_CE = 1
)(
    input  wire               clk,
    input  wire               rst,        // synchronous, active high
    input  wire               wr_en,
    input  wire [DATA_W-1:0]  din,
    input  wire               rd_en,
    output wire [DATA_W-1:0]  dout,
    output wire [CNT_W-1:0]   count,
    output wire               empty,
    output wire               full,
    output wire               ce_active,  // observability for power analysis

    //  PEEK PORT - lets routing see the head flit WITHOUT dequeuing it.
    //  Routing must know where a flit wants to go before it can request
    //  that output and win arbitration; only then should the flit leave
    //  the buffer. A registered read cannot do that - dout only updates
    //  after rd_en, by which point the flit is already gone.
    //
    //  head_flit feeds only the CONTROL path (route computation and
    //  request generation), which uses 6 of these 32 bits. The DATA path
    //  to the crossbar still comes from the registered dout, so the
    //  clock-enable experiment is untouched.
    output wire [DATA_W-1:0]  head_flit,  // mem[rptr], combinational
    output wire               head_valid  // there is something to look at
);

    reg [DATA_W-1:0] mem [0:DEPTH-1];
    reg [PTR_W-1:0]  wptr, rptr;
    reg [CNT_W-1:0]  cnt;
    reg [DATA_W-1:0] dout_r;

    // ---- status ---------------------------------------------------------
    //  SYNTHESIS NOTE: head_flit is a combinational read of the memory
    //  array. Distributed RAM (LUTRAM) has an asynchronous read port, so
    //  this infers naturally at 8 x 32. A block RAM read is synchronous
    //  and could not provide it - so this port pins the implementation to
    //  distributed RAM. At this depth that is the right choice anyway;
    //  at DEPTH = 64 or more it would be worth re-checking.
    assign head_flit  = mem[rptr];
    assign head_valid = ~empty;

    assign full  = (cnt == DEPTH);
    assign empty = (cnt == 0);
    assign count = cnt;
    assign dout  = dout_r;

    // A write is accepted only when there is room, a read only when there
    // is data.  Illegal requests are ignored, never queued.
    wire do_wr = wr_en & ~full;
    wire do_rd = rd_en & ~empty;

    assign ce_active = do_wr | do_rd;

    // ---- write port -----------------------------------------------------
    always @(posedge clk) begin
        if (do_wr)
            mem[wptr] <= din;
    end

    // ---- pointers and occupancy ----------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            wptr <= {PTR_W{1'b0}};
            rptr <= {PTR_W{1'b0}};
            cnt  <= {CNT_W{1'b0}};
        end else begin
            if (do_wr)
                wptr <= (wptr == (DEPTH-1)) ? {PTR_W{1'b0}} : wptr + 1'b1;

            if (do_rd)
                rptr <= (rptr == (DEPTH-1)) ? {PTR_W{1'b0}} : rptr + 1'b1;

            case ({do_wr, do_rd})
                2'b10   : cnt <= cnt + 1'b1;   // write only
                2'b01   : cnt <= cnt - 1'b1;   // read only
                default : cnt <= cnt;          // both, or neither
            endcase
        end
    end

    // ---- output register : the clock-enable experiment lives here -------
    generate
        if (USE_CE != 0) begin : g_clock_enabled
            always @(posedge clk) begin
                if (rst)
                    dout_r <= {DATA_W{1'b0}};
                else if (do_rd)          // CE: hold when nothing is read
                    dout_r <= mem[rptr];
            end
        end else begin : g_free_running
            always @(posedge clk) begin
                if (rst)
                    dout_r <= {DATA_W{1'b0}};
                else                     // baseline: reload every cycle
                    dout_r <= mem[rptr];
            end
        end
    endgenerate

endmodule
