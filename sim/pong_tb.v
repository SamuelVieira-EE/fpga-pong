// Pong game-logic testbench (Icarus Verilog).
// Simulates video_timing + pong, dumps the playfield as ASCII art at a few
// frames, and asserts the ball never leaves the playfield and paddles work.
`timescale 1ns/1ps

module pong_tb;
    reg clk = 0;
    always #19.841 clk = ~clk;   // 25.2 MHz pixel clock

    reg reset = 1;
    reg btn_up_n = 1;   // active low: 0 = pressed
    reg btn_dn_n = 1;

    wire [9:0] cx, cy;
    wire hsync, vsync, de, frame_tick;
    wire [23:0] rgb;
    wire game_over, heartbeat;

    video_timing vt (
        .clk_pix(clk), .reset(reset),
        .cx(cx), .cy(cy),
        .hsync(hsync), .vsync(vsync), .de(de),
        .frame_tick(frame_tick)
    );

    pong dut (
        .clk_pix(clk), .reset(reset),
        .btn_up(btn_up_n), .btn_dn(btn_dn_n),
        .cx(cx), .cy(cy), .de(de), .frame_tick(frame_tick),
        .rgb(rgb), .game_over(game_over), .led_heartbeat(heartbeat)
    );

    // ---------- ASCII framebuffer: 80 x 30 ----------
    reg [79:0] fb [0:29];
    integer fr, fc;
    initial begin
        for (fr = 0; fr < 30; fr = fr + 1)
            fb[fr] = 80'd0;
    end

    always @(posedge clk) begin
        if (!reset && de && cx < 640 && cy < 480 &&
            cx[2:0] == 3'd0 && cy[3:0] == 4'd0)
            fb[cy[8:4]][cx[9:3]] <= (rgb != 24'd0);
    end

    task dump_fb;
        input integer frame_no;
        integer r, c;
        begin
            $display("=== frame %0d | ball=(%0d,%0d) vy=%0d dir=%s | paddles P=%0d A=%0d | score %0d:%0d | over=%b",
                     frame_no, dut.ball_x, dut.ball_y, dut.vy,
                     dut.dir_x ? "R" : "L",
                     dut.pad_p_y, dut.pad_a_y,
                     dut.score_p, dut.score_a, game_over);
            for (r = 0; r < 30; r = r + 1) begin
                for (c = 0; c < 80; c = c + 1)
                    $write("%s", fb[r][c] ? "#" : ".");
                $write("\n");
            end
        end
    endtask

    // ---------- test scenario ----------
    integer frame = 0;
    integer errors = 0;
    integer pad_at_press;

    always @(posedge clk) begin
        if (frame_tick && !reset) begin
            frame <= frame + 1;

            // Ball must always be inside the playfield (scoring resets it to
            // center before it could ever wrap, so > 640 / > 472 is a bug).
            if (dut.ball_x > 640 || dut.ball_y > 480 - 8) begin
                $display("ERROR @frame %0d: ball out of bounds (%0d,%0d)",
                         frame, dut.ball_x, dut.ball_y);
                $fflush;
                errors <= errors + 1;
            end
            // Paddles must always be inside the playfield.
            if (dut.pad_p_y > 480 - 64 || dut.pad_a_y > 480 - 64) begin
                $display("ERROR @frame %0d: paddle out of bounds P=%0d A=%0d",
                         frame, dut.pad_p_y, dut.pad_a_y);
                $fflush;
                errors <= errors + 1;
            end

            if (frame % 30 == 0) begin
                $display("... frame %0d | ball=(%0d,%0d) score %0d:%0d",
                         frame, dut.ball_x, dut.ball_y, dut.score_p, dut.score_a);
                $fflush;
            end
            if (frame == 30)  dump_fb(30);    // serve pause done, ball moving
            if (frame == 130) dump_fb(130);   // mid-game
        end
    end

    initial begin
        $display("t=0: reset asserted");
        $fflush;
        #2000;
        reset = 0;
        $display("t=%0t: reset released, serve pause = 45 frames", $time);
        $fflush;

        // Let the AI rally by itself for a bit.
        wait (frame >= 40);

        // Press UP for 0.5 s: paddle must move up from where it was.
        pad_at_press = dut.pad_p_y;
        $display("t=%0t: pressing UP (paddle at %0d)", $time, pad_at_press);
        $fflush;
        btn_up_n = 0;
        wait (frame >= 70);
        btn_up_n = 1;
        $display("t=%0t: released UP (paddle at %0d)", $time, dut.pad_p_y);
        $fflush;
        if (dut.pad_p_y >= pad_at_press) begin
            $display("ERROR: paddle did not move up!");
            errors = errors + 1;
        end

        // Press DOWN for ~0.65 s: paddle must move down from where it was.
        pad_at_press = dut.pad_p_y;
        btn_dn_n = 0;
        wait (frame >= 110);
        btn_dn_n = 1;
        $display("t=%0t: released DOWN (paddle at %0d)", $time, dut.pad_p_y);
        $fflush;
        if (dut.pad_p_y <= pad_at_press) begin
            $display("ERROR: paddle did not move down!");
            errors = errors + 1;
        end

        // Deterministic scoring test: teleport the ball to the left edge moving
        // left, with the player paddle parked at the bottom (out of the way).
        // The AI must score within a few frames.
        wait (frame >= 115);
        force dut.ball_x = 10'd30;
        force dut.ball_y = 10'd100;
        force dut.dir_x  = 1'b0;
        force dut.vy     = 4'sd0;
        wait (frame >= 117);
        release dut.ball_x;
        release dut.ball_y;
        release dut.dir_x;
        release dut.vy;
        $display("t=%0t: forced ball toward open goal, waiting for AI score...", $time);
        $fflush;
        wait (frame >= 140);
        if (dut.score_a !== 4'd1) begin
            $display("ERROR: AI did not score (score %0d:%0d)",
                     dut.score_p, dut.score_a);
            errors = errors + 1;
        end else begin
            $display("t=%0t: AI scored, score is 0:1 as expected", $time);
        end
        $fflush;

        wait (frame >= 160);
        dump_fb(160);
        $display("t=%0t: done (game_over=%b)", $time, game_over);
        $fflush;

        if (errors == 0)
            $display("PASS: no errors in 160 frames");
        else
            $display("FAIL: %0d errors", errors);
        $fflush;
        $finish;
    end

    // Safety timeout: 160 frames ~ 2.7 s of video.
    initial begin
        #4_000_000_000;
        $display("TIMEOUT");
        $finish;
    end
endmodule
