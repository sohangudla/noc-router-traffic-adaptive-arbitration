//==========================================================================
//  tb_arb_adaptive.v  -  the three arbitration policies, side by side
//
//  All three arbiters see the SAME requests, the SAME occupancy and the
//  SAME waiting times in every scenario. The table shows where they agree
//  and where they diverge.
//
//  This is the demonstration of the whole project. The claim is not that
//  one policy is always better - it is that different traffic conditions
//  call for different policies, and a fixed arbiter cannot follow.
//
//  Two scenarios matter most:
//    SCENARIO 5  equal occupancy and equal wait -> all three agree.
//                This is why adaptive should MATCH round-robin under
//                uniform traffic, not beat it.
//    SCENARIO 3  a long-starved port with an empty buffer. Only the age
//                policy serves it - which is why the starvation override
//                selects HIGH mode specifically.
//  DEPTH NOTE: this unit test's hand-written inputs assume FIFO_DEPTH = 8
//  (4-bit occupancy values up to 8). It is run only at depth 8; the
//  depth-generic checks are tb_monitor_norm and the integration tests.
//==========================================================================
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_arb_adaptive;

    localparam N      = `N_PORTS;
    localparam CNT_W  = `CNT_W;
    localparam WAIT_W = `WAIT_W;

    reg                    clk = 0;
    reg                    rst;
    reg  [N-1:0]           req;
    reg  [N*CNT_W-1:0]     occ_flat;
    reg  [N*WAIT_W-1:0]    wait_flat;
    reg                    update_en;

    wire [N-1:0] g_rr, g_occ, g_age;
    wire [2:0]   p_rr, p_occ, p_age;

    integer errors = 0, checks = 0;
    integer i;

    always #5 clk = ~clk;

    arb_rr u_rr (
        .clk(clk), .rst(rst), .req(req),
        .update_en(update_en), .ptr_load(1'b0), .ptr_in(3'd0),
        .grant(g_rr), .ptr_dbg(p_rr));

    arb_occ u_occ (
        .clk(clk), .rst(rst), .req(req), .occ_flat(occ_flat),
        .update_en(update_en), .ptr_load(1'b0), .ptr_in(3'd0),
        .grant(g_occ), .ptr_dbg(p_occ));

    arb_age u_age (
        .clk(clk), .rst(rst), .req(req),
        .occ_flat(occ_flat), .wait_flat(wait_flat),
        .update_en(update_en), .ptr_load(1'b0), .ptr_in(3'd0),
        .grant(g_age), .ptr_dbg(p_age));

    function integer winner;
        input [N-1:0] g;
        integer k;
        begin
            winner = -1;
            for (k = 0; k < N; k = k + 1)
                if (g[k]) winner = k;
        end
    endfunction

    task check;
        input            cond;
        input [8*60-1:0] name;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("  FAIL  t=%0t  %0s", $time, name);
                $display("        req=%05b  rr=%05b occ=%05b age=%05b",
                         req, g_rr, g_occ, g_age);
            end
        end
    endtask

    task show;
        input [8*64-1:0] label;
        integer k;
        begin
            $display("");
            $display("  %0s", label);
            $display("   port | req | occupancy | waiting | age priority");
            $display("   -----+-----+-----------+---------+-------------");
            for (k = 0; k < N; k = k + 1)
                $display("     %0d  |  %0d  |     %0d     |   %3d   |     %0d",
                         k, req[k],
                         occ_flat [k*CNT_W  +: CNT_W ],
                         wait_flat[k*WAIT_W +: WAIT_W],
                         wait_flat[k*WAIT_W +: WAIT_W]
                           + `ARB_AGE_W_OCC * occ_flat[k*CNT_W +: CNT_W]);
            $display("   -----+-----+-----------+---------+-------------");
            $display("     round-robin       -> port %0d", winner(g_rr));
            $display("     occupancy-aware   -> port %0d", winner(g_occ));
            $display("     age + congestion  -> port %0d", winner(g_age));
        end
    endtask

    task set_occ;
        input integer a, b, c, d, e;
        begin
            occ_flat = {d[CNT_W-1:0], d[CNT_W-1:0], c[CNT_W-1:0],
                        b[CNT_W-1:0], a[CNT_W-1:0]};
            occ_flat[0*CNT_W +: CNT_W] = a[CNT_W-1:0];
            occ_flat[1*CNT_W +: CNT_W] = b[CNT_W-1:0];
            occ_flat[2*CNT_W +: CNT_W] = c[CNT_W-1:0];
            occ_flat[3*CNT_W +: CNT_W] = d[CNT_W-1:0];
            occ_flat[4*CNT_W +: CNT_W] = e[CNT_W-1:0];
        end
    endtask

    task set_wait;
        input integer a, b, c, d, e;
        begin
            wait_flat[0*WAIT_W +: WAIT_W] = a[WAIT_W-1:0];
            wait_flat[1*WAIT_W +: WAIT_W] = b[WAIT_W-1:0];
            wait_flat[2*WAIT_W +: WAIT_W] = c[WAIT_W-1:0];
            wait_flat[3*WAIT_W +: WAIT_W] = d[WAIT_W-1:0];
            wait_flat[4*WAIT_W +: WAIT_W] = e[WAIT_W-1:0];
        end
    endtask

    task reset_all;
        begin
            rst = 1; update_en = 0;
            @(posedge clk); @(posedge clk);
            rst = 0;
            @(negedge clk);
        end
    endtask

    initial begin
        $display("");
        $display("==================================================");
        $display("  tb_arb_adaptive : three policies, same inputs");
        $display("==================================================");

        req = 0; occ_flat = 0; wait_flat = 0; update_en = 0;
        reset_all;

        //================================================ SCENARIO 1
        req = 5'b00111;
        set_occ (8, 1, 1, 0, 0);
        set_wait(0, 0, 0, 0, 0);
        #1;
        show("SCENARIO 1 : port 0 nearly full, nobody has waited");
        check(winner(g_rr)  == 0, "rr picks the first from the pointer");
        check(winner(g_occ) == 0, "occ picks the fullest buffer");
        check(winner(g_age) == 0, "age agrees - occupancy is the only signal");
        $display("   note: all three agree here. Occupancy and position");
        $display("         happen to point the same way.");
        @(posedge clk);

        //================================================ SCENARIO 2
        @(negedge clk);
        req = 5'b00111;
        set_occ (1, 8, 1, 0, 0);
        set_wait(0, 0, 0, 0, 0);
        #1;
        show("SCENARIO 2 : the FULLEST port is not the first in rotation");
        check(winner(g_rr)  == 0, "rr still takes port 0 - it is blind to fullness");
        check(winner(g_occ) == 1, "occ takes port 1, the fullest");
        check(winner(g_age) == 1, "age agrees via the congestion term");
        $display("   note: THIS is the MEDIUM-mode argument. Round-robin");
        $display("         serves the nearly-empty port while port 1 fills");
        $display("         toward backpressure.");
        @(posedge clk);

        //================================================ SCENARIO 3
        @(negedge clk);
        req = 5'b00111;
        set_occ (8, 1, 0, 0, 0);
        set_wait(0, 0, 250, 0, 0);
        #1;
        show("SCENARIO 3 : port 2 starved 250 cycles, buffer nearly empty");
        check(winner(g_occ) == 0, "occ ignores the starved port entirely");
        check(winner(g_age) == 2, "age serves the starved port");
        $display("   note: THIS is why the starvation override selects HIGH.");
        $display("         A starved port looks unimportant to every signal");
        $display("         except age - empty buffer, no contention. Only an");
        $display("         age-dominated policy will ever serve it.");
        @(posedge clk);

        //================================================ SCENARIO 4
        @(negedge clk);
        req = 5'b00011;
        set_occ (4, 0, 0, 0, 0);
        set_wait(100, 100, 0, 0, 0);
        #1;
        show("SCENARIO 4 : equal wait - congestion breaks the tie");
        check(winner(g_age) == 0, "age uses occupancy to break an equal wait");
        $display("   note: port 0 has 100 + 8*4 = 132, port 1 has 100.");
        $display("         Age leads, congestion decides near-ties.");
        @(posedge clk);

        //================================================ SCENARIO 5
        @(negedge clk);
        req = 5'b11111;
        set_occ (4, 4, 4, 4, 4);
        set_wait(10, 10, 10, 10, 10);
        #1;
        show("SCENARIO 5 : uniform traffic - every port identical");
        check(winner(g_rr) == winner(g_occ),
              "occ reduces exactly to round-robin");
        check(winner(g_rr) == winner(g_age),
              "age reduces exactly to round-robin");
        $display("   note: THE KEY RESULT. With equal occupancy and equal");
        $display("         wait there is nothing to discriminate on, so all");
        $display("         three make the same decision. That is why the");
        $display("         adaptive scheme should MATCH round-robin under");
        $display("         uniform traffic - claiming a gain there would be");
        $display("         the suspicious result, not the null one.");
        @(posedge clk);

        //================================================ SCENARIO 6
        @(negedge clk);
        req = 5'b00000;
        set_occ (8, 8, 8, 8, 8);
        set_wait(255, 255, 255, 255, 255);
        #1;
        check(g_rr  == 5'b0, "rr grants nothing when nobody asks");
        check(g_occ == 5'b0, "occ grants nothing when nobody asks");
        check(g_age == 5'b0, "age grants nothing when nobody asks");
        $display("");
        $display("  SCENARIO 6 : no requests - all three grant nothing");
        $display("   note: full buffers and maximum wait do not create a");
        $display("         request. Only a flit does.");
        @(posedge clk);

        //================================================ invariants
        @(negedge clk);
        req = 5'b10110;
        set_occ (3, 7, 2, 0, 5);
        set_wait(40, 5, 90, 0, 12);
        #1;
        show("INVARIANT CHECK : mixed state");
        check((g_rr  & ~req) == 5'b0, "rr never grants a non-requester");
        check((g_occ & ~req) == 5'b0, "occ never grants a non-requester");
        check((g_age & ~req) == 5'b0, "age never grants a non-requester");
        check(winner(g_occ) == 1, "occ picks port 1 (occupancy 7)");
        check(winner(g_age) == 2, "age picks port 2 (90 + 16 = 106)");

        //================================================ report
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
        #100000;
        $display("  FAIL  watchdog expired");
        $display("==========  TEST FAILED  ==========");
        $finish;
    end

endmodule
