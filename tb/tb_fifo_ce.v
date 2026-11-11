//==========================================================================
//  tb_fifo_ce.v  -  self-checking testbench for fifo_ce
//
//  Every check goes through check() which counts errors.  The run ends
//  with a PASS or FAIL banner and a non-zero error count on failure, so
//  the result does not depend on anyone reading the waveform.
//
//  A watchdog kills the simulation if it ever hangs.
//
//  Run in Vivado:   xvlog -i ../rtl ../rtl/fifo_ce.v tb_fifo_ce.v
//                   xelab -debug typical tb_fifo_ce -s tb
//                   xsim tb -runall
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_fifo_ce;

    localparam DATA_W = `DATA_W;
    localparam DEPTH  = `FIFO_DEPTH;
    localparam OW1    = (DEPTH * 5) / 8;     // offset-wrap test sizes
    localparam OW2    = (DEPTH * 3) / 8;
    localparam CNT_W  = `CNT_W;

    reg                clk = 0;
    reg                rst;
    reg                wr_en, rd_en;
    reg  [DATA_W-1:0]  din;
    wire [DATA_W-1:0]  dout;
    wire [CNT_W-1:0]   count;
    wire               empty, full, ce_active;
    wire [DATA_W-1:0]  head_flit;
    wire               head_valid;

    integer errors = 0;
    integer checks = 0;

    reg [DATA_W-1:0] popped;   // declared before the tasks that use it
    integer          i;

    always #5 clk = ~clk;              // 100 MHz

    fifo_ce #(.USE_CE(1)) dut (
        .clk(clk), .rst(rst),
        .wr_en(wr_en), .din(din),
        .rd_en(rd_en), .dout(dout),
        .count(count), .empty(empty), .full(full),
        .ce_active(ce_active),
        .head_flit(head_flit), .head_valid(head_valid)
    );

    // Second instance with USE_CE = 0, used only by test 8b to show the
    // behavioural contrast the power comparison relies on.
    reg                base_rst, base_wr, base_rd;
    reg  [DATA_W-1:0]  base_din;
    wire [DATA_W-1:0]  base_dout;

    fifo_ce #(.USE_CE(0)) dut_base (
        .clk(clk), .rst(base_rst),
        .wr_en(base_wr), .din(base_din),
        .rd_en(base_rd), .dout(base_dout),
        .count(), .empty(), .full(), .ce_active()
    );

    // ---- checking ------------------------------------------------------
    task check;
        input              cond;
        input [8*48-1:0]   name;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("  FAIL  t=%0t  %0s", $time, name);
            end
        end
    endtask

    task check_eq;
        input [31:0]       got;
        input [31:0]       exp;
        input [8*48-1:0]   name;
        begin
            checks = checks + 1;
            if (got !== exp) begin
                errors = errors + 1;
                $display("  FAIL  t=%0t  %0s : got %0d (0x%08h), expected %0d (0x%08h)",
                         $time, name, got, got, exp, exp);
            end
        end
    endtask

    // ---- bus helpers ---------------------------------------------------
    task do_reset;
        begin
            rst = 1; wr_en = 0; rd_en = 0; din = 0;
            @(posedge clk); @(posedge clk);
            rst = 0;
            @(posedge clk);
        end
    endtask

    task push;                          // write one word
        input [DATA_W-1:0] d;
        begin
            @(negedge clk);
            din = d; wr_en = 1;
            @(posedge clk);
            @(negedge clk);
            wr_en = 0;
        end
    endtask

    task pop;                           // read one word into popped
        begin
            @(negedge clk);
            rd_en = 1;
            @(posedge clk);             // rptr advances here
            @(negedge clk);
            rd_en = 0;
            popped = dout;              // valid in the cycle after rd_en
        end
    endtask

    // ---- watchdog ------------------------------------------------------
    initial begin
        #200000;
        $display("");
        $display("  FAIL  watchdog expired - simulation hung");
        $display("==========  TEST FAILED  ==========");
        $finish;
    end

    // ---- stimulus ------------------------------------------------------
    initial begin
        $display("");
        $display("========== tb_fifo_ce : DATA_W=%0d DEPTH=%0d ==========",
                 DATA_W, DEPTH);

        //------------------------------------------------ 1. reset state
        do_reset;
        check(empty == 1'b1,  "after reset: empty asserted");
        check(full  == 1'b0,  "after reset: full deasserted");
        check_eq(count, 0,    "after reset: count is zero");

        //------------------------------------------------ 2. fill to full
        for (i = 0; i < DEPTH; i = i + 1) begin
            push(32'hA000_0000 + i);
            check_eq(count, i + 1, "count increments on each write");
        end
        check(full  == 1'b1, "full asserted when DEPTH words written");
        check(empty == 1'b0, "empty deasserted when data present");

        //------------------------------------------ 3. write when full is ignored
        push(32'hDEAD_BEEF);
        check_eq(count, DEPTH, "write while full does not change count");

        //------------------------------------------------ 4. drain in order
        for (i = 0; i < DEPTH; i = i + 1) begin
            pop;
            check_eq(popped, 32'hA000_0000 + i, "FIFO order preserved");
            check_eq(count, DEPTH - 1 - i, "count decrements on each read");
        end
        check(empty == 1'b1, "empty asserted after draining");
        check(full  == 1'b0, "full deasserted after draining");

        //------------------------------------------ 5. read when empty is ignored
        @(negedge clk); rd_en = 1; @(posedge clk); @(negedge clk); rd_en = 0;
        check_eq(count, 0, "read while empty does not change count");

        //------------------------------------------------ 6. pointer wraparound
        // The pointers have now wrapped once.  Refill and drain again: if
        // the wrap logic is wrong the data comes back in the wrong order.
        for (i = 0; i < DEPTH; i = i + 1)
            push(32'hB000_0000 + i);
        check(full == 1'b1, "full asserted after refill across the wrap");
        for (i = 0; i < DEPTH; i = i + 1) begin
            pop;
            check_eq(popped, 32'hB000_0000 + i, "order preserved across wrap");
        end
        check(empty == 1'b1, "empty asserted after second drain");

        //-------------------------------- 6b. wraparound at an offset
        // Push 5/8 of DEPTH, pop 3/8, push 5/8 more (5, 3, 5 at depth 8).
        // The write pointer now crosses the end of the array while the
        // read pointer is mid-array, which is the case a naive wrap
        // condition gets wrong. Scaled so it holds at any depth.
        for (i = 0; i < OW1; i = i + 1)
            push(32'hE000_0000 + i);
        for (i = 0; i < OW2; i = i + 1) begin
            pop;
            check_eq(popped, 32'hE000_0000 + i, "offset wrap: first words out");
        end
        for (i = OW1; i < 2*OW1; i = i + 1)
            push(32'hE000_0000 + i);
        check_eq(count, 2*OW1 - OW2, "offset wrap: 7/8 of depth queued");

        for (i = OW2; i < 2*OW1; i = i + 1) begin
            pop;
            check_eq(popped, 32'hE000_0000 + i, "offset wrap: remaining words in order");
        end
        check(empty == 1'b1, "empty after offset-wrap drain");

        //------------------------------------ 7. simultaneous read and write
        push(32'hC000_0001);
        push(32'hC000_0002);
        check_eq(count, 2, "two words queued before concurrent access");

        @(negedge clk);
        din = 32'hC000_0003; wr_en = 1; rd_en = 1;
        @(posedge clk);
        @(negedge clk);
        wr_en = 0; rd_en = 0;
        check_eq(count, 2, "concurrent read and write leaves count unchanged");
        check_eq(dout, 32'hC000_0001, "concurrent access returns the head");

        pop;
        check_eq(popped, 32'hC000_0002, "order held through concurrent access");
        pop;
        check_eq(popped, 32'hC000_0003, "word written during concurrent access");
        check(empty == 1'b1, "empty after concurrent-access sequence");

        //------------------------------------------ 8. clock enable behaviour
        // With USE_CE = 1, dout must HOLD while no read is issued.
        push(32'h1234_5678);
        pop;
        check_eq(popped, 32'h1234_5678, "CE variant delivers the flit");
        push(32'h8765_4321);            // new data in, but no read issued
        repeat (4) @(posedge clk);
        check_eq(dout, 32'h1234_5678,
                 "CE: dout holds last read value while idle");

        //------------------------- 8b. baseline must NOT hold (contrast)
        // The always-clocked instance is driven with the same stimulus.
        // Its dout follows the buffer head continuously - that difference
        // in switching activity is what the power comparison measures.
        base_rst = 1; base_wr = 0; base_rd = 0; base_din = 0;
        @(posedge clk); @(posedge clk);
        base_rst = 0;
        @(negedge clk); base_din = 32'h1111_1111; base_wr = 1;
        @(posedge clk); @(negedge clk); base_wr = 0;
        @(negedge clk); base_rd = 1;
        @(posedge clk); @(negedge clk); base_rd = 0;
        check_eq(base_dout, 32'h1111_1111, "baseline delivers the flit");
        @(negedge clk); base_din = 32'h2222_2222; base_wr = 1;
        @(posedge clk); @(negedge clk); base_wr = 0;
        repeat (4) @(posedge clk);
        @(negedge clk);
        check_eq(base_dout, 32'h2222_2222,
                 "baseline: dout free-runs to the new head");

        //------------------------------------ 8c. the peek port
        // Routing has to see the head BEFORE the flit is dequeued. These
        // checks are what make that contract real rather than intended.
        do_reset;
        check(head_valid == 1'b0, "peek: invalid while the FIFO is empty");

        push(32'hAAAA_0001);
        check(head_valid == 1'b1, "peek: valid once something is stored");
        check_eq(head_flit, 32'hAAAA_0001, "peek: shows the first flit");

        push(32'hAAAA_0002);
        push(32'hAAAA_0003);
        check_eq(head_flit, 32'hAAAA_0001,
                 "peek: still shows the OLDEST, not the newest");
        check_eq(count, 3, "peek: looking does not change occupancy");

        // peeking repeatedly must have no side effects at all
        repeat (5) @(posedge clk);
        check_eq(head_flit, 32'hAAAA_0001, "peek: stable while idle");
        check_eq(count, 3, "peek: still no side effect after many cycles");

        pop;
        check_eq(popped, 32'hAAAA_0001, "peek: the flit we saw is the one we got");
        check_eq(head_flit, 32'hAAAA_0002, "peek: advances to the next flit");
        check_eq(count, 2, "peek: occupancy dropped by exactly one");

        pop;
        check_eq(head_flit, 32'hAAAA_0003, "peek: advances again");
        pop;
        check(head_valid == 1'b0, "peek: invalid again once drained");
        check_eq(count, 0, "peek: FIFO is empty");

        //------------------------------------------------ 9. reset mid-flight
        push(32'hFFFF_0000);
        push(32'hFFFF_0001);
        do_reset;
        check_eq(count, 0, "reset clears occupancy");
        check(empty == 1'b1, "reset leaves FIFO empty");

        //------------------------------------------------ report
        $display("");
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0)
            $display("==========  TEST PASSED  ==========");
        else
            $display("==========  TEST FAILED  ==========");
        $display("");
        $finish;
    end

    //  Waveform capture for the report: compile with -DWAVES.
`ifdef WAVES
    initial begin
        $dumpfile("wave_fifo.vcd");
        $dumpvars(1, tb_fifo_ce);
        $dumpvars(1, tb_fifo_ce.dut);
    end
`endif

endmodule
