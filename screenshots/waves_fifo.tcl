# Waveform view for tb_fifo_ce: write/read pointers wrap, full/empty, clock enable
add_wave /tb_fifo_ce/dut/clk
add_wave /tb_fifo_ce/dut/wr_en
add_wave /tb_fifo_ce/dut/rd_en
add_wave -radix hex /tb_fifo_ce/dut/din
add_wave -radix unsigned /tb_fifo_ce/dut/wptr
add_wave -radix unsigned /tb_fifo_ce/dut/rptr
add_wave -radix unsigned /tb_fifo_ce/dut/cnt
add_wave /tb_fifo_ce/dut/full
add_wave /tb_fifo_ce/dut/empty
add_wave -radix hex /tb_fifo_ce/dut/dout
add_wave /tb_fifo_ce/dut/ce_active
run all
