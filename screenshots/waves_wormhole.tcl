# Waveform view for tb_wormhole (scenario A: three multi-flit packets fight for EAST)
# Shows: head flit of every input, grants, output reservation (resv/owner),
#        EAST output valid/flit, protocol error. Adaptive router (dut_a).
add_wave_divider "inputs: head flit at each buffer (type = bits 31:30)"
add_wave /tb_wormhole/dut_a/clk
add_wave -radix hex /tb_wormhole/dut_a/head_flat
add_wave -radix bin /tb_wormhole/dut_a/head_valid
add_wave_divider "arbitration"
add_wave -radix bin /tb_wormhole/dut_a/grant_any
add_wave -radix bin /tb_wormhole/dut_a/traffic_class
add_wave_divider "output reservation (bit 2 = EAST; owner field 8:6)"
add_wave -radix bin /tb_wormhole/dut_a/resv
add_wave -radix bin /tb_wormhole/dut_a/owner
add_wave_divider "outputs"
add_wave -radix bin /tb_wormhole/dut_a/out_valid
add_wave -radix hex /tb_wormhole/dut_a/out_flit
add_wave -radix bin /tb_wormhole/dut_a/proto_err
run 300 ns
