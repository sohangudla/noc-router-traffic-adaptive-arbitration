//==========================================================================
//  tb_ctrl_chain.v  -  THE CONTROL PATH, END TO END
//
//  Every other testbench exercises one module with hand-written inputs.
//  This one wires the verified modules together and pushes REAL FLITS in,
//  so each stage is driven by the stage before it:
//
//     5 x fifo_ce  ->  5 x port_route  ->  req_gen
//                            |                |
//                            +----------------+--> traffic_monitor
//                                                        |
//                                                   classifier
//
//  There is no arbiter and no crossbar in this chain yet, so rd_en is tied
//  low and nothing is ever granted. That is not a limitation for the
//  demonstration - it is what makes it legible. Flits accumulate, the
//  buffers fill, the waiting counters climb, and the router escalates
//  LOW -> MEDIUM -> HIGH on its own. Then, at WAIT_PANIC, the starvation
//  override fires.
//
//  This router sits at (0,1) in the mesh.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_ctrl_chain;

    localparam N      = `N_PORTS;
    localparam DATA_W = `DATA_W;
    localparam CNT_W  = `CNT_W;
    localparam WAIT_W = `WAIT_W;
    localparam CONT_W = `CONT_W;
    localparam SCORE_W= `SCORE_W;
    localparam DIR_W  = `NOC_DIR_W;

    localparam [1:0] CUR_X = 2'd0;
    localparam [1:0] CUR_Y = 2'd1;

    reg clk = 0, rst;
    always #5 clk = ~clk;

    reg  [N-1:0]        wr_en;
    reg  [N*DATA_W-1:0] din_flat;

    wire [N*DATA_W-1:0] head_flat;
    wire [N-1:0]        head_valid;
    wire [N*CNT_W-1:0]  count_flat;
    wire [N-1:0]        full, empty;
    wire [N*DIR_W-1:0]  dir_flat;
    wire [N-1:0]        dir_valid;
    wire [N*N-1:0]      request_matrix;
    wire [N*CNT_W-1:0]  occ_flat;
    wire [N*WAIT_W-1:0] wait_flat;
    wire [N*CONT_W-1:0] cont_flat;
    wire [N*SCORE_W-1:0]score_flat;
    wire [N-1:0]        starved;
    wire [SCORE_W-1:0]  agg_score;
    wire [1:0]          traffic_class;
    wire                override_hit;

    integer errors = 0, checks = 0;
    integer c;

    // ---- five input ports: buffer + routing ---------------------------
    genvar g;
    generate
        for (g = 0; g < N; g = g + 1) begin : gp
            fifo_ce u_fifo (
                .clk(clk), .rst(rst),
                .wr_en(wr_en[g]), .din(din_flat[g*DATA_W +: DATA_W]),
                .rd_en(1'b0),                    // no arbiter yet
                .dout(), .count(count_flat[g*CNT_W +: CNT_W]),
                .empty(empty[g]), .full(full[g]), .ce_active(),
                .head_flit(head_flat[g*DATA_W +: DATA_W]),
                .head_valid(head_valid[g]));

            port_route u_rt (
                .clk(clk), .rst(rst),
                .flit_valid(head_valid[g]),
                .flit_taken(1'b0),            // no arbiter here: nothing leaves
                .flit(head_flat[g*DATA_W +: DATA_W]),
                .cur_x(CUR_X), .cur_y(CUR_Y),
                .dir(dir_flat[g*DIR_W +: DIR_W]),
                .dir_valid(dir_valid[g]), .proto_err());
        end
    endgenerate

    req_gen u_req (.dir_flat(dir_flat), .dir_valid(dir_valid),
                   .request_matrix(request_matrix));

    traffic_monitor u_mon (
        .clk(clk), .rst(rst),
        .count_flat(count_flat), .request_matrix(request_matrix),
        .grant({N{1'b0}}),                       // nothing is ever granted
        .occ_flat(occ_flat), .wait_flat(wait_flat), .cont_flat(cont_flat),
        .score_flat(score_flat), .starved(starved));

    classifier u_cls (.score_flat(score_flat), .starved(starved),
                      .agg_score(agg_score), .traffic_class(traffic_class),
                      .override_hit(override_hit));

    // ---- helpers ------------------------------------------------------
    function [8*6-1:0] pname;
        input integer p;
        begin
            case (p)
                0: pname="N"; 1: pname="S"; 2: pname="E";
                3: pname="W"; 4: pname="L"; default: pname="?";
            endcase
        end
    endfunction

    function [8*6-1:0] dname;
        input [DIR_W-1:0] d;
        begin
            case (d)
                `DIR_N: dname="NORTH"; `DIR_S: dname="SOUTH";
                `DIR_E: dname="EAST";  `DIR_W: dname="WEST";
                `DIR_L: dname="LOCAL"; default: dname="-";
            endcase
        end
    endfunction

    function [8*8-1:0] cname;
        input [1:0] cc;
        begin
            case (cc)
                `CLS_LOW: cname="LOW"; `CLS_MED: cname="MEDIUM";
                default:  cname="HIGH";
            endcase
        end
    endfunction

    task check;
        input            cond;
        input [8*56-1:0] name;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("  FAIL  t=%0t  %0s", $time, name);
            end
        end
    endtask

    task show_ports;
        integer p;
        begin
            $display("");
            $display("   port | buffered | head flit  | direction | requests | waited | contention | score");
            $display("   -----+----------+------------+-----------+----------+--------+------------+------");
            for (p = 0; p < N; p = p + 1) begin
                if (head_valid[p])
                    $display("     %0s   |    %0d     | %08h   |   %-6s  |    %0d     |  %3d   |     %0d      |  %3d",
                             pname(p), count_flat[p*CNT_W +: CNT_W],
                             head_flat[p*DATA_W +: DATA_W],
                             dname(dir_flat[p*DIR_W +: DIR_W]),
                             dir_valid[p],
                             wait_flat[p*WAIT_W +: WAIT_W],
                             cont_flat[p*CONT_W +: CONT_W],
                             score_flat[p*SCORE_W +: SCORE_W]);
                else
                    $display("     %0s   |    %0d     |    ----    |     -     |    0     |  %3d   |     %0d      |  %3d",
                             pname(p), count_flat[p*CNT_W +: CNT_W],
                             wait_flat[p*WAIT_W +: WAIT_W],
                             cont_flat[p*CONT_W +: CONT_W],
                             score_flat[p*SCORE_W +: SCORE_W]);
            end
            $display("   -----+----------+------------+-----------+----------+--------+------------+------");
            $display("   router traffic class = %0s   (aggregate score %0d)%0s",
                     cname(traffic_class), agg_score,
                     override_hit ? "   <-- STARVATION OVERRIDE" : "");
        end
    endtask

    task push;                          // inject one flit into port p
        input integer p;
        input [1:0]   dx, dy;
        begin
            wr_en[p] = 1'b1;
            din_flat[p*DATA_W +: DATA_W] = {`FT_SINGLE, dx, dy, 26'h0};
        end
    endtask

    initial begin
        $display("");
        $display("======================================================");
        $display("  tb_ctrl_chain : the control path, end to end");
        $display("  router position = (%0d,%0d)", CUR_X, CUR_Y);
        $display("======================================================");
        $display("");
        $display("  Real flits are injected into the input buffers. Each");
        $display("  stage below is driven by the stage before it - nothing");
        $display("  in this simulation is hand-written except the flits.");
        $display("");
        $display("  There is no arbiter yet, so nothing is ever dequeued.");
        $display("  Watch the router notice, and escalate on its own.");

        rst = 1; wr_en = 0; din_flat = 0;
        @(posedge clk); @(posedge clk);
        rst = 0; @(negedge clk);

        //=============================== one flit, Local -> (2,1)
        push(4, 2'd2, 2'd1);
        @(posedge clk); @(negedge clk);
        wr_en = 0;
        #1;
        $display("");
        $display("  ---- CYCLE 1 : one flit injected at Local, for node (2,1) ----");
        show_ports;
        check(dir_flat[4*DIR_W +: DIR_W] === `DIR_E,
              "Local flit for (2,1) routes EAST from x=0");
        check(request_matrix[4*N + `DIR_E] === 1'b1,
              "the request matrix records Local wanting EAST");
        check(traffic_class === `CLS_LOW, "one flit is LOW traffic");
        $display("");
        $display("   dest X 2 is greater than our X 0, so the flit must go EAST.");
        $display("   That decision became bit %0d of the request matrix.", 4*N + `DIR_E);

        //=============================== a second flit wanting the same output
        @(negedge clk);
        push(0, 2'd3, 2'd1);
        @(posedge clk); @(negedge clk);
        wr_en = 0; #1;
        $display("");
        $display("  ---- CYCLE 2 : North also injects, for node (3,1) ----");
        show_ports;
        check(dir_flat[0*DIR_W +: DIR_W] === `DIR_E, "North flit also routes EAST");
        check(cont_flat[4*CONT_W +: CONT_W] == 2,
              "contention on EAST is now 2");
        $display("");
        $display("   Two inputs now want EAST. Neither module was told this -");
        $display("   the contention count fell out of the request matrix.");

        //=============================== the other two directions
        @(negedge clk);
        push(3, 2'd0, 2'd3);
        @(posedge clk); @(negedge clk);
        wr_en = 0;
        @(negedge clk);
        push(2, 2'd0, 2'd1);
        @(posedge clk); @(negedge clk);
        wr_en = 0; #1;
        $display("");
        $display("  ---- CYCLE 4 : West injects for (0,3), East injects for (0,1) ----");
        show_ports;
        check(dir_flat[3*DIR_W +: DIR_W] === `DIR_N,
              "West flit for (0,3): X matches, so it goes NORTH");
        check(dir_flat[2*DIR_W +: DIR_W] === `DIR_L,
              "East flit for (0,1): it has arrived, so LOCAL");
        $display("");
        $display("   Four ports active, three different output directions.");
        $display("   The class has begun to rise as the buffers fill.");

        //=============================== keep injecting until full
        for (c = 0; c < `FIFO_DEPTH; c = c + 1) begin     // fill to DEPTH
            @(negedge clk);
            push(4, 2'd2, 2'd1); push(0, 2'd3, 2'd1);
            push(3, 2'd0, 2'd3); push(2, 2'd0, 2'd1);
            @(posedge clk); @(negedge clk);
            wr_en = 0;
        end
        #1;
        $display("");
        $display("  ---- BUFFERS NOW FULL ----");
        show_ports;
        check(traffic_class === `CLS_HIGH,
              "full buffers with contention classify as HIGH");
        check(override_hit === 1'b0,
              "the class reached HIGH on score alone, not the override");
        $display("");
        $display("   HIGH was reached on the weighted score alone. The");
        $display("   starvation override has NOT fired - these two");
        $display("   mechanisms are independent.");

        //=============================== run on to the override
        repeat (`WAIT_MAX + 40) @(posedge clk);
        @(negedge clk); #1;
        $display("");
        $display("  ---- WELL PAST %0d CYCLES WITHOUT SERVICE ----", `WAIT_PANIC);
        show_ports;
        check(starved[4] === 1'b1, "Local port is flagged as starved");
        check(override_hit === 1'b1, "the starvation override has now fired");
        check(traffic_class === `CLS_HIGH, "the class is HIGH");
        check(wait_flat[4*WAIT_W +: WAIT_W] == `WAIT_MAX,
              "the waiting counter has saturated and holds at WAIT_MAX");
        $display("");
        $display("   Every waiting counter has saturated at %0d and holds -", `WAIT_MAX);
        $display("   it does not wrap. A wrapping counter would make the");
        $display("   oldest packet in the router look like the youngest.");

        //=============================== report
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
