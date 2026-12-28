// Render-path unit test: drives cx/cy directly into pong's combinational
// renderer and checks each visual element lights up. No timing needed,
// so this runs in microseconds of sim time.
`timescale 1ns/1ps

module render_tb;
    reg clk = 0;
    always #19.841 clk = ~clk;

    reg reset = 1;
    reg [9:0] cx = 0, cy = 0;
    reg de = 1;
    wire [23:0] rgb;
    wire game_over;

    pong dut (
        .clk_pix(clk), .reset(reset),
        .btn_up(1'b1), .btn_dn(1'b1),
        .cx(cx), .cy(cy), .de(de), .frame_tick(1'b0),
        .rgb(rgb), .game_over(game_over), .led_heartbeat()
    );

    integer errors = 0;
    integer lit, x, y;

    // Count lit pixels in a rectangle.
    task count_lit;
        input [9:0] x0, y0, x1, y1;
        output integer n;
        begin
            n = 0;
            for (y = y0; y < y1; y = y + 1)
                for (x = x0; x < x1; x = x + 1) begin
                    cx = x; cy = y; #1;
                    if (rgb != 24'd0) n = n + 1;
                end
        end
    endtask

    initial begin
        #100;
        reset = 0;
        #100;

        // Ball at reset = center (316,236), size 8 -> should light up.
        count_lit(316, 236, 324, 244, lit);
        $display("ball region lit pixels: %0d (expect 64)", lit);
        if (lit != 64) begin $display("ERROR: ball render"); errors = errors + 1; end

        // Player paddle at reset: x 24..34, y 208..272.
        count_lit(24, 208, 34, 272, lit);
        $display("player paddle lit pixels: %0d (expect 640)", lit);
        if (lit != 640) begin $display("ERROR: player paddle render"); errors = errors + 1; end

        // AI paddle at reset: x 606..616, y 208..272.
        count_lit(606, 208, 616, 272, lit);
        $display("AI paddle lit pixels: %0d (expect 640)", lit);
        if (lit != 640) begin $display("ERROR: AI paddle render"); errors = errors + 1; end

        // Center dashes: x 318..322, sample y 0..64 (two dashes expected).
        count_lit(318, 0, 322, 64, lit);
        $display("center line lit pixels: %0d (expect 128)", lit);
        if (lit != 128) begin $display("ERROR: center line render"); errors = errors + 1; end

        // Score digits: force 2:7, check both digit boxes light up.
        force dut.score_p = 4'd2;
        force dut.score_a = 4'd7;
        #10;
        count_lit(292, 24, 304, 44, lit);
        $display("player digit '2' lit pixels: %0d (expect >0)", lit);
        if (lit == 0) begin $display("ERROR: player digit render"); errors = errors + 1; end
        count_lit(336, 24, 348, 44, lit);
        $display("AI digit '7' lit pixels: %0d (expect >0)", lit);
        if (lit == 0) begin $display("ERROR: AI digit render"); errors = errors + 1; end
        release dut.score_p;
        release dut.score_a;

        // Background corner: nothing should light up.
        count_lit(100, 100, 200, 200, lit);
        $display("background lit pixels: %0d (expect 0)", lit);
        if (lit != 0) begin $display("ERROR: background not black"); errors = errors + 1; end

        // de=0 must blank the screen even over the ball.
        de = 0; cx = 320; cy = 240; #1;
        if (rgb != 24'd0) begin $display("ERROR: de=0 did not blank"); errors = errors + 1; end
        else $display("blanking (de=0): OK");
        de = 1;

        if (errors == 0) $display("PASS: all render checks");
        else $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
