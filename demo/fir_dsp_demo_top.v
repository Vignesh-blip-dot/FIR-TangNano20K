// Observe an actual two-tone FIR stream via JTAG/RTL GAO, not UART.
// Every rising edge accepts a sample after reset. The input and index
// pipeline align with fir_stream's registered result at edge N+2.
module fir_dsp_demo_top(
    input clk,
    input reset_button,
    output led_n
);
    reg [1:0] reset_pipe = 2'b11;
    always @(posedge clk or posedge reset_button)
        if (reset_button) reset_pipe <= 2'b11;
        else reset_pipe <= {reset_pipe[0], 1'b0};
    wire rst = reset_pipe[1];

    reg [9:0] sample_index;
    wire signed [7:0] input_sample;
    demo_tone_rom signal_source(sample_index[5:0], input_sample);

    wire signed [23:0] result;
    wire valid_out;
    fir_stream core(clk, rst, !rst, input_sample, result, valid_out);

    reg signed [7:0] x0, x1, aligned_input;
    reg [9:0] i0, i1, aligned_index;
    reg [23:0] heartbeat;
    reg seen_nonzero;
    wire capture_start = valid_out && (aligned_index == 10'd64);
    assign led_n = ~(heartbeat[23] && seen_nonzero);

    always @(posedge clk) begin
        if (rst) begin
            sample_index <= 0;
            x0 <= 0; x1 <= 0; aligned_input <= 0;
            i0 <= 0; i1 <= 0; aligned_index <= 0;
            heartbeat <= 0;
            seen_nonzero <= 0;
        end else begin
            sample_index <= sample_index + 1'b1;
            x0 <= input_sample;
            x1 <= x0;
            aligned_input <= x1;
            i0 <= sample_index;
            i1 <= i0;
            aligned_index <= i1;
            if (valid_out) begin
                heartbeat <= heartbeat + 1'b1;
                if (result != 0)
                    seen_nonzero <= 1'b1;
            end
        end
    end
endmodule
