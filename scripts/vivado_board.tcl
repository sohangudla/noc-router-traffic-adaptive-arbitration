#=============================================================================
#  vivado_board.tcl  -  build the Basys-3 demonstration bitstream
#
#  Usage:
#    vivado -mode batch -nojournal -source final/scripts/vivado_board.tcl
#
#  Top: rtl/board/basys3_top.v (two routers + on-chip traffic + checkers)
#  Constraints: rtl/board/basys3.xdc
#  Router clock: 50 MHz from the MMCM (CLKOUT_DIV = 20). The adaptive
#  router's out-of-context post-route Fmax is ~95 MHz, so 50 MHz leaves
#  margin for the wrapper logic and in-context placement.
#
#  Writes final/reports/board/: utilisation, timing, power (vectorless),
#  clock summary, and basys3_top.bit
#
#  Batch B058
#=============================================================================
set PART   xc7a35tcpg236-1
set HERE   [file normalize [file dirname [info script]]/..]
set RTLDIR [file join $HERE rtl]
#  optional -tclargs <folder name under reports/>; default "board"
set LABEL  [expr {[llength $argv] > 0 ? [lindex $argv 0] : "board"}]
set OUT    [file join $HERE reports $LABEL]
file mkdir $OUT
set_param general.maxThreads 4

set SRC {fifo_ce xy_route port_route req_gen traffic_monitor classifier
         arb_rr arb_occ arb_age arb_select crossbar router_top}
foreach m $SRC { read_verilog [list [file join $RTLDIR $m.v]] }
read_verilog [list [file join $RTLDIR board basys3_top.v]]
read_xdc     [list [file join $RTLDIR board basys3.xdc]]

synth_design -top basys3_top -part $PART -include_dirs [list $RTLDIR]
opt_design
place_design
phys_opt_design
route_design

report_utilization    -file [file join $OUT util.txt]
report_utilization    -hierarchical -file [file join $OUT util_hier.txt]
report_timing_summary -file [file join $OUT timing.txt] -max_paths 10
report_clocks         -file [file join $OUT clocks.txt]
report_power          -file [file join $OUT power_vectorless.txt]
report_drc            -file [file join $OUT drc.txt]
write_checkpoint -force [file join $OUT basys3_top_routed.dcp]
write_bitstream  -force [file join $OUT basys3_top.bit]
puts "BOARD BUILD DONE"
