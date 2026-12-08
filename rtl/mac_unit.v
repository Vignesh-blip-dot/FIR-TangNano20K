// mac_unit.v
// Single Multiply-Accumulate unit — one tap of the FIR filter
// Multiplies one delayed sample by one fixed coefficient

module mac_unit #(
    parameter DATA_WIDTH  = 8,   // input sample bit width
    parameter COEFF_WIDTH = 8,   // coefficient bit width
    parameter OUT_WIDTH   = 16   // product bit width (DATA + COEFF)
)(
    input  wire signed [DATA_WIDTH-1:0]  sample,  // one delayed sample x[n-k]
    input  wire signed [COEFF_WIDTH-1:0] coeff,   // fixed coefficient h[k]
    output wire signed [OUT_WIDTH-1:0]   product  // sample × coeff
);

    // Signed multiplication — Verilog handles 2's complement correctly
    // when both operands are declared signed
    // Result bit width = DATA_WIDTH + COEFF_WIDTH = 16 bits
    assign product = sample * coeff;

endmodule