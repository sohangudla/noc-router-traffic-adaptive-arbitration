//==========================================================================
//  tb_req_gen.v  -  request matrix generator
//
//  Prints the request matrix as a readable 5 x 5 grid for every case, so
//  the result can be shown and explained rather than just asserted.
//  The self-checking still runs underneath: PASS/FAIL at the end.
//
//    rows    = input ports  (who is asking)
//    columns = output ports (what they are asking for)
//    column sum = contention for that output, which is exactly the signal
//                 the traffic monitor consumes next.
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module tb_req_gen;

    localparam N     = `N_PORTS;
    localparam DIR_W = `NOC_DIR_W;

    reg  [N*DIR_W-1:0] dir_flat;
    reg  [N-1:0]       dir_valid;
    wire [N*N-1:0]     request_matrix;

    integer errors = 0, checks = 0;
    integer i, j, ones, col;

    req_gen dut (.dir_flat(dir_flat), .dir_valid(dir_valid),
                 .request_matrix(request_matrix));

    //---------------------------------------------------------------- names
    function [8*6-1:0] pname;
        input integer p;
        begin
            case (p)
                0 : pname = "N";
                1 : pname = "S";
                2 : pname = "E";
                3 : pname = "W";
                4 : pname = "L";
                default : pname = "?";
            endcase
        end
    endfunction

    //------------------------------------------------------------- display
    task show_matrix;
        input [8*44-1:0] label;
        integer ii, jj, csum;
        begin
            $display("");
            $display("  %0s", label);
            $display("  valid = %b   (port 4..0)", dir_valid);
            $display("");
            $display("                    OUTPUT PORT");
            $display("                N    S    E    W    L");
            $display("             -------------------------");
            for (ii = 0; ii < N; ii = ii + 1) begin
                $write("   in %0d (%0s)  |", ii, pname(ii));
                for (jj = 0; jj < N; jj = jj + 1) begin
                    if (request_matrix[ii*N + jj]) $write("   1 ");
                    else                           $write("   . ");
                end
                $write("\n");
            end
            $display("             -------------------------");
            $write("   contention |");
            for (jj = 0; jj < N; jj = jj + 1) begin
                csum = 0;
                for (ii = 0; ii < N; ii = ii + 1)
                    csum = csum + request_matrix[ii*N + jj];
                $write("   %0d ", csum);
            end
            $write("\n");
            $display("");
            $display("   request_matrix = 25'b%025b", request_matrix);
        end
    endtask

    task check;
        input            cond;
        input [8*44-1:0] name;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("  FAIL  %0s", name);
            end
        end
    endtask

    initial begin
        $display("");
        $display("==================================================");
        $display("  tb_req_gen : request matrix generator");
        $display("==================================================");

        //================================================== CASE 1
        dir_flat  = {`DIR_W, `DIR_L, `DIR_N, `DIR_E, `DIR_E};  // port4..port0
        dir_valid = 5'b11111;
        #1;
        show_matrix("CASE 1 : in0->E  in1->E  in2->N  in3->L  in4->W");
        $display("   note: two inputs want EAST, so EAST contention = 2");

        check(request_matrix[0*N + `DIR_E] === 1'b1, "input 0 requests EAST");
        check(request_matrix[1*N + `DIR_E] === 1'b1, "input 1 requests EAST");
        check(request_matrix[2*N + `DIR_N] === 1'b1, "input 2 requests NORTH");
        check(request_matrix[3*N + `DIR_L] === 1'b1, "input 3 requests LOCAL");
        check(request_matrix[4*N + `DIR_W] === 1'b1, "input 4 requests WEST");

        ones = 0;
        for (i = 0; i < N*N; i = i + 1) ones = ones + request_matrix[i];
        check(ones == 5, "exactly five bits set");

        for (i = 0; i < N; i = i + 1) begin
            ones = 0;
            for (j = 0; j < N; j = j + 1) ones = ones + request_matrix[i*N + j];
            check(ones == 1, "input group is one-hot");
        end

        col = 0;
        for (i = 0; i < N; i = i + 1) col = col + request_matrix[i*N + `DIR_E];
        check(col == 2, "two inputs contend for EAST");
        col = 0;
        for (i = 0; i < N; i = i + 1) col = col + request_matrix[i*N + `DIR_S];
        check(col == 0, "no input contends for SOUTH");

        //================================================== CASE 2
        dir_valid = 5'b00001;
        #1;
        show_matrix("CASE 2 : same directions, only input 0 is valid");
        $display("   note: an empty buffer must not request anything");

        ones = 0;
        for (i = 0; i < N*N; i = i + 1) ones = ones + request_matrix[i];
        check(ones == 1, "only the valid port produces a request");

        //================================================== CASE 3
        dir_valid = 5'b00000;
        #1;
        show_matrix("CASE 3 : no port valid - idle router");
        check(request_matrix === {(N*N){1'b0}}, "idle router gives an empty matrix");

        //================================================== CASE 4
        dir_flat  = {`DIR_N, `DIR_N, `DIR_N, `DIR_N, `DIR_N};
        dir_valid = 5'b11111;
        #1;
        show_matrix("CASE 4 : worst case - all five inputs want NORTH");
        $display("   note: contention = 5. This is the case the HIGH-traffic");
        $display("         arbitration mode exists to handle.");

        col = 0;
        for (i = 0; i < N; i = i + 1) col = col + request_matrix[i*N + `DIR_N];
        check(col == 5, "all five inputs can contend for one output");

        //================================================== CASE 5
        dir_flat  = {`DIR_L, `DIR_W, `DIR_E, `DIR_S, `DIR_N};
        dir_valid = 5'b11111;
        #1;
        show_matrix("CASE 5 : no contention - every input wants a different output");
        $display("   note: all five can be granted in the SAME cycle.");
        $display("         This is why the crossbar is 5 x 5.");

        for (j = 0; j < N; j = j + 1) begin
            col = 0;
            for (i = 0; i < N; i = i + 1) col = col + request_matrix[i*N + j];
            check(col == 1, "each output requested exactly once");
        end

        //================================================== report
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
