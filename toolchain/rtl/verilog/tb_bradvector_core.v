`timescale 1ns / 1ps
// Smoke testbench for the bradvector_core prototype.
// PROTOTYPE -- NOT AN IMPLEMENTATION OF THE PUBLISHED BRADVECTOR ISA.
// This checks reset/launch/fetch plumbing and basic elaboration behavior;
// BVRT remains the semantic golden reference for BradVector.
//
// Run:
//   cd src/rtl/verilog
//   iverilog -g2012 -o /tmp/tb_bradvector_core.out tb_bradvector_core.v bradvector_core.v
//   vvp /tmp/tb_bradvector_core.out    # expect: PASS: bradvector_core smoke test

module tb_bradvector_core;
    reg         clk;
    reg         rst_n;
    reg         enable;
    reg [4:0]   warp_id;
    reg         launch;
    reg [31:0]  launch_pc;
    wire [31:0] ifetch_addr;
    reg  [127:0] ifetch_data;
    reg         ifetch_valid;
    wire        ifetch_ready;
    wire [31:0] mem_addr;
    wire [255:0] mem_wdata;
    reg  [255:0] mem_rdata;
    wire        mem_write;
    wire        mem_read;
    reg         mem_ready;
    wire        busy;
    wire [7:0]  perf_cnt;

    bradvector_core dut (
        .clk(clk),
        .rst_n(rst_n),
        .enable(enable),
        .warp_id(warp_id),
        .launch(launch),
        .launch_pc(launch_pc),
        .ifetch_addr(ifetch_addr),
        .ifetch_data(ifetch_data),
        .ifetch_valid(ifetch_valid),
        .ifetch_ready(ifetch_ready),
        .mem_addr(mem_addr),
        .mem_wdata(mem_wdata),
        .mem_rdata(mem_rdata),
        .mem_write(mem_write),
        .mem_read(mem_read),
        .mem_ready(mem_ready),
        .busy(busy),
        .perf_cnt(perf_cnt)
    );

    always #5 clk = ~clk;

    integer cycles;
    reg saw_fetch;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        enable = 1'b0;
        warp_id = 5'd0;
        launch = 1'b0;
        launch_pc = 32'd0;
        ifetch_data = 128'd0;
        ifetch_valid = 1'b0;
        mem_rdata = 256'd0;
        mem_ready = 1'b1;
        saw_fetch = 1'b0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        enable = 1'b1;

        @(posedge clk);
        launch = 1'b1;
        launch_pc = 32'h0000_0100;
        @(posedge clk);
        launch = 1'b0;

        // Feed zeroed packets (prototype NOP-ish/default behavior).
        for (cycles = 0; cycles < 64; cycles = cycles + 1) begin
            @(posedge clk);
            ifetch_valid <= 1'b1;
            ifetch_data  <= 128'd0;
            if (ifetch_ready || ifetch_addr != 32'd0)
                saw_fetch = 1'b1;
        end

        if (!saw_fetch) begin
            $display("FAIL: core never presented a fetch address after launch");
            $fatal(1);
        end

        if (^ifetch_addr === 1'bx) begin
            $display("FAIL: ifetch_addr is X");
            $fatal(1);
        end

        $display("PASS: bradvector_core smoke test (launch/fetch plumbing)");
        $finish;
    end
endmodule
