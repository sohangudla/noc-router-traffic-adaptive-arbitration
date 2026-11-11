//==========================================================================
//  req_gen.v  -  request matrix generator  (MODULE 3)
//
//  Turns five 3-bit directions into one 25-bit request matrix, which is
//  the arbitration problem stated as a single number.
//
//    bit (i*5 + j) = 1   means   input port i wants output port j
//
//  Each input requests exactly one output, so each group of five bits is
//  one-hot (or all zero if that port has no valid flit).  The contention
//  monitor later counts the ones in each COLUMN to see how many inputs are
//  fighting over the same output.
//
//  Purely combinational.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module req_gen #(
    parameter N_PORTS = `N_PORTS,
    parameter DIR_W   = `NOC_DIR_W
)(
    input  wire [N_PORTS*DIR_W-1:0] dir_flat,     // five directions packed
    input  wire [N_PORTS-1:0]       dir_valid,    // per-port validity
    output reg  [N_PORTS*N_PORTS-1:0] request_matrix
);

    integer i;
    reg [DIR_W-1:0] d;

    always @* begin
        request_matrix = {(N_PORTS*N_PORTS){1'b0}};
        for (i = 0; i < N_PORTS; i = i + 1) begin
            d = dir_flat[i*DIR_W +: DIR_W];
            if (dir_valid[i] && (d < N_PORTS))
                request_matrix[i*N_PORTS + d] = 1'b1;
        end
    end

endmodule
