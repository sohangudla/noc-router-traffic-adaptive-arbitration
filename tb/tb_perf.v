//==========================================================================
//  tb_perf.v  -  performance measurement, adaptive vs round-robin baseline
//
//  Replaces tb_traffic / tb_sweep for reported results (Phase 2). Fixes the
//  measurement problems found in the audit:
//
//    * CLOSED-LOOP sources. A flit the router cannot take waits in an
//      unbounded source queue; nothing is dropped. Latency is measured from
//      GENERATION, so queueing in front of a congested router counts.
//    * FAIRNESS is Jain's index over the five INPUTS' delivered flits. Every
//      input offers the same load, so equal service means index 1.0. (The
//      old "spread" compared OUTPUT counts, which reflects where traffic
//      goes, not how fairly inputs are served.)
//    * Several offered loads, single- or multi-flit packets, optional
//      random output stalls, any number of seeds.
//    * A SCOREBOARD on every run: per-source order, nothing lost, nothing
//      duplicated, no protocol error. A measurement from a broken run is
//      flagged rather than reported.
//
//  Both routers see the same generated traffic and the same stall pattern;
//  each has its own source queues, so neither can disturb the other.
//
//  PLUSARGS
//    +seed=<n>      random seed                        (default 1)
//    +pattern=<0|1> 0 uniform random, 1 hotspot 70% to (3,1)  (default 0)
//    +load=<pct>    flit injection rate per input, % of 1 flit/cycle (60)
//    +pktlen=<n>    flits per packet, 1 = single-flit packets      (1)
//    +stall=<pct>   chance each output is NOT ready in a cycle     (0)
//    +warmup=<n>    cycles before measurement                    (1000)
//    +cycles=<n>    measurement window                           (10000)
//    +csv=<file>    append one result line per router
//  COMPILE-TIME (macros, see params.vh):
//    ARB_AGE_W_OCC, TH_LOW, TH_HIGH, WAIT_PANIC
//
//  Router at (1,1).  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_perf;

    localparam N   = `N_PORTS;
    localparam DW  = `DATA_W;
    localparam QD  = 65536;                 // source queue / tag space
    localparam QB  = 16;                    // log2(QD)

    reg clk = 0, rst = 1;
    always #5 clk = ~clk;

    // ---------------- run configuration ----------------
    integer seed, seed0, pattern, load, pktlen, stall, warmup, cycles;
    reg [8*256-1:0] csv_path;
    integer csv = 0;

    // ---------------- the two routers (d=0 adaptive, d=1 baseline) -------
    reg  [2*N-1:0]    in_valid;
    reg  [2*N*DW-1:0] in_flit;
    wire [2*N-1:0]    in_ready, out_valid, perr;
    wire [2*N*DW-1:0] out_flit;
    reg  [N-1:0]      out_ready;
    wire [`CLASS_W-1:0] cls_a;
    wire              ovr_a;

    router_top #(.FORCE_RR(0)) dut_a (
        .clk(clk), .rst(rst), .cur_x(2'd1), .cur_y(2'd1),
        .in_valid(in_valid[0 +: N]), .in_flit(in_flit[0 +: N*DW]), .in_ready(in_ready[0 +: N]),
        .out_valid(out_valid[0 +: N]), .out_flit(out_flit[0 +: N*DW]), .out_ready(out_ready),
        .agg_score(), .traffic_class(cls_a), .override_hit(ovr_a), .proto_err(perr[0 +: N]),
        .occ_flat());
    router_top #(.FORCE_RR(1)) dut_b (
        .clk(clk), .rst(rst), .cur_x(2'd1), .cur_y(2'd1),
        .in_valid(in_valid[N +: N]), .in_flit(in_flit[N*DW +: N*DW]), .in_ready(in_ready[N +: N]),
        .out_valid(out_valid[N +: N]), .out_flit(out_flit[N*DW +: N*DW]), .out_ready(out_ready),
        .agg_score(), .traffic_class(), .override_hit(), .proto_err(perr[N +: N]),
        .occ_flat());

    // ---------------- sources ----------------
    //  One generated flit stream per input, shared by both routers. Each
    //  router has its own read pointer into it, so it is a separate queue.
    //  flit payload: [25:22] source, [21:0] sequence number
    reg  [DW-1:0] gen_flit [0:N-1][0:QD-1];
    integer       gen_time [0:N-1][0:QD-1];
    integer       gen_cnt  [0:N-1];
    integer       rd_ptr   [0:1][0:N-1];
    integer       pkt_left [0:N-1];          // flits still to emit of current packet
    reg  [1:0]    pkt_dx [0:N-1], pkt_dy [0:N-1];

    integer cyc = 0;
    reg     gen_on = 0;

    task gen_one;                             // append one flit at input p
        input integer p;
        reg [1:0] ty;
        integer dx, dy;
        begin
            if (pkt_left[p] == 0) begin       // start a new packet
                if (pattern == 1 && ({$random(seed)} % 100) < 70) begin
                    dx = 3; dy = 1;
                end else begin
                    dx = {$random(seed)} % 4; dy = {$random(seed)} % 4;
                end
                pkt_dx[p] = dx; pkt_dy[p] = dy;
                pkt_left[p] = pktlen;
                ty = (pktlen == 1) ? `FT_SINGLE : `FT_HEAD;
            end else if (pkt_left[p] == 1) ty = `FT_TAIL;
            else                            ty = `FT_BODY;
            gen_flit[p][gen_cnt[p] % QD] = {ty, pkt_dx[p], pkt_dy[p], p[3:0], gen_cnt[p][21:0]};
            gen_time[p][gen_cnt[p] % QD] = cyc;
            gen_cnt[p]  = gen_cnt[p] + 1;
            pkt_left[p] = pkt_left[p] - 1;
        end
    endtask

    // ---------------- drive (negedge) ----------------
    //  Generation is in whole packets: a packet starts with probability
    //  load/pktlen per cycle and its flits are queued over the following
    //  cycles, so the offered FLIT rate is load% per input.
    integer dp, dd, gp;
    always @(negedge clk) begin
        if (!rst) begin
            for (gp = 0; gp < N; gp = gp + 1)
                if (pkt_left[gp] > 0)
                    gen_one(gp);
                else if (gen_on && ({$random(seed)} % (100 * pktlen)) < load)
                    gen_one(gp);
            for (dp = 0; dp < N; dp = dp + 1)
                out_ready[dp] = (({$random(seed)} % 100) >= stall);
        end
        for (dd = 0; dd < 2; dd = dd + 1)
            for (dp = 0; dp < N; dp = dp + 1) begin
                in_valid[dd*N + dp] = 1'b0;
                if (!rst && rd_ptr[dd][dp] < gen_cnt[dp] && in_ready[dd*N + dp]) begin
                    in_valid[dd*N + dp] = 1'b1;
                    in_flit[(dd*N + dp)*DW +: DW] = gen_flit[dp][rd_ptr[dd][dp] % QD];
                end
            end
    end

    // ---------------- measurement (posedge) ----------------
    integer errors = 0;
    integer mb, mj, src, sq, lat, k;
    reg [DW-1:0] of;
    integer next_seq [0:1][0:N-1];
    integer delivered_all [0:1];
    integer win_flits [0:1];                  // delivered inside the window
    integer serv [0:1][0:N-1];                // per-input, inside the window
    // latency of flits GENERATED inside the window
    integer m_cnt [0:1];
    real    m_sum [0:1];
    integer m_max [0:1];
    integer m_in_cnt [0:1][0:N-1];
    real    m_in_sum [0:1][0:N-1];
    integer m_in_max [0:1][0:N-1];
    integer win_start, win_end;
    integer cls_hist [0:3];
    integer ovr_cycles = 0;
    integer lat_hist [0:1][0:1023];           // for the 99th percentile

    always @(posedge clk) if (!rst) begin
        cyc = cyc + 1;
        if (cyc > win_start && cyc <= win_end) begin
            cls_hist[cls_a] = cls_hist[cls_a] + 1;
            if (ovr_a) ovr_cycles = ovr_cycles + 1;
        end
        for (mb = 0; mb < 2; mb = mb + 1) begin
            for (mj = 0; mj < N; mj = mj + 1)
                if (in_valid[mb*N + mj]) rd_ptr[mb][mj] = rd_ptr[mb][mj] + 1;
            if (perr[mb*N +: N] !== {N{1'b0}}) begin
                errors = errors + 1;
                if (errors <= 5) $display("  ERROR t=%0t proto_err", $time);
            end
            for (mj = 0; mj < N; mj = mj + 1)
                if (out_valid[mb*N + mj]) begin
                    of  = out_flit[(mb*N + mj)*DW +: DW];
                    src = of[25:22];
                    sq  = of[21:0];
                    if (src >= N || sq != next_seq[mb][src]) begin
                        errors = errors + 1;
                        if (errors <= 5)
                            $display("  ERROR t=%0t router %0d: source %0d seq %0d, expected %0d",
                                     $time, mb, src, sq, (src < N) ? next_seq[mb][src] : -1);
                    end
                    if (src < N) begin
                        next_seq[mb][src] = sq + 1;
                        delivered_all[mb] = delivered_all[mb] + 1;
                        if (cyc > win_start && cyc <= win_end) begin
                            win_flits[mb] = win_flits[mb] + 1;
                            serv[mb][src] = serv[mb][src] + 1;
                        end
                        k = gen_time[src][sq % QD];
                        if (k > win_start && k <= win_end) begin
                            lat = cyc - k;
                            m_cnt[mb] = m_cnt[mb] + 1;
                            m_sum[mb] = m_sum[mb] + lat;
                            if (lat > m_max[mb]) m_max[mb] = lat;
                            m_in_cnt[mb][src] = m_in_cnt[mb][src] + 1;
                            m_in_sum[mb][src] = m_in_sum[mb][src] + lat;
                            if (lat > m_in_max[mb][src]) m_in_max[mb][src] = lat;
                            lat_hist[mb][(lat > 1023) ? 1023 : lat] =
                                lat_hist[mb][(lat > 1023) ? 1023 : lat] + 1;
                        end
                    end
                end
        end
    end

    // ---------------- reporting ----------------
    function real jain;                       // Jain's index over 5 values
        input integer b;
        real s, s2;
        integer q;
        begin
            s = 0; s2 = 0;
            for (q = 0; q < N; q = q + 1) begin
                s  = s  + serv[b][q];
                s2 = s2 + serv[b][q] * serv[b][q];
            end
            jain = (s2 > 0) ? (s * s) / (N * s2) : 0.0;
        end
    endfunction

    function integer p99;
        input integer b;
        integer q, acc, target;
        begin
            target = (m_cnt[b] * 99 + 99) / 100;
            acc = 0; p99 = 0;
            for (q = 0; q < 1024; q = q + 1) begin
                acc = acc + lat_hist[b][q];
                if (acc < target) p99 = q + 1;
            end
        end
    endfunction

    function real in_lat_spread;              // worst / best per-input mean latency
        input integer b;
        real lo, hi, m;
        integer q;
        begin
            lo = 1.0e9; hi = 0.0;
            for (q = 0; q < N; q = q + 1)
                if (m_in_cnt[b][q] > 0) begin
                    m = m_in_sum[b][q] / m_in_cnt[b][q];
                    if (m < lo) lo = m;
                    if (m > hi) hi = m;
                end
            in_lat_spread = (lo > 0 && lo < 1.0e9) ? hi / lo : 0.0;
        end
    endfunction

    integer b, q, offered_win, drained;
    initial begin
        if (!$value$plusargs("seed=%d",    seed))    seed    = 1;
        seed0 = seed;                         // $random overwrites seed
        if (!$value$plusargs("pattern=%d", pattern)) pattern = 0;
        if (!$value$plusargs("load=%d",    load))    load    = 60;
        if (!$value$plusargs("pktlen=%d",  pktlen))  pktlen  = 1;
        if (!$value$plusargs("stall=%d",   stall))   stall   = 0;
        if (!$value$plusargs("warmup=%d",  warmup))  warmup  = 1000;
        if (!$value$plusargs("cycles=%d",  cycles))  cycles  = 10000;
        if ($value$plusargs("csv=%s", csv_path)) csv = $fopen(csv_path, "a");
        win_start = warmup; win_end = warmup + cycles;

        for (q = 0; q < N; q = q + 1) begin
            gen_cnt[q] = 0; pkt_left[q] = 0; pkt_dx[q] = 0; pkt_dy[q] = 0;
        end
        for (b = 0; b < 2; b = b + 1) begin
            delivered_all[b] = 0; win_flits[b] = 0; m_cnt[b] = 0; m_sum[b] = 0; m_max[b] = 0;
            for (q = 0; q < N; q = q + 1) begin
                rd_ptr[b][q] = 0; next_seq[b][q] = 0; serv[b][q] = 0;
                m_in_cnt[b][q] = 0; m_in_sum[b][q] = 0; m_in_max[b][q] = 0;
            end
            for (q = 0; q < 1024; q = q + 1) lat_hist[b][q] = 0;
        end
        for (q = 0; q < 4; q = q + 1) cls_hist[q] = 0;
        in_valid = 0; in_flit = 0; out_ready = {N{1'b1}};

        repeat (3) @(posedge clk);
        @(negedge clk) rst = 0;
        gen_on = 1;
        wait (cyc >= win_end);
        @(negedge clk) gen_on = 0;
        //  drain: wait until both routers delivered everything generated
        drained = 0;
        while (!drained && cyc < win_end + 200000) begin
            @(posedge clk);
            drained = (delivered_all[0] == gen_cnt[0]+gen_cnt[1]+gen_cnt[2]+gen_cnt[3]+gen_cnt[4]) &&
                      (delivered_all[1] == gen_cnt[0]+gen_cnt[1]+gen_cnt[2]+gen_cnt[3]+gen_cnt[4]);
        end
        if (!drained) begin
            errors = errors + 1;
            $display("  ERROR: not drained - generated %0d, delivered %0d / %0d",
                     gen_cnt[0]+gen_cnt[1]+gen_cnt[2]+gen_cnt[3]+gen_cnt[4],
                     delivered_all[0], delivered_all[1]);
        end

        $display("");
        $display("  tb_perf  seed %0d  pattern %0s  load %0d%%  pktlen %0d  stall %0d%%  window %0d cycles",
                 seed0, pattern ? "HOTSPOT" : "UNIFORM", load, pktlen, stall, cycles);
        $display("  AGE_W_OCC %0d  TH_LOW %0d  TH_HIGH %0d  WAIT_PANIC %0d",
                 `ARB_AGE_W_OCC, `TH_LOW, `TH_HIGH, `WAIT_PANIC);
        $display("  router     thru(fl/cyc) avg_lat  p99  max_lat  jain   in_lat_spread  delivered");
        for (b = 0; b < 2; b = b + 1)
            $display("  %0s  %8.4f   %7.2f  %4d  %5d   %6.4f  %6.3f        %0d",
                     b ? "baseline" : "adaptive", 1.0 * win_flits[b] / cycles,
                     (m_cnt[b] > 0) ? m_sum[b] / m_cnt[b] : 0.0, p99(b), m_max[b],
                     jain(b), in_lat_spread(b), delivered_all[b]);
        $display("  adaptive class cycles  LOW %0d  MED %0d  HIGH %0d   override %0d",
                 cls_hist[0], cls_hist[1], cls_hist[2], ovr_cycles);
        $display("  scoreboard errors : %0d", errors);
        if (errors == 0) $display("  RUN VALID"); else $display("  RUN INVALID");

        if (csv != 0) begin
            for (b = 0; b < 2; b = b + 1)
                $fdisplay(csv, "%0s,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0.4f,%0.3f,%0d,%0d,%0.4f,%0.4f,%0d,%0d,%0d,%0d,%0d,%0d",
                    b ? "baseline" : "adaptive", seed0, pattern, load, pktlen, stall,
                    `ARB_AGE_W_OCC, `TH_LOW, `TH_HIGH, `WAIT_PANIC, cycles,
                    1.0 * win_flits[b] / cycles,
                    (m_cnt[b] > 0) ? m_sum[b] / m_cnt[b] : 0.0, p99(b), m_max[b],
                    jain(b), in_lat_spread(b),
                    cls_hist[0], cls_hist[1], cls_hist[2], ovr_cycles, errors, `FIFO_DEPTH);
            $fclose(csv);
        end
        $finish;
    end

endmodule
