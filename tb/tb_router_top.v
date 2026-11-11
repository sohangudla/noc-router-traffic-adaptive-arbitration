//==========================================================================
//  tb_router_top.v  -  the complete router, end to end
//
//  A SCOREBOARD testbench. Instead of looking at the outputs at one chosen
//  instant, a monitor records every flit that leaves, which port it left
//  by, and when. The checks then examine that record.
//
//  This matters because out_valid is a one-cycle pulse: the router has two
//  pipeline stages, so a flit appears on its output exactly one cycle and
//  is gone. Sampling at a fixed delay is fragile and breaks the moment the
//  pipeline depth changes. Recording everything does not.
//
//  Router position is (1,1), so all four directions are reachable.
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_router_top;

    localparam N      = `N_PORTS;
    localparam DATA_W = `DATA_W;
    localparam CNT_W  = `CNT_W;
    localparam MAXLOG = 256;

    reg                     clk = 0, rst;
    reg  [`COORD_W-1:0]     cur_x = 2'd1, cur_y = 2'd1;
    reg  [N-1:0]            in_valid;
    reg  [N*DATA_W-1:0]     in_flit;
    wire [N-1:0]            in_ready;
    wire [N-1:0]            out_valid;
    wire [N*DATA_W-1:0]     out_flit;
    reg  [N-1:0]            out_ready;
    wire [`SCORE_W-1:0]     agg_score;
    wire [`CLASS_W-1:0]     traffic_class;
    wire                    override_hit;
    wire [N-1:0]            proto_err;
    wire [N*CNT_W-1:0]      occ_flat;

    integer errors = 0, checks = 0;
    integer refused;
    integer i, j, c, n;

    always #5 clk = ~clk;

    router_top dut (
        .clk(clk), .rst(rst), .cur_x(cur_x), .cur_y(cur_y),
        .in_valid(in_valid), .in_flit(in_flit), .in_ready(in_ready),
        .out_valid(out_valid), .out_flit(out_flit), .out_ready(out_ready),
        .agg_score(agg_score), .traffic_class(traffic_class),
        .override_hit(override_hit), .proto_err(proto_err),
        .occ_flat(occ_flat));

    //====================================================================
    //  SCOREBOARD
    //====================================================================
    integer           accepted = 0;          // writes the router took
    integer           delivered = 0;         // flits that left
    reg [DATA_W-1:0]  log_flit [0:MAXLOG-1];
    integer           log_port [0:MAXLOG-1];
    integer           log_time [0:MAXLOG-1];

    // count only the writes the router actually accepted
    always @(posedge clk) if (!rst)
        for (i = 0; i < N; i = i + 1)
            if (in_valid[i] && in_ready[i])
                accepted = accepted + 1;

    // record every flit that leaves, whenever it leaves
    always @(posedge clk) if (!rst)
        for (i = 0; i < N; i = i + 1)
            if (out_valid[i] && delivered < MAXLOG) begin
                log_flit[delivered] = out_flit[i*DATA_W +: DATA_W];
                log_port[delivered] = i;
                log_time[delivered] = $time;
                delivered = delivered + 1;
            end

    function [8*6-1:0] pname;
        input integer p;
        begin
            case (p)
                0: pname="N"; 1: pname="S"; 2: pname="E";
                3: pname="W"; 4: pname="L"; default: pname="?";
            endcase
        end
    endfunction

    task check;
        input            cond;
        input [8*58-1:0] name;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("  FAIL  t=%0t  %0s", $time, name);
            end
        end
    endtask

    // search the record for a payload; returns the port it left by, or -1
    function integer port_of;
        input [25:0] payload;
        integer k;
        begin
            port_of = -1;
            for (k = 0; k < delivered; k = k + 1)
                if (log_flit[k][25:0] === payload) port_of = log_port[k];
        end
    endfunction

    // how many flits left in the same cycle as entry k
    function integer same_cycle_count;
        input integer t;
        integer k, cnt;
        begin
            cnt = 0;
            for (k = 0; k < delivered; k = k + 1)
                if (log_time[k] == t) cnt = cnt + 1;
            same_cycle_count = cnt;
        end
    endfunction

    task show_log;
        input integer from;
        input [8*44-1:0] label;
        integer k;
        begin
            $display("");
            $display("  %0s", label);
            $display("    flit       left by   at");
            $display("    ---------  -------   --------");
            for (k = from; k < delivered; k = k + 1)
                $display("    %08h   %0s         %0t",
                         log_flit[k], pname(log_port[k]), log_time[k]);
        end
    endtask

    task inject;                       // present one flit for one cycle
        input integer p;
        input [1:0]   dx, dy;
        input [25:0]  payload;
        begin
            in_valid[p] = 1'b1;
            in_flit[p*DATA_W +: DATA_W] = {`FT_SINGLE, dx, dy, payload};
        end
    endtask

    task settle;                       // let the pipeline drain
        input integer cycles;
        begin
            in_valid = 0;
            repeat (cycles) @(posedge clk);
            @(negedge clk);
        end
    endtask

    integer mark;

    initial begin
        $display("");
        $display("======================================================");
        $display("  tb_router_top : the complete router");
        $display("  router position = (%0d,%0d)", cur_x, cur_y);
        $display("======================================================");

        rst = 1; in_valid = 0; in_flit = 0; out_ready = {N{1'b1}};
        @(posedge clk); @(posedge clk);
        rst = 0; @(negedge clk);

        //================================ 1. one flit, one hop
        mark = delivered;
        inject(4, 2'd3, 2'd1, 26'h1AAAAA);   // Local -> (3,1), so EAST
        @(posedge clk); settle(6);
        show_log(mark, "ONE FLIT : Local, addressed to (3,1)");
        check(delivered == mark + 1, "exactly one flit came out");
        check(port_of(26'h1AAAAA) == `DIR_E,
              "a flit for (3,1) leaves this router by EAST");
        $display("");
        $display("   Our X is 1, the destination X is 3, so it must go east.");

        //================================ 2. four directions at once
        mark = delivered;
        inject(4, 2'd3, 2'd1, 26'h000001);   // east
        inject(0, 2'd0, 2'd1, 26'h000002);   // west
        inject(1, 2'd1, 2'd3, 26'h000003);   // north
        inject(2, 2'd1, 2'd0, 26'h000004);   // south
        @(posedge clk); settle(8);
        show_log(mark, "FOUR FLITS, FOUR DIFFERENT EXITS");
        check(delivered == mark + 4, "all four came out");
        check(port_of(26'h000001) == `DIR_E, "flit 1 left by EAST");
        check(port_of(26'h000002) == `DIR_W, "flit 2 left by WEST");
        check(port_of(26'h000003) == `DIR_N, "flit 3 left by NORTH");
        check(port_of(26'h000004) == `DIR_S, "flit 4 left by SOUTH");
        check(same_cycle_count(log_time[mark]) == 4,
              "all four left in the SAME cycle");
        $display("");
        $display("   Four transfers in one cycle, no waiting. This is why");
        $display("   the crossbar is five by five.");

        //================================ 3. two inputs, one exit
        mark = delivered;
        inject(0, 2'd3, 2'd1, 26'h0000AA);   // North -> east
        inject(1, 2'd3, 2'd1, 26'h0000BB);   // South -> east
        @(posedge clk); settle(10);
        show_log(mark, "TWO INPUTS BOTH WANT EAST");
        check(delivered == mark + 2, "both flits eventually came out");
        check(port_of(26'h0000AA) == `DIR_E, "the first left by EAST");
        check(port_of(26'h0000BB) == `DIR_E, "the second left by EAST");
        check(log_time[mark] != log_time[mark+1],
              "they left in DIFFERENT cycles - one exit, one at a time");
        $display("");
        $display("   The loser was not dropped. It waited and went next.");

        //================================ 4. arrival
        mark = delivered;
        inject(0, 2'd1, 2'd1, 26'h00CAFE);   // destination is this node
        @(posedge clk); settle(6);
        show_log(mark, "A FLIT ADDRESSED TO THIS ROUTER");
        check(port_of(26'h00CAFE) == `DIR_L,
              "it is delivered to the LOCAL port, not forwarded");

        //================================ 5. backpressure
        settle(6);
        out_ready[`DIR_E] = 1'b0;            // block the east link
        //  The source obeys the handshake: it offers a flit only while
        //  in_ready is high (Phase 2: ready = room for two more, B3).
        refused = 0;
        for (c = 0; c < `FIFO_DEPTH + 2; c = c + 1) begin    // more than fit
            if (in_ready[4]) inject(4, 2'd3, 2'd1, 26'h020000 + c);
            else             refused = refused + 1;
            @(posedge clk); @(negedge clk);
            in_valid = 0;
        end
        @(negedge clk);
        check(in_ready[4] === 1'b0,
              "a nearly full buffer deasserts ready instead of dropping");
        check(occ_flat[4*CNT_W +: CNT_W] == `FIFO_DEPTH - 1,
              "a same-cycle source fills the buffer to DEPTH-1");
        check(refused == 3, "the rest were held back");
        $display("");
        $display("  BACKPRESSURE : east link blocked, Local buffer filled");
        $display("      in_ready for Local = %0b  - upstream must stop sending",
                 in_ready[4]);
        $display("      flits held         = %0d", occ_flat[4*CNT_W +: CNT_W]);

        mark = delivered;
        out_ready = {N{1'b1}};               // release it
        settle(40);
        check(occ_flat[4*CNT_W +: CNT_W] == 0,
              "once the link frees, the queue drains completely");
        check(delivered == mark + `FIFO_DEPTH - 1, "all held flits came out");
        $display("      after release      : %0d still held, %0d delivered",
                 occ_flat[4*CNT_W +: CNT_W], delivered - mark);

        //================================ 6. nothing lost
        settle(20);
        $display("");
        $display("  FLIT ACCOUNTING");
        $display("      accepted by router : %0d", accepted);
        $display("      delivered          : %0d", delivered);
        check(delivered == accepted,
              "every flit the router accepted was delivered");
        $display("");
        $display("   Note this counts flits the router ACCEPTED. The %0d", refused);
        $display("   held back while ready was low were never offered -");
        $display("   that is backpressure, not loss.");

        //================================ 7. protocol
        check(proto_err === {N{1'b0}}, "no protocol errors during the run");

        //================================ report
        $display("");
        $display("======================================================");
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0) $display("  ==========  TEST PASSED  ==========");
        else             $display("  ==========  TEST FAILED  ==========");
        $display("======================================================");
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
