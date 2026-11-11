//==========================================================================
//  xy_route.v  -  XY dimension-order route computation  (MODULE 2)
//
//  WHAT IT DOES
//    Given a flit and this router's own (x,y) position, decide which of the
//    five output ports the flit must leave by.
//
//  THE RULE
//    Travel in X first, then in Y.  Only when the X coordinate matches do
//    we start moving in Y.  When both match, the flit has arrived and goes
//    to the Local port.
//
//  WHY THIS RULE
//    Completing X before Y means no packet ever turns from Y back into X.
//    That removes every cycle from the channel dependency graph, and a
//    routing function with no cycle cannot deadlock.  This is the reason
//    we keep routing fixed and put all the adaptivity in the arbiter.
//
//  Purely combinational - no clock, no state.
//
//  Convention: y increases towards NORTH, x increases towards EAST.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module xy_route #(
    parameter DATA_W  = `DATA_W,
    parameter COORD_W = `COORD_W,
    parameter DIR_W   = `NOC_DIR_W
)(
    input  wire [DATA_W-1:0]   flit,
    input  wire [COORD_W-1:0]  cur_x,
    input  wire [COORD_W-1:0]  cur_y,
    output reg  [DIR_W-1:0]    dir
);

    wire [COORD_W-1:0] dest_x = `FLIT_DX(flit);
    wire [COORD_W-1:0] dest_y = `FLIT_DY(flit);

    always @* begin
        if      (dest_x > cur_x) dir = `DIR_E;   // still east of us
        else if (dest_x < cur_x) dir = `DIR_W;   // still west of us
        else if (dest_y > cur_y) dir = `DIR_N;   // x done, go north
        else if (dest_y < cur_y) dir = `DIR_S;   // x done, go south
        else                     dir = `DIR_L;   // arrived
    end

endmodule
