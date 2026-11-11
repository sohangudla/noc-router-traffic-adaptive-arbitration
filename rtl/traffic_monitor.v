//==========================================================================
//  traffic_monitor.v  -  measures this router's own traffic  (MODULE 4)
//
//  This is the sensing layer, and it is the part that does not exist in
//  the reference architecture.  It measures three things per input port,
//  normalises them onto a common scale, and combines them into one 8-bit
//  score per port.
//
//  THE THREE SIGNALS
//    occupancy    how full that input's FIFO is        (from count)
//    waiting      how long its head flit has waited    (saturating counter)
//    contention   how many inputs want the same output (from the matrix)
//
//  EVERY ONE OF THESE IS LOCAL.  Nothing arrives from a neighbouring
//  router, so nothing can be stale and there is no prediction to do.
//  That is the design decision that separates this from congestion-aware
//  routing schemes, which must predict because their data has travelled.
//
//  WHY NORMALISE
//    The three signals have ranges 0..8, 0..255 and 0..5.  Weighting them
//    raw lets the waiting term swamp the other two and overflow the score.
//    Each is scaled to 0..255 first.  See params.vh.
//
//  SCORE_PIPE  (Phase 2, timing)
//    0  score is combinational from this cycle's requests (as verified by
//       tb_traffic_monitor, the original behaviour).
//    1  the score is pipelined for timing: contention is registered, the
//       score is computed from registered values only (occupancy, wait
//       counters, registered contention) and registered again. score_flat
//       then lags the traffic by two cycles. router_top uses 1: it removes
//       the buffer -> routing -> contention -> score -> classifier chain
//       from a single clock cycle. Congestion builds over tens to hundreds
//       of cycles, so a two-cycle lag in the policy choice is small; its
//       effect is measured, not assumed (tb_perf, CHANGELOG P2-8).
//    The waiting counters and the starvation flag are NOT delayed in
//    either mode.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module traffic_monitor #(
    parameter N_PORTS = `N_PORTS,
    parameter CNT_W   = `CNT_W,
    parameter WAIT_W  = `WAIT_W,
    parameter CONT_W  = `CONT_W,
    parameter SCORE_W = `SCORE_W,
    parameter DEPTH   = `FIFO_DEPTH,         // occupancy full scale
    parameter PTR_W   = `PTR_W,              // log2(DEPTH)
    parameter SCORE_PIPE = 0
)(
    input  wire                        clk,
    input  wire                        rst,
    input  wire [N_PORTS*CNT_W-1:0]    count_flat,      // from the five FIFOs
    input  wire [N_PORTS*N_PORTS-1:0]  request_matrix,  // from req_gen
    input  wire [N_PORTS-1:0]          grant,           // port i won this cycle

    output wire [N_PORTS*CNT_W-1:0]    occ_flat,        // observability
    output wire [N_PORTS*WAIT_W-1:0]   wait_flat,       // observability
    output wire [N_PORTS*CONT_W-1:0]   cont_flat,       // observability
    output wire [N_PORTS*SCORE_W-1:0]  score_flat,      // to the classifier
    output wire [N_PORTS-1:0]          starved          // hard fairness flag
);

    integer i, j;

    //======================================================================
    //  BLOCK 1 : OCCUPANCY MONITOR
    //  Pure pass-through - the FIFOs already count for us, which is why
    //  fifo_ce keeps an explicit counter instead of comparing pointers.
    //======================================================================
    assign occ_flat = count_flat;

    //======================================================================
    //  BLOCK 2 : CONTENTION MONITOR
    //  Column j of the request matrix says how many inputs want output j.
    //  An input port's contention is the contention of the output IT is
    //  asking for - "how crowded is the door I am queuing at".
    //======================================================================
    reg [CONT_W-1:0] col_count [0:N_PORTS-1];   // per OUTPUT port
    reg [CONT_W-1:0] cont      [0:N_PORTS-1];   // per INPUT port

    always @* begin
        for (j = 0; j < N_PORTS; j = j + 1) begin
            col_count[j] = {CONT_W{1'b0}};
            for (i = 0; i < N_PORTS; i = i + 1)
                col_count[j] = col_count[j] + request_matrix[i*N_PORTS + j];
        end
        for (i = 0; i < N_PORTS; i = i + 1) begin
            cont[i] = {CONT_W{1'b0}};
            for (j = 0; j < N_PORTS; j = j + 1)
                if (request_matrix[i*N_PORTS + j])
                    cont[i] = col_count[j];
        end
    end

    //======================================================================
    //  BLOCK 3 : WAITING MONITOR
    //  One saturating counter per input port.
    //    pending and not granted -> count up
    //    granted                 -> clear
    //    nothing pending         -> clear
    //  It SATURATES at WAIT_MAX and never wraps.  A wrapping counter would
    //  turn the oldest packet in the router into the youngest, which is
    //  exactly the starvation the HIGH mode exists to prevent.
    //======================================================================
    reg  [WAIT_W-1:0] wait_cnt [0:N_PORTS-1];
    wire [N_PORTS-1:0] pending;

    genvar p;
    generate
        for (p = 0; p < N_PORTS; p = p + 1) begin : g_pending
            assign pending[p] = |request_matrix[p*N_PORTS +: N_PORTS];
        end
    endgenerate

    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < N_PORTS; i = i + 1)
                wait_cnt[i] <= {WAIT_W{1'b0}};
        end else begin
            for (i = 0; i < N_PORTS; i = i + 1) begin
                if (!pending[i] || grant[i])
                    wait_cnt[i] <= {WAIT_W{1'b0}};
                else if (wait_cnt[i] != `WAIT_MAX)
                    wait_cnt[i] <= wait_cnt[i] + 1'b1;
            end
        end
    end

    //======================================================================
    //  BLOCK 4 : TRAFFIC SCORE
    //  Normalise each signal to 0..255, then take the weighted average.
    //  The weights sum to 8, so the divide is a shift.
    //======================================================================
    //  occupancy 0..DEPTH -> 0..255: count * (256 / DEPTH), with a full
    //  buffer clamped to 255. Phase 2 (depth sweep): this was hard-coded
    //  for DEPTH = 8 ({c[2:0], 5'b0}), so at depth 16 a half-full buffer
    //  read as full and at depth 4 a full buffer never did. For DEPTH = 8
    //  the result is bit-identical to the old code.
    function [7:0] norm_occ;
        input [CNT_W-1:0] c;
        reg   [CNT_W+7:0] sh;
        begin
            sh = c << (8 - PTR_W);
            norm_occ = (c >= DEPTH) ? 8'd255 : sh[7:0];
        end
    endfunction

    function [7:0] norm_cont;                // 0..5  ->  0..255
        input [CONT_W-1:0] k;
        begin
            case (k)
                3'd0    : norm_cont = 8'd0;
                3'd1    : norm_cont = 8'd51;
                3'd2    : norm_cont = 8'd102;
                3'd3    : norm_cont = 8'd153;
                3'd4    : norm_cont = 8'd204;
                default : norm_cont = 8'd255;
            endcase
        end
    endfunction

    reg [SCORE_W-1:0] score [0:N_PORTS-1];
    reg [11:0]        acc;                   // widest partial sum: 8*255 = 2040

    //  contention as used by the score: this cycle's (SCORE_PIPE = 0) or
    //  last cycle's, registered (SCORE_PIPE = 1)
    reg [CONT_W-1:0] cont_q   [0:N_PORTS-1];
    reg [CONT_W-1:0] cont_use [0:N_PORTS-1];
    always @(posedge clk)
        for (i = 0; i < N_PORTS; i = i + 1)
            cont_q[i] <= rst ? {CONT_W{1'b0}} : cont[i];

    always @* begin
        for (i = 0; i < N_PORTS; i = i + 1) begin
            cont_use[i] = (SCORE_PIPE != 0) ? cont_q[i] : cont[i];
            acc = `W_OCC  * norm_occ (count_flat[i*CNT_W +: CNT_W])
                + `W_WAIT * wait_cnt[i]
                + `W_CONT * norm_cont(cont_use[i]);
            score[i] = acc >> `SCORE_SHIFT;
        end
    end

    reg [SCORE_W-1:0] score_q [0:N_PORTS-1];
    always @(posedge clk)
        for (i = 0; i < N_PORTS; i = i + 1)
            score_q[i] <= rst ? {SCORE_W{1'b0}} : score[i];

    //======================================================================
    //  flatten for the output ports
    //======================================================================
    generate
        for (p = 0; p < N_PORTS; p = p + 1) begin : g_flat
            assign wait_flat [p*WAIT_W  +: WAIT_W ] = wait_cnt[p];
            assign cont_flat [p*CONT_W  +: CONT_W ] = cont[p];
            assign score_flat[p*SCORE_W +: SCORE_W] = (SCORE_PIPE != 0) ? score_q[p] : score[p];
            assign starved   [p] = (wait_cnt[p] >= `WAIT_PANIC);
        end
    endgenerate

endmodule
