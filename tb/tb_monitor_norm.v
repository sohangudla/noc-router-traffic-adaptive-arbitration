//==========================================================================
//  tb_monitor_norm.v  -  occupancy normalisation, at any FIFO depth
//
//  The traffic score scales occupancy 0..DEPTH onto 0..255 before
//  weighting. Until the depth sweep this was hard-coded for DEPTH = 8.
//  This bench checks it exhaustively for whatever depth it is compiled
//  with (default 8; the depth sweep also runs it at 4 and 16):
//
//      expected norm = (count == DEPTH) ? 255 : count * 256 / DEPTH
//      expected score = (W_OCC * norm) >> SCORE_SHIFT   (no wait, no requests)
//
//  Every count 0..DEPTH is driven on every port in turn, the other ports
//  held at a different count, so a mixed-up port index would also fail.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_monitor_norm;

    localparam N     = `N_PORTS;
    localparam CW    = `CNT_W;
    localparam SW    = `SCORE_W;
    localparam DEPTH = `FIFO_DEPTH;

    reg clk = 0, rst = 1;
    always #5 clk = ~clk;

    reg  [N*CW-1:0] count;
    wire [N*SW-1:0] score;

    traffic_monitor #(.SCORE_PIPE(0)) dut (
        .clk(clk), .rst(rst), .count_flat(count),
        .request_matrix({(N*N){1'b0}}), .grant({N{1'b0}}),
        .occ_flat(), .wait_flat(), .cont_flat(), .score_flat(score), .starved());

    integer errors = 0, checks = 0, p, q, c, norm, exp_score, other;

    initial begin
        $display("");
        $display("==========================================================");
        $display("  tb_monitor_norm : occupancy normalisation, DEPTH = %0d", DEPTH);
        $display("==========================================================");
        count = 0;
        repeat (2) @(posedge clk);
        rst = 0;                                // wait counters stay 0: no requests
        for (p = 0; p < N; p = p + 1)
            for (c = 0; c <= DEPTH; c = c + 1) begin
                other = (c + 1) % (DEPTH + 1);
                for (q = 0; q < N; q = q + 1)
                    count[q*CW +: CW] = (q == p) ? c : other;
                #1;
                norm      = (c == DEPTH) ? 255 : (c * 256) / DEPTH;
                exp_score = (`W_OCC * norm) >> `SCORE_SHIFT;
                checks = checks + 1;
                if (score[p*SW +: SW] !== exp_score) begin
                    errors = errors + 1;
                    $display("  FAIL  port %0d count %0d: score %0d, expected %0d",
                             p, c, score[p*SW +: SW], exp_score);
                end
            end
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0) $display("  ==========  TEST PASSED  ==========");
        else             $display("  ==========  TEST FAILED  ==========");
        $finish;
    end
endmodule
