`timescale 1ns / 1ps
// Behavioural smoke test for bradgfx_top: reset, MMIO identity reads and
// write/read-back of a control register.  The child cores are structural
// stubs with tied-off inputs, so this proves the top-level register
// interface and elaboration under simulation -- not a datapath.

module tb_bradgfx_top;
    reg         clk;
    reg         rst_n;
    reg  [31:0] mmio_addr;
    reg  [31:0] mmio_wdata;
    wire [31:0] mmio_rdata;
    reg         mmio_write;
    reg         mmio_read;
    wire        mmio_ready;
    wire [47:0] fabric_addr;
    wire [511:0] fabric_wdata;
    reg  [511:0] fabric_rdata;
    wire        fabric_write;
    wire        fabric_read;
    reg         fabric_ready;
    wire        fabric_valid;
    wire [8:0]  irq;
    reg  [2:0]  pwr_state;
    wire        pwr_ack;

    bradgfx_top #(.NUM_VEC(2), .NUM_RT(1), .NUM_NSU(1), .SKU_ID(2)) dut (
        .clk(clk), .rst_n(rst_n),
        .mmio_addr(mmio_addr), .mmio_wdata(mmio_wdata),
        .mmio_rdata(mmio_rdata), .mmio_write(mmio_write),
        .mmio_read(mmio_read), .mmio_ready(mmio_ready),
        .fabric_addr(fabric_addr), .fabric_wdata(fabric_wdata),
        .fabric_rdata(fabric_rdata), .fabric_write(fabric_write),
        .fabric_read(fabric_read), .fabric_ready(fabric_ready),
        .fabric_valid(fabric_valid), .irq(irq),
        .pwr_state(pwr_state), .pwr_ack(pwr_ack)
    );

    always #5 clk = ~clk;

    task mmio_read_word(input [31:0] addr, output [31:0] data);
        begin
            @(negedge clk);
            mmio_addr  = addr;
            mmio_read  = 1'b1;
            mmio_write = 1'b0;
            @(posedge clk);
            #1;
            if (!mmio_ready) begin
                $display("FAIL: mmio_ready low on read @%h", addr);
                $fatal(1);
            end
            data = mmio_rdata;
            @(negedge clk);
            mmio_read = 1'b0;
        end
    endtask

    task mmio_write_word(input [31:0] addr, input [31:0] data);
        begin
            @(negedge clk);
            mmio_addr  = addr;
            mmio_wdata = data;
            mmio_write = 1'b1;
            mmio_read  = 1'b0;
            @(posedge clk);
            #1;
            @(negedge clk);
            mmio_write = 1'b0;
        end
    endtask

    reg [31:0] v;
    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        mmio_addr = 32'd0;
        mmio_wdata = 32'd0;
        mmio_write = 1'b0;
        mmio_read = 1'b0;
        fabric_rdata = 512'd0;
        fabric_ready = 1'b1;
        pwr_state = 3'd0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        if (^fabric_addr === 1'bx || ^irq === 1'bx || pwr_ack === 1'bx) begin
            $display("FAIL: X on top-level outputs after reset");
            $fatal(1);
        end

        mmio_read_word(32'h0000_000C, v);   // word 3: SKU_ID
        if (v !== 32'd2) begin
            $display("FAIL: SKU_ID read %0d, expected 2", v);
            $fatal(1);
        end

        mmio_read_word(32'h0000_0010, v);   // word 4: NUM_VEC
        if (v !== 32'd2) begin
            $display("FAIL: NUM_VEC read %0d, expected 2", v);
            $fatal(1);
        end

        mmio_write_word(32'h0000_0000, 32'h0000_0005);  // gfx_ctrl
        mmio_read_word(32'h0000_0000, v);
        if (v !== 32'h0000_0005) begin
            $display("FAIL: gfx_ctrl readback %h, expected 00000005", v);
            $fatal(1);
        end

        $display("PASS: bradgfx_top smoke test (reset + MMIO identity/control)");
        $finish;
    end
endmodule
