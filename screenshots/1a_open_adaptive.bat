@echo off
REM ===================================================================
REM  1a_open_adaptive.bat - open the adaptive build in Vivado with the report tabs ready:
REM  device view, utilization, timing summary, power, schematic.
REM  Double-click. Nothing on disk is changed.
REM ===================================================================
cd /d "%~dp0"
if not exist logs mkdir logs
call C:\Xilinx\Vivado\2018.2\bin\vivado.bat -mode gui -nojournal -log logs\views_adaptive.log -source vivado_views.tcl -tclargs adaptive
