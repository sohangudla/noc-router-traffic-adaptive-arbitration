#=============================================================================
#  vivado_place_sweep.tcl  -  one netlist, several placements
#
#  Usage (from final/reports/logs):
#    vivado -mode batch -nojournal -source ..\..\scripts\vivado_place_sweep.tcl \
#           -tclargs <label> <FORCE_RR> <USE_CE>
#
#  WHY
#    Comparing builds that differ in RTL (W, USE_CE) cannot separate an RTL
#    effect from placement luck. This script synthesises ONE netlist and
#    implements it several times, changing only the placer directive
#    (Vivado 2018.2's place_design has no -seed option; the directives are
#    its supported way of exploring different placements). Same netlist,
#    same constraint, same flow otherwise - so the spread of the results
#    IS the placement variation.
#
#  Writes final/reports/ps_<label>_<directive>/ :
#    post_route_util.txt  post_route_timing.txt  post_route.dcp  summary.txt
#  (the same layout as vivado_impl.tcl, so power_flow.sh works on each)
#
#  Batch B058
#=============================================================================
set LABEL    [lindex $argv 0]
set FORCE_RR [lindex $argv 1]
set USE_CE   [lindex $argv 2]
set PERIOD   10.0
set PART     xc7a35tcpg236-1
set HERE     [file normalize [file dirname [info script]]/..]
set RTLDIR   [file join $HERE rtl]
set DIRECTIVES {Default Explore ExtraNetDelay_high AltSpreadLogic_high}
set_param general.maxThreads 4

#  Resumable: the synthesised netlist is saved once and reused, and a
#  placement whose summary.txt exists is not redone.
set SYN [file join $HERE reports ps_${LABEL}_synth.dcp]
if {![file exists $SYN]} {
    set SRC {fifo_ce xy_route port_route req_gen traffic_monitor classifier
             arb_rr arb_occ arb_age arb_select crossbar router_top}
    foreach m $SRC { read_verilog [list [file join $RTLDIR $m.v]] }
    synth_design -top router_top -part $PART -mode out_of_context \
                 -include_dirs [list $RTLDIR] \
                 -generic FORCE_RR=$FORCE_RR -generic USE_CE=$USE_CE
    create_clock -name clk -period $PERIOD [get_ports clk]
    write_checkpoint -force $SYN
    close_design
}

proc util_val {pattern} {
    foreach line [split [report_utilization -return_string] "\n"] {
        if {[string match $pattern $line]} {
            return [string trim [lindex [split $line "|"] 2]]
        }
    }
    return "-"
}

foreach d $DIRECTIVES {
    set OUT [file join $HERE reports ps_${LABEL}_$d]
    if {[file exists [file join $OUT summary.txt]]} { puts "PLACE SKIP $LABEL $d"; continue }
    file mkdir $OUT
    open_checkpoint $SYN
    opt_design
    place_design -directive $d
    phys_opt_design
    route_design
    report_utilization    -file [file join $OUT post_route_util.txt]
    report_timing_summary -file [file join $OUT post_route_timing.txt] -max_paths 10
    write_checkpoint -force [file join $OUT post_route.dcp]
    set p   [get_timing_paths -delay_type max -max_paths 1]
    set wns [get_property SLACK $p]
    set fh [open [file join $OUT summary.txt] w]
    puts $fh "label=$LABEL directive=$d FORCE_RR=$FORCE_RR USE_CE=$USE_CE period_ns=$PERIOD same_synth_netlist=1"
    puts $fh "slice_luts=[util_val {| Slice LUTs*}] ffs=[util_val {| Slice Registers*}] slices=[util_val {| Slice  *}]"
    puts $fh "wns_ns=$wns fmax_mhz=[format %.1f [expr {1000.0 / ($PERIOD - $wns)}]] logic_levels=[get_property LOGIC_LEVELS $p] logic_ns=[format %.3f [get_property DATAPATH_LOGIC_DELAY $p]] route_ns=[format %.3f [get_property DATAPATH_NET_DELAY $p]]"
    close $fh
    puts "PLACE DONE $LABEL $d wns=$wns"
    close_design
}
puts "SWEEP DONE $LABEL"
