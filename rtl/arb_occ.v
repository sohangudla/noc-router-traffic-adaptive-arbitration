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

module arb_occ #(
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
    output wire [N_PORTS-1:0]        grant,
    output wire [PTRW-1:0]           ptr_dbg
);

    reg [PTRW-1:0] ptr;

    //  When ptr_load is high the pointer is being driven from outside, and
    //  the scan must use that value IMMEDIATELY - not the registered copy,
    //  which is a cycle behind. Waiting for the register halves the
    //  rotation rate: the arbiter decides on last cycle's pointer while
    //  the owner has already moved on.
    wire [PTRW-1:0] ptr_eff = ptr_load ? ptr_in : ptr;

    //------------------------------------------------------------------
    //  PAIRWISE-PRIORITY FORM  (Phase 2, fix B4 - timing)
    //
    //  The winner is the requester that beats every other requester:
    //
    //      grant[i] = req[i] & AND over k != i of ( ~req[k] | beats[i][k] )
    //
    //  beats[i][k] depends only on REGISTERED state (the pointer, and the
    //  FIFO occupancy), never
    //  on the requests, so it is computed in parallel with buffer read and
    //  route computation instead of after them. Once the requests arrive,
    //  only the two-level AND above remains. The previous serial scan
    //  (search from the pointer, keep a running best) chained five
    //  occupancy
    //  comparisons behind the requests and set the router's critical path.
    //
    //  The decision is unchanged: the fullest buffer wins, ties broken by
    //  rotation order from the pointer. tb_arb_equiv checks this
    //  cycle-for-cycle against the original serial arbiter.
    //------------------------------------------------------------------

    //  rank(x) = position of port x in the rotation that starts at ptr_eff
    wire [PTRW-1:0] rank [0:N_PORTS-1];
    wire [N_PORTS*N_PORTS-1:0] beats;           // [i*N + k] : i beats k
    wire [N_PORTS*CNT_W-1:0]   key;             // the quantity being compared
    genvar ga, gb;
    generate
        for (ga = 0; ga < N_PORTS; ga = ga + 1) begin : g_rank
            wire [PTRW:0] diff = ga + N_PORTS - ptr_eff;
            assign rank[ga] = (diff >= N_PORTS) ? diff - N_PORTS : diff;
        end

        //  key = occupancy
        for (ga = 0; ga < N_PORTS; ga = ga + 1) begin : g_key
            assign key[ga*CNT_W +: CNT_W] = occ_flat[ga*CNT_W +: CNT_W];
        end
        for (ga = 0; ga < N_PORTS; ga = ga + 1) begin : g_beats_i
            for (gb = 0; gb < N_PORTS; gb = gb + 1) begin : g_beats_k
                if (ga == gb) begin : g_self
                    assign beats[ga*N_PORTS + gb] = 1'b1;
                end else begin : g_pair
                    assign beats[ga*N_PORTS + gb] =
                        (key[ga*CNT_W +: CNT_W] >  key[gb*CNT_W +: CNT_W]) |
                       ((key[ga*CNT_W +: CNT_W] == key[gb*CNT_W +: CNT_W]) &
                        (rank[ga] < rank[gb]));
                end
            end
            assign grant[ga] = req[ga] & (&(~req | beats[ga*N_PORTS +: N_PORTS]));
        end
    endgenerate

    //  winner index, for the pointer update
    reg [PTRW-1:0] win;
    reg            found;
    integer i;
    always @* begin
        win   = {PTRW{1'b0}};
        found = |grant;
        for (i = 0; i < N_PORTS; i = i + 1)
            if (grant[i]) win = i[PTRW-1:0];
    end

    assign ptr_dbg = ptr;

    always @(posedge clk) begin
        if (rst)
            ptr <= {PTRW{1'b0}};
        else if (ptr_load)
            ptr <= ptr_in;
        else if (update_en && found)
            ptr <= (win == N_PORTS-1) ? {PTRW{1'b0}} : win + 1'b1;
    end

endmodule
