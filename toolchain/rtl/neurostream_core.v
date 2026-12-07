`timescale 1ns / 1ps

// Structural reference stub for the Neuro-Stream block.
//
// The original module could never leave FEATURE_EXTRACT: weight_req was
// asserted and deasserted by NBA in the same clocked block (last write won),
// and its four-tap MAC kept only the final tap for the same reason.  It also
// claimed convolution/MLP/temporal paths that copied nothing.  This rewrite
// keeps an honest streaming handshake and a single-accumulator reduction;
// the convolution and MLP arithmetic is DESIGNED, not implemented here.

module neurostream_core (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         enable,
    input  wire [1:0]   quality_mode,
    output wire [15:0]  weight_addr,
    input  wire [127:0] weight_rdata,
    output wire         weight_req,
    input  wire         weight_valid,
    input  wire [31:0]  frame_pixel,
    input  wire         frame_valid,
    output wire [31:0]  out_pixel,
    output wire         out_valid,
    input  wire         out_ready,
    output wire         busy
);

    localparam IDLE        = 2'd0;
    localparam WEIGHT_REQ  = 2'd1;
    localparam WEIGHT_WAIT = 2'd2;
    localparam OUTPUT      = 2'd3;

    // quality_mode selects how many weight words to stream.  It is a
    // throughput control here, not a quality claim about rendered output.
    wire [4:0] weight_count = (quality_mode == 2'b00) ? 5'd4 :
                              (quality_mode == 2'b01) ? 5'd8 : 5'd16;

    reg [1:0]  state;
    reg [4:0]  weight_ptr;
    reg [31:0] pixel_in_r;
    reg [31:0] pixel_out_r;
    reg [31:0] accum;
    reg        out_valid_r;

    assign busy        = (state != IDLE);
    assign weight_addr = {11'd0, weight_ptr};
    assign weight_req  = (state == WEIGHT_REQ);
    assign out_pixel   = pixel_out_r;
    assign out_valid   = out_valid_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= IDLE;
            weight_ptr  <= 4'd0;
            pixel_in_r  <= 32'd0;
            pixel_out_r <= 32'd0;
            accum       <= 32'd0;
            out_valid_r <= 1'b0;
        end else begin
            case (state)
                IDLE: begin
                    out_valid_r <= 1'b0;
                    if (frame_valid && enable) begin
                        pixel_in_r <= frame_pixel;
                        accum      <= 32'd0;
                        weight_ptr <= 4'd0;
                        state      <= WEIGHT_REQ;
                    end
                end

                WEIGHT_REQ: state <= WEIGHT_WAIT;

                WEIGHT_WAIT: begin
                    if (weight_valid) begin
                        // One accumulation per cycle: no last-write-wins.
                        accum <= accum + (weight_rdata[31:0] ^ pixel_in_r);
                        weight_ptr <= weight_ptr + 4'd1;
                        if (weight_ptr + 5'd1 >= weight_count)
                            state <= OUTPUT;
                        else
                            state <= WEIGHT_REQ;
                    end
                end

                OUTPUT: begin
                    pixel_out_r <= accum;
                    out_valid_r <= 1'b1;
                    if (out_ready)
                        state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
