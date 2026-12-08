module board_top #(parameter SAMPLE_PERIOD=27000, parameter CLKS_PER_BIT=234)
    (input clk, input reset_button, output uart_txd, output led_n);
    reg [1:0] reset_pipe = 2'b11;
    always @(posedge clk or posedge reset_button)
        if (reset_button) reset_pipe <= 2'b11;
        else reset_pipe <= {reset_pipe[0], 1'b0};
    wire rst = reset_pipe[1];
    reg [15:0] countdown;
    reg signed [7:0] sample;
    wire busy, valid_out;
    reg [9:0] result_count;
    assign led_n = ~result_count[9];
    always @(posedge clk)
        if (rst) result_count <= 0;
        else if (valid_out) result_count <= result_count + 1'b1;
    reg pending;
    wire accept = (countdown == 0) && !busy && !pending && !rst;
    wire signed [23:0] result;
    fir_stream core(clk, rst, accept, sample, result, valid_out);
    uart_word_tx #(.CLKS_PER_BIT(CLKS_PER_BIT)) serial
        (clk, rst, valid_out, result, busy, uart_txd);
    always @(posedge clk) begin
        if (rst) begin
            countdown <= SAMPLE_PERIOD-1;
            sample <= 0;
            pending <= 0;
        end else if (accept) begin
            countdown <= SAMPLE_PERIOD-1;
            sample <= sample + 1'b1;
            pending <= 1;
        end else begin
            if (countdown != 0) countdown <= countdown-1'b1;
            if (valid_out) pending <= 0;
        end
    end
endmodule

