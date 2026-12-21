`timescale 1ns/1ps
module tb_fir_bist;
    reg clk=0;
    always #5 clk=~clk;
    reg button=1;
    wire pass_n, fail_n, run_n;
    fir_bist_top #(.SAMPLE_PERIOD(8),.TIMEOUT_CYCLES(12))
        dut(clk,button,pass_n,fail_n,run_n);
    integer accepted, outputs;
    // Count actual requests and responses, not just the display.
    always @(posedge clk) begin
        if (dut.rst) begin
            accepted <= 0;
            outputs <= 0;
        end else begin
            if (dut.accept) accepted <= accepted+1;
            if (dut.valid_out) outputs <= outputs+1;
        end
    end

    task restart;
        begin
            @(negedge clk); button=1;
            repeat(5) @(negedge clk);
            if ({pass_n,fail_n,run_n} !== 3'b111)
                $fatal(1,"Reset must turn off LEDs");
            button=0;
            wait(dut.rst===1'b0);
            @(negedge clk);
            if ({pass_n,fail_n,run_n} !== 3'b110)
                $fatal(1,"Expected running indication after reset");
        end
    endtask

    initial begin
        restart();
        wait(pass_n===1'b0 || fail_n===1'b0);
        @(negedge clk);
        if ({pass_n,fail_n,run_n}!==3'b011 ||
            dut.checked_count!==10'd512 ||
            accepted!==512 || outputs!==512)
            $fatal(1,"512-sample test failed: checked=%0d accepted=%0d outputs=%0d",
                dut.checked_count,accepted,outputs);
        repeat(60) @(negedge clk);
        if ({pass_n,fail_n,run_n}!==3'b011 || accepted!==512)
            $fatal(1,"PASS did not latch or BIST issued extra samples");
        $display("PASS: 512/512 FIR samples and latched PASS.");

        restart();
        wait(dut.checked_count==10'd7 && dut.valid_out===1'b1);
        @(negedge clk);
        force dut.result=24'h123456;
        @(negedge clk);
        release dut.result;
        if ({pass_n,fail_n,run_n}!==3'b101 ||
            dut.checked_count!==10'd7 || dut.error_code!==2'd1)
            $fatal(1,"Mismatch not detected");
        repeat(30) @(negedge clk);
        if (fail_n!==1'b0) $fatal(1,"FAIL did not latch");
        $display("PASS: injected wrong result detected at sample index 7.");

        restart();
        force dut.valid_out=1'b0;
        wait(fail_n===1'b0);
        @(negedge clk);
        release dut.valid_out;
        if ({pass_n,fail_n,run_n}!==3'b101 ||
            dut.checked_count!==10'd0 || dut.error_code!==2'd2)
            $fatal(1,"Missing valid_out not detected");
        $display("PASS: missing valid_out watchdog detected.");

        restart();
        wait(pass_n===1'b0 || fail_n===1'b0);
        @(negedge clk);
        if (pass_n!==1'b0 || dut.checked_count!==10'd512)
            $fatal(1,"Recovery after fault failed");
        $display("PASS: reset restores self-test after fault.");
        $display("ALL BIST TESTS PASSED");
        $finish;
    end
    initial begin
        #200000 $fatal(1,"Testbench timeout");
    end
endmodule
