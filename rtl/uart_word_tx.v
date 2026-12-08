// Sends one signed 24-bit word as three contiguous 8N1 frames, low byte first.
module uart_word_tx #(parameter CLKS_PER_BIT=234)
    (input clk, input rst, input start, input [23:0] word_in,
     output busy, output tx);
    reg [29:0] frame;
    reg [4:0] remaining;
    reg [15:0] divider;
    assign busy = remaining != 0;
    assign tx = busy ? frame[0] : 1'b1;
    always @(posedge clk) begin
        if (rst) begin
            remaining <= 0;
            divider <= 0;
            frame <= 0;
        end else if (!busy) begin
            if (start) begin
                frame <= {1'b1, word_in[23:16], 1'b0,
                          1'b1, word_in[15:8], 1'b0,
                          1'b1, word_in[7:0], 1'b0};
                remaining <= 30;
                divider <= CLKS_PER_BIT-1;
            end
        end else if (divider == 0) begin
            frame <= {1'b1, frame[29:1]};
            remaining <= remaining-1'b1;
            divider <= CLKS_PER_BIT-1;
        end else divider <= divider-1'b1;
    end
endmodule
