`timescale 1ns / 1ps

// Structural reference stub for the BradRT trace block.
//
// This module implements the BVH traversal *handshake and control flow* only.
// It deliberately does NOT implement ray-triangle intersection arithmetic:
// the original file tried to do IEEE-754 math on raw bit patterns with
// integer operators, read child pointers one cycle after latching them, and
// left tri_v1/tri_v2 unassigned.  A leaf BVH response now carries the hit
// distance directly, and that is what the core records.  This is DESIGNED
// control, not a claim of a working ray tracer.

module bradrt_core (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         enable,
    input  wire [95:0]  ray_origin,
    input  wire [95:0]  ray_direction,
    input  wire         ray_valid,
    output wire         ray_ready,
    output wire [31:0]  bvh_addr,
    input  wire [127:0] bvh_data,
    input  wire         bvh_valid,
    output wire         hit,
    output wire [31:0]  hit_tri_id,
    output wire [31:0]  hit_distance,
    output wire [95:0]  hit_barycentric,
    output wire         result_valid,
    input  wire         result_ready,
    output wire         busy
);

    localparam STACK_DEPTH = 16;
    localparam FAR         = 32'h7F7FFFFF;

    localparam IDLE        = 3'd0;
    localparam BVH_REQ     = 3'd1;
    localparam BVH_WAIT    = 3'd2;
    localparam TRI         = 3'd3;
    localparam WRITEBACK   = 3'd4;

    reg [2:0]  state;
    reg [31:0] traversal_stack [0:STACK_DEPTH-1];
    reg [4:0]  stack_ptr;
    reg [31:0] node_addr;
    reg [31:0] closest_tri;
    reg [31:0] closest_dist;
    reg [95:0] closest_bary;
    reg [95:0] ray_origin_r;
    reg [95:0] ray_dir_r;
    reg        hit_seen;

    assign busy      = (state != IDLE);
    assign ray_ready = (state == IDLE);
    assign bvh_addr  = node_addr;

    assign hit           = hit_seen;
    assign hit_tri_id    = closest_tri;
    assign hit_distance  = closest_dist;
    assign hit_barycentric = closest_bary;
    assign result_valid  = (state == WRITEBACK);

    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state        <= IDLE;
            stack_ptr    <= 5'd0;
            node_addr    <= 32'd0;
            closest_tri  <= 32'd0;
            closest_dist <= FAR;
            closest_bary <= 96'd0;
            ray_origin_r <= 96'd0;
            ray_dir_r    <= 96'd0;
            hit_seen     <= 1'b0;
            for (i = 0; i < STACK_DEPTH; i = i + 1)
                traversal_stack[i] <= 32'd0;
        end else begin
            case (state)
                IDLE: begin
                    if (ray_valid && enable) begin
                        ray_origin_r <= ray_origin;
                        ray_dir_r    <= ray_direction;
                        node_addr    <= 32'd0;
                        stack_ptr    <= 5'd0;
                        closest_dist <= FAR;
                        closest_tri  <= 32'd0;
                        closest_bary <= 96'd0;
                        hit_seen     <= 1'b0;
                        state        <= BVH_REQ;
                    end
                end

                BVH_REQ: state <= BVH_WAIT;

                BVH_WAIT: begin
                    if (bvh_valid) begin
                        if (bvh_data[127]) begin
                            // Internal node.  Latch both children into named
                            // wires-style temporaries before deciding; no
                            // NBA is read in the same cycle.
                            if (stack_ptr < STACK_DEPTH[4:0]) begin
                                traversal_stack[stack_ptr] <= bvh_data[63:32];
                                stack_ptr <= stack_ptr + 5'd1;
                            end
                            node_addr <= bvh_data[95:64];
                            state <= BVH_REQ;
                        end else begin
                            // Leaf response carries distance + barycentric
                            // data.  No intersection arithmetic is claimed.
                            if (bvh_data[31:0] < closest_dist) begin
                                closest_dist <= bvh_data[31:0];
                                closest_tri  <= node_addr;
                                closest_bary <= {32'd0, bvh_data[127:96]};
                                hit_seen     <= 1'b1;
                            end
                            state <= TRI;
                        end
                    end
                end

                TRI: begin
                    if (stack_ptr != 0) begin
                        stack_ptr <= stack_ptr - 5'd1;
                        node_addr <= traversal_stack[stack_ptr - 5'd1];
                        state <= BVH_REQ;
                    end else begin
                        state <= WRITEBACK;
                    end
                end

                WRITEBACK: begin
                    if (result_ready)
                        state <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
