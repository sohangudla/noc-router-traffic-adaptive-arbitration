//==========================================================================
//  tb_basys3.v  -  the board wrapper, simulated before it goes on a board
//
//  REGRESSION_EXTRA: board/basys3_top.v ../tb/sim_stubs/xilinx_clk_stubs.v
//
//  Compile with tb/sim_stubs/xilinx_clk_stubs.v and rtl/board/basys3_top.v.
//  For each switch setting (pattern, packet size, stalls, load) the
//  wrapper runs for a while and the bench checks:
//    - flits are actually delivered by both routers
//    - the on-chip sinks report no loss / reorder (led[3], led[4])
//    - no protocol error (led[5])
//  Both routers get the same traffic, so their delivered counts are also
//  printed side by side.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_basys3;

    reg         clk = 0, btnC = 1;
    reg  [15:0] sw = 0;
    wire [15:0] led;
    wire [6:0]  seg;
    wire [3:0]  an;
    wire        dp;
    always #5 clk = ~clk;                       // 100 MHz board clock

    basys3_top dut (.clk(clk), .btnC(btnC), .sw(sw), .led(led), .seg(seg), .dp(dp), .an(an));

    integer errors = 0, checks = 0, t;
    task check;
        input cond;
        input [8*48-1:0] name;
        begin
            checks = checks + 1;
            if (!cond) begin errors = errors + 1; $display("  FAIL  %0s", name); end
        end
    endtask

    task run_cfg;
        input [7:0] setting;
        input integer cycles;
        input         below_sat;            // offered load below saturation
        integer a0, b0;
        begin
            btnC = 1; sw = {8'h00, setting};
            repeat (200) @(posedge clk);
            btnC = 0;
            repeat (100) @(posedge clk);
            a0 = dut.cnt[0]; b0 = dut.cnt[1];
            repeat (cycles) @(posedge clk);
            $display("  sw=%b  load %2d/16  %0s  %0s  %0s : delivered adaptive %0d, baseline %0d   leds %b",
                     setting[6:0], setting[3:0], setting[4] ? "hotspot" : "uniform",
                     setting[5] ? "4-flit" : "1-flit", setting[6] ? "stalls" : "      ",
                     dut.cnt[0] - a0, dut.cnt[1] - b0, led[7:0]);
            check(dut.cnt[0] - a0 > 100 && dut.cnt[1] - b0 > 100, "both routers deliver traffic");
            check(led[3] == 1'b0, "adaptive sink: no loss or reorder");
            check(led[4] == 1'b0, "baseline sink: no loss or reorder");
            check(led[5] == 1'b0, "no protocol error");
            if (below_sat)
                check(led[7:6] == 2'b00, "no source-queue overflow below saturation");
        end
    endtask

    initial begin
        $display("");
        $display("==========================================================");
        $display("  tb_basys3 : on-chip traffic generators and checkers");
        $display("==========================================================");
        //  saturation: uniform ~40% (6/16), hotspot ~23% (3/16), less with stalls
        run_cfg(8'b0000_0100, 40000, 1);        // uniform, 1-flit, 4/16 load
        run_cfg(8'b0001_0011, 40000, 1);        // hotspot, 1-flit, 3/16
        run_cfg(8'b0010_0101, 40000, 1);        // uniform, 4-flit, 5/16
        run_cfg(8'b0111_0010, 40000, 1);        // hotspot, 4-flit, stalls, 2/16
        run_cfg(8'b0111_0101, 40000, 0);        // hotspot, 4-flit, stalls, 5/16 (overloaded)
        run_cfg(8'b0100_1111, 40000, 0);        // uniform, 1-flit, stalls, 15/16 (overloaded)
        $display("");
        $display("==========================================================");
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0) $display("  ==========  TEST PASSED  ==========");
        else             $display("  ==========  TEST FAILED  ==========");
        $display("==========================================================");
        $finish;
    end
endmodule
