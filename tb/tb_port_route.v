//==========================================================================
//  tb_port_route.v  -  wormhole lock test
//
//  The body and tail flits in this test carry payloads that LOOK like a
//  different destination.  If the lock is broken and they get re-routed,
//  they go to a different output port and the test fails loudly.  That is
//  the whole point: a packet must never be split.
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_port_route;

    localparam DATA_W  = `DATA_W;
    localparam COORD_W = `COORD_W;
    localparam DIR_W   = `NOC_DIR_W;

    reg                 clk = 0;
    reg                 rst, flit_valid;
    reg  [DATA_W-1:0]   flit;
    reg  [COORD_W-1:0]  cur_x, cur_y;
    wire [DIR_W-1:0]    dir;
    wire                dir_valid, proto_err;

    integer errors = 0, checks = 0;

    always #5 clk = ~clk;

    reg flit_taken;                 // the flit leaves the buffer this cycle

    port_route dut (
        .clk(clk), .rst(rst),
        .flit_valid(flit_valid), .flit_taken(flit_taken), .flit(flit),
        .cur_x(cur_x), .cur_y(cur_y),
        .dir(dir), .dir_valid(dir_valid), .proto_err(proto_err)
    );

    task check_dir;
        input [DIR_W-1:0]  exp_dir;
        input              exp_val;
        input              exp_err;
        input [8*40-1:0]   name;
        begin
            checks = checks + 1;
            if (dir !== exp_dir || dir_valid !== exp_val || proto_err !== exp_err) begin
                errors = errors + 1;
                $display("  FAIL  t=%0t  %0s", $time, name);
                $display("        got dir=%0d valid=%0b err=%0b, expected dir=%0d valid=%0b err=%0b",
                         dir, dir_valid, proto_err, exp_dir, exp_val, exp_err);
            end
        end
    endtask

    task send;                      // present one flit; it is taken this cycle
        input [DATA_W-1:0] f;
        begin
            @(negedge clk);
            flit = f; flit_valid = 1; flit_taken = 1;
            #1;                     // let combinational outputs settle
        end
    endtask

    task present;                   // present one flit that is NOT taken
        input [DATA_W-1:0] f;
        begin
            @(negedge clk);
            flit = f; flit_valid = 1; flit_taken = 0;
            #1;
        end
    endtask

    task finish_cycle;
        begin
            @(posedge clk);
            @(negedge clk);
            flit_valid = 0;
        end
    endtask

    initial begin
        $display("");
        $display("========== tb_port_route : wormhole lock ==========");

        rst = 1; flit_valid = 0; flit_taken = 0; flit = 0; cur_x = 0; cur_y = 0;
        @(posedge clk); @(posedge clk);
        rst = 0;
        @(negedge clk);

        //---------------- packet A : head to (3,3), 2 body, tail --------
        // router is at (0,0), so the head routes EAST
        send({`FT_HEAD, 2'd3, 2'd3, 26'h0});
        check_dir(`DIR_E, 1'b1, 1'b0, "head routes EAST");
        finish_cycle;

        // body payload looks like destination (0,0) -> would be LOCAL
        send({`FT_BODY, 2'd0, 2'd0, 26'h111});
        check_dir(`DIR_E, 1'b1, 1'b0, "body follows the head, not its payload");
        finish_cycle;

        send({`FT_BODY, 2'd0, 2'd0, 26'h222});
        check_dir(`DIR_E, 1'b1, 1'b0, "second body still follows the head");
        finish_cycle;

        send({`FT_TAIL, 2'd0, 2'd0, 26'h333});
        check_dir(`DIR_E, 1'b1, 1'b0, "tail follows the head");
        finish_cycle;

        //---------------- packet B : must be routed fresh ---------------
        send({`FT_HEAD, 2'd0, 2'd2, 26'h0});
        check_dir(`DIR_N, 1'b1, 1'b0, "next packet routes fresh, not from the old lock");
        finish_cycle;

        send({`FT_TAIL, 2'd0, 2'd0, 26'h444});
        check_dir(`DIR_N, 1'b1, 1'b0, "packet B tail follows packet B head");
        finish_cycle;

        //---------------- a tail that has to WAIT keeps its route ------
        //  (fix B1) The tail sits at the head of the buffer for several
        //  cycles while it loses arbitration. The lock must survive until
        //  the tail actually leaves; the old design dropped it at once.
        send({`FT_HEAD, 2'd3, 2'd0, 26'h0});
        check_dir(`DIR_E, 1'b1, 1'b0, "packet C head routes EAST");
        finish_cycle;
        present({`FT_TAIL, 2'd0, 2'd0, 26'h666});
        check_dir(`DIR_E, 1'b1, 1'b0, "waiting tail, cycle 1: still EAST");
        finish_cycle;
        present({`FT_TAIL, 2'd0, 2'd0, 26'h666});
        check_dir(`DIR_E, 1'b1, 1'b0, "waiting tail, cycle 2: lock survives");
        finish_cycle;
        present({`FT_TAIL, 2'd0, 2'd0, 26'h666});
        check_dir(`DIR_E, 1'b1, 1'b0, "waiting tail, cycle 3: lock survives");
        finish_cycle;
        send({`FT_TAIL, 2'd0, 2'd0, 26'h666});
        check_dir(`DIR_E, 1'b1, 1'b0, "tail finally taken, still EAST");
        finish_cycle;

        //---------------- a head that waits does not lock yet ------------
        present({`FT_HEAD, 2'd0, 2'd3, 26'h0});
        check_dir(`DIR_N, 1'b1, 1'b0, "waiting head routes NORTH");
        finish_cycle;
        //  The head above never left, so no lock was taken: a body now has
        //  nothing to follow and must be flagged, not routed.
        present({`FT_BODY, 2'd0, 2'd0, 26'h777});
        check_dir(`DIR_E, 1'b0, 1'b1, "head never taken: body sees no lock");
        finish_cycle;

        //---------------- single-flit packet ----------------------------
        send({`FT_SINGLE, 2'd3, 2'd0, 26'h0});
        check_dir(`DIR_E, 1'b1, 1'b0, "single-flit packet routes EAST");
        finish_cycle;

        //---------------- orphan body is a protocol error ---------------
        send({`FT_BODY, 2'd0, 2'd0, 26'h555});
        checks = checks + 1;
        if (proto_err !== 1'b1 || dir_valid !== 1'b0) begin
            errors = errors + 1;
            $display("  FAIL  orphan body should raise proto_err and clear dir_valid");
        end
        finish_cycle;

        $display("");
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0) $display("==========  TEST PASSED  ==========");
        else             $display("==========  TEST FAILED  ==========");
        $display("");
        $finish;
    end

    initial begin
        #100000;
        $display("  FAIL  watchdog expired");
        $display("==========  TEST FAILED  ==========");
        $finish;
    end

endmodule
