//==========================================================================
//  tb_sweep.v  -  ONE CSV LINE PER RUN
//
//  Same router, same stimulus generator and same measurement as
//  tb_traffic.v. The difference is the output: this one prints a single
//  machine-readable line so a batch file can sweep a parameter and
//  collect a table, instead of a human reading twenty-five consoles.
//
//  WHY THIS EXISTS
//    tb_traffic showed that the HIGH-mode arbiter raises throughput and
//    WORSENS worst-case latency (49 cycles against the round-robin
//    baseline's 41). The suspected cause is the occupancy weight:
//
//        priority(i) = wait[i] + AGE_W_OCC * occupancy[i]
//
//    params.vh justifies AGE_W_OCC = 8 on the grounds that wait spans
//    0..255, so 8*8 = 64 cannot outvote age. But the measurement says
//    real waits only reach about 45 under this load, so 64 DOES outvote
//    age and the arbiter is really an occupancy arbiter wearing an
//    age-arbiter's name.
//
//    If that is right, lowering the weight should IMPROVE maximum latency
//    and give back a little throughput. That is a falsifiable prediction,
//    and this file is how it gets tested.
//
//  TWO THINGS VARY
//    AGE_W_OCC   compile time, because a parameter is fixed at elaboration.
//                Set with -DAGEW=<n> on the iverilog command line.
//    seed        run time, with +seed=<n>.
//
//    The seed matters as much as the weight. A 2% difference on ONE seed
//    is not a result; it could be the random stream. Five seeds per
//    weight tell you whether the effect is larger than the noise.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

`ifndef AGEW
  `define AGEW `ARB_AGE_W_OCC      // default: whatever params.vh says
`endif

module tb_sweep;

    localparam N      = `N_PORTS;
    localparam DATA_W = `DATA_W;
    localparam RUN    = 2000;
    localparam MAXF   = 4000;

    reg clk = 0;
    always #5 clk = ~clk;

    reg rst;
    reg [`COORD_W-1:0] cur_x = 2'd1, cur_y = 2'd1;

    reg  [N-1:0]        in_valid;
    reg  [N*DATA_W-1:0] in_flit;
    reg  [N-1:0]        out_ready;

    // ---- adaptive, with the swept weight ----
    wire [N-1:0]        a_in_ready, a_out_valid;
    wire [N*DATA_W-1:0] a_out_flit;

    router_top #(.FORCE_RR(0), .AGE_W_OCC(`AGEW)) dut_adapt (
        .clk(clk), .rst(rst), .cur_x(cur_x), .cur_y(cur_y),
        .in_valid(in_valid), .in_flit(in_flit), .in_ready(a_in_ready),
        .out_valid(a_out_valid), .out_flit(a_out_flit), .out_ready(out_ready),
        .agg_score(), .traffic_class(), .override_hit(),
        .proto_err(), .occ_flat());

    // ---- baseline round-robin. The weight cannot affect it, since it
    //      never leaves LOW mode - so it is the control in every row and
    //      should come out IDENTICAL for a given seed regardless of AGEW.
    //      If it does not, the sweep is contaminated.
    wire [N-1:0]        b_in_ready, b_out_valid;
    wire [N*DATA_W-1:0] b_out_flit;

    router_top #(.FORCE_RR(1), .AGE_W_OCC(`AGEW)) dut_base (
        .clk(clk), .rst(rst), .cur_x(cur_x), .cur_y(cur_y),
        .in_valid(in_valid), .in_flit(in_flit), .in_ready(b_in_ready),
        .out_valid(b_out_valid), .out_flit(b_out_flit), .out_ready(out_ready),
        .agg_score(), .traffic_class(), .override_hit(),
        .proto_err(), .occ_flat());

    //====================================================================
    //  measurement
    //====================================================================
    integer a_sent, a_got, a_lat_sum, a_lat_max;
    integer b_sent, b_got, b_lat_sum, b_lat_max;
    integer a_serv [0:N-1];
    integer b_serv [0:N-1];
    integer inject_time [0:MAXF-1];
    integer cycle_count, seq;
    integer i, lat, idx;

    always @(posedge clk) if (!rst) cycle_count = cycle_count + 1;

    always @(posedge clk) if (!rst)
        for (i = 0; i < N; i = i + 1) begin
            if (in_valid[i] && a_in_ready[i]) a_sent = a_sent + 1;
            if (in_valid[i] && b_in_ready[i]) b_sent = b_sent + 1;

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
    //  stimulus - identical generator to tb_traffic
    //====================================================================
    integer seed = 12345;

    task gen_cycle;
        input integer pattern;
        input integer rate_pct;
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
                        if (({$random(seed)} % 100) < 70) begin
                            dx = 3; dy = 1;
                        end else begin
                            dx = {$random(seed)} % 4;
                            dy = {$random(seed)} % 4;
                        end
                    end
                    in_valid[p] = 1'b1;
                    in_flit[p*DATA_W +: DATA_W] =
                        {`FT_SINGLE, dx[1:0], dy[1:0], 14'h0, seq[11:0]};
                    inject_time[seq] = cycle_count;
                    seq = seq + 1;
                    if (seq >= MAXF) seq = 0;
                end
            end
        end
    endtask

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

    task run_experiment;
        input integer pattern;
        input integer rate_pct;
        integer c, p;
        begin
            rst = 1; in_valid = 0; in_flit = 0; out_ready = {N{1'b1}};
            cycle_count = 0; seq = 0;
            a_sent=0; a_got=0; a_lat_sum=0; a_lat_max=0;
            b_sent=0; b_got=0; b_lat_sum=0; b_lat_max=0;
            for (p = 0; p < N; p = p + 1) begin a_serv[p]=0; b_serv[p]=0; end
            @(posedge clk); @(posedge clk);
            rst = 0;
            for (c = 0; c < RUN; c = c + 1) begin
                @(negedge clk);
                gen_cycle(pattern, rate_pct);
                @(posedge clk);
            end
            @(negedge clk); in_valid = 0;
            repeat (100) @(posedge clk);
        end
    endtask

    //  One line, comma separated. Columns are named in run_sweep.bat so
    //  the CSV has a header exactly once.
    task emit;
        input integer pattern;
        begin
            $display("CSV,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
                     `AGEW,                       // weight under test
                     seed,                        // random seed
                     pattern,                     // 0 uniform, 1 hotspot
                     a_got,                       // adaptive delivered
                     (a_got*1000)/RUN,            // adaptive throughput
                     (a_lat_sum*100)/a_got,       // adaptive avg lat x100
                     a_lat_max,                   // adaptive MAX lat
                     spread(a_serv[0],a_serv[1],a_serv[2],a_serv[3],a_serv[4]),
                     b_got,                       // baseline delivered
                     (b_got*1000)/RUN,            // baseline throughput
                     (b_lat_sum*100)/b_got,       // baseline avg lat x100
                     b_lat_max);                  // baseline MAX lat
        end
    endtask

    initial begin
        if (!$value$plusargs("seed=%d", seed)) seed = 12345;

        run_experiment(0, 60);
        emit(0);

        run_experiment(1, 60);
        emit(1);

        $finish;
    end

    initial begin
        #2000000;
        $display("CSV,ERROR,watchdog");
        $finish;
    end

endmodule
