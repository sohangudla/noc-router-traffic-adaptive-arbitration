#=============================================================================
#  synth_both.tcl  -  synthesise the adaptive and baseline routers and
#                     report area and timing for each
#
#  WHAT THIS ANSWERS
#    The simulation results say what the adaptive arbitration does for
#    throughput, latency and fairness. They say nothing about what it
#    COSTS. This produces that number: LUTs, flip-flops, distributed RAM
#    and maximum clock frequency, for two builds of the same RTL that
#    differ only in FORCE_RR.
#
#    Both builds contain identical hardware. FORCE_RR=1 pins the traffic
#    class to LOW, which lets synthesis strip the two unused arbiters and
#    the sensing logic feeding them. The difference between the two
#    reports is therefore the cost of the adaptive mechanism.
#
#  HOW TO RUN
#    Vivado -> Tools -> Run Tcl Script, or in the Tcl console:
#
#      cd {C:/Users/admin/Downloads/ALL PROJECTS REPORTS/fypp1/ANTIG}
#      source sim/synth_both.tcl
#
#    FORWARD SLASHES in Tcl paths. Backslashes are escape characters:
#    "E:\finalyear" becomes "E:inalyear" because \f is a formfeed.
#
#    Needs no project. Runs out-of-context synthesis in memory and
#    writes reports to reports/.
#
#  Batch B058
#=============================================================================

set PART   xc7a35tcpg236-1
set TOP    router_top
set PERIOD 10.0                 ;# ns. Basys-3 oscillator is 100 MHz.

set HERE   [file normalize [file dirname [info script]]/..]
set RTLDIR [file join $HERE rtl]
set OUTDIR [file join $HERE reports]
file mkdir $OUTDIR

if {![file exists [file join $RTLDIR router_top.v]]} {
    puts "\nFAIL: no router_top.v in $RTLDIR"
    puts "      Run this from the folder holding rtl\\ and tb\\."
    return
}

#-----------------------------------------------------------------------------
#  summary, filled in as we go, printed at the end side by side
#-----------------------------------------------------------------------------
array set R {}

proc grab {rptfile pattern} {
    # pull the first integer following a utilisation row label
    if {![file exists $rptfile]} { return "-" }
    set fh [open $rptfile r]
    set txt [read $fh]
    close $fh
    foreach line [split $txt "\n"] {
        if {[string match $pattern $line]} {
            # utilisation rows look like: | Slice LUTs | 1234 | 0 | 20800 | 5.93 |
            set cells [split $line "|"]
            foreach c $cells {
                set c [string trim $c]
                if {[regexp {^[0-9]+$} $c]} { return $c }
            }
        }
    }
    return "-"
}

#-----------------------------------------------------------------------------
#  one build
#-----------------------------------------------------------------------------
proc build {label force_rr} {
    global PART TOP PERIOD RTLDIR OUTDIR R

    puts "\n========================================================"
    puts "  building $label   (FORCE_RR = $force_rr)"
    puts "========================================================"

    # a fresh in-memory design each time, so nothing leaks between builds
    close_design -quiet

    read_verilog [glob [file join $RTLDIR *.v]]

    # params.vh is a header, not a module - it is found by include path,
    # never read directly. Reading it as a source is the classic cause of
    # a screenful of syntax errors that have nothing to do with the code.
    #  -mode out_of_context : do NOT insert I/O buffers.
    #
    #  Without it the first run inserted 176 IBUF and 206 OBUF - 382 pads
    #  for a part with 210 pins. The design would not have pinned out at
    #  all. That is not a design flaw: router_top has five 32-bit flit
    #  inputs and five 32-bit outputs, so 320 signal bits at the boundary,
    #  which no package on this device could expose. A real demo keeps the
    #  traffic generator on-chip and brings out only a few status bits.
    #
    #  For an area comparison the pads are pure noise and would swamp the
    #  logic difference we are trying to measure, so they are excluded.
    synth_design -top $TOP -part $PART \
                 -mode out_of_context \
                 -include_dirs $RTLDIR \
                 -generic FORCE_RR=$force_rr \
                 -flatten_hierarchy none

    # Timing means nothing without a clock. Constrain at the board's
    # 100 MHz, then derive Fmax from the slack.
    create_clock -name clk -period $PERIOD [get_ports clk]

    set util [file join $OUTDIR util_$label.txt]
    set tim  [file join $OUTDIR timing_$label.txt]

    report_utilization    -file $util
    report_timing_summary -file $tim -delay_type max -max_paths 10

    # ---- area ----
    #  NOTE the spaces before each [grab. Without one, Tcl reads
    #  "R(adaptive,lutram)[grab ...]" as a single word, makes the
    #  variable name "R(adaptive,lutram)120", and set with one argument
    #  then tries to READ it. That is what failed on the first run.
    #
    #  Only rows that exist AFTER SYNTHESIS are collected here.
    #  "Occupied Slices" is a placement result and does not appear in a
    #  post-synthesis utilisation report - asking for it matched
    #  "Slice LUTs" instead and silently duplicated the LUT count.
    set R($label,lut)    [grab $util "*Slice LUTs*"]
    set R($label,ff)     [grab $util "*Register as Flip Flop*"]
    set R($label,lutlog) [grab $util "*LUT as Logic*"]
    set R($label,lutram) [grab $util "*LUT as Distributed RAM*"]
    set R($label,bram)   [grab $util "*Block RAM Tile*"]

    # ---- timing ----
    set wns [get_property SLACK [get_timing_paths -delay_type max]]
    if {$wns eq ""} { set wns 0 }
    set R($label,wns) $wns
    # Fmax = 1 / (achieved period) = 1 / (constrained period - slack)
    if {[expr {$PERIOD - $wns}] > 0} {
        set R($label,fmax) [format "%.1f" [expr {1000.0 / ($PERIOD - $wns)}]]
    } else {
        set R($label,fmax) "-"
    }

    puts "\n  $label : LUT $R($label,lut)  FF $R($label,ff)  WNS $wns ns  Fmax $R($label,fmax) MHz"
    puts "  reports -> $util"
    puts "             $tim"
}

#-----------------------------------------------------------------------------
build adaptive 0
build baseline 1

#-----------------------------------------------------------------------------
#  side by side
#-----------------------------------------------------------------------------
puts "\n"
puts "============================================================"
puts "  AREA AND TIMING - adaptive vs round-robin baseline"
puts "  part $PART, constrained at [format %.1f $PERIOD] ns"
puts "============================================================"
puts ""
#  Tcl's format has no ">" flag - "%>10s" is a bad field specifier and
#  throws. Right-align is the default; "%-10s" is the left-aligned one.
puts [format "  %-24s %10s %10s   %s" "" "adaptive" "baseline" "cost"]
puts "  ------------------------------------------------------------"

foreach {label key} {
    "Slice LUTs"             lut
    "Flip-flops"             ff
    "LUT as logic"           lutlog
    "LUT as distributed RAM" lutram
    "Block RAM tiles"        bram
} {
    set a $R(adaptive,$key)
    set b $R(baseline,$key)
    if {[string is integer -strict $a] && [string is integer -strict $b]} {
        set d [expr {$a - $b}]
        if {$b > 0} {
            set pct [format "%+.1f%%" [expr {100.0 * $d / $b}]]
            set cost "$d ($pct)"
        } else { set cost $d }
    } else { set cost "-" }
    puts [format "  %-24s %10s %10s   %s" $label $a $b $cost]
}

puts ""
puts [format "  %-24s %10s %10s" "WNS (ns)"    $R(adaptive,wns)  $R(baseline,wns)]
puts [format "  %-24s %10s %10s" "Fmax (MHz)"  $R(adaptive,fmax) $R(baseline,fmax)]
puts ""
puts "  HOW TO READ THIS"
puts "    The LUT/FF difference is what the adaptive mechanism costs in"
puts "    area. Quote it next to the hotspot throughput and fairness"
puts "    gain - a 2% throughput win for a 30% area increase is a very"
puts "    different claim from 2% for 5%."
puts ""
puts "    If Fmax is LOWER for the adaptive build, the arbiter is on the"
puts "    critical path and that is a second cost. Open timing_adaptive.txt"
puts "    and read the worst path to see which stage it runs through."
puts ""
puts "    Both numbers are out-of-context synthesis of ONE router, with"
puts "    no I/O buffers and no surrounding mesh. Say so when quoting."
puts "============================================================"
puts ""
