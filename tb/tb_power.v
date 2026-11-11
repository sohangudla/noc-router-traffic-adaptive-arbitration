//==========================================================================
//  tb_power.v  -  fixed stimulus for switching-activity (SAIF) capture
//
//  Drives ONE router_top (RTL, or the post-route functional netlist that
//  Vivado writes with write_verilog -mode funcsim) with a reproducible
//  traffic phase sequence. The same file and the same seed are used for
//  all four power builds (adaptive/baseline x USE_CE 1/0), so they see
//  identical input activity:
//
//      phase 1   2000 cycles idle               (clock-enable matters here)
//      phase 2   4000 cycles uniform, 20% load, single-flit packets
//      phase 3   4000 cycles hotspot, 15% load, single-flit packets
//      phase 4   2000 cycles idle
//
//  Clock 50 MHz (20 ns), the router clock used on the Basys-3 board.
//  The SAIF is recorded by the simulator script, not by this file.
//  Prints the number of flits delivered so the four runs can be checked
//  for equal work.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps

module tb_power;

    localparam N  = 5;
    localparam DW = 32;

    reg clk = 0, rst = 1;
    always #10 clk = ~clk;                      // 50 MHz

    reg  [N-1:0]    in_valid = 0;
    reg  [N*DW-1:0] in_flit  = 0;
    wire [N-1:0]    in_ready, out_valid, proto_err;
    wire [N*DW-1:0] out_flit;
    wire [7:0]      agg_score;
    wire [1:0]      traffic_class;
    wire            override_hit;

    router_top dut (
        .clk(clk), .rst(rst), .cur_x(2'd1), .cur_y(2'd1),
        .in_valid(in_valid), .in_flit(in_flit), .in_ready(in_ready),
        .out_valid(out_valid), .out_flit(out_flit), .out_ready({N{1'b1}}),
        .agg_score(agg_score), .traffic_class(traffic_class),
        .override_hit(override_hit), .proto_err(proto_err), .occ_flat());

    // closed-loop sources, small queue per input (counts only; payload random)
    integer seed = 2026, p, c, delivered = 0, generated = 0;
    integer pend [0:N-1];
    integer phase_load, phase_hot;
    reg [31:0] r32;
    reg [3:0]  dst;                              // explicit widths: {dx, dy}
    reg [25:0] pay;

    integer mp;                                 // own loop variable per block
    always @(posedge clk) if (!rst)
        for (mp = 0; mp < N; mp = mp + 1) begin
            if (in_valid[mp]) pend[mp] = pend[mp] - 1;
            if (out_valid[mp]) delivered = delivered + 1;
        end

    always @(negedge clk) begin
        for (p = 0; p < N; p = p + 1) begin
            if (!rst && phase_load > 0 && ({$random(seed)} % 100) < phase_load) begin
                pend[p] = pend[p] + 1;
                generated = generated + 1;
            end
            in_valid[p] = (!rst && pend[p] > 0 && in_ready[p]);
            if (in_valid[p]) begin
                r32 = $random(seed);
                dst = (phase_hot && ({$random(seed)} % 100) < 70) ? 4'b1101 : r32[3:0];
                pay = $random(seed);
                in_flit[p*DW +: DW] = {2'b11, dst, pay};      // single flit, dest, payload
            end
        end
    end

    initial begin
        for (p = 0; p < N; p = p + 1) pend[p] = 0;
        phase_load = 0; phase_hot = 0;
        repeat (5) @(posedge clk);
        @(negedge clk) rst = 0;
        repeat (2000) @(posedge clk);                      // idle
        phase_load = 20; phase_hot = 0;
        repeat (4000) @(posedge clk);                      // uniform 20%
        phase_load = 15; phase_hot = 1;
        repeat (4000) @(posedge clk);                      // hotspot 15%
        phase_load = 0; phase_hot = 0;
        repeat (2000) @(posedge clk);                      // idle + drain
        $display("POWER_TB generated %0d delivered %0d proto_err %b", generated, delivered, proto_err);
        $finish;
    end
endmodule
