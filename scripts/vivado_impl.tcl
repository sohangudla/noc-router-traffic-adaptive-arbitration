#=============================================================================
#  vivado_impl.tcl  -  synthesise, place and route ONE router build
#
#  Usage (Command Prompt or Git Bash):
#    vivado -mode batch -nojournal -nolog -source final/scripts/vivado_impl.tcl \
#           -tclargs <label> <FORCE_RR> <USE_CE> [period_ns]
#
#    label     name used for the report files, e.g. adaptive / baseline
#    FORCE_RR  0 = adaptive arbitration, 1 = round-robin baseline
#    USE_CE    1 = clock-enabled FIFO output register, 0 = always loaded
#    period_ns clock constraint (default 10.0 = 100 MHz)
#
#  What it does, identically for every build:
#    synth_design -mode out_of_context   (router only: no I/O buffers, so
#                                         the 382 router pins do not have
#                                         to fit the 106 package pins)
#    opt -> place -> phys_opt -> route
#
#  Writes to final/reports/<label>/ :
#    post_synth_util.txt  post_synth_timing.txt
#    post_route_util.txt  post_route_timing.txt  post_route_power_vectorless.txt
#    post_route.dcp       (for SAIF-based power later)
#    summary.txt          one-line figures used in the results tables
#
#  Fmax = 1000 / (period - WNS). This is valid when the constraint is close
#  to the achievable period; run again with a tighter period to confirm a
#  figure that comes out above the constraint.
#
#  Batch B058
#=============================================================================

if {[llength $argv] < 3} {
    puts "usage: -tclargs <label> <FORCE_RR> <USE_CE> \[period_ns\] \[NAME:value ...\]"
    exit 1
}
set LABEL    [lindex $argv 0]
set FORCE_RR [lindex $argv 1]
set USE_CE   [lindex $argv 2]
set PERIOD   [expr {[llength $argv] > 3 ? [lindex $argv 3] : 10.0}]
#  optional: Verilog macro overrides after the period, written NAME:value
#  (cmd.exe splits batch-file arguments at '=', so '=' cannot be used):
#      ... adaptive_d16 0 1 10.0 FIFO_DEPTH:16 PTR_W:4 CNT_W:5
set DEFINES  {}
foreach d [lrange $argv 4 end] { lappend DEFINES [string map {: =} $d] }
set DEFARGS  {}
foreach d $DEFINES { lappend DEFARGS -verilog_define $d }

set PART   xc7a35tcpg236-1
set TOP    router_top
set HERE   [file normalize [file dirname [info script]]/..]
set RTLDIR [file join $HERE rtl]
set OUT    [file join $HERE reports $LABEL]
file mkdir $OUT

set_param general.maxThreads 4

#  Read the RTL files explicitly (not a glob) so a stray file in rtl/ can
#  never become part of the build, and params.vh only via the include path.
set SRC {fifo_ce xy_route port_route req_gen traffic_monitor classifier
         arb_rr arb_occ arb_age arb_select crossbar router_top}
#  [list ...] keeps a path with spaces as ONE argument
foreach m $SRC { read_verilog [list [file join $RTLDIR $m.v]] }

synth_design -top $TOP -part $PART -mode out_of_context \
             -include_dirs [list $RTLDIR] \
             -generic FORCE_RR=$FORCE_RR -generic USE_CE=$USE_CE {*}$DEFARGS

create_clock -name clk -period $PERIOD [get_ports clk]

report_utilization    -file [file join $OUT post_synth_util.txt]
report_timing_summary -file [file join $OUT post_synth_timing.txt] -max_paths 10

opt_design
place_design
phys_opt_design
route_design

report_utilization    -file [file join $OUT post_route_util.txt]
report_timing_summary -file [file join $OUT post_route_timing.txt] -max_paths 10
report_power          -file [file join $OUT post_route_power_vectorless.txt]
write_checkpoint -force [file join $OUT post_route.dcp]

#----------------------------------------------------------------- summary
proc util_val {pattern} {
    set r [report_utilization -return_string]
    foreach line [split $r "\n"] {
        if {[string match $pattern $line]} {
            set f [split $line "|"]
            return [string trim [lindex $f 2]]
        }
    }
    return "-"
}
set p      [get_timing_paths -delay_type max -max_paths 1]
set wns    [get_property SLACK $p]
set logic  [get_property DATAPATH_LOGIC_DELAY $p]
set route  [get_property DATAPATH_NET_DELAY $p]
set levels [get_property LOGIC_LEVELS $p]
set fmax   [format "%.1f" [expr {1000.0 / ($PERIOD - $wns)}]]
set pw     [get_property TOTAL_POWER [current_design]]

set fh [open [file join $OUT summary.txt] w]
puts $fh "label=$LABEL FORCE_RR=$FORCE_RR USE_CE=$USE_CE part=$PART period_ns=$PERIOD mode=out_of_context stage=post_route defines=[join $DEFINES ,]"
puts $fh "slice_luts=[util_val {| Slice LUTs*}] lut_as_logic=[util_val {|   LUT as Logic*}] lutram=[util_val {|     LUT as Distributed RAM*}] ffs=[util_val {| Slice Registers*}] slices=[util_val {| Slice  *}]"
puts $fh "wns_ns=$wns fmax_mhz=$fmax logic_levels=$levels logic_ns=[format %.3f $logic] route_ns=[format %.3f $route]"
puts $fh "worst_path=[get_property STARTPOINT_PIN $p] -> [get_property ENDPOINT_PIN $p]"
puts $fh "vectorless_total_power_w=$pw (default activity, NOT a measurement)"
close $fh
puts "\n==== [file join $OUT summary.txt]"
puts [exec cat [file join $OUT summary.txt]]
