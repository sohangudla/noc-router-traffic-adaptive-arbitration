//==========================================================================
//  tb_crossbar.v  -  5 x 5 switch fabric
//
//  Prints which input reaches which output, so the switching is visible
//  rather than asserted. The scenario to show is number 2: five flits
//  crossing simultaneously in one cycle, each to a different output.
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_crossbar;

    localparam N      = `N_PORTS;
    localparam DATA_W = `DATA_W;

    reg  [N*N-1:0]      grant_matrix;
    reg  [N*DATA_W-1:0] din_flat;
    wire [N*DATA_W-1:0] dout_flat;
    wire [N-1:0]        out_valid;

    integer errors = 0, checks = 0;
    integer i, j;

    crossbar dut (.grant_matrix(grant_matrix), .din_flat(din_flat),
                  .dout_flat(dout_flat), .out_valid(out_valid));

    function [8*6-1:0] pname;
        input integer p;
        begin
            case (p)
                0: pname = "N"; 1: pname = "S"; 2: pname = "E";
                3: pname = "W"; 4: pname = "L"; default: pname = "?";
            endcase
        end
    endfunction

    task check;
        input            cond;
        input [8*56-1:0] name;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("  FAIL  %0s", name);
            end
        end
    endtask

    task connect;                     // grant input i to output j
        input integer i_in, j_out;
        begin
            grant_matrix[i_in*N + j_out] = 1'b1;
        end
    endtask

    task show;
        input [8*56-1:0] label;
        integer k;
        begin
            $display("");
            $display("  %0s", label);
            $display("   output | valid |   data    | came from");
            $display("   -------+-------+-----------+----------");
            for (k = 0; k < N; k = k + 1) begin
                if (out_valid[k])
                    $display("     %0s    |   1   | %08h  |  input %0s",
                             pname(k), dout_flat[k*DATA_W +: DATA_W],
                             pname(src(k)));
                else
                    $display("     %0s    |   0   |    ----   |    -",
                             pname(k));
            end
        end
    endtask

    function integer src;             // which input drove output j
        input integer j_out;
        integer k;
        begin
            src = -1;
            for (k = 0; k < N; k = k + 1)
                if (grant_matrix[k*N + j_out]) src = k;
        end
    endfunction

    initial begin
        $display("");
        $display("==================================================");
        $display("  tb_crossbar : 5 x 5 switch fabric");
        $display("==================================================");

        // give each input a recognisable flit
        for (i = 0; i < N; i = i + 1)
            din_flat[i*DATA_W +: DATA_W] = 32'h1111_1111 * (i + 1);

        //========================================== 1. one connection
        grant_matrix = 0;
        connect(4, 2);                       // Local -> East
        #1;
        show("SCENARIO 1 : Local -> East, one connection only");
        check(dout_flat[2*DATA_W +: DATA_W] == din_flat[4*DATA_W +: DATA_W],
              "East output carries the Local input's flit");
        check(out_valid == 5'b00100, "only the East output is valid");
        $display("   note: the other four outputs carry nothing. One grant,");
        $display("         one connection - the crossbar decided nothing.");

        //========================================== 2. five at once
        grant_matrix = 0;
        connect(0, 1);                       // N -> S
        connect(1, 0);                       // S -> N
        connect(2, 3);                       // E -> W
        connect(3, 4);                       // W -> L
        connect(4, 2);                       // L -> E
        #1;
        show("SCENARIO 2 : five flits crossing in the SAME cycle");
        check(dout_flat[1*DATA_W +: DATA_W] == din_flat[0*DATA_W +: DATA_W], "N->S");
        check(dout_flat[0*DATA_W +: DATA_W] == din_flat[1*DATA_W +: DATA_W], "S->N");
        check(dout_flat[3*DATA_W +: DATA_W] == din_flat[2*DATA_W +: DATA_W], "E->W");
        check(dout_flat[4*DATA_W +: DATA_W] == din_flat[3*DATA_W +: DATA_W], "W->L");
        check(dout_flat[2*DATA_W +: DATA_W] == din_flat[4*DATA_W +: DATA_W], "L->E");
        check(out_valid == 5'b11111, "all five outputs are valid");
        $display("   note: THIS is why the fabric is 5 x 5. Five transfers");
        $display("         in one cycle, no contention, nothing serialised.");

        //========================================== 3. idle
        grant_matrix = 0;
        #1;
        check(out_valid == 5'b00000, "no grants means no valid outputs");
        check(dout_flat == {(N*DATA_W){1'b0}}, "outputs are cleared when idle");
        $display("");
        $display("  SCENARIO 3 : no grants - the fabric passes nothing");

        //========================================== 4. broadcast is allowed
        // One input to several outputs is legal: the restriction is one
        // input PER OUTPUT, not one output per input.
        grant_matrix = 0;
        connect(0, 1);
        connect(0, 2);
        connect(0, 3);
        #1;
        show("SCENARIO 4 : one input fanned out to three outputs");
        check(dout_flat[1*DATA_W +: DATA_W] == din_flat[0*DATA_W +: DATA_W],
              "fan-out works: output S");
        check(dout_flat[2*DATA_W +: DATA_W] == din_flat[0*DATA_W +: DATA_W],
              "fan-out works: output E");
        check(out_valid == 5'b01110, "three outputs valid from one input");
        $display("   note: the arbiter never produces this - each input has");
        $display("         one destination - but the fabric does not forbid");
        $display("         it. The one-flit-per-output rule is what matters.");

        //========================================== 5. every single path
        $display("");
        $display("  Exhaustive: all 25 input-to-output paths, one at a time");
        for (i = 0; i < N; i = i + 1)
            for (j = 0; j < N; j = j + 1) begin
                grant_matrix = 0;
                connect(i, j);
                #1;
                check(dout_flat[j*DATA_W +: DATA_W] == din_flat[i*DATA_W +: DATA_W],
                      "path input -> output carries the right flit");
                check(out_valid[j] == 1'b1, "the granted output is valid");
            end
        $display("    all 25 paths verified");

        //========================================== report
        $display("");
        $display("==================================================");
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0) $display("  ==========  TEST PASSED  ==========");
        else             $display("  ==========  TEST FAILED  ==========");
        $display("==================================================");
        $display("");
        $finish;
    end

endmodule
