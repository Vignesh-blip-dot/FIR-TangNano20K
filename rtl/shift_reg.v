module shift_reg(input clk, input rst, input enable,
                 input signed [7:0] x_in, output reg [127:0] taps);
    // The newest signed byte occupies bits 7:0.
    always @(posedge clk)
        if (rst) taps <= 0;
        else if (enable) taps <= {taps[119:0], x_in};
endmodule
