// Self-test wrapper. Uses the unmodified FIR core and a fixed golden ROM.
// LEDs are active low; S1 is active high.
module fir_bist_top #(
    parameter integer SAMPLE_PERIOD = 27000,  // 1 ksample/s at 27 MHz
    parameter integer TIMEOUT_CYCLES = 32    // wait limit per accepted sample
) (
    input clk,
    input reset_button,
    output led_pass_n,   // LED0, remains ON after 512 correct results
    output led_fail_n,   // LED1, remains ON after first mismatch/timeout
    output led_run_n     // LED2, ON during test
);
    localparam [1:0] ISSUE = 2'd0, WAIT_RESULT = 2'd1,
                     PASS = 2'd2, FAIL = 2'd3;

    // Same reset synchronizer as the production board wrapper.
    reg [1:0] reset_pipe = 2'b11;
    always @(posedge clk or posedge reset_button)
        if (reset_button) reset_pipe <= 2'b11;
        else reset_pipe <= {reset_pipe[0], 1'b0};
    wire rst = reset_pipe[1];

    reg [1:0] state;
    reg [8:0] index;
    reg [9:0] checked_count;
    reg [31:0] countdown;
    reg [31:0] wait_count;
    reg [1:0] error_code; // 0=none, 1=value mismatch, 2=missing valid_out
    reg [23:0] expected_latched;
    wire [23:0] expected_rom;
    wire signed [7:0] sample = index[7:0];
    wire signed [23:0] result;
    wire valid_out;
    wire accept = (state == ISSUE) && (countdown == 0) && !rst;

    fir_bist_golden golden(index, expected_rom);
    fir_stream core(clk, rst, accept, sample, result, valid_out);

    assign led_pass_n = rst || (state != PASS);
    assign led_fail_n = rst || (state != FAIL);
    assign led_run_n = rst || ((state != ISSUE) && (state != WAIT_RESULT));

    always @(posedge clk) begin
        if (rst) begin
            state <= ISSUE;
            index <= 0;
            checked_count <= 0;
            countdown <= SAMPLE_PERIOD - 1;
            wait_count <= 0;
            expected_latched <= 0;
            error_code <= 0;
        end else begin
            // Set the next issue time relative to each accepted sample.
            if (countdown != 0)
                countdown <= countdown - 1;
            if (accept)
                countdown <= SAMPLE_PERIOD - 1;

            case (state)
                ISSUE: begin
                    if (accept) begin
                        expected_latched <= expected_rom;
                        wait_count <= 0;
                        state <= WAIT_RESULT;
                    end
                end
                WAIT_RESULT: begin
                    if (valid_out) begin
                        if (result == expected_latched) begin
                            checked_count <= checked_count + 1'b1;
                            if (index == 9'd511)
                                state <= PASS;
                            else begin
                                index <= index + 1'b1;
                                state <= ISSUE;
                            end
                        end else begin
                            error_code <= 2'd1;
                            state <= FAIL;
                        end
                    end else if (wait_count >= TIMEOUT_CYCLES - 1) begin
                        error_code <= 2'd2;
                        state <= FAIL;
                    end else
                        wait_count <= wait_count + 1;
                end
                PASS:  state <= PASS;
                FAIL:  state <= FAIL;
                default: state <= FAIL;
            endcase
        end
    end
endmodule
