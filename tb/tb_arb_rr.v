//==========================================================================
//  tb_arb_rr.v  -  round-robin arbiter
//
//  Prints the grant decisions so the rotation is visible, and checks the
//  four invariants that define a correct arbiter:
//
//    1. at most one grant       (a link carries one flit per cycle)
//    2. grant is a subset of req (never grant a port that did not ask)
//    3. someone asking means someone is granted (no idle cycles wasted)
//    4. service is equal over time (fairness)
//
//  Ends with a 100-cycle fairness measurement, which is the result to show.
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_arb_rr;

    localparam N = `N_PORTS;

    reg            clk = 0;
    reg            rst;
    reg  [N-1:0]   req;
    reg            update_en;
    wire [N-1:0]   grant;
    wire [2:0]     ptr_dbg;

    integer errors = 0, checks = 0;
    integer i, c, ones, win, prev;
    integer seen [0:N-1];
    integer served [0:N-1];

    always #5 clk = ~clk;

    //  ptr_load / ptr_in were added so arb_select can keep all three
    //  policies' pointers in step. Here they are tied off: this test
    //  exercises the arbiter standing alone, using its own pointer.
    //  Leaving them unconnected makes them float, which makes the scan
    //  index unknown and the grant permanently zero.
    arb_rr dut (
        .clk(clk), .rst(rst),
        .req(req), .update_en(update_en),
        .ptr_load(1'b0), .ptr_in(3'd0),
        .grant(grant), .ptr_dbg(ptr_dbg)
    );

    task check;
        input            cond;
        input [8*56-1:0] name;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("  FAIL  t=%0t  %0s   req=%05b grant=%05b ptr=%0d",
                         $time, name, req, grant, ptr_dbg);
            end
        end
    endtask

    // the four invariants, checked on whatever is on the bus right now
    task check_invariants;
        integer k, g;
        begin
            g = 0;
            for (k = 0; k < N; k = k + 1) g = g + grant[k];
            check(g <= 1, "at most one grant");
            check((grant & ~req) == {N{1'b0}}, "grant is a subset of req");
            if (|req) check(g == 1, "a request exists, so a grant must exist");
            else      check(g == 0, "no request, no grant");
        end
    endtask

    function integer winner;
        input [N-1:0] g;
        integer k;
        begin
            winner = -1;
            for (k = 0; k < N; k = k + 1)
                if (g[k]) winner = k;
        end
    endfunction

    task step;                       // one cycle with the current stimulus
        begin
            @(negedge clk);
            #1;
            check_invariants;
            @(posedge clk);
        end
    endtask

    initial begin
        $display("");
        $display("==================================================");
        $display("  tb_arb_rr : round-robin arbitration, one output");
        $display("==================================================");

        rst = 1; req = 0; update_en = 1;
        @(posedge clk); @(posedge clk);
        rst = 0; @(negedge clk);

        //============================================= 1. no request
        req = 5'b00000; #1;
        check_invariants;
        check(grant == 5'b00000, "idle: no grant when nobody asks");
        @(posedge clk);

        //============================================= 2. lone requester
        $display("");
        $display("  A lone requester always wins, whatever the pointer:");
        for (i = 0; i < N; i = i + 1) begin
            @(negedge clk);
            req = (5'b00001 << i); #1;
            check(grant == req, "lone requester is granted");
            $display("    req=%05b  ->  grant=%05b   (ptr was %0d)",
                     req, grant, ptr_dbg);
            @(posedge clk);
        end

        //============================================= 3. strict rotation
        // The property is that each grant moves to the NEXT port, wrapping.
        // Do not anchor to an absolute starting port: the phase depends on
        // how many cycles elapsed since reset, which is not part of the spec.
        $display("");
        $display("  All five requesting every cycle - priority must rotate:");
        rst = 1; @(posedge clk); @(negedge clk); rst = 0;
        req = 5'b11111;
        prev = -1;
        for (i = 0; i < N; i = i + 1) seen[i] = 0;
        for (c = 0; c < 10; c = c + 1) begin
            @(negedge clk); #1;
            check_invariants;
            win = winner(grant);
            $display("    cycle %2d   ptr=%0d   grant=%05b   -> port %0d",
                     c, ptr_dbg, grant, win);
            if (prev >= 0)
                check(win == ((prev + 1) % N),
                      "each grant moves to the next port, wrapping");
            if (c < N) seen[win] = seen[win] + 1;
            prev = win;
            @(posedge clk);
        end
        // over any five consecutive cycles every port must be served once
        for (i = 0; i < N; i = i + 1)
            check(seen[i] == 1, "all five ports served in five cycles");

        //============================================= 4. skipping
        $display("");
        $display("  Non-requesters are skipped, and the search wraps:");
        rst = 1; @(posedge clk); @(negedge clk); rst = 0;
        // pointer is 0; only ports 2 and 4 ask -> 2 wins
        req = 5'b10100; #1;
        check(winner(grant) == 2, "from ptr 0 the first requester is port 2");
        $display("    ptr=%0d  req=%05b  -> port %0d", ptr_dbg, req, winner(grant));
        @(posedge clk); @(negedge clk);
        // pointer is now 3; ports 2 and 4 still ask -> 4 wins
        #1;
        check(winner(grant) == 4, "from ptr 3 the next requester is port 4");
        $display("    ptr=%0d  req=%05b  -> port %0d", ptr_dbg, req, winner(grant));
        @(posedge clk); @(negedge clk);
        // pointer wrapped to 0; port 2 wins again
        #1;
        check(winner(grant) == 2, "search wrapped past the end back to port 2");
        $display("    ptr=%0d  req=%05b  -> port %0d", ptr_dbg, req, winner(grant));
        @(posedge clk);

        //============================================= 5. update_en
        $display("");
        $display("  The pointer only moves when update_en is high:");
        rst = 1; @(posedge clk); @(negedge clk); rst = 0;
        req = 5'b11111; update_en = 0;
        repeat (3) @(posedge clk);
        @(negedge clk); #1;
        check(ptr_dbg == 0, "pointer holds while update_en is low");
        $display("    after 3 cycles with update_en=0, ptr=%0d", ptr_dbg);
        update_en = 1;
        @(posedge clk); @(negedge clk); #1;
        check(ptr_dbg == 1, "pointer advances once update_en is high");
        $display("    after 1 cycle with update_en=1, ptr=%0d", ptr_dbg);

        //============================================= 6. fairness
        $display("");
        $display("  Fairness: 100 cycles with all five requesting");
        rst = 1; @(posedge clk); @(negedge clk); rst = 0;
        for (i = 0; i < N; i = i + 1) served[i] = 0;
        req = 5'b11111; update_en = 1;
        for (c = 0; c < 100; c = c + 1) begin
            @(negedge clk); #1;
            win = winner(grant);
            if (win >= 0) served[win] = served[win] + 1;
            @(posedge clk);
        end
        $display("");
        $display("    port | times served");
        $display("    -----+-------------");
        for (i = 0; i < N; i = i + 1) begin
            $display("      %0d  |     %0d", i, served[i]);
            check(served[i] == 20, "each port served exactly 20 times in 100");
        end
        $display("");
        $display("    Equal service with no traffic information at all.");
        $display("    That is why round-robin is a hard baseline, not a strawman.");

        //============================================= 7. no starvation
        $display("");
        $display("  Starvation freedom: port 3 asks while 0,1,2 also ask");
        rst = 1; @(posedge clk); @(negedge clk); rst = 0;
        req = 5'b01111; update_en = 1;
        for (i = 0; i < N; i = i + 1) served[i] = 0;
        for (c = 0; c < 40; c = c + 1) begin
            @(negedge clk); #1;
            win = winner(grant);
            if (win >= 0) served[win] = served[win] + 1;
            @(posedge clk);
        end
        check(served[3] >= 9, "port 3 is served repeatedly, never starved");
        check(served[4] == 0, "port 4 never asked, so was never granted");
        $display("    port 3 served %0d times in 40 cycles (never starved)",
                 served[3]);

        //============================================= report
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
        #200000;
        $display("  FAIL  watchdog expired");
        $display("==========  TEST FAILED  ==========");
        $finish;
    end

endmodule
