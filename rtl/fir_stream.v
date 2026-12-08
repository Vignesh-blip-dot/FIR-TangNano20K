module fir_stream(input clk, input rst, input sample_valid,
                  input signed [7:0] x_in, output reg signed [23:0] y_out,
                  output reg valid_out);
    // Byte 0 is h[0]. Coefficients have seven fractional bits.
    localparam [127:0] COEFF = 128'h00010205090d101212100d0905020100;
    wire [127:0] taps;
    reg [255:0] products;
    reg tap_valid, product_valid;
    wire signed [23:0] total;
    shift_reg history(clk, rst, sample_valid, x_in, taps);
    genvar k;
    generate
        for (k=0; k<16; k=k+1) begin: tap
            wire signed [15:0] product;
            mac_unit multiplier(.sample(taps[8*k +: 8]),
                                .coeff(COEFF[8*k +: 8]), .product(product));
            always @(posedge clk)
                if (tap_valid) products[16*k +: 16] <= product;
        end
    endgenerate
    adder_tree sum(products, total);
    always @(posedge clk) begin
        if (rst) begin
            tap_valid <= 0;
            product_valid <= 0;
            valid_out <= 0;
            y_out <= 0;
        end else begin
            tap_valid <= sample_valid;
            product_valid <= tap_valid;
            valid_out <= product_valid;
            if (product_valid) y_out <= total;
        end
    end
endmodule
