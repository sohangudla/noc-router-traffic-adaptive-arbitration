#=============================================================================
#  vivado_views.tcl  -  open a routed design with every report tab ready
#
#  Opened by the .bat files in this folder (Vivado GUI mode):
#    vivado -mode gui -source vivado_views.tcl -tclargs <reports dir name>
#  e.g. adaptive, baseline, board
#
#  Creates these tabs in the Vivado window, ready to screenshot:
#    Device view        (opens automatically with the checkpoint)
#    Utilization        report_utilization  -name
#    Timing Summary     report_timing_summary -name   (router builds: 10 ns
#                       out-of-context constraint; board: 50 MHz MMCM clock)
#    Power              report_power -name, with the SAIF activity loaded
#                       when it exists (router builds), in mW
#    Schematic          top level (router builds)
#
#  Nothing is written or changed on disk.
#
#  Batch B058
#=============================================================================
set LABEL [lindex $argv 0]
set HERE  [file normalize [file dirname [info script]]/..]
set DIR   [file join $HERE reports $LABEL]
set DCP   [expr {$LABEL eq "board" ? [file join $DIR basys3_top_routed.dcp] : [file join $DIR post_route.dcp]}]

open_checkpoint $DCP

report_utilization    -name "Utilization - $LABEL"
report_timing_summary -name "Timing - $LABEL" -max_paths 10

set SAIF [file join $DIR power activity.saif]
if {$LABEL ne "board" && [file exists $SAIF]} {
    #  same settings as the reported power estimate (scripts/power_vivado.tcl)
    create_clock -name clk -period 20.000 [get_ports clk]
    read_saif -strip_path tb_power/dut $SAIF
}
set_units -power mW
report_power -name "Power - $LABEL"

#  top-level schematic of the router (skipped for the board: too large)
if {$LABEL ne "board" && [info commands show_schematic] ne ""} {
    catch { show_schematic [get_cells -filter {IS_PRIMITIVE == 0}] }
}
puts "VIEWS READY: device / utilization / timing / power tabs for $LABEL"
