module adder_tree(input [255:0] products, output signed [23:0] sum_out);
    wire signed [16:0] pairs [0:7];
    wire signed [17:0] groups [0:3];
    wire signed [18:0] halves [0:1];
    genvar i;
    generate
        for (i=0; i<8; i=i+1) begin: pair_level
            assign pairs[i] = $signed(products[32*i +: 16])
                            + $signed(products[32*i+16 +: 16]);
        end
        for (i=0; i<4; i=i+1) begin: group_level
            assign groups[i] = pairs[2*i] + pairs[2*i+1];
        end
        for (i=0; i<2; i=i+1) begin: half_level
            assign halves[i] = groups[2*i] + groups[2*i+1];
        end
    endgenerate
    assign sum_out = halves[0] + halves[1];
endmodule
