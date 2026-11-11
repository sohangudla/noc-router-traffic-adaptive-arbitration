//==========================================================================
//  basys3_top.v  -  on-board demonstration wrapper for the B058 router
//
//  The router has 382 signal pins; the Basys-3 package has 106. So the
//  board does not drive the router's ports from outside. Instead this
//  wrapper generates traffic ON CHIP and checks it ON CHIP, and the board
//  I/O only sets the experiment and shows the result.
//
//  WHAT IS ON THE CHIP
//    Two routers side by side, at node (1,1):
//        dut_a  FORCE_RR = 0   adaptive arbitration
//        dut_b  FORCE_RR = 1   round-robin baseline
//    Five LFSR traffic generators, one per input. Each generated flit is
//    queued for BOTH routers in separate 16-entry source queues, so both
//    are offered identical traffic and each drains at its own pace.
//    Five sinks per router that check every flit arrives in per-source
//    order (any loss, duplicate or reordering latches the error LED).
//
//  CONTROLS
//    sw[3:0]   offered load, sw/16 flits per cycle per input (0 = idle)
//    sw[4]     0 uniform random, 1 hotspot (70% to node (3,1))
//    sw[5]     0 single-flit packets, 1 four-flit packets
//    sw[6]     random output stalls (each output ready 75% of cycles)
//    sw[7]     display: 0 adaptive router, 1 baseline router
//    btnC      reset
//
//  DISPLAY
//    7-segment  flits delivered by the selected router in the last
//               2^20 router cycles, divided by 2^8 (hex). Throughput in
//               flits/cycle = value * 256 / 2^20 = value / 4096.
//    led[1:0]   adaptive router traffic class (00 LOW, 01 MED, 10 HIGH)
//    led[2]     starvation override active (adaptive)
//    led[3]     adaptive sink error (latched)
//    led[4]     baseline sink error (latched)
//    led[5]     any protocol error (latched)
//    led[6]     adaptive source queue overflowed (load too high, latched)
//    led[7]     baseline source queue overflowed (load too high, latched)
//    led[15]    heartbeat, ~1 Hz at the router clock
//
//  CLOCK
//    An MMCM derives the router clock from the 100 MHz board oscillator.
//    ROUTER_MHZ must not exceed the post-route Fmax of the ADAPTIVE build.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module basys3_top #(
    parameter real CLKOUT_DIV = 20.0          // VCO 1000 MHz / 20 = 50 MHz
)(
    input  wire        clk,                    // 100 MHz, W5
    input  wire        btnC,
    input  wire [15:0] sw,
    output wire [15:0] led,
    output reg  [6:0]  seg,
    output wire        dp,
    output reg  [3:0]  an
);

    localparam N  = `N_PORTS;
    localparam DW = `DATA_W;

    //------------------------------------------------------------ clocking
    wire clk_fb, clk_mmcm, locked, rclk;
    MMCME2_BASE #(
        .CLKIN1_PERIOD   (10.0),
        .CLKFBOUT_MULT_F (10.0),               // VCO = 1000 MHz
        .DIVCLK_DIVIDE   (1),
        .CLKOUT0_DIVIDE_F(CLKOUT_DIV)
    ) u_mmcm (
        .CLKIN1(clk), .CLKFBIN(clk_fb), .CLKFBOUT(clk_fb),
        .CLKOUT0(clk_mmcm), .LOCKED(locked), .RST(1'b0), .PWRDWN(1'b0),
        .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(),
        .CLKOUT3(), .CLKOUT3B(), .CLKOUT4(), .CLKOUT5(), .CLKOUT6(),
        .CLKFBOUTB());
    BUFG u_bufg (.I(clk_mmcm), .O(rclk));

    //  reset: button or MMCM not locked, synchronised into rclk
    reg [2:0] rst_sync = 3'b111;
    always @(posedge rclk or negedge locked)
        if (!locked) rst_sync <= 3'b111;
        else         rst_sync <= {rst_sync[1:0], btnC};
    wire rst = rst_sync[2];

    //  switches are slow; register them into rclk once
    reg [15:0] sw_q;
    always @(posedge rclk) sw_q <= sw;
    wire [3:0] load    = sw_q[3:0];
    wire       hotspot = sw_q[4];
    wire       pkt4    = sw_q[5];
    wire       stalls  = sw_q[6];

    //------------------------------------------------------------ randomness
    //  32-bit Galois LFSR, one per input, plus one for the output stalls.
    //  Both routers consume the SAME draws.
    function [31:0] lfsr_next;
        input [31:0] s;
        lfsr_next = s[0] ? (s >> 1) ^ 32'hA3000000 : (s >> 1);
    endfunction

    reg [31:0] rnd [0:N];
    integer r;
    always @(posedge rclk)
        if (rst) for (r = 0; r <= N; r = r + 1) rnd[r] <= 32'h1234_5678 ^ (r * 32'h9E37_79B9);
        else     for (r = 0; r <= N; r = r + 1) rnd[r] <= lfsr_next(rnd[r]);

    //------------------------------------------------------------ routers
    wire [2*N-1:0]    in_ready, out_valid, perr;
    wire [2*N*DW-1:0] out_flit;
    reg  [2*N-1:0]    in_valid;
    reg  [2*N*DW-1:0] in_flit;
    wire [N-1:0]      out_ready = stalls ? {rnd[N][3:2] != 2'b00, rnd[N][7:6] != 2'b00,
                                            rnd[N][11:10] != 2'b00, rnd[N][15:14] != 2'b00,
                                            rnd[N][19:18] != 2'b00} : {N{1'b1}};
    wire [1:0] cls_a;
    wire       ovr_a;

    router_top #(.FORCE_RR(0)) dut_a (
        .clk(rclk), .rst(rst), .cur_x(2'd1), .cur_y(2'd1),
        .in_valid(in_valid[0 +: N]), .in_flit(in_flit[0 +: N*DW]), .in_ready(in_ready[0 +: N]),
        .out_valid(out_valid[0 +: N]), .out_flit(out_flit[0 +: N*DW]), .out_ready(out_ready),
        .agg_score(), .traffic_class(cls_a), .override_hit(ovr_a), .proto_err(perr[0 +: N]),
        .occ_flat());
    router_top #(.FORCE_RR(1)) dut_b (
        .clk(rclk), .rst(rst), .cur_x(2'd1), .cur_y(2'd1),
        .in_valid(in_valid[N +: N]), .in_flit(in_flit[N*DW +: N*DW]), .in_ready(in_ready[N +: N]),
        .out_valid(out_valid[N +: N]), .out_flit(out_flit[N*DW +: N*DW]), .out_ready(out_ready),
        .agg_score(), .traffic_class(), .override_hit(), .proto_err(perr[N +: N]),
        .occ_flat());

    //------------------------------------------------------------ sources
    //  ONE generator per input decides, every cycle, whether a new flit is
    //  offered - the same decision for both routers. The flit is then
    //  pushed into a separate 16-entry source queue per router, and each
    //  router drains its own queue at its own pace. So both routers are
    //  offered exactly the same traffic, and neither router's speed holds
    //  the other back: delivered counts can genuinely differ.
    //  If a router falls so far behind that its queue fills, the flit is
    //  dropped AT THE SOURCE and led[6]/led[7] latch - that load is past
    //  what the router can carry, and the display is then not comparable.
    localparam QD = 16;
    reg [21:0]   seq   [0:N-1];
    reg [1:0]    left  [0:N-1];                 // flits left in current packet
    reg [1:0]    pdx [0:N-1], pdy [0:N-1];
    reg [DW-1:0] gflit [0:N-1];                 // flit generated this cycle
    reg          gval  [0:N-1];
    wire [1:0]   hdx [0:N-1], hdy [0:N-1];
    genvar gg;
    generate
        for (gg = 0; gg < N; gg = gg + 1) begin : g_dst
            wire hot = hotspot && (rnd[gg][31:25] < 7'd90);     // 90/128 = 70%
            assign hdx[gg] = hot ? 2'd3 : rnd[gg][11:10];
            assign hdy[gg] = hot ? 2'd1 : rnd[gg][13:12];
        end
    endgenerate

    integer p;
    always @(posedge rclk) begin
        for (p = 0; p < N; p = p + 1) begin
            gval[p] <= 1'b0;
            if (rst) begin
                seq[p] <= 0; left[p] <= 0; pdx[p] <= 0; pdy[p] <= 0; gflit[p] <= 0;
            end else if (left[p] != 0) begin                    // continue a packet
                gflit[p] <= {(left[p] == 1) ? `FT_TAIL : `FT_BODY, pdx[p], pdy[p], p[3:0], seq[p]};
                gval[p]  <= 1'b1;
                left[p]  <= left[p] - 1'b1;
                seq[p]   <= seq[p] + 1'b1;
            end else if (load != 0 && rnd[p][7:0] < {load, 4'b0000}
                         && (!pkt4 || rnd[p][9:8] == 2'b00)) begin   // new packet
                //  pkt4: a packet starts with 1/4 the chance, so the offered
                //  FLIT rate stays load/16 per input
                pdx[p]   <= hdx[p];
                pdy[p]   <= hdy[p];
                gflit[p] <= {pkt4 ? `FT_HEAD : `FT_SINGLE, hdx[p], hdy[p], p[3:0], seq[p]};
                gval[p]  <= 1'b1;
                left[p]  <= pkt4 ? 2'd3 : 2'd0;
                seq[p]   <= seq[p] + 1'b1;
            end
        end
    end

    //  per-router source queues: ten small FIFOs, distributed RAM
    wire [2*N-1:0] q_full, q_ovf;
    wire [2*N-1:0] q_nonempty;
    wire [2*N*DW-1:0] q_head;
    generate
        for (gg = 0; gg < 2*N; gg = gg + 1) begin : g_sq
            localparam integer SRC = gg % N;
            reg [DW-1:0] mem [0:QD-1];
            reg [3:0]    wp, rp;
            reg [4:0]    n;
            reg          ovf_l;
            reg          admit;                 // current packet admitted
            reg [21:0]   qseq;                  // sequence, numbered at entry
            //  A packet is admitted WHOLE or not at all: at its first flit
            //  there must be room for all of it. Flits are numbered as they
            //  enter this queue, so a packet dropped at the source (load
            //  past saturation) never shows up as a gap at the sink -
            //  the sinks keep checking for router loss exactly.
            wire first    = (gflit[SRC][31:30] == `FT_HEAD) || (gflit[SRC][31:30] == `FT_SINGLE);
            wire room     = (n + (pkt4 ? 5'd4 : 5'd1)) <= QD;
            wire push     = gval[SRC] && (first ? room : admit);
            wire pop      = in_valid[gg];
            always @(posedge rclk) begin
                if (push) mem[wp] <= {gflit[SRC][31:22], qseq};
                if (rst) begin
                    wp <= 0; rp <= 0; n <= 0; ovf_l <= 1'b0; admit <= 1'b0; qseq <= 0;
                end else begin
                    if (gval[SRC] && first) admit <= room;
                    if (push) begin wp <= wp + 1'b1; qseq <= qseq + 1'b1; end
                    if (pop)  rp <= rp + 1'b1;
                    n <= n + push - pop;
                    if (gval[SRC] && first && !room) ovf_l <= 1'b1;
                end
            end
            assign q_nonempty[gg] = (n != 0);
            assign q_head[gg*DW +: DW] = mem[rp];
            assign q_ovf[gg] = ovf_l;
        end
    endgenerate
    wire ovf0 = |q_ovf[0 +: N];
    wire ovf1 = |q_ovf[N +: N];

    //  each router takes the head of its own queue when it is ready
    integer d, q;
    always @* begin
        for (d = 0; d < 2; d = d + 1)
            for (q = 0; q < N; q = q + 1) begin
                in_valid[d*N + q] = q_nonempty[d*N + q] & in_ready[d*N + q];
                in_flit[(d*N + q)*DW +: DW] = q_head[(d*N + q)*DW +: DW];
            end
    end

    //------------------------------------------------------------ sinks
    reg [21:0] expect [0:2*N-1];               // [router*N + source]
    reg        err    [0:1];
    reg        perr_l;
    integer    s, o, src, dd;
    always @(posedge rclk) begin
        if (rst) begin
            for (s = 0; s < 2*N; s = s + 1) expect[s] <= 0;
            err[0] <= 0; err[1] <= 0; perr_l <= 0;
        end else begin
            if (|perr) perr_l <= 1'b1;
            for (dd = 0; dd < 2; dd = dd + 1)
                for (o = 0; o < N; o = o + 1)
                    if (out_valid[dd*N + o]) begin
                        src = out_flit[(dd*N + o)*DW + 22 +: 4];
                        if (src >= N || out_flit[(dd*N + o)*DW +: 22] != expect[dd*N + src])
                            err[dd] <= 1'b1;
                        else
                            expect[dd*N + src] <= out_flit[(dd*N + o)*DW +: 22] + 1'b1;
                    end
        end
    end

    //------------------------------------------------------------ throughput
    //  Flits delivered per router in a 2^20-cycle window.
    reg [19:0] win;
    reg [23:0] cnt [0:1], shown [0:1];
    function [2:0] popc5; input [4:0] v; popc5 = v[0]+v[1]+v[2]+v[3]+v[4]; endfunction
    always @(posedge rclk) begin
        if (rst) begin
            win <= 0; cnt[0] <= 0; cnt[1] <= 0; shown[0] <= 0; shown[1] <= 0;
        end else begin
            win <= win + 1'b1;
            if (win == 20'hFFFFF) begin
                shown[0] <= cnt[0] + popc5(out_valid[0 +: N]);
                shown[1] <= cnt[1] + popc5(out_valid[N +: N]);
                cnt[0] <= 0; cnt[1] <= 0;
            end else begin
                cnt[0] <= cnt[0] + popc5(out_valid[0 +: N]);
                cnt[1] <= cnt[1] + popc5(out_valid[N +: N]);
            end
        end
    end

    //------------------------------------------------------------ display
    wire [15:0] value = sw_q[7] ? shown[1][23:8] : shown[0][23:8];
    reg  [16:0] scan;
    always @(posedge rclk) scan <= scan + 1'b1;
    reg  [3:0] nib;
    always @* begin
        case (scan[16:15])
            2'd0: begin an = 4'b1110; nib = value[3:0];   end
            2'd1: begin an = 4'b1101; nib = value[7:4];   end
            2'd2: begin an = 4'b1011; nib = value[11:8];  end
            default: begin an = 4'b0111; nib = value[15:12]; end
        endcase
        case (nib)                                  // segments g..a, active low
            4'h0: seg = 7'b1000000; 4'h1: seg = 7'b1111001; 4'h2: seg = 7'b0100100;
            4'h3: seg = 7'b0110000; 4'h4: seg = 7'b0011001; 4'h5: seg = 7'b0010010;
            4'h6: seg = 7'b0000010; 4'h7: seg = 7'b1111000; 4'h8: seg = 7'b0000000;
            4'h9: seg = 7'b0010000; 4'hA: seg = 7'b0001000; 4'hB: seg = 7'b0000011;
            4'hC: seg = 7'b1000110; 4'hD: seg = 7'b0100001; 4'hE: seg = 7'b0000110;
            default: seg = 7'b0001110;
        endcase
    end
    assign dp = 1'b1;

    reg [25:0] hb;
    always @(posedge rclk) hb <= hb + 1'b1;

    assign led = {hb[25], 7'd0, ovf1, ovf0, perr_l, err[1], err[0], ovr_a, cls_a};

endmodule
