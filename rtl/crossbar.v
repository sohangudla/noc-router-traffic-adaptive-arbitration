//==========================================================================
//  crossbar.v  -  5 x 5 switch fabric                         (MODULE 8)
//
//  The end of the data path. Five 32-bit inputs, five 32-bit outputs, and
//  a switch that can connect any input to any output.
//
//  "5 x 5" means five inputs by five outputs: 25 possible connections, of
//  which up to FIVE can be active at once - one per output. That is the
//  best case, and it is why the fabric is this wide rather than narrower.
//
//  IT DECIDES NOTHING.
//    Routing decided WHERE a flit goes. Arbitration decided WHO goes and
//    WHEN. The crossbar only implements the connection it is told to make.
//    Electrically it is just five 5-to-1 multiplexers, one per output, and
//    column j of the grant matrix is the select line for output j.
//
//    Keeping it decision-free matters: it means there is exactly one place
//    in the router that explains why a flit went where it did.
//
//  GRANT MATRIX CONVENTION
//    grant_matrix[i*5 + j] = 1  means  input i is connected to output j.
//    At most one bit set per output column - the arbiter guarantees that,
//    and this module checks it in simulation rather than assuming it.
//
//  Purely combinational.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module crossbar #(
    parameter N_PORTS = `N_PORTS,
    parameter DATA_W  = `DATA_W
)(
    input  wire [N_PORTS*N_PORTS-1:0] grant_matrix,
    input  wire [N_PORTS*DATA_W-1:0]  din_flat,     // five input flits
    output reg  [N_PORTS*DATA_W-1:0]  dout_flat,    // five output flits
    output reg  [N_PORTS-1:0]         out_valid     // which outputs carry data
);

    integer i, j;

    always @* begin
        dout_flat = {(N_PORTS*DATA_W){1'b0}};
        out_valid = {N_PORTS{1'b0}};

        // one multiplexer per OUTPUT port: scan its column of the matrix
        for (j = 0; j < N_PORTS; j = j + 1) begin
            for (i = 0; i < N_PORTS; i = i + 1) begin
                if (grant_matrix[i*N_PORTS + j]) begin
                    dout_flat[j*DATA_W +: DATA_W] = din_flat[i*DATA_W +: DATA_W];
                    out_valid[j] = 1'b1;
                end
            end
        end
    end

`ifdef ASSERT_ON
    // The arbiter must never grant two inputs to the same output. Checking
    // it here turns a silent data corruption into a visible message.
    integer c, k, col;
    always @* begin
        for (c = 0; c < N_PORTS; c = c + 1) begin
            col = 0;
            for (k = 0; k < N_PORTS; k = k + 1)
                col = col + grant_matrix[k*N_PORTS + c];
            if (col > 1)
                $display("ASSERT FAIL %0t : output %0d granted to %0d inputs",
                         $time, c, col);
        end
    end
`endif

endmodule
