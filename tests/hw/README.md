# Hardware test (ESP32 + FPGA)

Checks `papilio_wishbone_hdmi` on a Papilio RetroCade with an HDMI monitor or capture card.

## FPGA design

`fpga/` is a complete reference design (the PlatformIO project is `tests/hw/fpga`; its sources, constraints and Gowin project file are in `tests/hw/fpga/fpga/`; the HDMI library under test is this checkout):

| Address | Peripheral |
|---------|------------|
| 0x0000 (slot 0) | `wb_register_block` (bridge sanity check) |
| 0x2000 (extended tier) | `papilio_hdmi_wb`, 32 KB window 0x2000-0x9FFF |

Build with `pio run -e fpga_oss` (open-source flow) or `pio run -e fpga_gowin` inside `fpga/`, then load the bitstream
into SRAM. `fpga/fpga/constraints/hdmi.cst` is a copy of `gateware/constraints/papilio_retrocade.cst` (platform-gowin does
not add library constraint files); keep them in sync.

## ESP32 side

SPI pins: GPIO 1 (CLK), 2 (MOSI), 3 (CS), 4 (MISO). Do not use GPIO 10-13.

`pio run -e esp32` builds the test; `-e esp32_cli` builds the interactive version (`-DENABLE_PAPILIO_OS`): after the register checks it runs the Papilio OS command line (`hdmi tutorial`, `hdmi status`, ...) instead of the automatic screen cycle.
Open the serial monitor at 115200 baud.

1. Part 1 prints `[PASS]`/`[FAIL]` lines for the mode register, the pattern register, the text cursor registers and
   mode switching out of framebuffer and text mode, then `RESULT: PASS` or `RESULT: FAIL`.
2. Part 2 prints `SHOW:<mode>` and holds that mode on screen for 7 seconds: bars, grid, grayscale, text, full-screen text (all 80 x 26 cells, every printable character), framebuffer, full-screen framebuffer (all 160 x 120 pixels with a frame and corner squares), and the window check (writes at 0xA100 and 0xE100, outside the 32 KB window, must not show up as a pixel at the top-left corner).
   `capture_modes.py` waits for each `SHOW:` line and saves a screenshot from OBS (`obsshot.mjs`).

```
python capture_modes.py COM10 <out folder> <obsshot.mjs> <obs .env file>
```

## Audio test

1. FPGA: `examples/HdmiAudioTone/fpga` (HDMI with audio, 1 kHz tone), loaded into SRAM.
2. ESP32: `pio run -e esp32_audio`. It checks the built-in flag, the sample rate (48000 per second), the tone's peak and mute, prints
   `RESULT:`, then switches between tone and silence every 8 seconds (`AUDIO:tone`, `AUDIO:mute`).
   `-e esp32_audio_cli` runs the command line instead (`hdmi audio`, `hdmi mute on`).
3. Record the HDMI sound with a capture device and run `python check_audio.py <recording.wav>`: it reports frequency and
   level per second and fails when the tone is not 1 kHz.
