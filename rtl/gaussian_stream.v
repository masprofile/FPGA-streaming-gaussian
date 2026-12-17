`timescale 1ns/1ps

module gaussian_stream #(
    parameter integer WIDTH = 48,
    parameter integer HEIGHT = 32
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       in_valid,
    output wire       in_ready,
    input  wire [7:0] in_pixel,
    output reg        out_valid,
    input  wire       out_ready,
    output reg  [7:0] out_pixel,
    output reg        out_sof,
    output reg        out_eol
);
    localparam integer X_BITS = $clog2(WIDTH);
    localparam integer Y_BITS = $clog2(HEIGHT);
    localparam [X_BITS-1:0] LAST_X = WIDTH - 1;
    localparam [Y_BITS-1:0] LAST_Y = HEIGHT - 1;

    reg [X_BITS-1:0] x;
    reg [Y_BITS-1:0] y;
    reg [7:0] previous_row [0:WIDTH-1];
    reg [7:0] older_row [0:WIDTH-1];

    reg [7:0] top_left, top_mid;
    reg [7:0] mid_left, mid_mid;
    reg [7:0] bot_left, bot_mid;

    wire [7:0] top_right = older_row[x];
    wire [7:0] mid_right = previous_row[x];

    // Kernel rows are [1 2 1], [2 4 2], [1 2 1].
    wire [11:0] top_sum = {4'b0, top_left} + {3'b0, top_mid, 1'b0}
                        + {4'b0, top_right};
    wire [11:0] mid_sum = {3'b0, mid_left, 1'b0} + {2'b0, mid_mid, 2'b0}
                        + {3'b0, mid_right, 1'b0};
    wire [11:0] bot_sum = {4'b0, bot_left} + {3'b0, bot_mid, 1'b0}
                        + {4'b0, in_pixel};
    wire [11:0] rounded_sum = top_sum + mid_sum + bot_sum + 12'd8;

    assign in_ready = !rst && (!out_valid || out_ready);

    // Only accepted pixels advance the window. The first two rows and columns
    // warm it up, so stale row memory is never used for a valid result.
    always @(posedge clk) begin
        if (in_valid && in_ready) begin
            previous_row[x] <= in_pixel;
            older_row[x] <= mid_right;
            top_left <= top_mid;
            top_mid <= top_right;
            mid_left <= mid_mid;
            mid_mid <= mid_right;
            bot_left <= bot_mid;
            bot_mid <= in_pixel;
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            x <= 0;
            y <= 0;
            out_valid <= 0;
            out_pixel <= 0;
            out_sof <= 0;
            out_eol <= 0;
        end else if (in_ready) begin
            out_valid <= in_valid && (x >= 2) && (y >= 2);
            if (in_valid) begin
                if (x >= 2 && y >= 2) begin
                    out_pixel <= rounded_sum[11:4];
                    out_sof <= (x == 2) && (y == 2);
                    out_eol <= (x == LAST_X);
                end
                if (x == LAST_X) begin
                    x <= 0;
                    y <= (y == LAST_Y) ? {Y_BITS{1'b0}} : y + 1'b1;
                end else begin
                    x <= x + 1'b1;
                end
            end
        end
    end
endmodule
