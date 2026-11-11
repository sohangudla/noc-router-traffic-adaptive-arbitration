#!/bin/bash
#==========================================================================
#  power_flow.sh  -  SAIF-based power estimate for one implemented build
#
#  Usage:  bash final/scripts/power_flow.sh <label>
#    needs final/reports/<label>/post_route.dcp from vivado_impl.tcl
#
#  1. Vivado writes the post-route functional netlist of the router.
#  2. xsim simulates that NETLIST under tb/tb_power.v (identical stimulus
#     for every build) and records every net's switching in a SAIF file.
#  3. Vivado reads the SAIF back onto the same checkpoint and reports
#     power at 50 MHz.
#
#  Zero-delay functional simulation: glitches are not modelled, so the
#  dynamic figures are a lower bound on logic power. The comparison
#  between builds is like-for-like.
#
#  Batch B058
#==========================================================================
set -eu
LABEL=$1
VBIN=/c/Xilinx/Vivado/2018.2/bin
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PDIR="$HERE/reports/$LABEL/power"
mkdir -p "$PDIR"
W() { cygpath -w "$1"; }
#  resumable: a finished estimate is not redone
if [ -f "$PDIR/power_saif_mW.txt" ] && grep -qs "REPORT DONE" "$PDIR/report.log"; then
    echo "skip $LABEL (done)"; exit 0
fi

cd "$PDIR"
#  Scripts are passed to Vivado by RELATIVE path: the absolute path contains
#  spaces ("ALL PROJECTS REPORTS") and cmd /c splits it.
cmd //c "$(W $VBIN/vivado.bat) -mode batch -nojournal -log export.log -source ..\..\..\scripts\power_vivado.tcl -tclargs export $LABEL" > /dev/null 2>&1 || true
grep -q "EXPORT DONE" export.log || { echo "export failed ($LABEL)"; exit 1; }

cp "$HERE/tb/tb_power.v" tb_power.v
cp /c/Xilinx/Vivado/2018.2/data/verilog/src/glbl.v glbl.v
cat > saif.tcl <<'EOF'
open_saif activity.saif
log_saif [get_objects -r /tb_power/dut/*]
run all
close_saif
quit
EOF
cmd //c "$(W $VBIN/xvlog.bat) funcsim.v tb_power.v glbl.v" > xvlog.out 2>&1 || true
cmd //c "$(W $VBIN/xelab.bat) -debug typical -L unisims_ver -L secureip -s pw tb_power glbl" > xelab.out 2>&1 || true
cmd //c "$(W $VBIN/xsim.bat) pw -tclbatch saif.tcl" > xsim.out 2>&1 || true
grep "POWER_TB" xsim.out || { echo "simulation failed ($LABEL)"; tail -20 xsim.out; exit 1; }

cmd //c "$(W $VBIN/vivado.bat) -mode batch -nojournal -log report.log -source ..\..\..\scripts\power_vivado.tcl -tclargs report $LABEL" > /dev/null 2>&1 || true
grep -q "REPORT DONE" report.log || { echo "report failed ($LABEL)"; exit 1; }
grep -E "Total On-Chip Power|Dynamic \(W\)|Device Static|Confidence" power_saif.txt
grep -iE "matched|annotat" report.log | head -5
