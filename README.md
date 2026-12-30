# papilio_wishbone_hdmi

PlatformIO/Arduino library for HDMI 720p video output on Papilio FPGA boards via Wishbone-over-SPI. Supports test patterns, text mode, framebuffer, and an optional interactive CLI.

## Features

- **720p Output**: 1280×720 @ 60Hz using open-source TMDS (no Gowin DVI IP required)
- **Test Patterns**: Color bars, grid, grayscale
- **Text Mode**: 80×26 character display, 16 foreground/background colors, 8×8 VGA font, cursor control
- **Framebuffer**: 160×120 RGB332 scaled 6× to 720p
- **Audio over HDMI (optional)**: 16-bit stereo at 48 kHz in the same cable, `ENABLE_AUDIO = 1`; off by default
- **Standard API**: `PapilioHdmi` facade class — or use `HDMIController` directly (backward compatible)
- **CLI Plugin**: `hdmi` command group via `papilio_os` (`ENABLE_PAPILIO_OS`)
- **Graphics Adapters**: Adafruit GFX, TFT_eSPI, U8g2, LVGL, LiquidCrystal-compatible APIs

## Hardware Requirements

- Papilio Retrocade (or other Gowin GW2A-18C board)
- HDMI TMDS differential pairs connected per `gateware/constraints/papilio_retrocade.cst` (copy it into your project's `fpga/constraints/`)
- ESP32 connected to FPGA via SPI (CLK=GPIO 1, MOSI=GPIO 2, CS=GPIO 3, MISO=GPIO 4 by default; never use GPIO 10-13)

## Where it sits on the bus

The HDMI peripheral is an **extended tier** device at `0x2000` with a 32 KB window (`0x2000-0x9FFF`). SDRAM and DDR3 use the large tier (`0x01_0000` and up), so there is no overlap, and `0xA000-0xFFFF` stays free for another extended-tier peripheral. See `INTEGRATION.md`.

## Installation

```ini
; platformio.ini
lib_deps =
    https://github.com/Papilio-Labs/papilio_wishbone_hdmi.git
    https://github.com/Papilio-Labs/papilio_wishbone_bus.git
    https://github.com/Papilio-Labs/papilio_spi_slave.git
```

The Adafruit GFX / U8g2 / LVGL / TFT_eSPI adapters need their own libraries added to `lib_deps`; the core library does not pull them in.

## Quick Start — Programmatic API

### Using `PapilioHdmi` (recommended for new code)

```cpp
#include <SPI.h>
#include <WishboneSPI.h>
#include <PapilioHdmi.h>

SPIClass fpgaSPI;
PapilioHdmi hdmi(PAPILIO_HDMI_BASE_ADDR);   // extended tier, 0x2000

void setup() {
    Serial.begin(115200);
    fpgaSPI.begin(1, 4, 2, 3);              // CLK, MISO, MOSI, CS = GPIO 1-4
    wishboneInit(&fpgaSPI, 3);
    hdmi.begin();

    // Test pattern
    hdmi.setPattern(0);   // 0=color bars, 1=grid, 2=grayscale

    // Text mode
    hdmi.enableTextMode();
    hdmi.clearScreen();
    hdmi.setTextColor(HDMI_COLOR_WHITE, HDMI_COLOR_BLACK);
    hdmi.setCursor(0, 0);
    hdmi.println("Hello, Papilio!");
}
```

### Using `HDMIController` (backward compatible — all existing examples unchanged)

```cpp
#include <HDMIController.h>

HDMIController hdmi(nullptr, 3, 1, 2, 4);  // CS, CLK, MOSI, MISO (GPIO 3, 1, 2, 4)

void setup() {
    hdmi.begin();
    hdmi.setVideoPattern(1);   // grid
    hdmi.enableTextMode();
    hdmi.println("Hello, HDMI!");
}
```

## Quick Start — CLI Interface

Add `-DENABLE_PAPILIO_OS` to your **build flags** (a `#define` in the sketch is not enough: the plugin code is compiled in the library) and `papilio_os` `>=0.4.0` to `lib_deps`:

```cpp
#include <PapilioHdmi.h>
#include <PapilioHdmiOS.h>   // only included when ENABLE_PAPILIO_OS is defined

PapilioHdmi hdmi(PAPILIO_HDMI_BASE_ADDR);
#ifdef ENABLE_PAPILIO_OS
PapilioHdmiOS hdmi_os(&hdmi);   // a global is fine
#endif

void setup() {
    // SPI and wishboneInit() as above
    hdmi.begin();
    PapilioOS.begin();
}
void loop() { PapilioOS.handle(); }
```

Then from the serial terminal:
```
> hdmi tutorial          # Interactive walkthrough
> hdmi status            # Show current mode and cursor
> hdmi pattern 1         # Grid test pattern
> hdmi pattern 3         # Enable text mode
> hdmi color 15 1        # White text on blue background
> hdmi text Hello World  # Write text to screen
> hdmi cursor 0 2        # Move cursor to row 2 (0-25)
> hdmi clear             # Clear screen
> hdmi help              # All commands
```

## Audio over HDMI

Off by default: the block then sends the same DVI-style signal as before. Set `ENABLE_AUDIO` to 1 and connect a sound
source, and the monitor gets a real HDMI signal with 16-bit stereo audio at 48 kHz:

```verilog
`EXT_CONNECT(papilio_hdmi_wb #(.BASE_ADDR(16'h2000), .ENABLE_AUDIO(1)), ext_hdmi),
    .audio_clk(clk),          // clock of the three signals below
    .pcm_l(pcm_l),            // signed 16-bit
    .pcm_r(pcm_r),
    .pcm_valid(pcm_valid),    // one clock per stereo sample
    .O_tmds_clk_p(O_tmds_clk_p), .O_tmds_clk_n(O_tmds_clk_n),
    .O_tmds_data_p(O_tmds_data_p), .O_tmds_data_n(O_tmds_data_n)
);
```

**The sample rate has to be exactly 48 kHz on average, made from the 27 MHz board clock.** The monitor rebuilds the
audio clock from the pixel clock, so samples from another crystal slowly run out of step and click. `pcm_valid` may
jitter by a clock or two (27 MHz / 48 kHz is 562.5).

`papilio_hdmi_tone.v` is a 1 kHz test source (-12 dBFS). `examples/HdmiAudioTone/` has the FPGA design and a sketch.

```cpp
if (hdmi.hasAudio()) {                       // false on gateware without audio
    hdmi.setAudioMute(true);                 // silent samples, the monitor keeps the audio signal
    PapilioHdmiAudioStatus s = hdmi.getAudioStatus();
    Serial.println(s.samples);               // counts 48000 per second
}
```

Command line: `hdmi audio` and `hdmi mute [on|off]`.

The HDMI packet and TERC4 code comes from [hdl-util/hdmi](https://github.com/hdl-util/hdmi) by Sameer Puri (MIT OR
Apache-2.0, used under MIT); see `gateware/third_party/hdl-util-hdmi/`.

## API Reference

### PapilioHdmi

| Method | Description |
|--------|-------------|
| `begin()` | Initialize controller; returns `true` on success |
| `setPattern(n)` | Test pattern: 0=bars, 1=grid, 2=grayscale |
| `getPattern()` | Get current test pattern |
| `enableTextMode()` | Switch to text mode |
| `disableTextMode()` | Return to test pattern mode |
| `clearScreen()` | Clear screen, reset cursor to (0, 0) |
| `setCursor(x, y)` | Set cursor position (x: 0–79, y: 0–25) |
| `setTextColor(fg, bg)` | Set text colors (0–15) |
| `print(str)` | Print string at cursor |
| `println(str)` | Print string + newline |
| `writeChar(c)` | Write single character |
| `getCursorX()` / `getCursorY()` | Get cursor position |
| `getVideoMode()` | 0=test-pattern, 1=text, 2=framebuffer |
| `getVideoStatus()` | Gateware version byte |
| `hasAudio()` | `true` when the gateware was built with `ENABLE_AUDIO = 1` |
| `setAudioMute(on)` | Send silent samples; `false` when the gateware has no audio |
| `getAudioStatus()` | `builtIn`, `active`, `muted`, `samples`, `lastLeft`, `lastRight` |
| `waitForFPGA(ms)` | Wait for FPGA ready (default 5000ms) |
| `setLEDColor(grb)` | Set RGB LED (GRB format) |
| `setLEDColorRGB(r,g,b)` | Set RGB LED (RGB format) |
| `controller()` | Access underlying `HDMIController*` |

### Text Color Constants

```cpp
HDMI_COLOR_BLACK         // 0x00
HDMI_COLOR_BLUE          // 0x01
HDMI_COLOR_GREEN         // 0x02
HDMI_COLOR_CYAN          // 0x03
HDMI_COLOR_RED           // 0x04
HDMI_COLOR_MAGENTA       // 0x05
HDMI_COLOR_BROWN         // 0x06
HDMI_COLOR_LIGHT_GRAY    // 0x07
HDMI_COLOR_DARK_GRAY     // 0x08
HDMI_COLOR_LIGHT_BLUE    // 0x09
HDMI_COLOR_LIGHT_GREEN   // 0x0A
HDMI_COLOR_LIGHT_CYAN    // 0x0B
HDMI_COLOR_LIGHT_RED     // 0x0C
HDMI_COLOR_LIGHT_MAGENTA // 0x0D
HDMI_COLOR_YELLOW        // 0x0E
HDMI_COLOR_WHITE         // 0x0F
```

## Gateware Register Map

| Address | Register | Description |
|---------|----------|-------------|
| 0x0000 | VIDEO_MODE | 0=test-pattern, 1=text, 2=framebuffer |
| 0x0004-0x000D | AUDIO_* | Mute, status, sample counter, last sample; only with `ENABLE_AUDIO = 1` (see `gateware/README.md`) |
| 0x0010 | TP_PATTERN | 0=color bars, 1=grid, 2=grayscale |
| 0x0011 | TP_STATUS | Gateware version |
| 0x0020 | TEXT_CONTROL | Bit 0: clear, Bit 1: cursor enable |
| 0x0021 | TEXT_CURSOR_X | Cursor X (0–79) |
| 0x0022 | TEXT_CURSOR_Y | Cursor Y (0–25) |
| 0x0023 | TEXT_ATTR | [7:4]=bg color, [3:0]=fg color |
| 0x0024 | TEXT_CHAR | Write character at cursor (auto-advance) |
| 0x0100–0x4BFF | FRAMEBUFFER | 160×120 RGB332 pixels, one byte each |

## Gateware — Canonical Top-Level

Use `gateware/video_top_modular.v` — it supports all video modes with runtime switching.

```verilog
module video_top_modular (
    input         I_clk,       // 27MHz
    input         I_rst_n,
    input  [15:0] I_wb_adr,    // 16-bit Wishbone address
    input  [7:0]  I_wb_dat,
    input         I_wb_we, I_wb_stb, I_wb_cyc,
    output        O_wb_ack,
    output [7:0]  O_wb_dat,
    output        O_tmds_clk_p, O_tmds_clk_n,
    output [2:0]  O_tmds_data_p, O_tmds_data_n
);
```

See `gateware/README.md` for full file listing, register map, and constraint file documentation.

## Supported Boards

| Board | Constraint File |
|-------|----------------|
| Papilio Retrocade (GW2A-18C) | `gateware/constraints/papilio_retrocade.cst` |

## Examples

| Example | Description |
|---------|-------------|
| `examples/HdmiCLI/` | Standard CLI + API example: shared bus at 0x2000, `handle()`, tutorial |
| `examples/HdmiAudioTone/` | 1 kHz tone over HDMI, mute and status (with its FPGA design) |
| `examples/papilio_hdmi_example/` | Basic test patterns and RGB LED |
| `examples/papilio_hdmi_text_example/` | Text mode demonstration |
| `examples/gfx_demo/` | Adafruit GFX graphics |
| `examples/tft_espi_demo/` | TFT_eSPI display adapter |
| `examples/u8g2_demo/` | U8g2 graphics library |
| `examples/lvgl_demo/` | LVGL GUI framework |
| `examples/spaceinvaders_hqvga/` | Space Invaders on HQVGA |
| `examples/bricks_hqvga/` | Breakout game on HQVGA |

The other examples use `HDMIController` / `HQVGA` in the legacy dedicated-SPI mode (device at address 0, SPI on GPIO 1-4). They need a design with `video_top_modular` wired straight to the SPI bridge. The simple SPI bridge does single-byte transfers only, so row-at-a-time framebuffer calls (`clearFramebuffer`, `drawColorBars`, `fillRect`, the `HQVGA` drawing calls) need the shared-bus design or a bridge with burst support; see `INTEGRATION.md`.

## Testing

### Simulation Tests (requires OSS CAD Suite / iverilog)

```bash
cd tests/sim
python run_all_sims.py
```

Testbenches, one or more per video mode (they run 720p timing against the real mode modules):
- `tb_wb_video_testpattern.v`: mode 0, colour bars, grid and grayscale ramp on a frame
- `tb_wb_video_text.v`: mode 1, text and cursor
- `tb_wb_video_framebuffer.v`: mode 2, RGB332 pixels scaled 6x on a frame
- `tb_font_rom.v`: every printable ASCII character has a glyph
- `tb_hdmi_audio.v`, `tb_hdmi_audio_480p.v`: HDMI audio; `decode_hdmi.py` decodes the TMDS words and checks them against the HDMI rules
- `tb_hdmi_audio_reset.v`: no stale sample after a reset
- `tb_hdmi_audio_off.v`: with `ENABLE_AUDIO = 0` the TMDS output is the one from before audio was added

`run_all_sims.py` needs `papilio_dev_tools` next to this library. To run from the dev tools instead:
`python run_all_sims.py --libraries papilio_wishbone_hdmi --root <folder that holds the clone>`.
The retired register-block modules and their testbenches are in `gateware/archive/` and `tests/sim/archive/`.

### Hardware test (ESP32 + FPGA)

`tests/hw/fpga` is a reference design (register block in slot 0, HDMI at 0x2000) and `tests/hw/main_hdmi_test.cpp`
checks all three modes through the bridge, then shows each mode for a few seconds so the screen can be captured.
See `tests/hw/README.md`.

### All Tests

```bash
python run_all_tests.py
```

### Hardware test, audio

`tests/hw/main_hdmi_audio_test.cpp` with the FPGA design in `examples/HdmiAudioTone/fpga`; `tests/hw/check_audio.py`
measures the recorded tone. See `tests/hw/README.md`.

## Development Guide

### Adding a new video mode

1. Create `gateware/wb_video_<mode>.v` with Wishbone interface
2. Add to `video_top_modular.v` address decoder and output mux
3. Add register constants to `src/HDMIController.h`
4. Add firmware methods to `HDMIController` and `PapilioHdmi`
5. Add CLI command to `PapilioHdmiOS`
6. Write testbench `tests/sim/tb_wb_<mode>.v`

See `AI_SKILL.md` for detailed patterns and troubleshooting.

