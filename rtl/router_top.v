//==========================================================================
//  router_top.v  -  the complete five-port router          (MODULE 12)
//
//  Wires together every block that was verified on its own:
//
//    5 x fifo_ce  ->  5 x port_route  ->  req_gen
//                                            |
//                            traffic_monitor -> classifier
//                                            |
//                                   5 x arb_select
//                                            |
//                                       crossbar  ->  outputs
//
//  TWO PIPELINE STAGES
//    Stage 1 (decide)  look at the head flit of each buffer, route it,
//                      build the request matrix, measure the traffic,
//                      classify it, and arbitrate. Assert rd_en on the
//                      winners.
//    Stage 2 (move)    the winning flits are now on each FIFO's registered
//                      output. The registered grant drives the crossbar and
//                      the flits leave.
//
//    Splitting it this way matters for two reasons. It keeps the long
//    combinational path - buffer head, routing, sensing, scoring,
//    classification, arbitration - inside one cycle instead of also
//    including the crossbar. And it means the DATA leaving the router comes
//    from the FIFO's registered output, which is where the clock-enable
//    experiment lives. Taking the data from the combinational peek instead
//    would have made that experiment meaningless.
//
//  BACKPRESSURE  -  ready-latency-1 contract (fix B3, Phase 2)
//    A flit is granted in one cycle and leaves the router in the NEXT one
//    (stage 2). So out_ready[j] is sampled one cycle before the flit
//    appears, and by then another flit may already be on the link.
//    The contract on every port is therefore:
//
//        a sender may present a flit in cycle t+1 if ready was high in
//        cycle t  (it may also present it in cycle t: that is safer still)
//
//    in_ready[i] is high while the buffer has room for TWO more flits
//    (count <= DEPTH-2): one that may already be in flight and one more.
//    The old "buffer not full" ready let two flits chase one free slot,
//    and the second was silently dropped by the FIFO.
//
//    out_ready[j] masks the requests for output j, so no input is granted
//    an output the downstream router cannot accept.
//
//  PACKET INTEGRITY  -  output reservation (fix B2, Phase 2)
//    Arbitration is per flit, so without help two multi-flit packets bound
//    for the same output would interleave their flits. When a HEAD wins an
//    output, that output is reserved for its input until the TAIL leaves;
//    meanwhile only the owner's requests for it are allowed through.
//    Single-flit packets never reserve.
//
//    Note the monitor sees the UNMASKED requests. A port blocked by a busy
//    downstream link is still waiting, and should accumulate waiting time.
//    The monitor measures demand; the arbiter allocates what is available.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module router_top #(
    parameter N_PORTS = `N_PORTS,
    parameter DATA_W  = `DATA_W,
    parameter CNT_W   = `CNT_W,
    parameter WAIT_W  = `WAIT_W,
    parameter COORD_W = `COORD_W,
    parameter DIR_W   = `NOC_DIR_W,
    parameter USE_CE   = 1,                // 1 = clock-enabled buffers
    parameter FORCE_RR = 0,                // 1 = baseline: plain round-robin
    parameter AGE_W_OCC = `ARB_AGE_W_OCC   // occupancy weight in HIGH mode
)(
    input  wire                       clk,
    input  wire                       rst,

    input  wire [COORD_W-1:0]         cur_x,     // this router's position
    input  wire [COORD_W-1:0]         cur_y,

    // ---- input side ----
    input  wire [N_PORTS-1:0]         in_valid,
    input  wire [N_PORTS*DATA_W-1:0]  in_flit,
    output wire [N_PORTS-1:0]         in_ready,  // room for 2 more (see above)

    // ---- output side ----
    output wire [N_PORTS-1:0]         out_valid,
    output wire [N_PORTS*DATA_W-1:0]  out_flit,
    input  wire [N_PORTS-1:0]         out_ready,

    // ---- observability ----
    output wire [`SCORE_W-1:0]        agg_score,
    output wire [`CLASS_W-1:0]        traffic_class,   // after FORCE_RR
    output wire                       override_hit,
    output wire [N_PORTS-1:0]         proto_err,
    output wire [N_PORTS*CNT_W-1:0]   occ_flat
);

    integer i, j;
    genvar  g, k;

    // ------------------------------------------------------------------
    //  buffers and per-port routing
    // ------------------------------------------------------------------
    wire [N_PORTS*DATA_W-1:0] head_flat, dout_flat;
    wire [N_PORTS-1:0]        head_valid, full, empty;
    wire [N_PORTS*CNT_W-1:0]  count_flat;
    wire [N_PORTS*DIR_W-1:0]  dir_flat;
    wire [N_PORTS-1:0]        dir_valid;
    wire [N_PORTS-1:0]        grant_any;        // this input won something

    generate
        for (g = 0; g < N_PORTS; g = g + 1) begin : grdy
            assign in_ready[g] = (count_flat[g*CNT_W +: CNT_W] <= `FIFO_DEPTH - 2);
        end
    endgenerate

    generate
        for (g = 0; g < N_PORTS; g = g + 1) begin : gp
            fifo_ce #(.USE_CE(USE_CE)) u_fifo (
                .clk(clk), .rst(rst),
                .wr_en(in_valid[g] & ~full[g]),
                .din(in_flit[g*DATA_W +: DATA_W]),
                .rd_en(grant_any[g]),
                .dout(dout_flat[g*DATA_W +: DATA_W]),
                .count(count_flat[g*CNT_W +: CNT_W]),
                .empty(empty[g]), .full(full[g]), .ce_active(),
                .head_flit(head_flat[g*DATA_W +: DATA_W]),
                .head_valid(head_valid[g]));

            port_route u_rt (
                .clk(clk), .rst(rst),
                .flit_valid(head_valid[g]),
                .flit_taken(grant_any[g]),     // lock moves on dequeue (B1)
                .flit(head_flat[g*DATA_W +: DATA_W]),
                .cur_x(cur_x), .cur_y(cur_y),
                .dir(dir_flat[g*DIR_W +: DIR_W]),
                .dir_valid(dir_valid[g]),
                .proto_err(proto_err[g]));
        end
    endgenerate

    // ------------------------------------------------------------------
    //  request matrix
    // ------------------------------------------------------------------
    wire [N_PORTS*N_PORTS-1:0] request_matrix;

    req_gen u_req (.dir_flat(dir_flat), .dir_valid(dir_valid),
                   .request_matrix(request_matrix));

    //  Mask by downstream readiness. An output the neighbour cannot accept
    //  must not be granted - but the request still counts as demand, which
    //  is why the monitor below sees the unmasked matrix.
    //
    //  Then mask by output reservation (B2): while output k is reserved,
    //  only its owner may request it. The update logic is further down,
    //  next to the grant matrix it depends on.
    reg  [N_PORTS-1:0]         resv;            // output k is mid-packet
    reg  [N_PORTS*3-1:0]       owner;           // input that holds output k
    wire [N_PORTS*N_PORTS-1:0] req_masked;
    generate
        for (g = 0; g < N_PORTS; g = g + 1) begin : gmask_i
            for (k = 0; k < N_PORTS; k = k + 1) begin : gmask_j
                assign req_masked[g*N_PORTS + k] =
                       request_matrix[g*N_PORTS + k] & out_ready[k] &
                       (~resv[k] | (owner[k*3 +: 3] == g));
            end
        end
    endgenerate

    // ------------------------------------------------------------------
    //  sensing and classification
    // ------------------------------------------------------------------
    wire [N_PORTS*WAIT_W-1:0]   wait_flat;
    wire [N_PORTS*`CONT_W-1:0]  cont_flat;
    wire [N_PORTS*`SCORE_W-1:0] score_flat;
    wire [N_PORTS-1:0]          starved;

    //  SCORE_PIPE = 1: the score is registered (Phase 2, timing). See
    //  traffic_monitor.v. The class used by the arbiters is therefore
    //  based on traffic three cycles old (score, then class_q below).
    traffic_monitor #(.SCORE_PIPE(1)) u_mon (
        .clk(clk), .rst(rst),
        .count_flat(count_flat),
        .request_matrix(request_matrix),      // unmasked: demand, not supply
        .grant(grant_any),
        .occ_flat(occ_flat), .wait_flat(wait_flat), .cont_flat(cont_flat),
        .score_flat(score_flat), .starved(starved));

    wire [`CLASS_W-1:0] class_adaptive;

    classifier u_cls (
        .score_flat(score_flat), .starved(starved),
        .agg_score(agg_score), .traffic_class(class_adaptive),
        .override_hit(override_hit));

    //  BASELINE MODE
    //    With FORCE_RR = 1 the class is pinned to LOW, so every arbiter
    //    uses plain round-robin and the sensing has no effect on behaviour.
    //    Everything else - buffers, routing, request matrix, crossbar,
    //    pipeline depth - is bit-for-bit the same build.
    //
    //    That is what makes the comparison honest: the adaptive router and
    //    the baseline differ in exactly one thing.
    wire [`CLASS_W-1:0] class_comb = (FORCE_RR != 0) ? `CLS_LOW : class_adaptive;

    //====================================================================
    //  PIPELINE REGISTER ON THE TRAFFIC CLASS
    //
    //  WHY THIS REGISTER EXISTS
    //    Without it, one combinational chain ran through every module in
    //    the router. The monitor's `grant` input is grant_any, which comes
    //    straight out of the arbiters, so a single path existed:
    //
    //      rptr -> LUTRAM read -> port_route -> xy_route -> req_gen
    //           -> monitor pending/contention -> score -> classifier
    //           -> traffic_class -> arb_select -> arb_age 5-way 9-bit
    //              compare -> grant_matrix -> grant_any -> wait_cnt reset
    //
    //    MEASURED post-route, 28 Oct, xc7a35tcpg236-1:
    //      adaptive  WNS -14.791 ns   Fmax  40.3 MHz   logic 6.53 ns
    //      baseline  WNS  +0.218 ns   Fmax 102.2 MHz   logic 2.13 ns
    //
    //    The baseline met 100 MHz through the same flow, so the flow was
    //    not at fault - the chain was. 6.53 ns of pure LOGIC delay leaves
    //    under 3.5 ns for every wire hop combined at 100 MHz.
    //
    //  WHAT IT CHANGES
    //    The arbiters see the class computed LAST cycle. Cost: 2 FFs.
    //
    //  PHASE 2 CORRECTIONS (audit, 30 Oct)
    //    * On its own this register did NOT improve timing: synthesis WNS
    //      was identical before and after (-14.928 ns), because the path
    //      request -> arb_age serial compare -> grant -> wait_cnt was just
    //      as long. That was fixed by the pairwise arbiters (P2-5); then
    //      the class path itself became critical and the score was
    //      pipelined as well (traffic_monitor SCORE_PIPE, P2-8).
    //    * The lag IS observable: simulation results change slightly with
    //      it (audit section 10). Its effect is measured by tb_perf rather
    //      than assumed to be zero.
    //
    //  WITH FORCE_RR = 1 class_comb is a constant, so constant
    //  propagation removes this register entirely and the baseline build
    //  is unaffected. The comparison stays one-variable.
    //====================================================================
    reg [`CLASS_W-1:0] class_q;

    always @(posedge clk) begin
        if (rst) class_q <= `CLS_LOW;
        else     class_q <= class_comb;
    end

    assign traffic_class = class_q;

    // ------------------------------------------------------------------
    //  arbitration - one arb_select per OUTPUT port
    // ------------------------------------------------------------------
    wire [N_PORTS*N_PORTS-1:0] grant_matrix;   // [i*N + j] : input i -> output j

    generate
        for (k = 0; k < N_PORTS; k = k + 1) begin : garb
            // column k of the masked matrix: who wants output k
            wire [N_PORTS-1:0] req_col;
            for (g = 0; g < N_PORTS; g = g + 1) begin : gcol
                assign req_col[g] = req_masked[g*N_PORTS + k];
            end

            wire [N_PORTS-1:0] grant_col;

            arb_select #(.AGE_W_OCC(AGE_W_OCC)) u_arb (
                .clk(clk), .rst(rst),
                .req(req_col),
                .occ_flat(occ_flat), .wait_flat(wait_flat),
                .traffic_class(traffic_class),
                .grant(grant_col), .ptr_dbg(), .policy_dbg());

            // scatter the column back into the matrix
            for (g = 0; g < N_PORTS; g = g + 1) begin : gscat
                assign grant_matrix[g*N_PORTS + k] = grant_col[g];
            end
        end
    endgenerate

    //  An input requests exactly one output, so at most one bit of its row
    //  can be set. OR-ing the row is therefore safe.
    generate
        for (g = 0; g < N_PORTS; g = g + 1) begin : gany
            assign grant_any[g] = |grant_matrix[g*N_PORTS +: N_PORTS];
        end
    endgenerate

    // ------------------------------------------------------------------
    //  output reservation update (B2)
    //
    //  A granted HEAD reserves its output for its input; a granted TAIL
    //  releases it. Body flits leave it alone, and SINGLE flits never
    //  reserve. While reserved, the mask above lets only the owner request
    //  that output, so the owner is the only possible winner.
    // ------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            resv  <= {N_PORTS{1'b0}};
            owner <= {(N_PORTS*3){1'b0}};
        end else begin
            for (j = 0; j < N_PORTS; j = j + 1)
                for (i = 0; i < N_PORTS; i = i + 1)
                    if (grant_matrix[i*N_PORTS + j]) begin
                        if (head_flat[i*DATA_W + DATA_W-2 +: 2] == `FT_HEAD) begin
                            resv[j]          <= 1'b1;
                            owner[j*3 +: 3]  <= i;
                        end else if (head_flat[i*DATA_W + DATA_W-2 +: 2] == `FT_TAIL)
                            resv[j]          <= 1'b0;
                    end
        end
    end

    // ------------------------------------------------------------------
    //  stage 2 : the granted flits move
    //
    //  rd_en was asserted last cycle, so each winner's flit is now on that
    //  FIFO's registered output. Replay the grant to steer the crossbar.
    // ------------------------------------------------------------------
    reg [N_PORTS*N_PORTS-1:0] grant_q;

    always @(posedge clk) begin
        if (rst) grant_q <= {(N_PORTS*N_PORTS){1'b0}};
        else     grant_q <= grant_matrix;
    end

    crossbar u_xbar (
        .grant_matrix(grant_q),
        .din_flat(dout_flat),
        .dout_flat(out_flit),
        .out_valid(out_valid));

endmodule
