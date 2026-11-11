//==========================================================================
//  classifier.v  -  five scores to one router mode  (MODULE 5)
//
//  Collapses the five per-port traffic scores into a single 2-bit class
//  that selects which arbitration policy the router uses this cycle.
//
//    LOW     round-robin                 cheap, fair, nothing to exploit
//    MEDIUM  occupancy-aware round-robin relieve the fuller buffer
//    HIGH    age + congestion            bound the worst-case wait
//
//  AGGREGATION - a real design decision, not an implementation detail
//    Five ports produce five scores, but the arbitration mode is one
//    router-wide choice, so the five must be reduced to one.
//
//    AGG_MAX = 1 (default) : take the MAXIMUM.
//        Backpressure starts at the single worst-loaded port, not at the
//        average one.  A router with one port about to overflow and four
//        idle ports is in trouble, and the mean would hide that.
//
//    AGG_MAX = 0           : take the MEAN, to react to overall load.
//        Implemented by comparing the SUM against five times the
//        threshold, which is arithmetically identical to comparing the
//        mean against the threshold - and needs no divider.
//
//  Purely combinational.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"

module classifier #(
    parameter N_PORTS = `N_PORTS,
    parameter SCORE_W = `SCORE_W,
    parameter CLASS_W = `CLASS_W,
    parameter AGG_MAX = `AGG_MAX
)(
    input  wire [N_PORTS*SCORE_W-1:0] score_flat,
    input  wire [N_PORTS-1:0]         starved,     // any port past WAIT_PANIC
    output reg  [SCORE_W-1:0]         agg_score,   // observability
    output reg  [CLASS_W-1:0]         traffic_class,
    output wire                       override_hit // starvation forced HIGH
);

    integer i;
    wire any_starved = |starved;
    assign override_hit = any_starved;

    reg [SCORE_W-1:0]   max_score;
    reg [SCORE_W+3-1:0] sum_score;      // 5 * 255 = 1275 needs 11 bits

    always @* begin
        max_score = {SCORE_W{1'b0}};
        sum_score = {(SCORE_W+3){1'b0}};

        for (i = 0; i < N_PORTS; i = i + 1) begin
            if (score_flat[i*SCORE_W +: SCORE_W] > max_score)
                max_score = score_flat[i*SCORE_W +: SCORE_W];
            sum_score = sum_score + score_flat[i*SCORE_W +: SCORE_W];
        end

        if (AGG_MAX != 0) begin
            agg_score = max_score;
            if      (max_score <= `TH_LOW)  traffic_class = `CLS_LOW;
            else if (max_score <= `TH_HIGH) traffic_class = `CLS_MED;
            else                            traffic_class = `CLS_HIGH;
        end else begin
            // mean, without dividing: compare sum against N * threshold
            agg_score = sum_score / N_PORTS;      // display only
            if      (sum_score <= N_PORTS * `TH_LOW)  traffic_class = `CLS_LOW;
            else if (sum_score <= N_PORTS * `TH_HIGH) traffic_class = `CLS_MED;
            else                                      traffic_class = `CLS_HIGH;
        end

        //------------------------------------------------------------------
        //  HARD FAIRNESS OVERRIDE - last word, beats the score
        //  A starved port forces the age-weighted policy regardless of what
        //  the weighted average says.  Without this, a port with an empty
        //  buffer and no contention could wait forever: its score stays low
        //  precisely because nothing else about it looks urgent.
        //------------------------------------------------------------------
        if (any_starved)
            traffic_class = `CLS_HIGH;
    end

endmodule
