#!/bin/bash
#==========================================================================
#  run_perf_sweep.sh  -  run tb_perf over a grid, in parallel, to CSV
#
#  Usage:  bash final/scripts/run_perf_sweep.sh <sweep> [jobs]
#    sweep = main | weights | thresholds | stall | all
#    jobs  = parallel simulations (default 6)
#
#  Each configuration of compile-time macros gets its own executable; the
#  run-time settings (seed, pattern, load, ...) are plusargs. Results are
#  appended to final/results/perf/<sweep>.csv - one line per router per
#  run - and every simulator log is kept next to it.
#
#  Batch B058
#==========================================================================
set -u
export PATH="/c/tools/oss-cad-suite/bin:/c/tools/oss-cad-suite/lib:$PATH"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$HERE/results/perf"
BIN="$OUT/bin"
mkdir -p "$OUT" "$BIN" "$OUT/logs"
JOBS=${2:-6}
SEEDS="1 2 3 4 5 6 7 8 9 10"
RTL="fifo_ce.v xy_route.v port_route.v req_gen.v traffic_monitor.v classifier.v
     arb_rr.v arb_occ.v arb_age.v arb_select.v crossbar.v router_top.v"
HEADER="router,seed,pattern,load,pktlen,stall,age_w_occ,th_low,th_high,wait_panic,cycles,throughput,avg_lat,p99_lat,max_lat,jain,in_lat_spread,cls_low,cls_med,cls_high,override_cycles,errors,depth"

# build <name> <defines...>
build() {
    local name=$1; shift
    ( cd "$HERE/rtl" && iverilog -g2005 -I . "$@" -o "$BIN/$name.vvp" $RTL ../tb/tb_perf.v ) \
        || { echo "compile failed: $name"; exit 1; }
}

# job lines: <exe> <csvname> <plusargs...>
JOBFILE="$OUT/jobs_$$.txt"; : > "$JOBFILE"
add() { echo "$*" >> "$JOBFILE"; }

#  the occupancy weight used by main/stall/thresholds: params.vh default
WDEF=$(grep -E '^`define ARB_AGE_W_OCC' "$HERE/rtl/params.vh" | awk '{print $3}')

sweep_main() {        # adaptive vs baseline across load, both packet sizes
    build w$WDEF -DARB_AGE_W_OCC=$WDEF
    for s in $SEEDS; do for pl in 1 4; do
        for ld in 10 20 30 40 50;    do add w$WDEF main +seed=$s +pattern=0 +load=$ld +pktlen=$pl; done
        for ld in 5 10 15 20 25 40;  do add w$WDEF main +seed=$s +pattern=1 +load=$ld +pktlen=$pl; done
    done; done
}
sweep_weights() {     # occupancy weight inside the age arbiter
    for w in 0 1 2 4 8; do build w$w -DARB_AGE_W_OCC=$w; done
    for s in $SEEDS; do for w in 0 1 2 4 8; do
        add w$w weights +seed=$s +pattern=1 +load=15 +pktlen=1
        add w$w weights +seed=$s +pattern=1 +load=20 +pktlen=1
        add w$w weights +seed=$s +pattern=1 +load=40 +pktlen=1
        add w$w weights +seed=$s +pattern=0 +load=30 +pktlen=1
    done; done
}
sweep_thresholds() {  # classifier thresholds (TH_LOW, TH_HIGH)
    local W=${AGEW:-$WDEF}
    for th in "64 128" "96 160" "128 192" "160 224"; do
        set -- $th; build th$1_$2_w$W -DARB_AGE_W_OCC=$W "-DTH_LOW=8'd$1" "-DTH_HIGH=8'd$2"
    done
    for s in $SEEDS; do for th in "64 128" "96 160" "128 192" "160 224"; do
        set -- $th
        add th$1_$2_w$W thresholds +seed=$s +pattern=1 +load=15 +pktlen=1
        add th$1_$2_w$W thresholds +seed=$s +pattern=1 +load=40 +pktlen=1
        add th$1_$2_w$W thresholds +seed=$s +pattern=0 +load=30 +pktlen=1
    done; done
}
sweep_stall() {       # downstream backpressure on every output
    build w$WDEF -DARB_AGE_W_OCC=$WDEF
    for s in $SEEDS; do for pl in 1 4; do
        add w$WDEF stall +seed=$s +pattern=0 +load=20 +pktlen=$pl +stall=25
        add w$WDEF stall +seed=$s +pattern=1 +load=10 +pktlen=$pl +stall=25
    done; done
}

sweep_depth() {       # FIFO depth 4 / 8 / 16 at the default W and thresholds
    build d4  -DARB_AGE_W_OCC=$WDEF -DFIFO_DEPTH=4  -DPTR_W=2 -DCNT_W=3
    build d8  -DARB_AGE_W_OCC=$WDEF -DFIFO_DEPTH=8  -DPTR_W=3 -DCNT_W=4
    build d16 -DARB_AGE_W_OCC=$WDEF -DFIFO_DEPTH=16 -DPTR_W=4 -DCNT_W=5
    for s in $SEEDS; do for d in d4 d8 d16; do for pl in 1 4; do
        for ld in 20 30 40; do add $d depth +seed=$s +pattern=0 +load=$ld +pktlen=$pl; done
        for ld in 10 15 20; do add $d depth +seed=$s +pattern=1 +load=$ld +pktlen=$pl; done
    done; done; done
}

case "${1:-}" in
    main) sweep_main ;;
    weights) sweep_weights ;;
    thresholds) sweep_thresholds ;;
    stall) sweep_stall ;;
    depth) sweep_depth ;;
    all) sweep_main; sweep_weights; sweep_thresholds; sweep_stall ;;
    *) echo "usage: $0 main|weights|thresholds|stall|depth|all [jobs]"; exit 1 ;;
esac

for f in $(cut -d' ' -f2 "$JOBFILE" | sort -u); do
    [ -f "$OUT/$f.csv" ] || echo "$HEADER" > "$OUT/$f.csv"
done

echo "$(wc -l < "$JOBFILE") runs, $JOBS in parallel"
run_one() {
    local exe=$1 csvn=$2; shift 2
    local tag="${exe}_${csvn}_$(echo "$*" | tr -d '+' | tr ' =' '_-')"
    # resumable: a run whose log already says RUN VALID has its CSV line
    grep -qs "RUN VALID" "$OUT/logs/$tag.log" && return 0
    ( cd "$OUT/logs" && vvp -n "$BIN/$exe.vvp" "$@" +csv="../$csvn.csv" > "$tag.log" 2>&1 )
    grep -q "RUN VALID" "$OUT/logs/$tag.log" || echo "INVALID RUN: $tag"
}
export -f run_one; export OUT BIN
xargs -P "$JOBS" -L 1 bash -c 'run_one "$@"' _ < "$JOBFILE"
rm -f "$JOBFILE"
echo "done: $(ls "$OUT"/*.csv)"
