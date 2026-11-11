//==========================================================================
//  tb_traffic_monitor.v  -  traffic monitor + classifier
//
//  Prints a readable table for each scenario so the result can be shown
//  and explained, with self-checking underneath.
//
//  The two scenarios that matter for the review:
//    SCENARIO 5  a starved port whose SCORE says MEDIUM, but which the
//                hard override lifts to HIGH.  This is the fairness
//                guarantee, and it is why the override exists.
//    SCENARIO 3  one hot port among four idle ones: maximum aggregation
//                sees it, mean aggregation would hide it.
//  DEPTH NOTE: this unit test's hand-written inputs assume FIFO_DEPTH = 8
//  (4-bit occupancy values up to 8). It is run only at depth 8; the
//  depth-generic checks are tb_monitor_norm and the integration tests.
//==========================================================================
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_traffic_monitor;

    localparam N       = `N_PORTS;
    localparam CNT_W   = `CNT_W;
    localparam WAIT_W  = `WAIT_W;
    localparam CONT_W  = `CONT_W;
    localparam SCORE_W = `SCORE_W;

    reg                clk = 0;
    reg                rst;
    reg  [N*CNT_W-1:0] count_flat;
    reg  [N*N-1:0]     request_matrix;
    reg  [N-1:0]       grant;

    wire [N*CNT_W-1:0]   occ_flat;
    wire [N*WAIT_W-1:0]  wait_flat;
    wire [N*CONT_W-1:0]  cont_flat;
    wire [N*SCORE_W-1:0] score_flat;
    wire [N-1:0]         starved;

    wire [SCORE_W-1:0]   agg_score;
    wire [`CLASS_W-1:0]  traffic_class;
    wire                 override_hit;

    integer errors = 0, checks = 0;
    integer i, t;
    integer mean_sum;

    always #5 clk = ~clk;

    traffic_monitor u_mon (
        .clk(clk), .rst(rst),
        .count_flat(count_flat), .request_matrix(request_matrix), .grant(grant),
        .occ_flat(occ_flat), .wait_flat(wait_flat), .cont_flat(cont_flat),
        .score_flat(score_flat), .starved(starved)
    );

    classifier u_cls (
        .score_flat(score_flat), .starved(starved),
        .agg_score(agg_score), .traffic_class(traffic_class),
        .override_hit(override_hit)
    );

    function [8*8-1:0] cname;
        input [`CLASS_W-1:0] c;
        begin
            case (c)
                `CLS_LOW  : cname = "LOW";
                `CLS_MED  : cname = "MEDIUM";
                `CLS_HIGH : cname = "HIGH";
                default   : cname = "BAD";
            endcase
        end
    endfunction

    task show;
        input [8*80-1:0] label;
        integer ii;
        begin
            $display("");
            $display("  %0s", label);
            $display("   port |  occ  wait  cont | score | starved");
            $display("   -----+------------------+-------+--------");
            for (ii = 0; ii < N; ii = ii + 1)
                $display("     %0d  |  %2d   %3d    %1d   |  %3d  |    %0d",
                         ii,
                         occ_flat  [ii*CNT_W   +: CNT_W  ],
                         wait_flat [ii*WAIT_W  +: WAIT_W ],
                         cont_flat [ii*CONT_W  +: CONT_W ],
                         score_flat[ii*SCORE_W +: SCORE_W],
                         starved[ii]);
            $display("   -----+------------------+-------+--------");
            $display("   aggregate score = %0d   ->  class = %0s%0s",
                     agg_score, cname(traffic_class),
                     override_hit ? "   (STARVATION OVERRIDE)" : "");
            // what the MEAN would have given, for comparison
            mean_sum = 0;
            for (ii = 0; ii < N; ii = ii + 1)
                mean_sum = mean_sum + score_flat[ii*SCORE_W +: SCORE_W];
            $display("   (mean would be %0d -> %0s)", mean_sum / N,
                     (mean_sum/N <= `TH_LOW)  ? "LOW"    :
                     (mean_sum/N <= `TH_HIGH) ? "MEDIUM" : "HIGH");
        end
    endtask

    task check;
        input            cond;
        input [8*64-1:0] name;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("  FAIL  %0s", name);
            end
        end
    endtask

    // helper: every input requests output `out`
    task all_request;
        input integer out;
        integer ii;
        begin
            request_matrix = {(N*N){1'b0}};
            for (ii = 0; ii < N; ii = ii + 1)
                request_matrix[ii*N + out] = 1'b1;
        end
    endtask

    initial begin
        $display("");
        $display("==================================================");
        $display("  tb_traffic_monitor : sensing and classification");
        $display("==================================================");

        rst = 1; count_flat = 0; request_matrix = 0; grant = 0;
        @(posedge clk); @(posedge clk);
        rst = 0; @(negedge clk);

        //=============================================== SCENARIO 1 : idle
        count_flat = 0; request_matrix = 0; grant = 0;
        @(posedge clk); @(negedge clk);
        show("SCENARIO 1 : idle router - nothing buffered, nothing requested");
        check(traffic_class === `CLS_LOW, "idle router is LOW");
        check(agg_score == 0, "idle score is zero");
        $display("   note: LOW selects plain round-robin - cheapest policy,");
        $display("         and with no contention there is nothing to exploit.");

        //======================================== SCENARIO 2 : light traffic
        count_flat = {4'd1, 4'd0, 4'd2, 4'd1, 4'd2};
        request_matrix = 0;
        request_matrix[0*N + `DIR_E] = 1'b1;
        request_matrix[2*N + `DIR_N] = 1'b1;
        grant = 5'b00001;
        @(posedge clk); @(negedge clk);
        show("SCENARIO 2 : light traffic - two ports active, no contention");
        check(traffic_class === `CLS_LOW, "light traffic stays LOW");

        //===================================== SCENARIO 3 : one hot port
        rst = 1; @(posedge clk); @(negedge clk); rst = 0;
        count_flat = {4'd0, 4'd0, 4'd0, 4'd0, 4'd8};   // port 0 full
        request_matrix = 0;
        request_matrix[0*N + `DIR_N] = 1'b1;            // ONLY port 0 asks
        grant = 5'b00000;                               // and is never served
        repeat (80) @(posedge clk);
        @(negedge clk);
        show("SCENARIO 3 : one full, starving port among four idle ones");
        check(score_flat[0*SCORE_W +: SCORE_W] >
              score_flat[1*SCORE_W +: SCORE_W],
              "the full port scores higher than the empty ones");
        check(traffic_class === `CLS_HIGH, "maximum aggregation reaches HIGH");
        check(override_hit === 1'b0, "and it got there on score, not override");
        $display("   note: MAX sees the hot port and selects HIGH.");
        $display("         The MEAN line above shows LOW - it averages the");
        $display("         one port in trouble against four empty ones.");
        $display("         Backpressure starts at ONE port, not the average.");

        //==================================== SCENARIO 4 : full contention
        rst = 1; @(posedge clk); @(negedge clk); rst = 0;
        count_flat = {4'd8, 4'd8, 4'd8, 4'd8, 4'd8};
        all_request(`DIR_N);
        grant = 5'b00000;
        repeat (4) @(posedge clk);
        @(negedge clk);
        show("SCENARIO 4 : congested - all buffers full, all want NORTH");
        check(traffic_class === `CLS_HIGH, "congested router is HIGH");
        for (i = 0; i < N; i = i + 1)
            check(cont_flat[i*CONT_W +: CONT_W] == 5,
                  "contention is 5 for every input");
        $display("   note: HIGH selects age + congestion weighting.");

        //================================ SCENARIO 5 : the starvation case
        rst = 1; @(posedge clk); @(negedge clk); rst = 0;
        // port 0: almost empty buffer, alone in requesting -> low score,
        // but never granted.  Exactly the case a weighted average misses.
        count_flat = {4'd0, 4'd0, 4'd0, 4'd0, 4'd1};
        request_matrix = 0;
        request_matrix[0*N + `DIR_N] = 1'b1;
        grant = 5'b00000;

        // before the override threshold
        repeat (50) @(posedge clk);
        @(negedge clk);
        show("SCENARIO 5a : port 0 denied for 50 cycles - score alone");
        check(traffic_class !== `CLS_HIGH,
              "the score alone has not reached HIGH yet");
        check(override_hit === 1'b0, "override has not fired yet");
        $display("   note: buffer nearly empty, no contention, so the weighted");
        $display("         score stays low no matter how long it waits.");

        // past the override threshold
        repeat (`WAIT_PANIC) @(posedge clk);
        @(negedge clk);
        show("SCENARIO 5b : the same port past WAIT_PANIC");
        check(starved[0] === 1'b1, "port 0 is flagged as starved");
        check(override_hit === 1'b1, "the starvation override fires");
        check(traffic_class === `CLS_HIGH, "override forces HIGH mode");
        $display("   note: THIS is the fairness guarantee. The score is a");
        $display("         performance heuristic and can be outvoted; the");
        $display("         override cannot. HIGH is the age-weighted policy,");
        $display("         so the starved port now wins the arbitration.");

        //================================ SCENARIO 6 : saturation, no wrap
        // At this point the port has been denied for 50 + WAIT_PANIC = 250
        // cycles, so the counter is still COUNTING, not yet saturated.
        check(wait_flat[0*WAIT_W +: WAIT_W] >= `WAIT_PANIC,
              "wait counter is past the panic threshold");
        check(wait_flat[0*WAIT_W +: WAIT_W] <  `WAIT_MAX,
              "and has not saturated yet at 250 cycles");

        // run past 255 and confirm it pins rather than wraps
        repeat (40) @(posedge clk);
        @(negedge clk);
        check(wait_flat[0*WAIT_W +: WAIT_W] == `WAIT_MAX,
              "wait counter reaches WAIT_MAX");
        repeat (40) @(posedge clk);
        @(negedge clk);
        check(wait_flat[0*WAIT_W +: WAIT_W] == `WAIT_MAX,
              "wait counter HOLDS at max - never wraps to zero");
        $display("");
        $display("  SCENARIO 6 : wait counter still %0d after 40 more cycles",
                 wait_flat[0*WAIT_W +: WAIT_W]);
        $display("   note: a wrapping counter would turn the oldest packet");
        $display("         in the router into the youngest.");

        //================================= SCENARIO 7 : a grant clears it
        grant = 5'b00001;
        @(posedge clk); @(negedge clk);
        grant = 5'b00000;
        @(posedge clk); @(negedge clk);
        check(wait_flat[0*WAIT_W +: WAIT_W] < 4,
              "a grant clears the wait counter");
        check(starved[0] === 1'b0, "starvation flag clears after service");
        show("SCENARIO 7 : port 0 finally granted - counter and flag clear");

        //================================================== report
        $display("");
        $display("==================================================");
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0) $display("  ==========  TEST PASSED  ==========");
        else             $display("  ==========  TEST FAILED  ==========");
        $display("==================================================");
        $display("");
        $finish;
    end

    initial begin
        #500000;
        $display("  FAIL  watchdog expired");
        $display("==========  TEST FAILED  ==========");
        $finish;
    end

endmodule
