// Top level: Pong -> HDMI on the Tang Nano 9K.
//
//   27 MHz --rPLL--> 126 MHz --CLKDIV/5--> 25.2 MHz pixel clock
//   pixel clock drives: video timing -> pong game -> RGB pixels
//                     -> TMDS encode (3 channels) -> OSER10 serializers
//                     -> ELVDS_OBUF differential pairs -> HDMI connector
//
// The TMDS/OSER10/ELVDS pipeline follows Project Apicula's DVI example
// (examples/DVI/dvi-example.v), which is proven on this board.
`default_nettype none
module top (
    input  wire       clk,        // 27 MHz board clock, pin 52
    input  wire       btn_up_n,   // S1, pin 3, active low
    input  wire       btn_dn_n,   // S2, pin 4, active low
    output wire       tmds_clk_p,
    output wire       tmds_clk_n,
    output wire [2:0] tmds_d_p,
    output wire [2:0] tmds_d_n,
    output wire       led         // heartbeat: blinks while the game runs
);

    // ---------- clocks ----------
    wire clk_x5, clk_pix, pll_lock;
    pll pll_inst (.clkin(clk), .clkout(clk_x5), .lock(pll_lock));

    CLKDIV #(.DIV_MODE("5")) div5 (
        .CLKOUT (clk_pix),
        .HCLKIN (clk_x5),
        .RESETN (pll_lock)
    );

    // Hold everything in reset until the PLL is locked, plus 255 pixel clocks.
    reg [7:0] rst_cnt = 8'd0;
    reg reset = 1'b1;
    always @(posedge clk_pix) begin
        if (!pll_lock) begin
            rst_cnt <= 8'd0;
            reset   <= 1'b1;
        end else if (rst_cnt != 8'hFF) begin
            rst_cnt <= rst_cnt + 8'd1;
        end else begin
            reset <= 1'b0;
        end
    end

    // ---------- buttons: synchronize + debounce into the pixel domain ----------
    wire btn_up, btn_dn;
    debounce db_up (.clk(clk_pix), .reset(reset), .noisy(btn_up_n), .clean(btn_up));
    debounce db_dn (.clk(clk_pix), .reset(reset), .noisy(btn_dn_n), .clean(btn_dn));

    // ---------- video timing ----------
    wire [9:0] cx, cy;
    wire hsync, vsync, de, frame_tick;
    video_timing vt (
        .clk_pix(clk_pix), .reset(reset),
        .cx(cx), .cy(cy),
        .hsync(hsync), .vsync(vsync), .de(de),
        .frame_tick(frame_tick)
    );

    // ---------- the game ----------
    wire [23:0] rgb;
    wire game_over, heartbeat;
    pong game (
        .clk_pix(clk_pix), .reset(reset),
        .btn_up(btn_up), .btn_dn(btn_dn),
        .cx(cx), .cy(cy), .de(de), .frame_tick(frame_tick),
        .rgb(rgb), .game_over(game_over), .led_heartbeat(heartbeat)
    );
    assign led = heartbeat;

    // ---------- TMDS pipeline ----------
    // Register the pixel stream by one clock so mode/video/control stay aligned.
    reg video_data_period = 1'b0;
    always @(posedge clk_pix) begin
        if (reset)
            video_data_period <= 1'b0;
        else
            video_data_period <= de;
    end

    reg [2:0]  mode = 3'd1;        // 1 = video data, 0 = control (sync)
    reg [23:0] video_data = 24'd0;
    reg [5:0]  control_data = 6'd0;
    always @(posedge clk_pix) begin
        if (reset) begin
            mode         <= 3'd0;
            video_data   <= 24'd0;
            control_data <= 6'd0;
        end else begin
            mode         <= video_data_period ? 3'd1 : 3'd0;
            video_data   <= rgb;
            control_data <= {4'b0000, vsync, hsync};  // ch0 carries hsync/vsync
        end
    end

    // One TMDS encoder per color channel.
    wire [9:0] tmds [2:0];
    genvar i;
    generate
        for (i = 0; i < 3; i = i + 1) begin : tmds_gen
            tmds_channel #(.CN(i)) enc (
                .clk_pixel       (clk_pix),
                .video_data      (video_data[i*8+7 : i*8]),
                .data_island_data(4'd0),
                .control_data    (control_data[i*2+1 : i*2]),
                .mode            (mode),
                .tmds            (tmds[i])
            );
        end
    endgenerate

    // 10:1 serializers: 10 bits per pixel clock -> 252 Mbps per pair.
    wire [2:0] tmds_ser;
    OSER10 ser0 (.Q(tmds_ser[0]),
        .D0(tmds[0][0]), .D1(tmds[0][1]), .D2(tmds[0][2]), .D3(tmds[0][3]),
        .D4(tmds[0][4]), .D5(tmds[0][5]), .D6(tmds[0][6]), .D7(tmds[0][7]),
        .D8(tmds[0][8]), .D9(tmds[0][9]),
        .PCLK(clk_pix), .FCLK(clk_x5), .RESET(reset));
    OSER10 ser1 (.Q(tmds_ser[1]),
        .D0(tmds[1][0]), .D1(tmds[1][1]), .D2(tmds[1][2]), .D3(tmds[1][3]),
        .D4(tmds[1][4]), .D5(tmds[1][5]), .D6(tmds[1][6]), .D7(tmds[1][7]),
        .D8(tmds[1][8]), .D9(tmds[1][9]),
        .PCLK(clk_pix), .FCLK(clk_x5), .RESET(reset));
    OSER10 ser2 (.Q(tmds_ser[2]),
        .D0(tmds[2][0]), .D1(tmds[2][1]), .D2(tmds[2][2]), .D3(tmds[2][3]),
        .D4(tmds[2][4]), .D5(tmds[2][5]), .D6(tmds[2][6]), .D7(tmds[2][7]),
        .D8(tmds[2][8]), .D9(tmds[2][9]),
        .PCLK(clk_pix), .FCLK(clk_x5), .RESET(reset));

    // Differential output buffers: 3 data pairs + the pixel clock pair.
    ELVDS_OBUF bufds [3:0] (
        .I ({clk_pix,  tmds_ser}),
        .O ({tmds_clk_p, tmds_d_p}),
        .OB({tmds_clk_n, tmds_d_n})
    );
endmodule
