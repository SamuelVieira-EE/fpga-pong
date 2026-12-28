// Button debouncer. Pushbuttons bounce for a few ms when pressed/released;
// this only flips the output after the input has been stable for ~40 ms.
// Both input and output are active-low (matching the Tang Nano 9K buttons).
module debounce (
    input  wire clk,
    input  wire reset,
    input  wire noisy,   // raw button, active low
    output reg  clean    // debounced button, active low
);
    localparam THRESH = 20'd1_000_000;  // ~40 ms at 25.2 MHz

    reg [1:0]  sync;    // 2-flop synchronizer (button is asynchronous)
    reg [19:0] cnt;
    reg        stable;   // 1 = released, 0 = pressed

    always @(posedge clk) begin
        if (reset) begin
            sync   <= 2'b11;
            cnt    <= 20'd0;
            stable <= 1'b1;
            clean  <= 1'b1;
        end else begin
            sync <= {sync[0], noisy};
            if (sync[1] == stable) begin
                cnt <= 20'd0;             // still the same -> restart timer
            end else begin
                cnt <= cnt + 20'd1;      // changed -> time how long it holds
                if (cnt == THRESH)
                    stable <= sync[1];   // held long enough -> accept it
            end
            clean <= stable;
        end
    end
endmodule
