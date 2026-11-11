//==========================================================================
//  params.vh  -  shared parameters for the NoC router
//  Batch B058 : C Deepthi Sree, G Sohan, K R Sujan Krishna
//
//  Every module includes this file.  Nothing here is hard-coded anywhere
//  else, so depth / width sweeps are a one-line change.
//==========================================================================
`ifndef NOC_PARAMS_VH
`define NOC_PARAMS_VH

// ---- datapath -----------------------------------------------------------
`define DATA_W      32           // flit width in bits
//  FIFO depth is overridable for the depth sweep. The three values go
//  together and must all be set: -DFIFO_DEPTH=16 -DPTR_W=4 -DCNT_W=5
//  (depth 4: 4/2/3, depth 8: 8/3/4). DEPTH must be a power of two.
`ifndef FIFO_DEPTH
`define FIFO_DEPTH  8            // flits per input buffer  (sweep 4 / 8 / 16)
`endif
`ifndef PTR_W
`define PTR_W       3            // log2(FIFO_DEPTH)
`endif
`ifndef CNT_W
`define CNT_W       4            // bits to hold 0..FIFO_DEPTH inclusive
`endif

// ---- topology -----------------------------------------------------------
`define N_PORTS     5            // N, S, E, W, Local
`define COORD_W     2            // up to a 4 x 4 mesh
`define NOC_DIR_W   3            // 3 bits encodes 5 directions

// port / direction encoding
//
//  CONTRACT: the direction code IS the output port index.
//    req_gen sets request_matrix[i*5 + dir], so column `dir` of the matrix
//    is output port `dir`.  The crossbar, the arbiters and the contention
//    monitor all inherit that.  Renumbering these five macros silently
//    renumbers every output port in the router.
//
//  So: these five values are not free to change.  Anything that reorders
//  them must reorder the crossbar output wiring to match.
`define DIR_N       3'd0
`define DIR_S       3'd1
`define DIR_E       3'd2
`define DIR_W       3'd3
`define DIR_L       3'd4

// ---- flit format --------------------------------------------------------
//  bit 31:30  flit type      (00 head, 01 body, 10 tail, 11 head+tail)
//  bit 29:28  dest_x
//  bit 27:26  dest_y
//  bit 25:0   payload
`define FT_HEAD     2'b00
`define FT_BODY     2'b01
`define FT_TAIL     2'b10
`define FT_SINGLE   2'b11

`define FLIT_TYPE(f)  (f[31:30])
`define FLIT_DX(f)    (f[29:28])
`define FLIT_DY(f)    (f[27:26])
`define FLIT_PAY(f)   (f[25:0])

// ---- traffic monitor ----------------------------------------------------
`define SCORE_W     8            // traffic score width
`define CLASS_W     2            // 00 LOW, 01 MEDIUM, 10 HIGH
`define CLS_LOW     2'b00
`define CLS_MED     2'b01
`define CLS_HIGH    2'b10

`define WAIT_W      8            // waiting-time counter width
`define WAIT_MAX    8'hFF        // saturating, never wraps
`define CONT_W      3            // contention count 0..5

// ---- traffic score arithmetic ------------------------------------------
//  The three measured signals have completely different natural ranges
//  (occupancy 0..8, waiting 0..255, contention 0..5).  Weighting them raw
//  lets the waiting term swamp the other two and overflow 8 bits, so each
//  signal is first NORMALISED onto a common 0..255 scale:
//
//      occupancy   count * 32, clamped        (0, 32, 64 ... 255)
//      waiting     already 0..255, saturating
//      contention  table lookup               (0, 51, 102, 153, 204, 255)
//
//  score = (W_OCC*occ_n + W_WAIT*wait_n + W_CONT*cont_n) >> SCORE_SHIFT
//
//  The weights deliberately sum to 8 so the normalisation is a three-bit
//  right shift, not a divider.  Changing a weight means changing another
//  to keep the sum at 8.
`define W_OCC        3
`define W_WAIT       2
`define W_CONT       3
`define SCORE_SHIFT  3           // log2(W_OCC + W_WAIT + W_CONT)

// classifier thresholds on the 0..255 score
//  These are DESIGN PARAMETERS to be fixed by simulation sweep, not
//  standards.  Starting points only.
`ifndef TH_LOW   // overridable: +define+TH_LOW=... for sweeps/tests
`define TH_LOW      8'd64        // <= this  -> LOW      (round-robin)
`endif
`ifndef TH_HIGH   // overridable: +define+TH_HIGH=... for sweeps/tests
`define TH_HIGH     8'd128       // <= this  -> MEDIUM   (occupancy-aware)
`endif
                                 // >  this  -> HIGH     (age + congestion)

// ---- starvation override ------------------------------------------------
//  The weighted score is a PERFORMANCE heuristic.  It must not be the only
//  thing standing between the router and starvation, because a weighted
//  average can always be outvoted: a port with a nearly empty buffer and
//  low contention scores low no matter how long it has waited.
//
//  So fairness gets its own hard mechanism.  Any port whose wait counter
//  reaches WAIT_PANIC forces the router into HIGH mode, whatever the score
//  says.  HIGH is the age-weighted policy, so the starved port then wins.
//
//  This is what makes "no input can starve" a guarantee rather than a hope.
`ifndef WAIT_PANIC   // overridable: +define+WAIT_PANIC=... for sweeps/tests
`define WAIT_PANIC  8'd200       // cycles; tune with the thresholds
`endif

// ---- arbitration ---------------------------------------------------------
//  Weight on occupancy inside the AGE + CONGESTION arbiter:
//      priority(i) = wait[i] + ARB_AGE_W_OCC * occupancy[i]
//
//  wait spans 0..255 and occupancy 0..8. The weight sets how much buffer
//  pressure can outvote age.
//
//  SET BY MEASUREMENT (Phase 2, 31 Oct): was 8. Real wait counters only
//  reach a few tens of cycles below saturation, so 8 x occupancy (up to
//  64) outvoted age and HIGH mode behaved like a second occupancy arbiter.
//  A 10-seed sweep over W = 0,1,2,4,8 (results/perf/weights.csv) gave the
//  best worst-case latency at W = 1-2 and the worst at W = 8 - the only
//  setting significantly worse than round-robin (hotspot 15%: +12.6% max
//  latency). W = 2 keeps some congestion awareness while age leads.
`ifndef ARB_AGE_W_OCC   // overridable: +define+ARB_AGE_W_OCC=... for sweeps/tests
`define ARB_AGE_W_OCC  2
`endif
`define ARB_PRI_W      10          // 255 + 8*W fits 10 bits for any W <= 96

// how five per-port scores become one router-level class
//   1 = maximum  (react to the worst-loaded port - backpressure starts there)
//   0 = mean     (react to overall load)
// Implemented without a divider: mean compares the SUM against 5x the
// threshold, which is arithmetically identical to comparing the mean.
`define AGG_MAX     1

`endif
