//==========================================================================
//  arb_select.v  -  policy selection for ONE output port      (MODULE 7)
//
//  Holds all three arbiters for one output port and picks whose grant is
//  used this cycle, based on the router-level traffic class.
//
//      CLS_LOW   -> arb_rr    round-robin
//      CLS_MED   -> arb_occ   occupancy-aware round-robin
//      CLS_HIGH  -> arb_age   age + congestion weighted
//
//  router_top instantiates FIVE of these, one per output port. Each one
//  sees only its own column of the request matrix.
//
//  THE SHARED POINTER - why this module owns it
//    Each arbiter has its own round-robin pointer. If each advanced only
//    while its policy was selected, the three would drift apart, and a
//    mode switch would land on a tiebreak order that reflected traffic
//    from many cycles ago.
//
//    So the pointer lives HERE, in one register, and is broadcast to all
//    three arbiters every cycle through their ptr_load ports. Whatever the
//    mode, the pointer advances past the actual winner, so all three agree
//    on the tiebreak order at every instant. Switching modes is then free
//    of history.
//
//  ALL THREE ARBITERS COMPUTE EVERY CYCLE
//    Only one grant is used, so the other two are wasted work. This is a
//    deliberate, measurable cost: the alternative - computing only the
//    selected policy - needs the class before arbitration can start and
//    lengthens the critical path. If synthesis shows the waste matters,
//    the standard remedy is operand isolation: hold the unselected
//    arbiters' inputs steady so their logic does not toggle. Decide that
//    from real numbers, not in advance.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module arb_select_ref #(
    parameter N_PORTS = `N_PORTS,
    parameter CNT_W   = `CNT_W,
    parameter WAIT_W  = `WAIT_W,
    parameter CLASS_W = `CLASS_W,
    parameter PTRW    = 3,
    parameter AGE_W_OCC = `ARB_AGE_W_OCC   // passed down to arb_age
)(
    input  wire                      clk,
    input  wire                      rst,
    input  wire [N_PORTS-1:0]        req,            // this output's column
    input  wire [N_PORTS*CNT_W-1:0]  occ_flat,
    input  wire [N_PORTS*WAIT_W-1:0] wait_flat,
    input  wire [CLASS_W-1:0]        traffic_class,
    output reg  [N_PORTS-1:0]        grant,
    output wire [PTRW-1:0]           ptr_dbg,
    output reg  [1:0]                policy_dbg      // which policy was used
);

    reg [PTRW-1:0] ptr;
    assign ptr_dbg = ptr;

    wire [N_PORTS-1:0] g_rr, g_occ, g_age;

    // All three share the one pointer: ptr_load is tied high and update_en
    // low, so each arbiter's internal pointer simply mirrors ptr.
    arb_rr_ref #(.N_PORTS(N_PORTS), .PTRW(PTRW)) u_rr (
        .clk(clk), .rst(rst), .req(req),
        .update_en(1'b0), .ptr_load(1'b1), .ptr_in(ptr),
        .grant(g_rr), .ptr_dbg());

    arb_occ_ref #(.N_PORTS(N_PORTS), .CNT_W(CNT_W), .PTRW(PTRW)) u_occ (
        .clk(clk), .rst(rst), .req(req), .occ_flat(occ_flat),
        .update_en(1'b0), .ptr_load(1'b1), .ptr_in(ptr),
        .grant(g_occ), .ptr_dbg());

    arb_age_ref #(.N_PORTS(N_PORTS), .CNT_W(CNT_W), .WAIT_W(WAIT_W), .PTRW(PTRW),
              .AGE_W_OCC(AGE_W_OCC)) u_age (
        .clk(clk), .rst(rst), .req(req),
        .occ_flat(occ_flat), .wait_flat(wait_flat),
        .update_en(1'b0), .ptr_load(1'b1), .ptr_in(ptr),
        .grant(g_age), .ptr_dbg());

    // ---- select ---------------------------------------------------------
    always @* begin
        case (traffic_class)
            `CLS_LOW  : begin grant = g_rr;  policy_dbg = 2'd0; end
            `CLS_MED  : begin grant = g_occ; policy_dbg = 2'd1; end
            `CLS_HIGH : begin grant = g_age; policy_dbg = 2'd2; end
            // 2'b11 is not produced by the classifier. Defaulting to the
            // age policy is the safe choice: it is the one that cannot
            // starve a port, so an unexpected class degrades to fair
            // rather than to unfair.
            default   : begin grant = g_age; policy_dbg = 2'd2; end
        endcase
    end

    // ---- the one round-robin pointer ------------------------------------
    integer k;
    reg [PTRW-1:0] win;
    reg            any;

    always @* begin
        win = {PTRW{1'b0}};
        any = 1'b0;
        for (k = 0; k < N_PORTS; k = k + 1)
            if (grant[k]) begin
                win = k[PTRW-1:0];
                any = 1'b1;
            end
    end

    always @(posedge clk) begin
        if (rst)
            ptr <= {PTRW{1'b0}};
        else if (any)
            ptr <= (win == N_PORTS-1) ? {PTRW{1'b0}} : win + 1'b1;
    end

endmodule
