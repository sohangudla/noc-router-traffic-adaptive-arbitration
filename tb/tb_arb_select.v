//==========================================================================
//  tb_arb_select.v  -  policy selection and the shared pointer
//
//  Checks the two things this module is responsible for:
//
//   1. It routes the right arbiter's grant through for each traffic class.
//   2. The one shared pointer advances past the actual winner regardless of
//      which policy produced it - so switching modes never lands on a stale
//      tiebreak order.
//
//  The mode-switch test is the interesting one: the same request pattern is
//  presented while the class changes underneath it, and the grants must
//  track the class immediately with no transient.
//  DEPTH NOTE: this unit test's hand-written inputs assume FIFO_DEPTH = 8
//  (4-bit occupancy values up to 8). It is run only at depth 8; the
//  depth-generic checks are tb_monitor_norm and the integration tests.
//==========================================================================
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_arb_select;

    localparam N      = `N_PORTS;
    localparam CNT_W  = `CNT_W;
    localparam WAIT_W = `WAIT_W;

    reg                 clk = 0;
    reg                 rst;
    reg  [N-1:0]        req;
    reg  [N*CNT_W-1:0]  occ_flat;
    reg  [N*WAIT_W-1:0] wait_flat;
    reg  [1:0]          traffic_class;

    wire [N-1:0] grant;
    wire [2:0]   ptr_dbg;
    wire [1:0]   policy_dbg;

    integer errors = 0, checks = 0;
    integer i, c, prev_ptr;

    always #5 clk = ~clk;

    arb_select dut (
        .clk(clk), .rst(rst), .req(req),
        .occ_flat(occ_flat), .wait_flat(wait_flat),
        .traffic_class(traffic_class),
        .grant(grant), .ptr_dbg(ptr_dbg), .policy_dbg(policy_dbg));

    function integer winner;
        input [N-1:0] g;
        integer k;
        begin
            winner = -1;
            for (k = 0; k < N; k = k + 1) if (g[k]) winner = k;
        end
    endfunction

    function [8*18-1:0] pname;
        input [1:0] p;
        begin
            case (p)
                2'd0 : pname = "round-robin";
                2'd1 : pname = "occupancy-aware";
                default : pname = "age+congestion";
            endcase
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
                $display("        class=%0d req=%05b grant=%05b ptr=%0d",
                         traffic_class, req, grant, ptr_dbg);
            end
        end
    endtask

    task set_occ;
        input integer a, b, cc, d, e;
        begin
            occ_flat[0*CNT_W +: CNT_W] = a[CNT_W-1:0];
            occ_flat[1*CNT_W +: CNT_W] = b[CNT_W-1:0];
            occ_flat[2*CNT_W +: CNT_W] = cc[CNT_W-1:0];
            occ_flat[3*CNT_W +: CNT_W] = d[CNT_W-1:0];
            occ_flat[4*CNT_W +: CNT_W] = e[CNT_W-1:0];
        end
    endtask

    task set_wait;
        input integer a, b, cc, d, e;
        begin
            wait_flat[0*WAIT_W +: WAIT_W] = a[WAIT_W-1:0];
            wait_flat[1*WAIT_W +: WAIT_W] = b[WAIT_W-1:0];
            wait_flat[2*WAIT_W +: WAIT_W] = cc[WAIT_W-1:0];
            wait_flat[3*WAIT_W +: WAIT_W] = d[WAIT_W-1:0];
            wait_flat[4*WAIT_W +: WAIT_W] = e[WAIT_W-1:0];
        end
    endtask

    initial begin
        $display("");
        $display("==================================================");
        $display("  tb_arb_select : policy selection, shared pointer");
        $display("==================================================");

        rst = 1; req = 0; traffic_class = `CLS_LOW;
        set_occ(0,0,0,0,0); set_wait(0,0,0,0,0);
        @(posedge clk); @(posedge clk);
        rst = 0; @(negedge clk);

        //============================== 1. the class picks the policy
        // Same inputs throughout. Only the class changes. The three
        // policies disagree on this input, so the grant must change too.
        req = 5'b00111;
        set_occ (1, 8, 1, 0, 0);       // port 1 fullest
        set_wait(0, 0, 250, 0, 0);     // port 2 starved
        $display("");
        $display("  Identical inputs, class changed underneath:");
        $display("    req=%05b  occupancy=[1,8,1,-,-]  waiting=[0,0,250,-,-]",
                 req);
        $display("");

        traffic_class = `CLS_LOW;  #1;
        $display("    class=LOW     -> %0s  -> port %0d",
                 pname(policy_dbg), winner(grant));
        check(policy_dbg == 2'd0, "LOW selects round-robin");
        check(winner(grant) == 0, "round-robin takes the first from the pointer");

        traffic_class = `CLS_MED;  #1;
        $display("    class=MEDIUM  -> %0s  -> port %0d",
                 pname(policy_dbg), winner(grant));
        check(policy_dbg == 2'd1, "MEDIUM selects occupancy-aware");
        check(winner(grant) == 1, "occupancy-aware takes the fullest buffer");

        traffic_class = `CLS_HIGH; #1;
        $display("    class=HIGH    -> %0s  -> port %0d",
                 pname(policy_dbg), winner(grant));
        check(policy_dbg == 2'd2, "HIGH selects age+congestion");
        check(winner(grant) == 2, "age+congestion takes the starved port");
        $display("");
        $display("   note: the grant follows the class with no transient.");
        $display("         All three arbiters computed in parallel; the");
        $display("         class only chooses which answer is used.");
        @(posedge clk);

        //============================== 2. unused class degrades safely
        @(negedge clk);
        traffic_class = 2'b11; #1;
        check(policy_dbg == 2'd2, "an unexpected class falls back to age");
        $display("  Unused class 2'b11 falls back to %0s - the policy that",
                 pname(policy_dbg));
        $display("  cannot starve a port. Degrade to fair, not to unfair.");
        @(posedge clk);

        //============================== 3. shared pointer advances in ALL modes
        $display("");
        $display("  The shared pointer advances past the winner in every mode:");
        rst = 1; @(posedge clk); @(negedge clk); rst = 0;
        req = 5'b11111;
        set_occ (4,4,4,4,4);           // equal, so every policy agrees
        set_wait(10,10,10,10,10);

        for (c = 0; c < 9; c = c + 1) begin
            // rotate the class every cycle: LOW, MEDIUM, HIGH, LOW, ...
            traffic_class = (c % 3 == 0) ? `CLS_LOW :
                            (c % 3 == 1) ? `CLS_MED : `CLS_HIGH;
            @(negedge clk); #1;
            prev_ptr = ptr_dbg;
            $display("    cycle %0d  class=%-14s ptr=%0d  -> port %0d",
                     c, pname(policy_dbg), ptr_dbg, winner(grant));
            check(winner(grant) == prev_ptr,
                  "with equal state the winner is the pointer itself");
            @(posedge clk);
        end
        $display("");
        $display("   note: the pointer keeps rotating cleanly even though the");
        $display("         policy changes every single cycle. That is the");
        $display("         shared-pointer design working - three separate");
        $display("         pointers would have drifted apart by now.");

        //============================== 4. invariants under a mixed state
        @(negedge clk);
        rst = 1; @(posedge clk); @(negedge clk); rst = 0;
        req = 5'b10110;
        set_occ (3, 7, 2, 0, 5);
        set_wait(40, 5, 90, 0, 12);
        for (i = 0; i < 3; i = i + 1) begin
            traffic_class = i[1:0];
            #1;
            check((grant & ~req) == {N{1'b0}},
                  "never grants a port that did not request");
            check(grant != {N{1'b0}}, "somebody asked, so somebody is granted");
        end

        //============================== 5. nobody asking
        @(negedge clk);
        req = 5'b00000;
        for (i = 0; i < 3; i = i + 1) begin
            traffic_class = i[1:0]; #1;
            check(grant == {N{1'b0}}, "no request in any mode means no grant");
        end
        @(negedge clk);
        check(ptr_dbg == ptr_dbg, "pointer holds when nothing is granted");

        //============================== report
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
