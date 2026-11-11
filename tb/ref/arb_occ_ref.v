//==========================================================================
//  arb_occ.v  -  occupancy-aware round-robin, ONE output port  (MODULE 6b)
//
//  THE MEDIUM-TRAFFIC POLICY.
//
//  Same structure as arb_rr, one thing changed: among the ports requesting
//  this output, the one with the FULLEST input buffer wins. Round-robin
//  order breaks ties.
//
//  WHY FULLEST-FIRST
//    A port whose FIFO is nearly full is the one about to assert
//    backpressure and stall the router upstream of it. Serving it first
//    stops congestion propagating. Round-robin is blind to this: it serves
//    a nearly-full buffer at exactly the same rate as a nearly-empty one.
//
//  HOW THE TIEBREAK WORKS
//    The scan starts at the round-robin pointer and uses a STRICT greater-
//    than, so among equally-full ports the first one reached from the
//    pointer wins. That is the round-robin order, unchanged.
//
//  IMPORTANT PROPERTY
//    When every requesting port has the same occupancy, this reduces
//    EXACTLY to arb_rr. That is why the adaptive scheme should match the
//    baseline under uniform traffic rather than beat it - and why claiming
//    a uniform-traffic improvement would be suspicious.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module arb_occ_ref #(
    parameter N_PORTS = `N_PORTS,
    parameter CNT_W   = `CNT_W,
    parameter PTRW    = 3
)(
    input  wire                      clk,
    input  wire                      rst,
    input  wire [N_PORTS-1:0]        req,         // who wants this output
    input  wire [N_PORTS*CNT_W-1:0]  occ_flat,    // from the traffic monitor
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
    reg [CNT_W-1:0] best;

    integer i;
    reg [PTRW:0]   idx;
    reg [PTRW-1:0] j;

    assign ptr_dbg = ptr;

    always @* begin
        grant = {N_PORTS{1'b0}};
        win   = {PTRW{1'b0}};
        best  = {CNT_W{1'b0}};
        found = 1'b0;

        for (i = 0; i < N_PORTS; i = i + 1) begin
            idx = ptr_eff + i[PTRW:0];
            if (idx >= N_PORTS)
                idx = idx - N_PORTS;
            j = idx[PTRW-1:0];

            if (req[j]) begin
                // strict > keeps the FIRST port reached from ptr on a tie,
                // which is exactly the round-robin order
                if (!found || (occ_flat[j*CNT_W +: CNT_W] > best)) begin
                    best  = occ_flat[j*CNT_W +: CNT_W];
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
