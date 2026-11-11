#=============================================================================
#  impl_both.tcl  -  PLACE AND ROUTE both builds, then report real timing
#
#  WHY THIS EXISTS, AND WHY synth_both.tcl IS NOT ENOUGH
#
#    synth_both.tcl reported Fmax 40.1 MHz for the adaptive router, with
#    a worst path of 24.3 ns. But the breakdown was:
#
#        logic  8.182 ns  (34%)
#        route 16.133 ns  (66%)
#
#    Two thirds of it was WIRE delay, in a design that had not been
#    placed. At the synthesis stage Vivado has no idea where any cell
#    will sit, so it applies a pessimistic estimate. The design occupies
#    about 12% of this part, so after placement the cells end up close
#    together and most of that estimated wire delay disappears.
#
#    A post-synthesis Fmax is therefore a guess, and on a small design
#    it is a bad one. The number to put in a report is the POST-ROUTE
#    number, which is what this script produces.
#
#    Expect the adaptive Fmax to come out well above 40 MHz. If it comes
#    out near 40 anyway, then the path really is too long and the fix is
#    to register the traffic class so the score/classify work and the
#    arbitration happen in different cycles.
#
#  ALSO REPORTS
#    Occupied slices, which do not exist until placement - so this is
#    the only place a true area-on-chip figure can come from.
#
#  HOW TO RUN  (Vivado Tcl console, forward slashes, braces)
#      cd {C:/Users/admin/Downloads/ALL PROJECTS REPORTS/fypp1/ANTIG}
#      source sim/impl_both.tcl
#
#  Takes a few minutes per build. Slower than synthesis - placement and
#  routing are the expensive steps.
#
#  Batch B058
#=============================================================================

set PART   xc7a35tcpg236-1
set TOP    router_top
set PERIOD 10.0                 ;# ns. Constrain at the board's 100 MHz,
                                 # then derive Fmax from the slack.

set HERE   [file normalize [file dirname [info script]]/..]
set RTLDIR [file join $HERE rtl]
set OUTDIR [file join $HERE reports]
file mkdir $OUTDIR

if {![file exists [file join $RTLDIR router_top.v]]} {
    puts "\nFAIL: no router_top.v in $RTLDIR"
    return
}

array set R {}

proc grab {rptfile pattern} {
    if {![file exists $rptfile]} { return "-" }
    set fh [open $rptfile r]
    set txt [read $fh]
    close $fh
    foreach line [split $txt "\n"] {
        if {[string match $pattern $line]} {
            foreach c [split $line "|"] {
                set c [string trim $c]
                if {[regexp {^[0-9]+$} $c]} { return $c }
            }
        }
    }
    return "-"
}

proc build {label force_rr} {
    global PART TOP PERIOD RTLDIR OUTDIR R

    puts "\n============================================================"
    puts "  $label   (FORCE_RR = $force_rr)   synth -> place -> route"
    puts "============================================================"

    close_design -quiet

    read_verilog [glob [file join $RTLDIR *.v]]

    synth_design -top $TOP -part $PART \
                 -mode out_of_context \
                 -include_dirs $RTLDIR \
                 -generic FORCE_RR=$force_rr

    create_clock -name clk -period $PERIOD [get_ports clk]

    puts "\n  -- opt_design --"
    opt_design
    puts "\n  -- place_design --"
    place_design
    puts "\n  -- phys_opt_design --"
    phys_opt_design
    puts "\n  -- route_design --"
    route_design

    set util [file join $OUTDIR impl_util_$label.txt]
    set tim  [file join $OUTDIR impl_timing_$label.txt]

    report_utilization    -file $util
    report_timing_summary -file $tim -delay_type max -max_paths 10

    set R($label,lut)    [grab $util "*Slice LUTs*"]
    set R($label,ff)     [grab $util "*Register as Flip Flop*"]
    set R($label,lutram) [grab $util "*LUT as Distributed RAM*"]
    set R($label,slice)  [grab $util "*Slice  *"]

    #  post-route slack, and the logic/route split that told us the
    #  synthesis-stage number was untrustworthy
    set p [get_timing_paths -delay_type max -max_paths 1]
    if {[llength $p]} {
        set R($label,wns)   [get_property SLACK $p]
        set R($label,logic) [format "%.3f" [get_property DATAPATH_LOGIC_DELAY $p]]
        set R($label,route) [format "%.3f" [get_property DATAPATH_NET_DELAY   $p]]
        set R($label,src)   [get_property STARTPOINT_PIN $p]
        set R($label,dst)   [get_property ENDPOINT_PIN   $p]
    } else {
        foreach k {wns logic route src dst} { set R($label,$k) "-" }
    }

    if {$R($label,wns) ne "-" && [expr {$PERIOD - $R($label,wns)}] > 0} {
        set R($label,fmax) [format "%.1f" \
            [expr {1000.0 / ($PERIOD - $R($label,wns))}]]
    } else {
        set R($label,fmax) "-"
    }

    puts "\n  $label POST-ROUTE : WNS $R($label,wns) ns   Fmax $R($label,fmax) MHz"
}

build adaptive 0
build baseline 1

#-----------------------------------------------------------------------------
puts "\n\n"
puts "================================================================"
puts "  POST-ROUTE RESULTS - adaptive vs round-robin baseline"
puts "  part $PART, out-of-context, constrained at [format %.1f $PERIOD] ns"
puts "================================================================"
puts ""
puts [format "  %-24s %12s %12s   %s" "" "adaptive" "baseline" "cost"]
puts "  --------------------------------------------------------------"

foreach {lbl key} {
    "Slice LUTs"             lut
    "Flip-flops"             ff
    "LUT as distributed RAM" lutram
    "Occupied slices"        slice
} {
    set a $R(adaptive,$key) ; set b $R(baseline,$key)
    if {[string is integer -strict $a] && [string is integer -strict $b] && $b > 0} {
        set d [expr {$a - $b}]
        set cost "[set d] ([format %+.1f%% [expr {100.0*$d/$b}]])"
    } else { set cost "-" }
    puts [format "  %-24s %12s %12s   %s" $lbl $a $b $cost]
}

puts ""
puts [format "  %-24s %12s %12s" "WNS (ns)"   $R(adaptive,wns)  $R(baseline,wns)]
puts [format "  %-24s %12s %12s" "Fmax (MHz)" $R(adaptive,fmax) $R(baseline,fmax)]
puts ""
puts "  worst path, logic vs route delay:"
puts [format "    adaptive  logic %s ns   route %s ns" \
         $R(adaptive,logic) $R(adaptive,route)]
puts [format "    baseline  logic %s ns   route %s ns" \
         $R(baseline,logic) $R(baseline,route)]
puts ""
puts "  adaptive worst path:"
puts "    from $R(adaptive,src)"
puts "    to   $R(adaptive,dst)"
puts ""
puts "  READING IT"
puts "    Compare these Fmax figures with the 40.1 / 98.6 MHz that"
puts "    synth_both.tcl reported. The difference is how much the"
puts "    synthesis-stage wire estimate was overstating things."
puts ""
puts "    If route delay is still most of the worst path, the design is"
puts "    spread out more than it needs to be. If logic now dominates,"
puts "    the path length is genuine and registering the traffic class"
puts "    is the fix."
puts ""
puts "    QUOTE THESE NUMBERS, not the synthesis ones. Post-route is"
puts "    what the hardware actually does."
puts "================================================================"
puts ""
