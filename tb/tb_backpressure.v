//==========================================================================
//  tb_backpressure.v  -  two routers in a chain, real link backpressure
//
//      R1 (1,1) EAST out ----> WEST in R2 (2,1) EAST out ----> sink
//      R1.out_ready[E] = R2.in_ready[W]       (exactly how a mesh is wired)
//
//  The sink stalls R2's EAST output most of the time, so R2's West buffer
//  fills and backpressure reaches R1. Sources at R1 North and Local send
//  packets (lengths 1..3) to (3,1), which must cross both routers.
//
//  CHECKS
//    - flit conservation: every flit accepted by R1 leaves R2 (none lost)
//    - per-source order is preserved end to end
//    - R2 never receives a flit on its West input while that buffer is full
//    - no protocol error in either router
//  Run for the adaptive and the baseline build.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_backpressure;

    localparam N  = `N_PORTS;
    localparam DW = `DATA_W;
    localparam CW = `CNT_W;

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

    // ---------------- per build (g = 0 adaptive, 1 baseline) -------------
    //  Flat vectors indexed [g*N + port]. (Arrays of wires indexed by a
    //  run-time variable are not reliable in every simulator.)
    reg  [2*N-1:0]    src_valid;
    reg  [2*N*DW-1:0] src_flit;
    wire [2*N-1:0]    r1_in_ready, r1_out_valid, r1_perr;
    wire [2*N*DW-1:0] r1_out_flit;
    wire [2*N-1:0]    r2_in_ready, r2_out_valid, r2_perr;
    wire [2*N*DW-1:0] r2_out_flit;
    wire [2*N*CW-1:0] r2_occ;
    reg  [N-1:0]      sink_ready;

    genvar g;
    generate
        for (g = 0; g < 2; g = g + 1) begin : gb
            wire [N-1:0]    r1_out_ready = {N{1'b1}} & ~(5'b00100 & {N{~r2_in_ready[g*N + `DIR_W]}});
            wire [N-1:0]    r2_in_valid  = {1'b0, r1_out_valid[g*N + `DIR_E], 3'b000};
            wire [N*DW-1:0] r2_in_flit   = {{DW{1'b0}}, r1_out_flit[(g*N + `DIR_E)*DW +: DW], {3*DW{1'b0}}};

            router_top #(.FORCE_RR(g)) r1 (
                .clk(clk), .rst(rst), .cur_x(2'd1), .cur_y(2'd1),
                .in_valid(src_valid[g*N +: N]), .in_flit(src_flit[g*N*DW +: N*DW]), .in_ready(r1_in_ready[g*N +: N]),
                .out_valid(r1_out_valid[g*N +: N]), .out_flit(r1_out_flit[g*N*DW +: N*DW]), .out_ready(r1_out_ready),
                .agg_score(), .traffic_class(), .override_hit(), .proto_err(r1_perr[g*N +: N]),
                .occ_flat());

            router_top #(.FORCE_RR(g)) r2 (
                .clk(clk), .rst(rst), .cur_x(2'd2), .cur_y(2'd1),
                .in_valid(r2_in_valid), .in_flit(r2_in_flit), .in_ready(r2_in_ready[g*N +: N]),
                .out_valid(r2_out_valid[g*N +: N]), .out_flit(r2_out_flit[g*N*DW +: N*DW]), .out_ready(sink_ready),
                .agg_score(), .traffic_class(), .override_hit(), .proto_err(r2_perr[g*N +: N]),
                .occ_flat(r2_occ[g*N*CW +: N*CW]));

            // R2 West buffer full and a flit arriving = that flit is dropped
            always @(posedge clk) if (!rst)
                if (r2_in_valid[`DIR_W] && r2_occ[(g*N + `DIR_W)*CW +: CW] == `FIFO_DEPTH)
                    check(0, "flit arrived at a full buffer (would be dropped)");
        end
    endgenerate

    // ---------------- sources: N (0) and L (4) of R1 -----------------------
    localparam QD = 8192;
    reg [DW-1:0] q [0:1][0:1][0:QD-1];       // [build][source][entry]
    integer qwr [0:1][0:1], qrd [0:1][0:1];
    integer nextseq [0:1][0:1];               // [build][source] expected sequence
    integer accepted [0:1], delivered [0:1];
    integer seq_cnt [0:1];

    function integer pidx; input integer s; pidx = s ? 4 : 0; endfunction

    task add_packet;                           // to both builds
        input integer s, len;
        integer f, b;
        reg [1:0] ty;
        begin
            for (f = 0; f < len; f = f + 1) begin
                if (len == 1)          ty = `FT_SINGLE;
                else if (f == 0)       ty = `FT_HEAD;
                else if (f == len - 1) ty = `FT_TAIL;
                else                   ty = `FT_BODY;
                for (b = 0; b < 2; b = b + 1) begin
                    q[b][s][qwr[b][s] % QD] = {ty, 2'd3, 2'd1, s[3:0], 2'b00, seq_cnt[s][19:0]};
                    qwr[b][s] = qwr[b][s] + 1;
                end
                seq_cnt[s] = seq_cnt[s] + 1;
            end
        end
    endtask

    integer b, s, j;          // initial-block loops
    integer db, ds, mb, ms, mj;  // one set per always block
    always @(negedge clk) begin
        for (db = 0; db < 2; db = db + 1) begin
            for (ds = 0; ds < 2; ds = ds + 1) begin
                src_valid[db*N + pidx(ds)] = 1'b0;
                if (!rst && qrd[db][ds] < qwr[db][ds] && r1_in_ready[db*N + pidx(ds)]) begin
                    src_valid[db*N + pidx(ds)] = 1'b1;
                    src_flit[(db*N + pidx(ds))*DW +: DW] = q[db][ds][qrd[db][ds] % QD];
                end
            end
        end
    end

    reg [DW-1:0] of;
    always @(posedge clk) if (!rst)
        for (mb = 0; mb < 2; mb = mb + 1) begin
            for (ms = 0; ms < 2; ms = ms + 1)
                if (src_valid[mb*N + pidx(ms)]) begin
                    qrd[mb][ms] = qrd[mb][ms] + 1;
                    accepted[mb] = accepted[mb] + 1;
                end
            if (r1_perr[mb*N +: N] !== 0 || r2_perr[mb*N +: N] !== 0) check(0, "proto_err asserted");
            for (mj = 0; mj < N; mj = mj + 1)
                if (r2_out_valid[mb*N + mj]) begin
                    of = r2_out_flit[(mb*N + mj)*DW +: DW];
                    delivered[mb] = delivered[mb] + 1;
                    check(mj == `DIR_E, "flit left R2 by the wrong port");
                    check(of[25:22] <= 1, "flit from an unknown source");
                    check(of[19:0] == nextseq[mb][of[22]],
                          "per-source order broken (lost or reordered flit)");
                    nextseq[mb][of[22]] = of[19:0] + 1;
                end
        end

    integer seed = 77, c;
    initial begin
        for (b = 0; b < 2; b = b + 1) begin
            accepted[b] = 0; delivered[b] = 0;
            for (s = 0; s < 2; s = s + 1) begin qwr[b][s] = 0; qrd[b][s] = 0; end
        end
        nextseq[0][0] = 0; nextseq[0][1] = 0; nextseq[1][0] = 0; nextseq[1][1] = 0;
        seq_cnt[0] = 0; seq_cnt[1] = 0;
        src_valid = 0; src_flit = 0;
        sink_ready = {N{1'b1}};

        $display("");
        $display("==========================================================");
        $display("  tb_backpressure : R1 -> R2 chain with a stalling sink");
        $display("==========================================================");
        repeat (3) @(posedge clk);
        @(negedge clk) rst = 0;

        for (c = 0; c < 3000; c = c + 1) begin
            @(negedge clk);
            for (s = 0; s < 2; s = s + 1)
                if (({$random(seed)} % 100) < 30)
                    add_packet(s, 1 + ({$random(seed)} % 3));
            sink_ready[`DIR_E] = (({$random(seed)} % 100) < 25);
        end
        sink_ready = {N{1'b1}};
        repeat (8000) @(posedge clk);

        for (b = 0; b < 2; b = b + 1) begin
            $display("  %0s : accepted by R1 %0d, delivered by R2 %0d, still queued at source %0d",
                     b ? "baseline" : "adaptive", accepted[b], delivered[b],
                     (qwr[b][0]-qrd[b][0]) + (qwr[b][1]-qrd[b][1]));
            check(accepted[b] == delivered[b], "every accepted flit delivered (no loss)");
            check(qrd[b][0] == qwr[b][0] && qrd[b][1] == qwr[b][1], "sources fully drained");
        end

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
        #5000000;
        $display("  FAIL  watchdog expired");
        $display("  ==========  TEST FAILED  ==========");
        $finish;
    end

    //  Waveform capture for the report: compile with -DWAVES.
`ifdef WAVES
    initial begin
        $dumpfile("wave_backpressure.vcd");
        $dumpvars(1, tb_backpressure);
        $dumpvars(1, tb_backpressure.gb[0].r1);
        $dumpvars(1, tb_backpressure.gb[0].r2);
    end
`endif

endmodule
