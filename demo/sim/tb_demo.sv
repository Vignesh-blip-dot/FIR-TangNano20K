`timescale 1ns/1ps
module tb_demo;
    reg clk=0;
    always #5 clk=~clk;
    reg button=1;
    wire led_n;
    fir_dsp_demo_top dut(clk,button,led_n);
    integer file_handle, k;
    initial begin
        repeat(5) @(negedge clk);
        button=0;
        wait(dut.capture_start===1'b1);
        // Observe stable post-edge signals (equivalent to a GAO capture
        // shifted by a clock edge). Start at aligned sample index 64.
        @(negedge clk);
        file_handle=$fopen("demo_capture_sim.csv","w");
        if(!file_handle) $fatal(1,"Cannot open capture");
        $fdisplay(file_handle,"Data:");
        $fdisplay(file_handle,"time unit: us, aligned_index[9:0], aligned_input[7:0], result[23:0], valid_out, capture_start, rst,");
        for(k=0;k<1024;k=k+1) begin
            if (dut.valid_out!==1'b1 || dut.aligned_index!==((64+k)%1024))
                $fatal(1,"Non-contiguous output: k=%0d index=%0d",k,dut.aligned_index);
            $fdisplay(file_handle,"%0d, %03h, %02h, %06h, %b, %b, %b,",
                k,dut.aligned_index,dut.aligned_input,dut.result,
                dut.valid_out,dut.capture_start,dut.rst);
            @(negedge clk);
        end
        $fclose(file_handle);
        if (dut.seen_nonzero!==1'b1) $fatal(1,"FIR output inactive");
        $display("PASS: 1024 continuous, aligned FIR output samples captured");
        $finish;
    end
    initial #30000 $fatal(1,"Demo timeout");
endmodule
