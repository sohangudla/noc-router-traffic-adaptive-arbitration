//==========================================================================
//  tb_traffic.v  -  traffic generators and measurement
//
//  Runs the SAME router twice under the SAME traffic, once adaptive and
//  once pinned to plain round-robin, and reports:
//
//      average latency      cycles from entering a buffer to leaving
//      maximum latency      the worst flit, which is what fairness is about
//      throughput           flits delivered per cycle
//      delivery ratio       delivered / accepted
//      per-port service     how evenly the five ports were served
//
//  TWO TRAFFIC PATTERNS
//    UNIFORM  every port picks a random destination. All exits equally
//             likely, so there is little to discriminate on - the adaptive
//             router should MATCH the baseline here, not beat it.
//    HOTSPOT  most traffic is aimed at one node, so one exit is heavily
//             contested. This is where adaptation has something to exploit.
//
//  Both routers are built from one source file with one parameter changed,
//  so any difference is attributable to the arbitration and nothing else.
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_traffic #(
    parameter ARB_AGE_W_OCC = `ARB_AGE_W_OCC
);

    localparam N      = `N_PORTS;
    localparam DATA_W = `DATA_W;
    localparam RUN    = 2000;            // cycles per experiment
    localparam MAXF   = 4000;

    reg clk = 0, rst;
    always #5 clk = ~clk;

    reg [`COORD_W-1:0] cur_x = 2'd1, cur_y = 2'd1;

    // ---- stimulus, shared by both routers ----
    reg  [N-1:0]        in_valid;
    reg  [N*DATA_W-1:0] in_flit;
    reg  [N-1:0]        out_ready;

    // ---- adaptive router ----
    wire [N-1:0]        a_in_ready, a_out_valid;
    wire [N*DATA_W-1:0] a_out_flit;
    wire [`CLASS_W-1:0] a_class;
    wire [N*`CNT_W-1:0] a_occ;
    wire [`SCORE_W-1:0] a_score;

    router_top #(
        .FORCE_RR(0),
        .ARB_AGE_W_OCC(ARB_AGE_W_OCC)
    ) dut_adapt (
        .clk(clk), .rst(rst), .cur_x(cur_x), .cur_y(cur_y),
        .in_valid(in_valid), .in_flit(in_flit), .in_ready(a_in_ready),
        .out_valid(a_out_valid), .out_flit(a_out_flit), .out_ready(out_ready),
        .agg_score(a_score), .traffic_class(a_class), .override_hit(),
        .proto_err(), .occ_flat(a_occ));

    // ---- baseline router : identical, round-robin pinned ----
    wire [N-1:0]        b_in_ready, b_out_valid;
    wire [N*DATA_W-1:0] b_out_flit;
    wire [`CLASS_W-1:0] b_class;

    router_top #(
        .FORCE_RR(1),
        .ARB_AGE_W_OCC(ARB_AGE_W_OCC)
    ) dut_base (
        .clk(clk), .rst(rst), .cur_x(cur_x), .cur_y(cur_y),
        .in_valid(in_valid), .in_flit(in_flit), .in_ready(b_in_ready),
        .out_valid(b_out_valid), .out_flit(b_out_flit), .out_ready(out_ready),
        .agg_score(), .traffic_class(b_class), .override_hit(),
        .proto_err(), .occ_flat());

    //====================================================================
    //  DIAGNOSTIC
    //
    //  If the two routers report identical numbers there are exactly two
    //  possible reasons, and this block separates them:
    //
    //    (a) the adaptive router never leaves LOW mode during the run.
    //        Then it IS round-robin and identity is the correct answer -
    //        the workload simply never triggers the mechanism.
    //
    //    (b) FORCE_RR is not reaching the hardware, so both instances are
    //        the same router.  The baseline must sit in LOW for 100% of
    //        cycles; if it does not, the parameter was ignored.
    //====================================================================
    integer a_cls_cnt [0:3];
    integer b_cls_cnt [0:3];
    integer peak_score = 0, peak_occ = 0;
    integer d;

    initial for (d = 0; d < 4; d = d + 1) begin
        a_cls_cnt[d] = 0; b_cls_cnt[d] = 0;
    end

    always @(posedge clk) if (!rst) begin
        a_cls_cnt[a_class] = a_cls_cnt[a_class] + 1;
        b_cls_cnt[b_class] = b_cls_cnt[b_class] + 1;
        if (a_score > peak_score) peak_score = a_score;
        for (d = 0; d < N; d = d + 1)
            if (a_occ[d*`CNT_W +: `CNT_W] > peak_occ)
                peak_occ = a_occ[d*`CNT_W +: `CNT_W];
    end

    //====================================================================
    //  measurement
    //====================================================================
    integer a_sent, a_got, a_lat_sum, a_lat_max;
    integer b_sent, b_got, b_lat_sum, b_lat_max;
    integer a_serv [0:N-1];
    integer b_serv [0:N-1];
    integer inject_time [0:MAXF-1];      // payload index -> cycle injected
    integer cycle_count;
    integer seq;                          // payload serial number

    integer i, k, lat, idx;

    always @(posedge clk) if (!rst) cycle_count = cycle_count + 1;

    // injection accounting - only writes the router accepted
    always @(posedge clk) if (!rst)
        for (i = 0; i < N; i = i + 1) begin
            if (in_valid[i] && a_in_ready[i]) a_sent = a_sent + 1;
            if (in_valid[i] && b_in_ready[i]) b_sent = b_sent + 1;
        end

    // delivery accounting
    always @(posedge clk) if (!rst)
        for (i = 0; i < N; i = i + 1) begin
            if (a_out_valid[i]) begin
                idx = a_out_flit[i*DATA_W +: DATA_W] & 26'hFFF;
                lat = cycle_count - inject_time[idx];
                a_got = a_got + 1;
                a_lat_sum = a_lat_sum + lat;
                if (lat > a_lat_max) a_lat_max = lat;
                a_serv[i] = a_serv[i] + 1;
            end
            if (b_out_valid[i]) begin
                idx = b_out_flit[i*DATA_W +: DATA_W] & 26'hFFF;
                lat = cycle_count - inject_time[idx];
                b_got = b_got + 1;
                b_lat_sum = b_lat_sum + lat;
                if (lat > b_lat_max) b_lat_max = lat;
                b_serv[i] = b_serv[i] + 1;
            end
        end

    //====================================================================
    //  traffic generation & configuration
    //====================================================================
    integer seed = 12345;
    integer seed_init = 12345;
    integer cli_seed;
    integer cli_agew;
    integer act_agew = ARB_AGE_W_OCC;
    reg [1023:0] csv_path;
    integer csv_file = 0;

    task log_csv_row;
        input [8*16-1:0] pat_name;
        real thru_gain, max_lat_reg;
        begin
            if (csv_file != 0) begin
                thru_gain = (b_got > 0) ? ((a_got - b_got) * 100.0 / b_got) : 0.0;
                max_lat_reg = (b_lat_max > 0) ? ((a_lat_max - b_lat_max) * 100.0 / b_lat_max) : 0.0;
                $fdisplay(csv_file, "%s,%0d,%0d,%0d,%0d,%0.2f,%0d.%02d,%0d.%02d,%0d,%0d,%0.2f,%0d,%0d",
                    pat_name,
                    act_agew,
                    seed_init,
                    (a_got*1000)/RUN,
                    (b_got*1000)/RUN,
                    thru_gain,
                    (a_lat_sum*100)/a_got / 100, ((a_lat_sum*100)/a_got)%100,
                    (b_lat_sum*100)/b_got / 100, ((b_lat_sum*100)/b_got)%100,
                    a_lat_max,
                    b_lat_max,
                    max_lat_reg,
                    spread(a_serv[0],a_serv[1],a_serv[2],a_serv[3],a_serv[4]),
                    spread(b_serv[0],b_serv[1],b_serv[2],b_serv[3],b_serv[4])
                );
            end
        end
    endtask

    // pattern 0 = uniform random, pattern 1 = hotspot on node (3,1)
    task gen_cycle;
        input integer pattern;
        input integer rate_pct;           // chance each port offers a flit
        integer p, dx, dy, r;
        begin
            in_valid = 0;
            for (p = 0; p < N; p = p + 1) begin
                r = {$random(seed)} % 100;
                if (r < rate_pct) begin
                    if (pattern == 0) begin
                        dx = {$random(seed)} % 4;
                        dy = {$random(seed)} % 4;
                    end else begin
                        // 70% of traffic to the hotspot at (3,1)
                        if (({$random(seed)} % 100) < 70) begin
                            dx = 3; dy = 1;
                        end else begin
                            dx = {$random(seed)} % 4;
                            dy = {$random(seed)} % 4;
                        end
                    end
                    in_valid[p] = 1'b1;
                    in_flit[p*DATA_W +: DATA_W] =
                        {`FT_SINGLE, dx[1:0], dy[1:0], 14'd0, seq[11:0]};
                    if (seq < MAXF) inject_time[seq] = cycle_count;
                    seq = seq + 1;
                    if (seq >= MAXF) seq = 0;
                end
            end
        end
    endtask

    task clear_stats;
        integer p;
        begin
            a_sent=0; a_got=0; a_lat_sum=0; a_lat_max=0;
            b_sent=0; b_got=0; b_lat_sum=0; b_lat_max=0;
            for (p = 0; p < N; p = p + 1) begin a_serv[p]=0; b_serv[p]=0; end
            for (p = 0; p < 4; p = p + 1) begin a_cls_cnt[p]=0; b_cls_cnt[p]=0; end
            peak_score = 0; peak_occ = 0;
        end
    endtask

    //  Reads the parameter out of each instance by hierarchical reference.
    //  If the router_top being compiled does not declare FORCE_RR at all,
    //  THIS LINE WILL NOT COMPILE - which is itself the diagnosis: the
    //  file in the project is an older copy than the one on disk.
    task show_params;
        begin
            $display("");
            $display("  parameter actually compiled into each instance:");
            $display("     dut_adapt.FORCE_RR = %0d   (expect 0)", dut_adapt.FORCE_RR);
            $display("     dut_base.FORCE_RR  = %0d   (expect 1)", dut_base.FORCE_RR);
            if (dut_base.FORCE_RR != 1)
                $display("     *** the override did not take effect ***");
        end
    endtask

    task diagnose;
        integer tot;
        begin
            tot = a_cls_cnt[0]+a_cls_cnt[1]+a_cls_cnt[2]+a_cls_cnt[3];
            if (tot == 0) tot = 1;
            $display("");
            $display("    DIAGNOSTIC : what mode was each router actually in?");
            $display("    class          LOW     MEDIUM    HIGH   (cycles)");
            $display("    adaptive : %7d  %7d  %7d",
                     a_cls_cnt[0], a_cls_cnt[1], a_cls_cnt[2]+a_cls_cnt[3]);
            $display("    baseline : %7d  %7d  %7d",
                     b_cls_cnt[0], b_cls_cnt[1], b_cls_cnt[2]+b_cls_cnt[3]);
            $display("    adaptive spent %0d%% of cycles in LOW",
                     (a_cls_cnt[0]*100)/tot);
            $display("    peak aggregate score %0d   (TH_LOW %0d, TH_HIGH %0d)",
                     peak_score, `TH_LOW, `TH_HIGH);
            $display("    peak buffer occupancy %0d of %0d", peak_occ, `FIFO_DEPTH);
            if (b_cls_cnt[0] != tot)
                $display("    *** FORCE_RR IS NOT WORKING - baseline left LOW mode ***");
            else if (a_cls_cnt[0] == tot)
                $display("    -> adaptive never left LOW, so it IS round-robin here.");
            else
                $display("    -> the two routers really did run different policies.");
        end
    endtask

    // fairness: max service divided by min service, x100.
    // 100 means perfectly even. Larger means less even.
    function integer spread;
        input integer a0,a1,a2,a3,a4;
        integer hi, lo;
        begin
            hi = a0; lo = a0;
            if (a1>hi) hi=a1; if (a1<lo) lo=a1;
            if (a2>hi) hi=a2; if (a2<lo) lo=a2;
            if (a3>hi) hi=a3; if (a3<lo) lo=a3;
            if (a4>hi) hi=a4; if (a4<lo) lo=a4;
            spread = (lo == 0) ? 9999 : (hi*100)/lo;
        end
    endfunction

    task report;
        input [8*30-1:0] label;
        begin
            $display("");
            $display("  ---- %0s ----", label);
            $display("");
            $display("    measure                 adaptive    baseline");
            $display("    ----------------------  --------    --------");
            $display("    flits accepted          %8d    %8d", a_sent, b_sent);
            $display("    flits delivered         %8d    %8d", a_got, b_got);
            $display("    delivery ratio          %6d.%02d%%   %6d.%02d%%",
                     (a_got*100)/a_sent, ((a_got*10000)/a_sent)%100,
                     (b_got*100)/b_sent, ((b_got*10000)/b_sent)%100);
            $display("    throughput /1000 cyc    %8d    %8d",
                     (a_got*1000)/RUN, (b_got*1000)/RUN);
            $display("    average latency x100    %8d    %8d",
                     (a_lat_sum*100)/a_got, (b_lat_sum*100)/b_got);
            $display("    MAXIMUM latency         %8d    %8d",
                     a_lat_max, b_lat_max);
            $display("    service spread x100     %8d    %8d",
                     spread(a_serv[0],a_serv[1],a_serv[2],a_serv[3],a_serv[4]),
                     spread(b_serv[0],b_serv[1],b_serv[2],b_serv[3],b_serv[4]));
            $display("");
            $display("    per-output service counts");
            $display("        port :     N      S      E      W      L");
            $display("    adaptive : %5d  %5d  %5d  %5d  %5d",
                     a_serv[0],a_serv[1],a_serv[2],a_serv[3],a_serv[4]);
            $display("    baseline : %5d  %5d  %5d  %5d  %5d",
                     b_serv[0],b_serv[1],b_serv[2],b_serv[3],b_serv[4]);
            diagnose;
        end
    endtask

    task run_experiment;
        input integer pattern;
        input integer rate_pct;
        integer c;
        begin
            rst = 1; in_valid = 0; in_flit = 0; out_ready = {N{1'b1}};
            cycle_count = 0; seq = 0;
            seed = seed_init;
            @(posedge clk); @(posedge clk);
            rst = 0;
            clear_stats;
            for (c = 0; c < RUN; c = c + 1) begin
                @(negedge clk);
                gen_cycle(pattern, rate_pct);
                @(posedge clk);
            end
            @(negedge clk); in_valid = 0;
            repeat (100) @(posedge clk);     // let both drain
        end
    endtask

    initial begin
        if ($value$plusargs("seed=%d", cli_seed)) begin
            seed_init = cli_seed;
            seed      = cli_seed;
        end
        if ($value$plusargs("agew=%d", cli_agew)) begin
            act_agew = cli_agew;
        end
        if ($value$plusargs("csv=%s", csv_path)) begin
            csv_file = $fopen(csv_path, "a");
        end

        $display("");
        $display("==========================================================");
        $display("  tb_traffic : measurement under two traffic patterns");
        $display("  %0d cycles per experiment, both routers fed identically",
                 RUN);
        $display("==========================================================");
        show_params;

        run_experiment(0, 60);
        report("UNIFORM RANDOM, 60%% offered");
        log_csv_row("UNIFORM");
        $display("");
        $display("    Expect these to be CLOSE. Under uniform traffic every");
        $display("    port looks the same, so the adaptive arbiter has");
        $display("    nothing to discriminate on and reduces to round-robin.");
        $display("    A large gain here would be the suspicious result.");

        run_experiment(1, 60);
        report("HOTSPOT 70%% to (3,1), 60%% offered");
        log_csv_row("HOTSPOT");
        $display("");
        $display("    This is where adaptation has something to exploit:");
        $display("    one exit is heavily contested, so buffer occupancy and");
        $display("    waiting time differ between ports. Watch the MAXIMUM");
        $display("    latency and the service spread rather than the average.");

        $display("");
        $display("==========================================================");
        $display("  These are first measurements, not final results.");
        $display("  No synthesis, timing or power figure is involved here.");
        $display("==========================================================");
        $display("");
        if (csv_file != 0) $fclose(csv_file);
        $finish;
    end

    initial begin
        #5000000;
        $display("  watchdog expired");
        $finish;
    end

endmodule