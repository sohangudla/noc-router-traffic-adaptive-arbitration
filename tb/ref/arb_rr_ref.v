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

module arb_rr_ref #(
    parameter N_PORTS = `N_PORTS,
    parameter PTRW    = 3                    // enough to index 0..N_PORTS-1
)(
    input  wire                clk,
    input  wire                rst,
    input  wire [N_PORTS-1:0]  req,          // who wants this output
    input  wire                update_en,    // advance the pointer this cycle
    input  wire                ptr_load,     // overwrite the pointer instead
    input  wire [PTRW-1:0]     ptr_in,       // value to load
    output reg  [N_PORTS-1:0]  grant,        // one-hot, or all zero
    output wire [PTRW-1:0]     ptr_dbg       // observability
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

    integer i;
    reg [PTRW:0] idx;                        // one bit wider: ptr+i before wrap

    assign ptr_dbg = ptr;

    // ---- combinational: search from ptr, wrapping -----------------------
    always @* begin
        grant = {N_PORTS{1'b0}};
        win   = {PTRW{1'b0}};
        found = 1'b0;
        for (i = 0; i < N_PORTS; i = i + 1) begin
            idx = ptr_eff + i[PTRW:0];
            if (idx >= N_PORTS)
                idx = idx - N_PORTS;
            if (!found && req[idx[PTRW-1:0]]) begin
                grant[idx[PTRW-1:0]] = 1'b1;
                win   = idx[PTRW-1:0];
                found = 1'b1;
            end
        end
    end

    // ---- sequential: move the pointer past the winner -------------------
    //  ptr_load lets arb_select keep all three policies' pointers identical.
    //  Without it each policy advances only while it is selected, so their
    //  pointers drift apart and a mode switch lands on a stale tiebreak
    //  order. Tie ptr_load low and this behaves exactly as before.
    always @(posedge clk) begin
        if (rst)
            ptr <= {PTRW{1'b0}};
        else if (ptr_load)
            ptr <= ptr_in;
        else if (update_en && found)
            ptr <= (win == N_PORTS-1) ? {PTRW{1'b0}} : win + 1'b1;
    end

endmodule
