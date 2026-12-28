// 640x480 @ 60 Hz video timing, driven by the ~25.2 MHz pixel clock.
//
// Standard timing:                   pixels
//   horizontal: 640 active + 16 front porch + 96 sync + 48 back porch = 800
//   vertical:   480 active + 10 front porch +  2 sync + 33 back porch = 525
//   800 x 525 x 60 Hz = 25.2 MHz pixel clock
module video_timing (
    input  wire       clk_pix,
    input  wire       reset,
    output reg  [9:0] cx,          // current pixel column 0..799
    output reg  [9:0] cy,          // current pixel row    0..524
    output wire       hsync,       // active low
    output wire       vsync,       // active low
    output wire       de,          // high during the visible 640x480 area
    output wire       frame_tick   // 1-cycle pulse on the last pixel of a frame
);
    localparam H_ACTIVE = 640, H_FP = 16, H_SYNC = 96, H_BP = 48;
    localparam H_TOTAL  = H_ACTIVE + H_FP + H_SYNC + H_BP;   // 800
    localparam V_ACTIVE = 480, V_FP = 10, V_SYNC = 2, V_BP = 33;
    localparam V_TOTAL  = V_ACTIVE + V_FP + V_SYNC + V_BP;   // 525

    always @(posedge clk_pix) begin
        if (reset) begin
            cx <= 10'd0;
            cy <= 10'd0;
        end else if (cx == H_TOTAL-1) begin
            cx <= 10'd0;
            cy <= (cy == V_TOTAL-1) ? 10'd0 : cy + 10'd1;
        end else begin
            cx <= cx + 10'd1;
        end
    end

    // Sync pulses sit in the blanking intervals, active low.
    assign hsync = ~((cx >= H_ACTIVE+H_FP) && (cx < H_ACTIVE+H_FP+H_SYNC));
    assign vsync = ~((cy >= V_ACTIVE+V_FP) && (cy < V_ACTIVE+V_FP+V_SYNC));
    assign de    = (cx < H_ACTIVE) && (cy < V_ACTIVE);

    assign frame_tick = (cx == H_TOTAL-1) && (cy == V_TOTAL-1);
endmodule
