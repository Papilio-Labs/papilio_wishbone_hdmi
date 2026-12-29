# Hardware test (ESP32 + FPGA)

Checks `papilio_wishbone_hdmi` on a Papilio RetroCade with an HDMI monitor or capture card.

## FPGA design

`fpga/` is a complete reference design:

| Address | Peripheral |
|---------|------------|
| 0x0000 (slot 0) | `wb_register_block` (bridge sanity check) |
| 0x2000 (extended tier) | `papilio_hdmi_wb`, 32 KB window 0x2000-0x9FFF |

Build with `pio run -e fpga_oss` (open-source flow) or `pio run -e fpga_gowin` inside `fpga/`, then load the bitstream
into SRAM. `fpga/constraints/hdmi.cst` is a copy of `gateware/constraints/papilio_retrocade.cst` (platform-gowin does
not add library constraint files); keep them in sync.

## ESP32 side

SPI pins: GPIO 1 (CLK), 2 (MOSI), 3 (CS), 4 (MISO). Do not use GPIO 10-13.

`pio run -e esp32` builds the test; `-e esp32_cli` adds the Papilio OS `hdmi` commands (`-DENABLE_PAPILIO_OS`).
Open the serial monitor at 115200 baud.

1. Part 1 prints `[PASS]`/`[FAIL]` lines for the mode register, the pattern register, the text cursor registers and
   mode switching out of framebuffer and text mode, then `RESULT: PASS` or `RESULT: FAIL`.
2. Part 2 prints `SHOW:<mode>` and holds that mode on screen for 7 seconds: bars, grid, grayscale, text, full-screen text (all 80 x 26 cells, every printable character), framebuffer, full-screen framebuffer (all 160 x 120 pixels with a frame and corner squares).
   `capture_modes.py` waits for each `SHOW:` line and saves a screenshot from OBS (`obsshot.mjs`).

```
python capture_modes.py COM10 <out folder> <obsshot.mjs> <obs .env file>
```
