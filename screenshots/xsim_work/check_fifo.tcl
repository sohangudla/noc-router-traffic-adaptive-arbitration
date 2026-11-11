# Waveform view for tb_fifo_ce: write/read pointers wrap, full/empty, clock enable
log_wave /tb_fifo_ce/dut/clk
log_wave /tb_fifo_ce/dut/wr_en
log_wave /tb_fifo_ce/dut/rd_en
log_wave /tb_fifo_ce/dut/din
log_wave /tb_fifo_ce/dut/wptr
log_wave /tb_fifo_ce/dut/rptr
log_wave /tb_fifo_ce/dut/cnt
log_wave /tb_fifo_ce/dut/full
log_wave /tb_fifo_ce/dut/empty
log_wave /tb_fifo_ce/dut/dout
log_wave /tb_fifo_ce/dut/ce_active
run all
quit
