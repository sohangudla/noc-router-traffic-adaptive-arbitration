#!/bin/bash
#==========================================================================
#  run_regression.sh  -  compile and run every self-checking testbench
#
#  Usage (Git Bash, from anywhere):
#      bash final/scripts/run_regression.sh            # all testbenches
#      bash final/scripts/run_regression.sh tb_fifo_ce # just one
#
#  Needs Icarus Verilog from oss-cad-suite (C:\tools\oss-cad-suite).
#  Logs go to final/results/regression/<tb>.log, a summary to
#  final/results/regression/SUMMARY.txt.  A testbench counts as passed
#  only if its log contains "TEST PASSED" and no "TEST FAILED".
#
#  Batch B058
#==========================================================================
set -u
export PATH="/c/tools/oss-cad-suite/bin:/c/tools/oss-cad-suite/lib:$PATH"

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RTL_DIR="$HERE/rtl"
TB_DIR="$HERE/tb"
#  Optional, for variant builds (e.g. the FIFO depth sweep):
#    REG_DEFINES="-DFIFO_DEPTH=16 -DPTR_W=4 -DCNT_W=5" REG_TAG=depth16 \
#        bash final/scripts/run_regression.sh
#  The defines are added to every compile; results go to regression_<tag>.
REG_DEFINES=${REG_DEFINES:-}
OUT="$HERE/results/regression${REG_TAG:+_$REG_TAG}"
mkdir -p "$OUT"

RTL=(fifo_ce xy_route port_route req_gen traffic_monitor classifier
     arb_rr arb_occ arb_age arb_select crossbar router_top)
RTL_FILES=()
for m in "${RTL[@]}"; do RTL_FILES+=("$RTL_DIR/$m.v"); done

TBS=(tb_fifo_ce tb_xy_route tb_port_route tb_req_gen tb_traffic_monitor
     tb_arb_rr tb_arb_adaptive tb_arb_select tb_arb_equiv tb_monitor_pipe tb_monitor_norm tb_crossbar
     tb_ctrl_chain tb_router_top tb_wormhole tb_backpressure tb_starvation tb_basys3)
[ $# -gt 0 ] && TBS=("$@")

pass=0; fail=0; total_checks=0; faillist=""
{
echo "B058 regression  $(date '+%Y-%m-%d %H:%M:%S')"
echo "simulator: $(iverilog -V 2>&1 | head -1)"
echo "extra defines: ${REG_DEFINES:-none}"
echo "rtl md5:"
( cd "$RTL_DIR" && md5sum *.v *.vh board/* )
echo
} > "$OUT/SUMMARY.txt"

for t in "${TBS[@]}"; do
    if [ ! -f "$TB_DIR/$t.v" ]; then
        printf "%-20s MISSING\n" "$t" | tee -a "$OUT/SUMMARY.txt"
        fail=$((fail+1)); faillist="$faillist $t"; continue
    fi
    # compile from inside rtl/ so `include "params.vh" can only resolve to
    # final/rtl/params.vh - the project root holds a stale params.vh.
    # a testbench may ask for macro overrides with a header line
    #   //  REGRESSION_DEFINES: -DNAME=value ...
    #  and for extra source files (paths relative to rtl/) with
    #   //  REGRESSION_EXTRA: board/x.v ../tb/y.v
    defs=$(grep -m1 "REGRESSION_DEFINES:" "$TB_DIR/$t.v" | sed 's/.*REGRESSION_DEFINES://')
    extra=$(grep -m1 "REGRESSION_EXTRA:" "$TB_DIR/$t.v" | sed 's/.*REGRESSION_EXTRA://')
    if ! ( cd "$RTL_DIR" && iverilog -g2005 -I . $REG_DEFINES $defs -s "$t" -o "$OUT/$t.vvp" \
            "${RTL[@]/%/.v}" $extra "$TB_DIR/$t.v" ) > "$OUT/$t.compile.log" 2>&1; then
        printf "%-20s COMPILE FAILED (see %s.compile.log)\n" "$t" "$t" | tee -a "$OUT/SUMMARY.txt"
        fail=$((fail+1)); faillist="$faillist $t"; continue
    fi
    ( cd "$OUT" && vvp -n "$t.vvp" > "$t.log" 2>&1 )
    chk=$(grep -m1 "checks run" "$OUT/$t.log" | grep -oE "[0-9]+" | head -1)
    chk=${chk:-0}
    if grep -q "TEST PASSED" "$OUT/$t.log" && ! grep -q "TEST FAILED" "$OUT/$t.log"; then
        printf "%-20s PASS   %5d checks\n" "$t" "$chk" | tee -a "$OUT/SUMMARY.txt"
        pass=$((pass+1)); total_checks=$((total_checks+chk))
    else
        printf "%-20s FAIL   (see %s.log)\n" "$t" "$t" | tee -a "$OUT/SUMMARY.txt"
        fail=$((fail+1)); faillist="$faillist $t"
    fi
    rm -f "$OUT/$t.vvp"
done

{
echo
echo "passed : $pass of ${#TBS[@]}"
echo "failed : $fail${faillist:+  ($faillist )}"
echo "checks : $total_checks (in passing testbenches)"
} | tee -a "$OUT/SUMMARY.txt"
[ $fail -eq 0 ]
