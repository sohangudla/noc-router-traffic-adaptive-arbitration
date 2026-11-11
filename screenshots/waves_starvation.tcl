# Waveform view for tb_starvation (compiled with TH_HIGH = 255)
# Shows: Local's wait counter climbing to 200 while it loses to fuller buffers,
#        the override firing, class switching to HIGH, and Local being granted.
add_wave /tb_starvation/dut_a/clk
add_wave -radix bin /tb_starvation/dut_a/in_valid
add_wave -radix bin /tb_starvation/dut_a/head_valid
add_wave_divider "wait counters (Local = bits 39:32), occupancy (Local = bits 19:16)"
add_wave -radix unsigned /tb_starvation/dut_a/wait_flat
add_wave -radix hex /tb_starvation/dut_a/occ_flat
add_wave_divider "classifier"
add_wave -radix unsigned /tb_starvation/dut_a/agg_score
add_wave -radix unsigned /tb_starvation/dut_a/traffic_class
add_wave /tb_starvation/dut_a/override_hit
add_wave_divider "grants (Local = bit 4)"
add_wave -radix bin /tb_starvation/dut_a/grant_any
run all
