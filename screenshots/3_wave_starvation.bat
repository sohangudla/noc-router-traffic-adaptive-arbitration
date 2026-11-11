@echo off
REM ===================================================================
REM  3_wave_starvation.bat - open the tb_starvation waveform in the Vivado simulator (xsim GUI)
REM  Double-click. Compiles the final RTL into screenshots\xsim_work,
REM  runs the test and opens the wave window with the signals added.
REM  Zoom with the toolbar (Zoom Fit, then drag) before the screenshot.
REM ===================================================================
cd /d "%~dp0"
if not exist xsim_work mkdir xsim_work
cd xsim_work
set V=C:\Xilinx\Vivado\2018.2\bin
echo -i ..\..\rtl -d TH_HIGH=8'd255> tb_starvation.opts
call %V%\xvlog.bat -f tb_starvation.opts ..\..\rtl\fifo_ce.v ..\..\rtl\xy_route.v ..\..\rtl\port_route.v ..\..\rtl\req_gen.v ..\..\rtl\traffic_monitor.v ..\..\rtl\classifier.v ..\..\rtl\arb_rr.v ..\..\rtl\arb_occ.v ..\..\rtl\arb_age.v ..\..\rtl\arb_select.v ..\..\rtl\crossbar.v ..\..\rtl\router_top.v ..\..\tb\tb_starvation.v
if errorlevel 1 goto :fail
call %V%\xelab.bat -debug typical tb_starvation -s tb_starvation_snap
if errorlevel 1 goto :fail
call %V%\xsim.bat tb_starvation_snap -gui -tclbatch ..\waves_starvation.tcl
goto :eof
:fail
echo.
echo COMPILE FAILED - see xvlog.log / xelab.log in screenshots\xsim_work
pause
