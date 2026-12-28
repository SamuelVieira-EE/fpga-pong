// Single-player Pong vs an AI opponent, 640x480 playfield.
//
// How it works:
//   * Game state (paddles, ball, score) advances once per frame on frame_tick
//     (60 Hz) — this is the "physics tick".
//   * Rendering is combinational: for every visible pixel (cx, cy) we decide
//     its color from the current game state.
//   * S1 (btn_up) moves your paddle up, S2 (btn_dn) moves it down.
//   * First to 9 wins. Press either button to start a new game.
module pong (
    input  wire        clk_pix,
    input  wire        reset,
    input  wire        btn_up,       // active-low, already debounced
    input  wire        btn_dn,       // active-low, already debounced
    input  wire [9:0]  cx,
    input  wire [9:0]  cy,
    input  wire        de,
    input  wire        frame_tick,
    output reg  [23:0] rgb,
    output reg         game_over,
    output wire        led_heartbeat // ~1 Hz blink: "the game is alive"
);

    // ---------- geometry & tuning ----------
    localparam H_RES = 640, V_RES = 480;
    localparam PADDLE_W = 10, PADDLE_H = 64;
    localparam PAD_P_X = 24;                    // your paddle (left)
    localparam PAD_A_X = H_RES - 24 - PADDLE_W; // AI paddle (right)
    localparam BALL_S = 8;
    localparam BALL_SPEED = 5;   // ball px per frame
    localparam PAD_SPEED  = 6;   // your paddle px per frame
    localparam AI_SPEED   = 4;   // AI paddle px per frame (slower -> beatable)
    localparam WIN_SCORE  = 9;
    localparam SERVE_WAIT = 45;  // frames of pause after a point (~0.75 s)

    // ---------- state ----------
    reg [9:0] pad_p_y, pad_a_y;  // paddle top edges
    reg [9:0] ball_x, ball_y;    // ball top-left corner
    reg       dir_x;             // 1 = ball moving right
    reg signed [3:0] vy;         // ball vertical speed, px/frame
    reg [3:0] score_p, score_a;
    reg [5:0] pause;
    reg [23:0] frame_cnt;

    // ---------- helpers ----------
    // Signed candidate positions for this frame.
    wire signed [10:0] next_x = dir_x ? ($signed({1'b0, ball_x}) + 11'd5)
                                      : ($signed({1'b0, ball_x}) - 11'd5);
    wire signed [10:0] next_y = $signed({1'b0, ball_y}) + {{7{vy[3]}}, vy};

    // Paddle "english": bounce angle depends on where the ball hits the paddle.
    // rel in [-36, +36] -> vy in [-4, +4] via arithmetic shift right by 3.
    function signed [3:0] hit_vy;
        input [9:0] by;  // ball top
        input [9:0] py;  // paddle top
        reg signed [10:0] rel;
        begin
            rel = ($signed({1'b0, by}) + 11'd4) - ($signed({1'b0, py}) + 11'd32);
            hit_vy = rel[10:3];
        end
    endfunction

    // ---------- physics: one step per frame ----------
    always @(posedge clk_pix) begin
        if (reset) begin
            pad_p_y   <= (V_RES - PADDLE_H) / 2;
            pad_a_y   <= (V_RES - PADDLE_H) / 2;
            ball_x    <= (H_RES - BALL_S) / 2;
            ball_y    <= (V_RES - BALL_S) / 2;
            dir_x     <= 1'b1;
            vy        <= 4'sd0;
            score_p   <= 4'd0;
            score_a   <= 4'd0;
            pause     <= SERVE_WAIT;
            game_over <= 1'b0;
            frame_cnt <= 24'd0;
        end else if (frame_tick) begin
            frame_cnt <= frame_cnt + 24'd1;

            if (game_over) begin
                if (!btn_up || !btn_dn) begin   // any press -> new game
                    score_p   <= 4'd0;
                    score_a   <= 4'd0;
                    game_over <= 1'b0;
                    pad_p_y   <= (V_RES - PADDLE_H) / 2;
                    pad_a_y   <= (V_RES - PADDLE_H) / 2;
                    ball_x    <= (H_RES - BALL_S) / 2;
                    ball_y    <= (V_RES - BALL_S) / 2;
                    dir_x     <= 1'b1;
                    vy        <= 4'sd0;
                    pause     <= SERVE_WAIT;
                end
            end else begin
                // --- your paddle ---
                if (!btn_up)
                    pad_p_y <= (pad_p_y > PAD_SPEED) ? pad_p_y - PAD_SPEED : 10'd0;
                if (!btn_dn)
                    pad_p_y <= (pad_p_y < V_RES-PADDLE_H-PAD_SPEED)
                             ? pad_p_y + PAD_SPEED : (V_RES-PADDLE_H);

                // --- AI paddle: chase the ball when it's coming, else recenter ---
                if (dir_x) begin
                    if (ball_y + BALL_S/2 < pad_a_y + PADDLE_H/2 - 4)
                        pad_a_y <= (pad_a_y > AI_SPEED) ? pad_a_y - AI_SPEED : 10'd0;
                    else if (ball_y + BALL_S/2 > pad_a_y + PADDLE_H/2 + 4)
                        pad_a_y <= (pad_a_y < V_RES-PADDLE_H-AI_SPEED)
                                 ? pad_a_y + AI_SPEED : (V_RES-PADDLE_H);
                end else begin
                    if (pad_a_y + PADDLE_H/2 < V_RES/2 - 2)
                        pad_a_y <= pad_a_y + 10'd2;
                    else if (pad_a_y + PADDLE_H/2 > V_RES/2 + 2)
                        pad_a_y <= pad_a_y - 10'd2;
                end

                // --- ball ---
                if (pause != 0) begin
                    pause <= pause - 6'd1;
                end else if (!dir_x && next_x < 0) begin
                    // past your paddle -> AI scores
                    score_a <= score_a + 4'd1;
                    if (score_a + 4'd1 >= WIN_SCORE)
                        game_over <= 1'b1;
                    else begin
                        ball_x <= (H_RES - BALL_S) / 2;
                        ball_y <= (V_RES - BALL_S) / 2;
                        dir_x  <= 1'b0;   // serve toward you
                        vy     <= 4'sd0;
                        pause  <= SERVE_WAIT;
                    end
                end else if (dir_x && next_x > H_RES) begin
                    // past the AI paddle -> you score
                    score_p <= score_p + 4'd1;
                    if (score_p + 4'd1 >= WIN_SCORE)
                        game_over <= 1'b1;
                    else begin
                        ball_x <= (H_RES - BALL_S) / 2;
                        ball_y <= (V_RES - BALL_S) / 2;
                        dir_x  <= 1'b1;   // serve toward the AI
                        vy     <= 4'sd0;
                        pause  <= SERVE_WAIT;
                    end
                end else begin
                    // vertical walls
                    if (next_y < 0) begin
                        ball_y <= 10'd0;
                        vy <= -vy;
                    end else if (next_y > V_RES - BALL_S) begin
                        ball_y <= V_RES - BALL_S;
                        vy <= -vy;
                    end else begin
                        ball_y <= next_y[9:0];
                    end

                    // paddle hits: the ball must CROSS the paddle face this frame
                    // (crossing test, so it can't tunnel through at 5 px/frame)
                    if (!dir_x && next_x <= PAD_P_X+PADDLE_W && ball_x > PAD_P_X+PADDLE_W &&
                        next_y + BALL_S >= $signed({1'b0, pad_p_y}) &&
                        next_y <= $signed({1'b0, pad_p_y}) + PADDLE_H) begin
                        dir_x  <= 1'b1;
                        ball_x <= PAD_P_X + PADDLE_W;
                        vy     <= hit_vy(ball_y, pad_p_y);
                    end else if (dir_x && next_x + BALL_S >= PAD_A_X && ball_x + BALL_S < PAD_A_X &&
                        next_y + BALL_S >= $signed({1'b0, pad_a_y}) &&
                        next_y <= $signed({1'b0, pad_a_y}) + PADDLE_H) begin
                        dir_x  <= 1'b0;
                        ball_x <= PAD_A_X - BALL_S;
                        vy     <= hit_vy(ball_y, pad_a_y);
                    end else begin
                        ball_x <= next_x[9:0];
                    end
                end
            end
        end
    end

    // ---------- rendering ----------
    // 3x5 pixel font for the score digits. glyph[14:12] is the top row.
    function [2:0] font_row;
        input [3:0] d;
        input [2:0] r;
        reg [14:0] glyph;
        begin
            case (d)
                4'd0: glyph = 15'b111_101_101_101_111;
                4'd1: glyph = 15'b010_010_010_010_010;
                4'd2: glyph = 15'b111_001_111_100_111;
                4'd3: glyph = 15'b111_001_111_001_111;
                4'd4: glyph = 15'b101_101_111_001_001;
                4'd5: glyph = 15'b111_100_111_001_111;
                4'd6: glyph = 15'b111_100_111_101_111;
                4'd7: glyph = 15'b111_001_001_001_001;
                4'd8: glyph = 15'b111_101_111_101_111;
                4'd9: glyph = 15'b111_101_111_001_111;
                default: glyph = 15'b000_000_000_000_000;
            endcase
            font_row = glyph[14 - 3*r -: 3];
        end
    endfunction

    // Is pixel (x, cy) inside the score digit at horizontal offset x0? (4x scale)
    function score_on;
        input [3:0] digit;
        input [9:0] x;
        input [9:0] x0;
        reg [2:0] row;
        reg [1:0] col;
        reg [2:0] fbits;
        begin
            score_on = 1'b0;
            if ((cy >= 24) && (cy < 44) && (x >= x0) && (x < x0 + 12)) begin
                row = (cy - 10'd24) >> 2;   // 0..4
                col = (x - x0) >> 2;        // 0..2
                fbits = font_row(digit, row);
                score_on = fbits[2 - col];
            end
        end
    endfunction

    wire blink    = frame_cnt[5];   // ~0.5 s blink for the winner's score
    wire show_p   = !game_over || (score_p <= score_a) || blink;
    wire show_a   = !game_over || (score_a <= score_p) || blink;

    always @(*) begin
        rgb = 24'h000000;
        if (de) begin
            if (cx >= 318 && cx < 322 && cy[5])          // dashed center line
                rgb = 24'h1a1a1a;
            if (cx >= PAD_P_X && cx < PAD_P_X+PADDLE_W && // your paddle
                cy >= pad_p_y && cy < pad_p_y+PADDLE_H)
                rgb = 24'hffffff;
            if (cx >= PAD_A_X && cx < PAD_A_X+PADDLE_W && // AI paddle
                cy >= pad_a_y && cy < pad_a_y+PADDLE_H)
                rgb = 24'hffffff;
            if (cx >= ball_x && cx < ball_x+BALL_S &&    // ball
                cy >= ball_y && cy < ball_y+BALL_S)
                rgb = 24'hffffff;
            if (show_p && score_on(score_p, cx, 292))   // your score
                rgb = 24'hffffff;
            if (show_a && score_on(score_a, cx, 336))   // AI score
                rgb = 24'hffffff;
        end
    end

    assign led_heartbeat = frame_cnt[5];
endmodule
