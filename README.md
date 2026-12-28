# FPGA Pong

Pong game in Verilog on a Tang Nano 9K FPGA board.

## What it does
- Single player Pong against AI
- 640x480 HDMI output, no graphics chip, I made the video timing and pixel data in hardware
- Buttons S1/S2 on the board move the paddle
- Score digits on screen

## Files
- src/top.v - top level, connects everything
- src/pong.v - game logic, ball, paddles, score, drawing
- src/video_timing.v - 640x480 timing, sync, blanking
- src/tmds_channel.v - TMDS encoding for HDMI
- src/pll.v - clock for HDMI
- src/debounce.v - button debounce
- sim/render_tb.v - checks drawing: ball, paddles, center line, digits, blanking
- sim/pong_tb.v - 160 frame gameplay test, buttons, scoring, bounds
- constraints/tangnano9k.cst - board pins
- Makefile - sim, synth, program commands
- BUILD.md - full build steps

## Test it
Needs Icarus Verilog and Make.
```
make sim
```
Render checks pass: ball 64 pixels, paddles 640 each, center line 128, background 0, blanking OK.

## Put it on the board
Needs OSS CAD Suite, USB-C cable, HDMI cable to a monitor or TV.
```
make program
```
Laptop HDMI is output only so it cannot show the game. Use a monitor, TV, or USB capture card.

## Tools
Verilog, Icarus Verilog, yosys, nextpnr, openFPGALoader, Tang Nano 9K (Gowin GW1NR-9)
