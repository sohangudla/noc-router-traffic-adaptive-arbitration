//==========================================================================
//  tb_xy_route.v  -  exhaustive test of XY route computation
//
//  Every router position (4x4) against every destination (4x4) = 256
//  cases, each checked against an independently written expected value.
//  Exhaustive is possible here because the input space is tiny, and it is
//  strictly better than sampling: there is no corner left untested.
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_xy_route;

    localparam DATA_W  = `DATA_W;
    localparam COORD_W = `COORD_W;
    localparam DIR_W   = `NOC_DIR_W;

    reg  [DATA_W-1:0]  flit;
    reg  [COORD_W-1:0] cur_x, cur_y;
    wire [DIR_W-1:0]   dir;

    integer cx, cy, dx, dy;
    integer errors = 0, checks = 0;
    reg [DIR_W-1:0] exp;

    xy_route dut (.flit(flit), .cur_x(cur_x), .cur_y(cur_y), .dir(dir));

    function [8*8-1:0] dname;
        input [DIR_W-1:0] d;
        begin
            case (d)
                `DIR_N : dname = "NORTH";
                `DIR_S : dname = "SOUTH";
                `DIR_E : dname = "EAST";
                `DIR_W : dname = "WEST";
                `DIR_L : dname = "LOCAL";
                default: dname = "BAD";
            endcase
        end
    endfunction

    initial begin
        $display("");
        $display("========== tb_xy_route : exhaustive 4x4 mesh ==========");

        for (cx = 0; cx < 4; cx = cx + 1)
        for (cy = 0; cy < 4; cy = cy + 1)
        for (dx = 0; dx < 4; dx = dx + 1)
        for (dy = 0; dy < 4; dy = dy + 1) begin
            cur_x = cx[COORD_W-1:0];
            cur_y = cy[COORD_W-1:0];
            flit  = {`FT_HEAD, dx[1:0], dy[1:0], 26'h0};
            #1;

            // expected, written independently of the DUT
            if      (dx > cx) exp = `DIR_E;
            else if (dx < cx) exp = `DIR_W;
            else if (dy > cy) exp = `DIR_N;
            else if (dy < cy) exp = `DIR_S;
            else              exp = `DIR_L;

            checks = checks + 1;
            if (dir !== exp) begin
                errors = errors + 1;
                $display("  FAIL  at (%0d,%0d) dest (%0d,%0d) : got %0s, expected %0s",
                         cx, cy, dx, dy, dname(dir), dname(exp));
            end
        end

        // the property the deadlock-freedom argument rests on:
        // X is always resolved before Y
        cur_x = 0; cur_y = 0; flit = {`FT_HEAD, 2'd3, 2'd3, 26'h0}; #1;
        checks = checks + 1;
        if (dir !== `DIR_E) begin
            errors = errors + 1;
            $display("  FAIL  X must be resolved before Y");
        end

        cur_x = 3; cur_y = 0; flit = {`FT_HEAD, 2'd3, 2'd3, 26'h0}; #1;
        checks = checks + 1;
        if (dir !== `DIR_N) begin
            errors = errors + 1;
            $display("  FAIL  Y movement must start once X matches");
        end

        $display("");
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0) $display("==========  TEST PASSED  ==========");
        else             $display("==========  TEST FAILED  ==========");
        $display("");
        $finish;
    end

endmodule
