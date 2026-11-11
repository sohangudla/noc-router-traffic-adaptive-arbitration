//==========================================================================
//  tb_starvation.v  -  the starvation override, exercised for real
//
//  REGRESSION_DEFINES: -DTH_HIGH=8'd255
//
//  The weighted score alone almost never leaves HIGH mode under heavy load,
//  so in normal traffic the override never fires. To test the GUARANTEE,
//  this bench is compiled with TH_HIGH = 255: the score can then never
//  select HIGH, and the router sits in MEDIUM (occupancy-aware) mode.
//
//  ADVERSARY
//    North, South and West flood output EAST with back-to-back flits, so
//    their buffers stay nearly full. Local then offers ONE flit to EAST.
//    The occupancy arbiter always prefers a fuller buffer, so Local - with
//    one flit queued - loses every round. Without the override it would
//    wait forever.
//
//  CHECKS (adaptive build)
//    - the router really is in MEDIUM while Local waits
//    - override_hit asserts once Local has waited WAIT_PANIC cycles
//    - Local's flit is delivered within WAIT_PANIC + 10 cycles
//  CHECK (baseline build)
//    - round-robin serves Local within 2*N cycles
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_starvation;

    localparam N  = `N_PORTS;
    localparam DW = `DATA_W;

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
                $display("  FAIL  t=%0t  %0s", $time, name);
            end
        end
    endtask

    reg  [N-1:0]    in_valid [0:1];
    reg  [N*DW-1:0] in_flit  [0:1];
    wire [N-1:0]    in_ready [0:1], out_valid [0:1];
    wire [N*DW-1:0] out_flit [0:1];
    wire [`CLASS_W-1:0] cls [0:1];
    wire            ovr [0:1];

    router_top #(.FORCE_RR(0)) dut_a (
        .clk(clk), .rst(rst), .cur_x(2'd1), .cur_y(2'd1),
        .in_valid(in_valid[0]), .in_flit(in_flit[0]), .in_ready(in_ready[0]),
        .out_valid(out_valid[0]), .out_flit(out_flit[0]), .out_ready({N{1'b1}}),
        .agg_score(), .traffic_class(cls[0]), .override_hit(ovr[0]), .proto_err(),
        .occ_flat());
    router_top #(.FORCE_RR(1)) dut_b (
        .clk(clk), .rst(rst), .cur_x(2'd1), .cur_y(2'd1),
        .in_valid(in_valid[1]), .in_flit(in_flit[1]), .in_ready(in_ready[1]),
        .out_valid(out_valid[1]), .out_flit(out_flit[1]), .out_ready({N{1'b1}}),
        .agg_score(), .traffic_class(cls[1]), .override_hit(ovr[1]), .proto_err(),
        .occ_flat());

    // flooders always have a flit; Local has one flit pending when armed
    reg     local_pending [0:1];
    integer d, p, j;
    reg     armed = 0;
    always @(negedge clk) begin
        for (d = 0; d < 2; d = d + 1) begin
            in_valid[d] = 0;
            if (!rst) begin
                for (p = 0; p < 4; p = p + 1)
                    if (p != `DIR_E && in_ready[d][p]) begin
                        in_valid[d][p] = 1'b1;
                        in_flit[d][p*DW +: DW] = {`FT_SINGLE, 2'd3, 2'd1, 26'h0000001};
                    end
                if (local_pending[d] && in_ready[d][`DIR_L]) begin
                    in_valid[d][`DIR_L] = 1'b1;
                    in_flit[d][`DIR_L*DW +: DW] = {`FT_SINGLE, 2'd3, 2'd1, 26'h3FFFFFF};
                end
            end
        end
    end

    integer cyc = 0, t_inj [0:1], t_out [0:1];
    integer med_cycles = 0, ovr_seen = 0;
    always @(posedge clk) if (!rst) begin
        cyc = cyc + 1;
        for (d = 0; d < 2; d = d + 1) begin
            if (in_valid[d][`DIR_L]) begin local_pending[d] = 0; t_inj[d] = cyc; end
            if (out_valid[d][`DIR_E] && out_flit[d][`DIR_E*DW +: 26] == 26'h3FFFFFF)
                t_out[d] = cyc;
        end
        if (armed && t_out[0] < 0) begin
            if (cls[0] == `CLS_MED) med_cycles = med_cycles + 1;
            if (ovr[0]) ovr_seen = 1;
        end
    end

    initial begin
        for (d = 0; d < 2; d = d + 1) begin
            in_valid[d] = 0; in_flit[d] = 0; local_pending[d] = 0;
            t_inj[d] = -1; t_out[d] = -1;
        end
        $display("");
        $display("==========================================================");
        $display("  tb_starvation : override under an adversarial pattern");
        $display("  TH_HIGH = %0d  WAIT_PANIC = %0d", `TH_HIGH, `WAIT_PANIC);
        $display("==========================================================");
        repeat (3) @(posedge clk);
        @(negedge clk) rst = 0;
        repeat (40) @(posedge clk);            // let the flood fill buffers
        @(negedge clk);
        local_pending[0] = 1; local_pending[1] = 1; armed = 1;
        repeat (600) @(posedge clk);

        $display("  adaptive : Local flit injected cycle %0d, delivered cycle %0d (wait %0d)",
                 t_inj[0], t_out[0], t_out[0] - t_inj[0]);
        $display("             cycles in MEDIUM while waiting %0d, override fired %0d",
                 med_cycles, ovr_seen);
        $display("  baseline : Local flit injected cycle %0d, delivered cycle %0d (wait %0d)",
                 t_inj[1], t_out[1], t_out[1] - t_inj[1]);

        check(t_out[0] > 0, "adaptive: starved flit eventually delivered");
        check(med_cycles > 100, "adaptive: router was in MEDIUM (occupancy) mode");
        check(ovr_seen == 1, "adaptive: starvation override fired");
        check(t_out[0] - t_inj[0] <= `WAIT_PANIC + 10,
              "adaptive: served within WAIT_PANIC + 10 cycles");
        check(t_out[0] - t_inj[0] >= `WAIT_PANIC - 10,
              "adaptive: occupancy policy really did starve it until the override");
        check(t_out[1] > 0 && t_out[1] - t_inj[1] <= 2 * N,
              "baseline: round-robin serves it within 2N cycles");

        $display("");
        $display("==========================================================");
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0) $display("  ==========  TEST PASSED  ==========");
        else             $display("  ==========  TEST FAILED  ==========");
        $display("==========================================================");
        $finish;
    end

    //  Waveform capture for the report: compile with -DWAVES.
`ifdef WAVES
    initial begin
        $dumpfile("wave_starvation.vcd");
        $dumpvars(1, tb_starvation.dut_a);
        $dumpvars(1, tb_starvation.dut_b);
    end
`endif

endmodule
