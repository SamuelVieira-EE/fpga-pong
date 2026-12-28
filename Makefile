# Pong on the Sipeed Tang Nano 9K.
# Fully open-source flow: yosys -> nextpnr-himbaechel -> gowin_pack -> openFPGALoader.
# All four tools ship in the OSS CAD Suite (see BUILD.md step 2).

TOP    := top
DEVICE := GW1NR-LV9QN88PC6/I5
FAMILY := GW1N-9C
BOARD  := tangnano9k

SRCS    := src/top.v src/pll.v src/video_timing.v src/debounce.v src/pong.v
SRCS_SV := src/tmds_channel.v
CST     := constraints/tangnano9k.cst
BUILD   := build

JSON := $(BUILD)/$(TOP).json
PNR  := $(BUILD)/$(TOP)_pnr.json
FS   := $(BUILD)/$(TOP).fs

.PHONY: all synth pnr pack program program-flash sim clean

all: pack

$(BUILD):
	mkdir -p $(BUILD)

# 1. Synthesis: Verilog -> generic netlist
synth: $(JSON)
$(JSON): $(SRCS) $(SRCS_SV) | $(BUILD)
	yosys -p "read_verilog -sv $(SRCS_SV); read_verilog $(SRCS); hierarchy -check -top $(TOP); synth_gowin -json $(JSON)"

# 2. Place & route: netlist -> placed/routed GW1NR-9 design
pnr: $(PNR)
$(PNR): $(JSON) $(CST)
	nextpnr-himbaechel --json $(JSON) --write $(PNR) --device $(DEVICE) --vopt family=$(FAMILY) --vopt cst=$(CST)

# 3. Bitstream pack
pack: $(FS)
$(FS): $(PNR)
	gowin_pack -d $(FAMILY) -o $(FS) $(PNR)

# 4a. Program into SRAM (lost on power cycle) -- use while iterating
program: $(FS)
	openFPGALoader -b $(BOARD) $(FS)

# 4b. Program into onboard SPI flash (persists across power cycles)
program-flash: $(FS)
	openFPGALoader -b $(BOARD) -f --verify $(FS)

# Logic simulation of the game (needs Icarus Verilog).
# Two testbenches: pong_tb = 160-frame gameplay regression (buttons, scoring,
# bound checks, ASCII framebuffer dumps); render_tb = combinational render
# checks (ball, paddles, center line, score digits, blanking).
sim: | $(BUILD)
	iverilog -g2012 -o $(BUILD)/render_tb -s render_tb sim/render_tb.v src/pong.v
	vvp $(BUILD)/render_tb
	iverilog -g2012 -o $(BUILD)/pong_tb -s pong_tb sim/pong_tb.v src/pong.v src/video_timing.v
	vvp $(BUILD)/pong_tb | tee $(BUILD)/sim.log | grep -vE "^(\.|#)" 

clean:
	rm -rf $(BUILD)
