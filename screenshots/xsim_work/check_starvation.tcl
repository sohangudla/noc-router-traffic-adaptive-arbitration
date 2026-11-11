# Waveform view for tb_starvation (compiled with TH_HIGH = 255)
# Shows: Local's wait counter climbing to 200 while it loses to fuller buffers,
#        the override firing, class switching to HIGH, and Local being granted.
log_wave /tb_starvation/dut_a/clk
log_wave /tb_starvation/dut_a/in_valid
log_wave /tb_starvation/dut_a/head_valid
log_wave /tb_starvation/dut_a/wait_flat
log_wave /tb_starvation/dut_a/occ_flat
log_wave /tb_starvation/dut_a/agg_score
log_wave /tb_starvation/dut_a/traffic_class
log_wave /tb_starvation/dut_a/override_hit
log_wave /tb_starvation/dut_a/grant_any
run all
quit
