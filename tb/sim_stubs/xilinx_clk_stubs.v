//==========================================================================
//  xilinx_clk_stubs.v  -  SIMULATION-ONLY stand-ins for MMCME2_BASE, BUFG
//
//  Lets Icarus simulate basys3_top without the Xilinx unisim library.
//  The MMCM stub divides the input by CLKOUT0_DIVIDE_F / CLKFBOUT_MULT_F
//  (integer ratio only) and asserts LOCKED after a few cycles. Never used
//  for synthesis - Vivado uses the real primitives.
//
//  Batch B058
//==========================================================================
`timescale 1ns/1ps
module MMCME2_BASE #(
    parameter real CLKIN1_PERIOD    = 10.0,
    parameter real CLKFBOUT_MULT_F  = 10.0,
    parameter integer DIVCLK_DIVIDE = 1,
    parameter real CLKOUT0_DIVIDE_F = 20.0
)(
    input  CLKIN1, CLKFBIN, RST, PWRDWN,
    output CLKFBOUT, CLKFBOUTB,
    output reg CLKOUT0 = 0,
    output CLKOUT0B, CLKOUT1, CLKOUT1B, CLKOUT2, CLKOUT2B, CLKOUT3, CLKOUT3B,
    output CLKOUT4, CLKOUT5, CLKOUT6,
    output reg LOCKED = 0
);
    localparam integer RATIO = CLKOUT0_DIVIDE_F / CLKFBOUT_MULT_F;   // 2 for 50 MHz
    integer n = 0, k = 0;
    always @(posedge CLKIN1) begin
        n = n + 1;
        if (n >= RATIO) begin n = 0; CLKOUT0 = ~CLKOUT0; end
        if (k < 20) k = k + 1; else LOCKED = 1;
    end
    always @(negedge CLKIN1) if (RATIO == 1) CLKOUT0 = ~CLKOUT0;
    assign CLKFBOUT = CLKIN1;
endmodule

module BUFG (input I, output O);
    assign O = I;
endmodule
