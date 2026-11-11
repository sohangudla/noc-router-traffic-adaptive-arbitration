//==========================================================================
//  port_route.v  -  per-port routing with wormhole lock  (MODULE 2b)
//
//  WHY THIS MODULE EXISTS
//    In wormhole switching a packet is a chain of flits: head, body...,
//    tail.  Only the HEAD carries the destination address.  The body and
//    tail flits carry payload in those bits, so routing them would send
//    them somewhere meaningless and split the packet across two output
//    ports.
//
//    So: route the head, remember the answer, and make every following
//    flit reuse it until the tail goes past.  That remembered answer is
//    the "wormhole lock".
//
//    This is the single easiest functional bug to introduce in the whole
//    router, and it is invisible in a flowchart.
//
//  FLIT TYPES
//    HEAD   (00)  route it, take the lock
//    BODY   (01)  use the locked direction
//    TAIL   (10)  use the locked direction, then release the lock
//    SINGLE (11)  one-flit packet: route it, never lock
//
//  WHEN THE LOCK CHANGES  (fix B1, Phase 2)
//    The lock is taken and released when a flit LEAVES the buffer
//    (flit_valid & flit_taken), not when it merely sits at the head.
//    A head or tail can wait at the head of the buffer for many cycles
//    while it loses arbitration. Updating the lock on visibility released
//    it as soon as a tail appeared, so a tail that had to wait lost its
//    route, could never request again, and blocked the port for good.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module port_route #(
    parameter DATA_W  = `DATA_W,
    parameter COORD_W = `COORD_W,
    parameter DIR_W   = `NOC_DIR_W
)(
    input  wire                clk,
    input  wire                rst,
    input  wire                flit_valid,   // a flit is presented this cycle
    input  wire                flit_taken,   // ...and it leaves the buffer now
    input  wire [DATA_W-1:0]   flit,
    input  wire [COORD_W-1:0]  cur_x,
    input  wire [COORD_W-1:0]  cur_y,
    output wire [DIR_W-1:0]    dir,          // direction for THIS flit
    output wire                dir_valid,    // dir is meaningful
    output wire                proto_err     // body/tail with no head first
);

    wire [1:0] ftype = `FLIT_TYPE(flit);

    wire is_head   = (ftype == `FT_HEAD);
    wire is_body   = (ftype == `FT_BODY);
    wire is_tail   = (ftype == `FT_TAIL);
    wire is_single = (ftype == `FT_SINGLE);

    // freshly computed direction, valid only for head and single flits
    wire [DIR_W-1:0] comp_dir;

    xy_route #(.DATA_W(DATA_W), .COORD_W(COORD_W), .DIR_W(DIR_W)) u_xy (
        .flit (flit),
        .cur_x(cur_x),
        .cur_y(cur_y),
        .dir  (comp_dir)
    );

    reg              locked;
    reg [DIR_W-1:0]  lock_dir;

    // head and single are routed fresh; body and tail follow the lock
    assign dir       = (is_head | is_single) ? comp_dir : lock_dir;
    assign dir_valid = flit_valid & (is_head | is_single | locked);
    assign proto_err = flit_valid & (is_body | is_tail) & ~locked;

    always @(posedge clk) begin
        if (rst) begin
            locked   <= 1'b0;
            lock_dir <= {DIR_W{1'b0}};
        end else if (flit_valid && flit_taken) begin
            if (is_head) begin
                locked   <= 1'b1;         // take the lock
                lock_dir <= comp_dir;
            end else if (is_tail) begin
                locked   <= 1'b0;         // release it
            end
            // body: hold; single: never locks
        end
    end

endmodule
