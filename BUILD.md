# Pong on the Tang Nano 9K — step-by-step build guide

You build this in two phases, exactly like you said: **software first** (write and
simulate the Verilog on your laptop), **then hardware** (synthesize it and flash
it onto the FPGA board). Every step below is in order. Don't skip the simulation
step — it's how you find bugs in seconds instead of minutes per flash cycle.

**What you're building:** a single-player Pong game (you vs. an AI) rendered at
640x480 over HDMI. S1 moves your paddle up, S2 moves it down. First to 9 wins.

**Files in this project:**

| File | What it does |
|---|---|
| `src/pong.v` | The game: physics runs once per frame, rendering is combinational |
| `src/video_timing.v` | 640x480@60 Hz timing counters (hsync/vsync/data-enable) |
| `src/debounce.v` | Cleans up the mechanical bounce of the pushbuttons |
| `src/pll.v` | rPLL: turns the 27 MHz board clock into 126 MHz |
| `src/tmds_channel.v` | TMDS encoder (HDMI Spec 1.4a, by Sameer Puri, MIT) |
| `src/top.v` | Wires everything together: game → TMDS → serializers → HDMI pins |
| `constraints/tangnano9k.cst` | Which FPGA pin does what (verified against Sipeed + Apicula) |
| `sim/pong_tb.v` | Testbench: simulates 160 frames of gameplay, prints the screen as ASCII art, tests buttons/scoring/bounds |
| `sim/render_tb.v` | Testbench: instant render-path checks (ball, paddles, digits, blanking) |
| `Makefile` | One command per build stage |

---

## Phase 1 — Software: write and simulate

### Step 1. Read the game logic (`src/pong.v`)

Open `src/pong.v` and read it top to bottom. It's ~200 lines and plain
Verilog-2001 (the same subset you use in ELEC2607). The two ideas that matter:

1. **Physics tick vs. render.** Game state (ball, paddles, score) updates once
   per video frame on `frame_tick` (60 Hz). Rendering is a combinational
   `always @(*)` block that colors each pixel from that state. This split is
   the standard way to structure any FPGA game.
2. **Crossing test for paddle hits.** The ball moves 5 px/frame, so instead of
   asking "is the ball touching the paddle" we ask "did it *cross* the paddle
   face this frame" — this is what stops the ball tunneling through.

Also skim `src/video_timing.v` (two counters + comparators = all of VGA timing)
and `src/debounce.v` (2-flop synchronizer + "stable for 40 ms" timer).

### Step 2. Install Icarus Verilog and simulate

```bash
sudo apt install iverilog    # Debian/Ubuntu
```

Then, from this project directory:

```bash
make sim
```

What happens: Icarus compiles the RTL and runs two testbenches.

**`render_tb`** (finishes instantly) drives pixel coordinates straight into the
game's renderer and checks every visual element lights up: ball (64 px), both
paddles (640 px each), dashed center line, both score digits, black background,
and that `de=0` blanks the screen. You want `PASS: all render checks`.

**`pong_tb`** (takes ~8 minutes — it's simulating 160 full video frames,
~67M clock cycles) plays the game: ASCII-art dumps of the playfield at frames
30, 130 and 160 — paddles as `#` columns, ball as a `#` blob. **Look at one.**
It also presses/releases the virtual S1/S2 buttons and checks the paddle moved
the right way, teleports the ball at an open goal and checks the AI scores
(0:1), and asserts every frame that the ball and paddles stay inside 640x480.

You want to see `PASS: no errors in 160 frames`. If anything fails, the bug is
in `pong.v` — fix it here, where iteration takes seconds (render_tb) to
minutes (pong_tb).

**Try breaking it on purpose** (this is the fastest way to learn): change
`BALL_SPEED` from 5 to 40 and re-run. You'll see the bound-check errors fire
because the crossing test can't keep up — that's tunneling, and it's why the
speeds are what they are.

### Step 3. (Optional but recommended) Watch the waveform

```bash
# add $dumpfile/$dumpvars to the testbench, or just trust the ASCII dump
```

The ASCII dump is usually enough for this project. If you want to dig into the
bounce math, install GTKWave and dump `dut.ball_x`, `dut.vy`, `dut.dir_x`.

---

## Phase 2 — Hardware: synthesize and flash

### Step 4. Get the board

- **Board:** Sipeed Tang Nano 9K (~$25 CAD on Amazon.ca/AliExpress). Chip is the
  Gowin GW1NR-9 (8,640 LUTs — this design uses a fraction of that).
- **Cables:** one USB-C cable (power + programming) and one HDMI cable + a
  monitor/TV with HDMI in.

No wiring, no breadboard — the game uses the two on-board buttons (S1/S2) and
the on-board HDMI port.

### Step 5. Install the FPGA toolchain (OSS CAD Suite)

Everything is free and open-source. One download covers all four tools:

1. Go to https://github.com/YosysHQ/oss-cad-suite-build/releases and download
   the Linux x64 tarball (`oss-cad-suite-linux-x64-*.tgz`).
2. Extract it somewhere permanent, e.g. `~/fpga/oss-cad-suite`.
3. Add `~/fpga/oss-cad-suite/bin` to your `PATH` (put it in `~/.bashrc`).

Verify:

```bash
yosys --version
nextpnr-himbaechel --version
gowin_pack --help | head -3
openFPGALoader --version
```

Linux USB permissions for flashing — add yourself to the right groups (one time):

```bash
sudo usermod -a -G dialout,plugdev $USER
# then log out and back in
```

### Step 6. Synthesize — Verilog becomes a netlist

```bash
make synth
```

Yosys reads the Verilog, checks the hierarchy (`-top top`), and runs
`synth_gowin` targeting the Gowin GW1N family. Output: `build/top.json`.
Read the last ~20 lines of output: cell counts and, importantly, **warnings**.
Warnings about undriven bits or width mismatches here are real bugs — fix them
in the RTL, not later.

### Step 7. Place & route — netlist becomes a physical layout

```bash
make pnr
```

`nextpnr-himbaechel` places the logic onto the actual GW1NR-9 die and routes
the wires, using `constraints/tangnano9k.cst` for the pinout. Output:
`build/top_pnr.json`. Check the timing report at the end — all clocks must meet
timing (positive slack). The two clocks are 126 MHz (serial) and 25.2 MHz
(pixel); both are slow for this chip, so this should pass comfortably.

### Step 8. Pack — layout becomes a bitstream

```bash
make pack
```

`gowin_pack` turns the placed design into `build/top.fs`, the bitstream the
FPGA actually loads.

### Step 9. Flash it and play

Plug the board in over USB-C, connect HDMI to your monitor, then:

```bash
make program
```

This loads the bitstream into the FPGA's **SRAM** — it runs immediately but is
erased on power-off. Perfect while iterating. Once you're happy:

```bash
make program-flash
```

This writes it to the on-board SPI flash with `--verify`, so the game boots
every time you power the board.

**Controls:** S1 (the button nearer the USB-C port) = paddle up, S2 = paddle
down. The LED blinks at ~1 Hz while the game runs — if the LED is blinking but
there's no picture, the game logic is fine and the problem is the HDMI path
(see troubleshooting).

**What you should see:** black screen, dashed gray center line, white paddles
left (you) and right (AI), white ball, scores `0 : 0` at the top center. Ball
serves after ~0.75 s. First to 9 wins; the winner's score blinks; press either
button for a new game.

### Step 10. Iterate

The loop from here is: edit `src/pong.v` → `make sim` (5 s) → `make program`
(~1 min). Ideas in increasing difficulty:

1. **Ball speeds up every rally** — add `+1` to effective speed every 5 paddle
   hits, capped. One register, a few lines.
2. **Two-player mode** — hold S1+S2 at boot to switch modes; player 2 uses two
   more buttons wired to the GPIO header (pins 29/30 area, LVCMOS33 bank —
   add two lines to the `.cst`). This is the version that impresses at demo day.
3. **Win at 11, deuce rules** — state machine practice.
4. **Sound** — the HDMI encoder here is video-only (DVI mode); real HDMI audio
   needs data islands. Alternatively, bit-bang a PWM beep to a GPIO pin driving
   a piezo buzzer on paddle hits. Much easier, still cool.

---

## Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| `make program` can't find the board | USB cable is charge-only (swap it); or group permissions — redo step 5's `usermod` and re-login |
| LED blinks, no HDMI picture | Monitor input selection; try another HDMI cable. Then flash the **known-good** Apicula DVI example to isolate: if the color-wipe pattern shows, your HDMI path is fine and the bug is in the game RTL |
| Picture but wrong colors / flicker | TMDS bit order or pair swap — check the `.cst` pair ordering (p on the odd pin: 71/73/75/69) |
| Paddle doesn't move / moves on its own | Buttons are active-low with pull-ups; if you edited `debounce.v`, check polarity. `make sim` first — the testbench covers this |
| Timing failure in `make pnr` | Shouldn't happen at these clock speeds; if it does, you changed a clock — check `pll.v`/CLKDIV |
| `gowin_pack` crashes or hangs | Update to the latest OSS CAD Suite; the OSER10+ELVDS path was fixed in Himbaechel-era builds |

## How this maps to what you're learning

- **ELEC2607 (this term):** combinational/sequential Verilog, state machines —
  `pong.v` is a bigger version of your lab exercises.
- **SYSC3600:** the whole thing is a discrete-time simulation with a fixed
  timestep (the frame tick) — same idea as your simulation labs, just in
  hardware.
- **Resume:** this is synthesizable RTL with clock-domain handling (PLL,
  2-flop synchronizers), a real high-speed serial interface (TMDS at
  252 Mbps/pair), and a testbench — that reads very differently from
  "Arduino project #47".

### Resume bullets (pick 2 when it's built and working)

- Designed and implemented a single-player Pong game in synthesizable Verilog
  on a Gowin GW1NR-9 FPGA, with per-frame physics, paddle-angle bounce model,
  and on-screen scoring rendered at 640x480.
- Built a custom HDMI video pipeline: rPLL clock generation (27 → 126 MHz),
  TMDS 8b/10b encoding, and 10:1 serialization via OSER10 primitives driving
  LVDS differential pairs at 252 Mbps/lane.
- Verified game logic with an Icarus Verilog testbench (600-frame regression:
  bound checks, paddle control, scoring); full open-source flow
  (Yosys → nextpnr → gowin_pack → openFPGALoader).
