//==========================================================================
//  tb_wormhole.v  -  multi-flit packets through the integrated router
//
//  WHAT THIS PROVES
//    1. Every flit of every packet leaves by the output XY routing chose
//       for its HEAD, in order, and nothing is lost or duplicated.
//    2. A packet occupies its output port from head to tail: no flit of
//       another packet appears on that output in between (no interleave).
//    3. A tail flit that has to WAIT for its output is still delivered
//       (the wormhole lock must survive the stall).
//    4. No protocol error is raised, and the router never presents a flit
//       on an output whose out_ready was low in the previous cycle
//       (ready-latency-1 contract).
//
//  Runs the adaptive build (FORCE_RR=0) and the baseline (FORCE_RR=1)
//  side by side, each with its own closed-loop sources fed the same
//  packet sequence.
//
//  Scenario A : directed - three inputs start multi-flit packets to the
//               same output in the same cycle (the case that used to
//               deadlock and interleave).
//  Scenario B : random - all five inputs, packet length 1..4, random
//               destinations, random output stalls, 3000 cycles.
//
//  Router position (1,1).
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_wormhole;

    localparam N      = `N_PORTS;
    localparam DW     = `DATA_W;
    localparam QD     = 4096;                 // source queue depth (flits)
    localparam NPKT   = 4096;                 // packet ids (12 bits)

    reg clk = 0, rst = 1;
    always #5 clk = ~clk;

    integer errors = 0, checks = 0;

    task check;
        input            cond;
        input [8*64-1:0] name;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                if (errors <= 20) $display("  FAIL  t=%0t  %0s", $time, name);
            end
        end
    endtask

    //--------------------------------------------------------------------
    //  two DUTs: d=0 adaptive, d=1 baseline
    //--------------------------------------------------------------------
    //  Flat vectors, indexed [d*N + p]. (Arrays of wires indexed by a
    //  run-time variable are not reliable in every simulator.)
    reg  [2*N-1:0]    in_valid;
    reg  [2*N*DW-1:0] in_flit;
    wire [2*N-1:0]    in_ready;
    wire [2*N-1:0]    out_valid;
    wire [2*N*DW-1:0] out_flit;
    reg  [N-1:0]      out_ready;              // shared stall pattern
    reg  [N-1:0]      out_ready_q;
    wire [2*N-1:0]    perr;

    router_top #(.FORCE_RR(0)) dut_a (
        .clk(clk), .rst(rst), .cur_x(2'd1), .cur_y(2'd1),
        .in_valid(in_valid[0 +: N]), .in_flit(in_flit[0 +: N*DW]), .in_ready(in_ready[0 +: N]),
        .out_valid(out_valid[0 +: N]), .out_flit(out_flit[0 +: N*DW]), .out_ready(out_ready),
        .agg_score(), .traffic_class(), .override_hit(), .proto_err(perr[0 +: N]),
        .occ_flat());

    router_top #(.FORCE_RR(1)) dut_b (
        .clk(clk), .rst(rst), .cur_x(2'd1), .cur_y(2'd1),
        .in_valid(in_valid[N +: N]), .in_flit(in_flit[N*DW +: N*DW]), .in_ready(in_ready[N +: N]),
        .out_valid(out_valid[N +: N]), .out_flit(out_flit[N*DW +: N*DW]), .out_ready(out_ready),
        .agg_score(), .traffic_class(), .override_hit(), .proto_err(perr[N +: N]),
        .occ_flat());

    //--------------------------------------------------------------------
    //  source queues (one per DUT per input) and the expected record
    //  flit payload: [25:22] input port, [21:10] packet id, [9:0] flit no.
    //--------------------------------------------------------------------
    reg [DW-1:0] q     [0:1][0:N-1][0:QD-1];
    integer      qwr   [0:1][0:N-1];
    integer      qrd   [0:1][0:N-1];

    integer exp_port [0:NPKT-1];             // output the packet must use
    integer exp_len  [0:NPKT-1];
    integer got_cnt  [0:1][0:NPKT-1];        // flits of packet seen so far
    integer pkts = 0, flits_sent = 0;
    integer delivered [0:1];

    // which packet currently owns each output (-1 = none)
    integer cur_pkt [0:1][0:N-1];

    function integer xy_port;                 // router at (1,1)
        input integer dx, dy;
        begin
            if      (dx > 1) xy_port = `DIR_E;
            else if (dx < 1) xy_port = `DIR_W;
            else if (dy > 1) xy_port = `DIR_N;
            else if (dy < 1) xy_port = `DIR_S;
            else             xy_port = `DIR_L;
        end
    endfunction

    // queue one packet at input p for BOTH DUTs
    task add_packet;
        input integer p, len, dx, dy;
        integer f, d;
        reg [1:0] ty;
        reg [DW-1:0] fl;
        begin
            exp_port[pkts] = xy_port(dx, dy);
            exp_len [pkts] = len;
            for (f = 0; f < len; f = f + 1) begin
                if (len == 1)            ty = `FT_SINGLE;
                else if (f == 0)         ty = `FT_HEAD;
                else if (f == len - 1)   ty = `FT_TAIL;
                else                     ty = `FT_BODY;
                fl = {ty, dx[1:0], dy[1:0], p[3:0], pkts[11:0], f[9:0]};
                // body/tail carry junk in the address bits so that
                // re-routing them would send them somewhere else
                if (ty == `FT_BODY || ty == `FT_TAIL)
                    fl[29:26] = ~fl[29:26];
                for (d = 0; d < 2; d = d + 1) begin
                    q[d][p][qwr[d][p] % QD] = fl;
                    qwr[d][p] = qwr[d][p] + 1;
                end
                flits_sent = flits_sent + 1;
            end
            pkts = pkts + 1;
        end
    endtask

    //--------------------------------------------------------------------
    //  drive: at negedge, present the queue head if the router is ready
    //--------------------------------------------------------------------
    integer d, p, j;          // driver / initial loops
    integer qd, qp, md, mj;   // one set per always block
    always @(negedge clk) begin
        for (d = 0; d < 2; d = d + 1) begin
            for (p = 0; p < N; p = p + 1) begin
                in_valid[d*N + p] = 1'b0;
                if (!rst && qrd[d][p] < qwr[d][p] && in_ready[d*N + p]) begin
                    in_valid[d*N + p] = 1'b1;
                    in_flit[(d*N + p)*DW +: DW] = q[d][p][qrd[d][p] % QD];
                end
            end
        end
    end

    // the flit is taken at the posedge where valid was high
    always @(posedge clk) if (!rst)
        for (qd = 0; qd < 2; qd = qd + 1)
            for (qp = 0; qp < N; qp = qp + 1)
                if (in_valid[qd*N + qp]) qrd[qd][qp] = qrd[qd][qp] + 1;

    //--------------------------------------------------------------------
    //  monitor and scoreboard
    //--------------------------------------------------------------------
    integer pid, fno, src;
    reg [1:0] ty;
    reg [DW-1:0] of;
    always @(posedge clk) if (!rst) begin
        for (md = 0; md < 2; md = md + 1) begin
            if (perr[md*N +: N] !== {N{1'b0}}) check(0, "proto_err asserted");
            for (mj = 0; mj < N; mj = mj + 1)
                if (out_valid[md*N + mj]) begin
                    of  = out_flit[(md*N + mj)*DW +: DW];
                    ty  = of[31:30];
                    src = of[25:22];
                    pid = of[21:10];
                    fno = of[9:0];
                    delivered[md] = delivered[md] + 1;
                    check(out_ready_q[mj], "flit presented on an output that was not ready");
                    check(exp_port[pid] == mj, "flit left by the wrong output");
                    check(got_cnt[md][pid] == fno, "flit out of order within its packet");
                    got_cnt[md][pid] = got_cnt[md][pid] + 1;
                    // contiguity: an open packet on this output must continue
                    if (cur_pkt[md][mj] >= 0)
                        check(cur_pkt[md][mj] == pid, "another packet interleaved on an output");
                    if (ty == `FT_HEAD) cur_pkt[md][mj] = pid;
                    if (ty == `FT_TAIL || ty == `FT_SINGLE) cur_pkt[md][mj] = -1;
                end
        end
        out_ready_q <= out_ready;
    end

    //--------------------------------------------------------------------
    task settle;
        input integer n;
        integer k;
        begin for (k = 0; k < n; k = k + 1) @(posedge clk); end
    endtask

    task check_all_delivered;
        input [8*40-1:0] label;
        integer k, dd, missing;
        begin
            for (dd = 0; dd < 2; dd = dd + 1) begin
                missing = 0;
                for (k = 0; k < pkts; k = k + 1)
                    if (got_cnt[dd][k] != exp_len[k]) missing = missing + 1;
                $display("  %0s  %0s: %0d flits sent, %0d delivered, %0d packets incomplete",
                         label, dd ? "baseline" : "adaptive", flits_sent, delivered[dd], missing);
                check(missing == 0, "every packet delivered completely");
                check(delivered[dd] == flits_sent, "flit count conserved");
            end
        end
    endtask

    integer seed = 2026, c, len, dx, dy, k;
    initial begin
        for (d = 0; d < 2; d = d + 1) begin
            delivered[d] = 0;
            for (p = 0; p < N; p = p + 1) begin
                qwr[d][p] = 0; qrd[d][p] = 0; cur_pkt[d][p] = -1;
            end
            for (k = 0; k < NPKT; k = k + 1) got_cnt[d][k] = 0;
        end
        in_valid = 0; in_flit = 0;
        out_ready = {N{1'b1}}; out_ready_q = {N{1'b1}};

        $display("");
        $display("==========================================================");
        $display("  tb_wormhole : multi-flit packets, adaptive and baseline");
        $display("==========================================================");

        repeat (3) @(posedge clk);
        @(negedge clk) rst = 0;

        //================ A. three packets fight for EAST at once
        add_packet(0, 3, 3, 1);       // N : 3 flits to (3,1) -> EAST
        add_packet(1, 3, 3, 1);       // S : 3 flits
        add_packet(3, 4, 3, 1);       // W : 4 flits
        add_packet(4, 2, 1, 3);       // L : 2 flits NORTH (independent)
        settle(60);
        check_all_delivered("A (directed)");

        //================ B. random traffic with output stalls
        for (c = 0; c < 3000; c = c + 1) begin
            @(negedge clk);
            for (p = 0; p < N; p = p + 1)
                if (({$random(seed)} % 100) < 12) begin
                    len = 1 + ({$random(seed)} % 4);
                    dx  = {$random(seed)} % 4;
                    dy  = {$random(seed)} % 4;
                    if (pkts < NPKT - 1) add_packet(p, len, dx, dy);
                end
            for (j = 0; j < N; j = j + 1)
                out_ready[j] = (({$random(seed)} % 100) < 80);
        end
        out_ready = {N{1'b1}};
        settle(2000);
        check_all_delivered("B (random) ");

        $display("");
        $display("==========================================================");
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0) $display("  ==========  TEST PASSED  ==========");
        else             $display("  ==========  TEST FAILED  ==========");
        $display("==========================================================");
        $finish;
    end

    initial begin
        #2000000;
        $display("  FAIL  watchdog expired");
        $display("  ==========  TEST FAILED  ==========");
        $finish;
    end

    //  Waveform capture for the report: compile with -DWAVES.
`ifdef WAVES
    initial begin
        $dumpfile("wave_wormhole.vcd");
        $dumpvars(1, tb_wormhole.dut_a);
        $dumpvars(1, tb_wormhole.dut_a.gp[0].u_rt);
        $dumpvars(1, tb_wormhole.dut_a.gp[1].u_rt);
        $dumpvars(1, tb_wormhole.dut_a.gp[3].u_rt);
    end
`endif

endmodule
