// Original continuous-input interface, retained for existing simulations.
module fir_top(input clk, input rst, input signed [7:0] x_in,
               output signed [23:0] y_out, output valid_out);
    fir_stream core(clk, rst, 1'b1, x_in, y_out, valid_out);
endmodule
