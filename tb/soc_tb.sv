// =============================================================================
// soc_tb.sv  —  boots the SoC, lets the firmware drive the NPU, checks the result
//   The firmware computes [[1,2],[3,4]] x [[5,6],[7,8]] = [[19,22],[43,50]]
//   on the NPU and stores it to RAM words 0..3 — which we verify here.
// =============================================================================
`timescale 1ns/1ps
`default_nettype none

module soc_tb;
    logic clk = 1'b0, rst_n;
    int errors = 0, checks = 0;

    soc_top dut (.clk, .rst_n);
    always #5 clk = ~clk;

    task automatic chk(input [31:0] act, input [31:0] exp, input string label);
        checks++;
        if (act === exp) $display("[ pass] %-10s = %0d", label, act);
        else begin
            errors++;
            $display("[FAIL ] %-10s = %0d (expected %0d)", label, act, exp);
        end
    endtask

    initial begin
        $dumpfile("soc.vcd"); $dumpvars(0, soc_tb);
        rst_n = 0; repeat (3) @(posedge clk); rst_n = 1;
        repeat (400) @(posedge clk);   // run the firmware to completion

        $display("CPU offloaded a 2x2 matmul to the NPU; result written to RAM:");
        chk(dut.u_ram.mem[0], 32'd19, "C[0][0]");
        chk(dut.u_ram.mem[1], 32'd22, "C[0][1]");
        chk(dut.u_ram.mem[2], 32'd43, "C[1][0]");
        chk(dut.u_ram.mem[3], 32'd50, "C[1][1]");

        $display("\n==== %0d checks, %0d failure(s) ====", checks, errors);
        if (errors == 0) $display(">>> ALL TESTS PASSED <<<");
        else             $display(">>> %0d TEST(S) FAILED <<<", errors);
        $finish;
    end
endmodule

`default_nettype wire
