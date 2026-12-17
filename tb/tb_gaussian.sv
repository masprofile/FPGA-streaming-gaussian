`timescale 1ns/1ps

module tb_gaussian;
    parameter integer WIDTH = 48;
    parameter integer HEIGHT = 32;
    localparam integer FRAMES = 6;
    localparam integer INPUTS = FRAMES * WIDTH * HEIGHT;
    localparam integer OUT_WIDTH = WIDTH - 2;
    localparam integer OUT_FRAME = OUT_WIDTH * (HEIGHT - 2);
    localparam integer OUTPUTS = FRAMES * OUT_FRAME;

    reg clk = 0;
    always #5 clk = !clk;
    reg rst = 1;
    reg in_valid = 0;
    wire in_ready;
    reg [7:0] in_pixel = 0;
    wire out_valid;
    reg out_ready = 0;
    wire [7:0] out_pixel;
    wire out_sof, out_eol;

    gaussian_stream #(.WIDTH(WIDTH), .HEIGHT(HEIGHT)) dut (.*);

    reg [7:0] stimulus [0:INPUTS-1];
    reg [7:0] golden [0:OUTPUTS-1];
    integer sent = 0;
    integer received = 0;
    integer cycle = 0;
    integer drain_cycles = 0;
    integer demo_file;
    reg input_accepted = 0;
    reg was_stalled = 0;
    reg [9:0] held_output;
    reg [31:0] random_bits = 32'h3b27d891;

    initial begin
        $readmemh("stimulus.hex", stimulus);
        $readmemh("golden.hex", golden);
        demo_file = $fopen("demo_output.hex", "w");
        if (!demo_file) $fatal(1, "Could not open demo output");
        if ($test$plusargs("vcd")) begin
            $dumpfile("gaussian.vcd");
            $dumpvars(0, tb_gaussian);
        end
        repeat (3) @(negedge clk);
        #1 rst = 0;
    end

    // A valid input remains asserted with its pixel until accepted.
    always @(negedge clk) begin
        if (!rst) begin
            random_bits = {random_bits[30:0],
                           random_bits[31] ^ random_bits[21] ^
                           random_bits[1] ^ random_bits[0]};
            out_ready = random_bits[1] | random_bits[8];
            if (!in_valid || input_accepted) begin
                in_valid = (sent < INPUTS) && (random_bits[4] | random_bits[11]);
                if (in_valid) in_pixel = stimulus[sent];
            end
        end
    end

    always @(posedge clk) begin
        if (!rst) begin
            cycle = cycle + 1;
            if (cycle > INPUTS * 12 + 100) $fatal(1, "Timed out");
            input_accepted = in_valid && in_ready;
            if (input_accepted) sent = sent + 1;

            if (was_stalled && (out_valid !== 1'b1 ||
                                {out_sof, out_eol, out_pixel} !== held_output))
                $fatal(1, "Output changed during backpressure");
            was_stalled = out_valid && !out_ready;
            held_output = {out_sof, out_eol, out_pixel};

            if (out_valid && out_ready) begin
                if (received >= OUTPUTS) $fatal(1, "Unexpected extra output");
                if (out_pixel !== golden[received] ||
                    out_sof !== ((received % OUT_FRAME) == 0) ||
                    out_eol !== ((received % OUT_WIDTH) == OUT_WIDTH-1))
                    $fatal(1, "Mismatch at output %0d. Got %0d, expected %0d",
                           received, out_pixel, golden[received]);
                if (received < OUT_FRAME) $fdisplay(demo_file, "%02x", out_pixel);
                received = received + 1;
            end

            if (sent == INPUTS && received == OUTPUTS) begin
                drain_cycles = drain_cycles + 1;
                if (drain_cycles == 8) begin
                    $fclose(demo_file);
                    $display("PASS Gaussian %0dx%0d: %0d frames, %0d output pixels",
                             WIDTH, HEIGHT, FRAMES, received);
                    $finish;
                end
            end
        end
    end
endmodule
