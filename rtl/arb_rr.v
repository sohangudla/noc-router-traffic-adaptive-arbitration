//==========================================================================
//  arb_rr.v  -  round-robin arbiter for ONE output port   (MODULE 6a)
//
//  WHAT IT DOES
//    Up to five input ports may request this output in the same cycle.
//    Only one can have it - a link carries one flit per cycle. This block
//    picks the winner, rotating priority so no input is favoured.
//
//  THE RULE
//    A pointer marks who currently has highest priority. Search from the
//    pointer upwards, wrapping past port 4 back to port 0, and grant to the
//    first requester found. After a grant the pointer moves to one past the
//    winner, so that input goes to the back of the queue.
//
//  WHY ROUND ROBIN IS THE BASELINE
//    It is what the reference architecture uses, it is starvation-free by
//    construction, and it uses no traffic information at all. That makes it
//    a hard baseline rather than a strawman: any improvement the adaptive
//    modes show has to be earned.
//
//  WHY FIVE INDEPENDENT ARBITERS ARE SAFE
//    Each input requests exactly one output, so a row of the request matrix
//    is one-hot. Five per-output arbiters therefore cannot grant the same
//    input twice in one cycle - the exclusion is structural, not something
//    this module has to check.
//
//  POINTER UPDATE
//    update_en exists because three arbitration policies will run in
//    parallel and only one grant is used. Only the selected policy should
//    advance its pointer; a pointer that moved on a grant that never
//    happened would be tracking a fiction.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module arb_rr #(
    parameter N_PORTS = `N_PORTS,
    parameter PTRW    = 3                    // enough to index 0..N_PORTS-1
)(
    input  wire                clk,
    input  wire                rst,
    input  wire [N_PORTS-1:0]  req,          // who wants this output
    input  wire                update_en,    // advance the pointer this cycle
    input  wire                ptr_load,     // overwrite the pointer instead
    input  wire [PTRW-1:0]     ptr_in,       // value to load
    output wire [N_PORTS-1:0]  grant,        // one-hot, or all zero
    output wire [PTRW-1:0]     ptr_dbg       // observability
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
    //  beats[i][k] depends only on REGISTERED state (the pointer only),
    //  never
    //  on the requests, so it is computed in parallel with buffer read and
    //  route computation instead of after them. Once the requests arrive,
    //  only the two-level AND above remains. The previous serial scan
    //  (search from the pointer, keep a running best) chained up to five
    //  comparisons behind the requests and set the router's critical path.
    //
    //  The decision is unchanged: the first requester in rotation order,
    //  ties broken by
    //  rotation order from the pointer. tb_arb_equiv checks this
    //  cycle-for-cycle against the original serial arbiter.
    //------------------------------------------------------------------

    //  rank(x) = position of port x in the rotation that starts at ptr_eff
    wire [PTRW-1:0] rank [0:N_PORTS-1];
    wire [N_PORTS*N_PORTS-1:0] beats;           // [i*N + k] : i beats k
    genvar ga, gb;
    generate
        for (ga = 0; ga < N_PORTS; ga = ga + 1) begin : g_rank
            wire [PTRW:0] diff = ga + N_PORTS - ptr_eff;
            assign rank[ga] = (diff >= N_PORTS) ? diff - N_PORTS : diff;
        end

        for (ga = 0; ga < N_PORTS; ga = ga + 1) begin : g_beats_i
            for (gb = 0; gb < N_PORTS; gb = gb + 1) begin : g_beats_k
                if (ga == gb) begin : g_self
                    assign beats[ga*N_PORTS + gb] = 1'b1;
                end else begin : g_pair
                    assign beats[ga*N_PORTS + gb] = (rank[ga] < rank[gb]);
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
