//==========================================================================
//  tb_arb_equiv.v  -  the rewritten arbiters decide exactly as before
//
//  Phase 2 (fix B4) rewrote arb_rr, arb_occ and arb_age from a serial scan
//  into a pairwise-priority form so the comparisons no longer sit behind
//  the requests on the critical path. That is a change of STRUCTURE only.
//  This bench proves the DECISIONS are unchanged.
//
//  The original modules are kept verbatim (renamed *_ref) in tb/ref/.
//  Both versions get identical inputs every cycle:
//
//    1. arb_select vs arb_select_ref        - all three policies through
//                                             the shared pointer, with the
//                                             class changing at random
//    2. arb_rr / arb_occ / arb_age vs refs  - standalone, with update_en
//                                             and ptr_load driven at random
//
//  Inputs are biased towards ties (few distinct occupancy / wait values)
//  because ties are where a tie-break difference would show. Grants and
//  pointers are compared every cycle.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
`include "params.vh"
`include "../tb/ref/arb_rr_ref.v"
`include "../tb/ref/arb_occ_ref.v"
`include "../tb/ref/arb_age_ref.v"
`include "../tb/ref/arb_select_ref.v"

module tb_arb_equiv;

    localparam N   = `N_PORTS;
    localparam CW  = `CNT_W;
    localparam WW  = `WAIT_W;
    localparam CYC = 200000;

    reg clk = 0, rst = 1;
    always #5 clk = ~clk;

    reg  [N-1:0]    req;
    reg  [N*CW-1:0] occ;
    reg  [N*WW-1:0] wt;
    reg  [1:0]      cls;
    reg             upd, pld;
    reg  [2:0]      pin;

    wire [N-1:0] g_sel, g_sel_r, g_rr, g_rr_r, g_occ, g_occ_r, g_age, g_age_r;
    wire [2:0]   p_sel, p_sel_r, p_rr, p_rr_r, p_occ, p_occ_r, p_age, p_age_r;

    arb_select     u_sel   (.clk(clk), .rst(rst), .req(req), .occ_flat(occ), .wait_flat(wt),
                            .traffic_class(cls), .grant(g_sel),   .ptr_dbg(p_sel),   .policy_dbg());
    arb_select_ref u_sel_r (.clk(clk), .rst(rst), .req(req), .occ_flat(occ), .wait_flat(wt),
                            .traffic_class(cls), .grant(g_sel_r), .ptr_dbg(p_sel_r), .policy_dbg());

    arb_rr      u_rr    (.clk(clk), .rst(rst), .req(req), .update_en(upd), .ptr_load(pld), .ptr_in(pin),
                         .grant(g_rr),   .ptr_dbg(p_rr));
    arb_rr_ref  u_rr_r  (.clk(clk), .rst(rst), .req(req), .update_en(upd), .ptr_load(pld), .ptr_in(pin),
                         .grant(g_rr_r), .ptr_dbg(p_rr_r));
    arb_occ     u_occ   (.clk(clk), .rst(rst), .req(req), .occ_flat(occ), .update_en(upd), .ptr_load(pld),
                         .ptr_in(pin), .grant(g_occ),   .ptr_dbg(p_occ));
    arb_occ_ref u_occ_r (.clk(clk), .rst(rst), .req(req), .occ_flat(occ), .update_en(upd), .ptr_load(pld),
                         .ptr_in(pin), .grant(g_occ_r), .ptr_dbg(p_occ_r));
    arb_age     u_age   (.clk(clk), .rst(rst), .req(req), .occ_flat(occ), .wait_flat(wt), .update_en(upd),
                         .ptr_load(pld), .ptr_in(pin), .grant(g_age),   .ptr_dbg(p_age));
    arb_age_ref u_age_r (.clk(clk), .rst(rst), .req(req), .occ_flat(occ), .wait_flat(wt), .update_en(upd),
                         .ptr_load(pld), .ptr_in(pin), .grant(g_age_r), .ptr_dbg(p_age_r));

    integer errors = 0, checks = 0, c, p, seed = 5150, mode;
    integer nz_grants = 0;

    task cmp;
        input [N-1:0] a, b;
        input [2:0]   pa, pb;
        input [8*24-1:0] name;
        begin
            checks = checks + 1;
            if (a !== b || pa !== pb) begin
                errors = errors + 1;
                if (errors <= 10)
                    $display("  FAIL  t=%0t %0s  new grant %b ptr %0d, ref grant %b ptr %0d  (req %b cls %0d)",
                             $time, name, a, pa, b, pb, req, cls);
            end
        end
    endtask

    initial begin
        $display("");
        $display("==========================================================");
        $display("  tb_arb_equiv : pairwise arbiters vs original serial ones");
        $display("  %0d random cycles", CYC);
        $display("==========================================================");
        req = 0; occ = 0; wt = 0; cls = 0; upd = 0; pld = 0; pin = 0;
        repeat (2) @(posedge clk);
        @(negedge clk) rst = 0;

        for (c = 0; c < CYC; c = c + 1) begin
            @(negedge clk);
            mode = {$random(seed)} % 4;              // how tie-heavy this cycle is
            req  = $random(seed);
            for (p = 0; p < N; p = p + 1) begin
                case (mode)
                    0: begin occ[p*CW +: CW] = {$random(seed)} % 9;   wt[p*WW +: WW] = $random(seed); end
                    1: begin occ[p*CW +: CW] = {$random(seed)} % 2;   wt[p*WW +: WW] = {$random(seed)} % 3; end
                    2: begin occ[p*CW +: CW] = 4'd8;                  wt[p*WW +: WW] = 8'd255; end
                    3: begin occ[p*CW +: CW] = {$random(seed)} % 9;   wt[p*WW +: WW] = 8 * ({$random(seed)} % 4); end
                endcase
            end
            cls = $random(seed);                     // includes the unused code 3
            upd = $random(seed);
            pld = (({$random(seed)} % 8) == 0);
            pin = {$random(seed)} % N;
            #1;
            cmp(g_sel, g_sel_r, p_sel, p_sel_r, "arb_select");
            cmp(g_rr,  g_rr_r,  p_rr,  p_rr_r,  "arb_rr");
            cmp(g_occ, g_occ_r, p_occ, p_occ_r, "arb_occ");
            cmp(g_age, g_age_r, p_age, p_age_r, "arb_age");
            if (g_sel != 0) nz_grants = nz_grants + 1;
        end

        $display("  cycles with a grant: %0d", nz_grants);
        $display("");
        $display("==========================================================");
        $display("  checks run : %0d", checks);
        $display("  errors     : %0d", errors);
        if (errors == 0) $display("  ==========  TEST PASSED  ==========");
        else             $display("  ==========  TEST FAILED  ==========");
        $display("==========================================================");
        $finish;
    end

endmodule
