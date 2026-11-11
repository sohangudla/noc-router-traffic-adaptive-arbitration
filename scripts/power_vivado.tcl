#=============================================================================
#  power_vivado.tcl  -  Vivado half of the SAIF power flow (see power_flow.sh)
#
#  vivado -mode batch -source power_vivado.tcl -tclargs export <label>
#      open reports/<label>/post_route.dcp and write the post-route
#      functional netlist reports/<label>/power/funcsim.v
#
#  vivado -mode batch -source power_vivado.tcl -tclargs report <label>
#      open the same checkpoint, set the clock to 50 MHz (the board's
#      router clock), read reports/<label>/power/activity.saif recorded
#      from that netlist under tb_power, and write
#      reports/<label>/power/power_saif.txt (W) and power_saif_mW.txt (mW, 3 decimals)
#
#  Single-file commands get the path as one Tcl word (it contains spaces);
#  [list ...] is only for commands that take a LIST of files.
#
#  This is a POWER ESTIMATE from Vivado's device models driven by
#  simulated switching activity. It is not a measurement on a board.
#
#  Batch B058
#=============================================================================
set MODE  [lindex $argv 0]
set LABEL [lindex $argv 1]
set HERE  [file normalize [file dirname [info script]]/..]
set DIR   [file join $HERE reports $LABEL]
set PDIR  [file join $DIR power]
file mkdir $PDIR

open_checkpoint [file join $DIR post_route.dcp]

if {$MODE eq "export"} {
    write_verilog -mode funcsim -force [file join $PDIR funcsim.v]
    puts "EXPORT DONE"
} else {
    # same constraint for every build: 50 MHz
    create_clock -name clk -period 20.000 [get_ports clk]
    set r [read_saif -strip_path tb_power/dut [file join $PDIR activity.saif]]
    report_power -file [file join $PDIR power_saif.txt]
    #  the default report rounds to 1 mW, too coarse to compare builds;
    #  in mW units it shows three decimals (1 uW resolution)
    set_units -power mW
    report_power -file [file join $PDIR power_saif_mW.txt]
    puts "REPORT DONE"
}
