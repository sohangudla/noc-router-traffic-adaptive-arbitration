//==========================================================================
//  arb_age.v  -  age + congestion weighted, ONE output port   (MODULE 6c)
//
//  THE HIGH-TRAFFIC POLICY, and the one the starvation override selects.
//
//  Among the ports requesting this output, the highest priority wins:
//
//      priority(i) = wait[i] + ARB_AGE_W_OCC * occupancy[i]
//
//  Round-robin order breaks ties.
//
//  WHY AGE DOMINATES
//    wait spans 0..255 and occupancy 0..8, so with a weight of 8 congestion
//    contributes at most 64 against age's 255. Age is therefore the primary
//    term and congestion breaks near-ties. That is what makes this the
//    policy that bounds worst-case latency: a port that has waited a long
//    time wins even if its buffer is nearly empty.
//
//    That last point is exactly why the classifier's starvation override
//    selects THIS mode. A starved port has a low score precisely because
//    nothing else about it looks urgent - low occupancy, low contention.
//    Only an age-dominated policy will serve it.
//
//  WHY NOT PURE OLDEST-FIRST
//    Setting ARB_AGE_W_OCC to 0 gives exactly oldest-first, which has good
//    worst-case latency but ignores buffer pressure entirely. The weight is
//    what keeps some backpressure awareness while age still leads. So pure
//    oldest-first is a special case of this module, not an alternative to
//    it - worth saying if asked why this scheme and not that one.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module arb_age_ref #(
    parameter N_PORTS = `N_PORTS,
    parameter CNT_W   = `CNT_W,
    parameter WAIT_W  = `WAIT_W,
    parameter PRI_W   = `ARB_PRI_W,
    parameter PTRW    = 3,

    //  WEIGHT ON OCCUPANCY, relative to age.
    //
    //  Was a `define. Promoted to a parameter so a sweep can vary it from
    //  outside without editing params.vh, which every module includes.
    //  The default is the `define, so nothing changes unless overridden.
    //
    //  MEASURED, 10 Oct: with this at 8 the occupancy term reaches
    //  8 x 8 = 64 while real wait counters only reach about 45 under
    //  60% load. So occupancy OUTVOTES age and this arbiter degenerates
    //  into a second occupancy arbiter - which raises throughput and
    //  worsens worst-case latency, exactly as observed (max latency 49
    //  against the round-robin baseline's 41).
    //
    //  0 gives pure oldest-first. Sweep it.
    parameter AGE_W_OCC = `ARB_AGE_W_OCC
)(
    input  wire                      clk,
    input  wire                      rst,
    input  wire [N_PORTS-1:0]        req,
    input  wire [N_PORTS*CNT_W-1:0]  occ_flat,     // from the traffic monitor
    input  wire [N_PORTS*WAIT_W-1:0] wait_flat,    // from the traffic monitor
    input  wire                      update_en,
    input  wire                      ptr_load,
    input  wire [PTRW-1:0]           ptr_in,
    output reg  [N_PORTS-1:0]        grant,
    output wire [PTRW-1:0]           ptr_dbg
);

    reg [PTRW-1:0] ptr;

    //  When ptr_load is high the pointer is being driven from outside, and
    //  the scan must use that value IMMEDIATELY - not the registered copy,
    //  which is a cycle behind. Waiting for the register halves the
    //  rotation rate: the arbiter decides on last cycle's pointer while
    //  the owner has already moved on.
    wire [PTRW-1:0] ptr_eff = ptr_load ? ptr_in : ptr;
    reg [PTRW-1:0] win;
    reg            found;
    reg [PRI_W-1:0] best;
    reg [PRI_W-1:0] pri;

    integer i;
    reg [PTRW:0]   idx;
    reg [PTRW-1:0] j;

    assign ptr_dbg = ptr;

    always @* begin
        grant = {N_PORTS{1'b0}};
        win   = {PTRW{1'b0}};
        best  = {PRI_W{1'b0}};
        pri   = {PRI_W{1'b0}};
        found = 1'b0;

        for (i = 0; i < N_PORTS; i = i + 1) begin
            idx = ptr_eff + i[PTRW:0];
            if (idx >= N_PORTS)
                idx = idx - N_PORTS;
            j = idx[PTRW-1:0];

            if (req[j]) begin
                pri = wait_flat[j*WAIT_W +: WAIT_W]
                    + AGE_W_OCC * occ_flat[j*CNT_W +: CNT_W];

                if (!found || (pri > best)) begin
                    best  = pri;
                    win   = j;
                    found = 1'b1;
                end
            end
        end

        if (found)
            grant[win] = 1'b1;
    end

    always @(posedge clk) begin
        if (rst)
            ptr <= {PTRW{1'b0}};
        else if (ptr_load)
            ptr <= ptr_in;
        else if (update_en && found)
            ptr <= (win == N_PORTS-1) ? {PTRW{1'b0}} : win + 1'b1;
    end

endmodule
