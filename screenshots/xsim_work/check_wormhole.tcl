# Waveform view for tb_wormhole (scenario A: three multi-flit packets fight for EAST)
# Shows: head flit of every input, grants, output reservation (resv/owner),
#        EAST output valid/flit, protocol error. Adaptive router (dut_a).
log_wave /tb_wormhole/dut_a/clk
log_wave /tb_wormhole/dut_a/head_flat
log_wave /tb_wormhole/dut_a/head_valid
log_wave /tb_wormhole/dut_a/grant_any
log_wave /tb_wormhole/dut_a/traffic_class
log_wave /tb_wormhole/dut_a/resv
log_wave /tb_wormhole/dut_a/owner
log_wave /tb_wormhole/dut_a/out_valid
log_wave /tb_wormhole/dut_a/out_flit
log_wave /tb_wormhole/dut_a/proto_err
run all
quit
