//==========================================================================
//  tb_monitor_pipe.v  -  SCORE_PIPE = 1 gives the same score, later
//
//  Two monitors share every input: one combinational (SCORE_PIPE = 0, the
//  version tb_traffic_monitor verifies) and one pipelined (SCORE_PIPE = 1,
//  the version router_top uses).
//
//  The pipelined score at cycle t is computed from occupancy and wait at
//  t-1 and contention at t-2. So whenever the request matrix did not change
//  between t-2 and t-1, it must equal the combinational score at t-1,
//  exactly. Wait counters and the starvation flag must match every cycle.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_monitor_pipe;

    localparam N  = `N_PORTS;
    localparam CW = `CNT_W;
    localparam SW = `SCORE_W;
    localparam WW = `WAIT_W;

    reg clk = 0, rst = 1;
    always #5 clk = ~clk;

    reg  [N*CW-1:0] count;
    reg  [N*N-1:0]  reqm;
    reg  [N-1:0]    grant;
    wire [N*SW-1:0] sc0, sc1;
    wire [N*WW-1:0] w0, w1;
    wire [N-1:0]    st0, st1;

    traffic_monitor #(.SCORE_PIPE(0)) m0 (.clk(clk), .rst(rst), .count_flat(count),
        .request_matrix(reqm), .grant(grant), .occ_flat(), .wait_flat(w0), .cont_flat(),
        .score_flat(sc0), .starved(st0));
    traffic_monitor #(.SCORE_PIPE(1)) m1 (.clk(clk), .rst(rst), .count_flat(count),
        .request_matrix(reqm), .grant(grant), .occ_flat(), .wait_flat(w1), .cont_flat(),
        .score_flat(sc1), .starved(st1));

    integer errors = 0, checks = 0, compared = 0, c, p, seed = 99, hold = 0;
    reg [N*SW-1:0] sc0_d1;
    reg [N*N-1:0]  req_d1, req_d2;

    task check;
        input cond;
        input [8*48-1:0] name;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                if (errors <= 10) $display("  FAIL  t=%0t  %0s", $time, name);
            end
        end
    endtask

    // one-hot request row per input (or idle)
    function [N-1:0] row;
        input integer r;
        row = (r % 6 == 5) ? {N{1'b0}} : (5'b00001 << (r % 6));
    endfunction

    initial begin
        $display("");
        $display("==========================================================");
        $display("  tb_monitor_pipe : pipelined score == earlier comb score");
        $display("==========================================================");
        count = 0; reqm = 0; grant = 0;
        repeat (2) @(posedge clk);
        @(negedge clk) rst = 0;
        for (c = 0; c < 20000; c = c + 1) begin
            @(negedge clk);
            if (hold == 0) begin                  // change the requests sometimes
                for (p = 0; p < N; p = p + 1)
                    reqm[p*N +: N] = row({$random(seed)});
                hold = {$random(seed)} % 4;
            end else hold = hold - 1;
            for (p = 0; p < N; p = p + 1)
                count[p*CW +: CW] = {$random(seed)} % 9;
            grant = $random(seed) & $random(seed);
            #1;
            check(w0 === w1 && st0 === st1, "wait counters / starved flag differ");
            if (req_d1 === req_d2) begin
                check(sc1 === sc0_d1, "pipelined score != comb score one cycle earlier");
                compared = compared + 1;
            end
        end
        $display("  score comparisons made : %0d", compared);
        $display("");
        $display("==========================================================");
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0 && compared > 1000) $display("  ==========  TEST PASSED  ==========");
        else                                $display("  ==========  TEST FAILED  ==========");
        $display("==========================================================");
        $finish;
    end

    // history, sampled at the clock edge
    always @(posedge clk) begin
        sc0_d1 <= sc0;
        req_d2 <= req_d1;
        req_d1 <= reqm;
    end

endmodule
