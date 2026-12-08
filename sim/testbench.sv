`timescale 1ns/1ps
module testbench;
    reg clk=0;
    always #18.519 clk = ~clk;
    reg rst, enable;
    reg signed [7:0] sample;
    wire signed [23:0] value;
    wire valid;
    fir_stream core(clk,rst,enable,sample,value,valid);
    integer file_id, fields, cycle=0, outputs=0;
    reg expected_valid;
    reg signed [23:0] expected;
    reg core_done=0;
    initial begin
        file_id=$fopen("core.txt","r");
        if (!file_id) $fatal(1,"Missing core vectors");
        while (!$feof(file_id)) begin
            @(negedge clk);
            fields=$fscanf(file_id,"%d %d %h %d %h\n",rst,enable,sample,expected_valid,expected);
            if (fields != 5) $fatal(1,"Invalid vector at %0d",cycle);
            @(posedge clk); #1;
            if (valid !== expected_valid || value !== expected)
                $fatal(1,"Cycle %0d got valid=%b y=%d expected %b %d",cycle,valid,value,expected_valid,expected);
            outputs=outputs+valid;
            cycle=cycle+1;
        end
        $display("CORE PASS: %0d cycles, %0d valid outputs",cycle,outputs);
        core_done=1;
    end
    wire normal_done, stress_done;
    serial_test #(.PERIOD(27000), .COUNT(260)) normal(normal_done,clk);
    serial_test #(.PERIOD(1), .COUNT(260)) saturated(stress_done,clk);
    initial begin
        wait(core_done && normal_done && stress_done);
        $display("ALL TESTS PASSED");
        $finish;
    end
    initial #300000000 $fatal(1,"Timed out");
endmodule

module serial_test #(parameter PERIOD=27000, COUNT=260)(output reg done, input clk);
    reg button=0;
    wire tx, led;
    board_top #(.SAMPLE_PERIOD(PERIOD)) dut(clk,button,tx,led);
    reg [23:0] golden [0:COUNT-1];
    integer i,j,k;
    reg [23:0] received;
    localparam real BIT_NS=1e9/115200.0;
    initial begin
        done=0;
        $readmemh("serial.hex",golden);
        #80 button=1;
        repeat(5) @(negedge clk);
        button=0;
        // Abort a transmission, then verify restart from a clean history.
        @(negedge tx); #(BIT_NS*3.25);
        button=1;
        repeat(5) @(negedge clk);
        if (tx !== 1'b1) $fatal(1,"Reset failed to return TX to idle");
        button=0;
        for (i=0;i<COUNT;i=i+1) begin
            for (j=0;j<3;j=j+1) begin
                @(negedge tx); #(BIT_NS*0.5);
                if(tx !== 0) $fatal(1,"Bad start bit");
                for(k=0;k<8;k=k+1) begin
                    #(BIT_NS);
                    received[j*8+k]=tx;
                end
                #(BIT_NS);
                if(tx !== 1) $fatal(1,"Bad stop bit");
            end
            if(received !== golden[i])
                $fatal(1,"UART period=%0d n=%0d got %h expected %h",PERIOD,i,received,golden[i]);
        end
        $display("UART PASS: period=%0d, %0d signed 24-bit words",PERIOD,COUNT);
        done=1;
    end
endmodule
