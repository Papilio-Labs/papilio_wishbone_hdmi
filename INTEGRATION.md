# papilio_wishbone_hdmi Integration Guide

HDMI 720p video output for the Papilio RetroCade, controlled from the ESP32 over the Papilio Wishbone bus
(`papilio_wishbone_bus`, SPI link on GPIO 1-4).

## Where it lives on the bus

`papilio_hdmi_wb` is an **extended tier** peripheral. It takes a 32 KB window:

| Bus address | Content |
|-------------|---------|
| `0x2000` + `0x0000-0x000F` | Video mode register (0 = test pattern, 1 = text, 2 = framebuffer) |
| `0x2000` + `0x0004-0x000D` | Audio registers, only with `ENABLE_AUDIO = 1` |
| `0x2000` + `0x0010-0x001F` | Test pattern registers |
| `0x2000` + `0x0020-0x00FF` | Text mode registers and character RAM |
| `0x2000` + `0x0100-0x4BFF` | Framebuffer, 160 x 120 RGB332, one byte per pixel |

`papilio_hdmi_wb` enforces the window: a request anywhere else in the extended tier gets an acknowledge and reads 0, and never reaches the video core (so it cannot alias into the framebuffer).

So the window is **0x2000-0x9FFF** (`0x0100-0x4BFF` of it carries the framebuffer; the rest of the 32 KB decode is unused).
The bus addresses `0x0000-0xFFFF`, so other extended-tier peripherals sit above this window: DDR3 at `0xA000` (to `0xB0FF`) and SDRAM at `0xC000` (to `0xC4FF`) by default.
Everything from `0xA000` to `0xFFFF` stays free for another extended-tier peripheral behind `pwb_wb_ext_router`
(for example `wb_bram` at `0xA000`).

## Firmware

`platformio.ini`:

```ini
build_flags = -DARDUINO_USB_CDC_ON_BOOT=1
lib_deps =
    https://github.com/Papilio-Labs/papilio_wishbone_hdmi.git
    https://github.com/Papilio-Labs/papilio_wishbone_bus.git
    https://github.com/Papilio-Labs/papilio_spi_slave.git
```

```cpp
#include <SPI.h>
#include <WishboneSPI.h>
#include <PapilioHdmi.h>

// SPI pins on the RetroCade: GPIO 1 (CLK), 2 (MOSI), 3 (CS), 4 (MISO). Never use GPIO 10-13.
SPIClass fpgaSPI;
PapilioHdmi hdmi(PAPILIO_HDMI_BASE_ADDR);    // 0x2000

void setup() {
    fpgaSPI.begin(1, 4, 2, 3);               // CLK, MISO, MOSI, CS
    wishboneInit(&fpgaSPI, 3);
    hdmi.begin();
    hdmi.setPattern(1);                      // grid
}
void loop() {}
```

The Adafruit GFX, U8g2, LVGL and TFT_eSPI adapters (`HQVGA_*.h`) need their libraries in your own `lib_deps`
(for example `adafruit/Adafruit GFX Library`). The core library does not pull them in.

### Legacy mode (dedicated SPI, device at address 0)

`PapilioHdmi hdmi;`, `HDMIController` and the `HQVGA*` classes also work without the shared bus, with the
device at address 0 behind `spi_wb_bridge`. Their default pins are GPIO 3 (CS), 1 (CLK), 2 (MOSI), 4 (MISO).
The older examples (`gfx_demo`, `bricks_hqvga`, ...) use this mode, so they need a gateware design with
`video_top_modular` wired straight to the SPI bridge.

**Limitation:** the simple SPI bridge in `papilio_spi_slave` (`spi_wb_bridge`) does single-byte transfers only.
Framebuffer operations that send a row at a time (`clearFramebuffer()`, `drawColorBars()`, `fillRect()` and the
`HQVGA` drawing calls) use burst writes, so they do not work through it. Use the shared-bus design
(`papilio_wishbone_bus`) for the framebuffer, or a dedicated SPI bridge with burst support. Test patterns,
text mode and single `setPixel()` writes work in either setup.

### CLI (Papilio OS)

```ini
build_flags = -DENABLE_PAPILIO_OS      ; must be a build flag, not a #define in the sketch
lib_deps    = https://github.com/Papilio-Labs/papilio_os.git#v0.4.0
```

```cpp
#include <PapilioHdmiOS.h>
PapilioHdmiOS hdmiOs(&hdmi);          // may be a global; commands register safely
void setup() { /* ...as above... */ PapilioOS.begin(); }
void loop()  { PapilioOS.handle(); }
```

`hdmi tutorial` runs one step per Enter and does not block `loop()`. See `examples/HdmiCLI`.

## Gateware

Add the library, include the wires header, and connect the peripheral with `EXT_CONNECT`:

```verilog
`include "pwb_bus_wires.vh"
...
`EXT_CONNECT(papilio_hdmi_wb #(.BASE_ADDR(16'h2000)), ext_hdmi),
    .O_tmds_clk_p(O_tmds_clk_p),
    .O_tmds_clk_n(O_tmds_clk_n),
    .O_tmds_data_p(O_tmds_data_p),
    .O_tmds_data_n(O_tmds_data_n)
);
```

With a second extended-tier peripheral use `EXT_SLOT_CONNECT` and the router (`NUM_EXT_SLOTS`, `EXT_BASE_ADDRS`,
`EXT_SIZES = 16'h8000` for the HDMI entry); see `papilio_wishbone_bus`.

Copy `gateware/constraints/papilio_retrocade.cst` into your project's `fpga/constraints/` (platform-gowin does not
add library constraint files for you). For the Gowin toolchain put all pins of the project in **one** `.cst` file: Gowin
EDA reads only one of several and places the other pins anywhere, without an error (no picture). The design needs a 27 MHz `clk_27mhz` and produces the 74.25 MHz pixel clock
and 371.25 MHz TMDS bit clock with the PLL (`TMDS_rPLL.v`).

Open-source flow: the pins must say `IO_TYPE=LVCMOS33D` (as `papilio_retrocade.cst` does) and the build needs
platform-gowin 1.4.0 or later, which packs those outputs the way Gowin EDA does. Older versions build, but the board
shows no picture. Check the picture on the board after every open-source build.

`tests/hw/fpga` (project sources in `tests/hw/fpga/fpga/`) is a complete reference design (register block in slot 0 plus HDMI), buildable with the open-source
flow (`pio run -e fpga_oss`) and with Gowin EDA (`pio run -e fpga_gowin`).

## Video modes

| Mode | Resolution | Notes |
|------|-----------|-------|
| Test pattern (0) | 1280 x 720 | `setPattern(0..2)`: colour bars, grid, grayscale ramp |
| Text (1) | 80 columns x 26 rows | 16 colours, 8x8 VGA font drawn at 16 x 16, cursor, auto-advance |
| Framebuffer (2) | 160 x 120 | RGB332, each pixel drawn 6 x 6 and centred |

## Troubleshooting

- **No picture:** check the 27 MHz clock, the TMDS pins in `papilio_retrocade.cst`, and run `hdmi status`.
- **Registers read back 0x00 or 0xFF:** the FPGA design with `papilio_hdmi_wb` is not loaded, or the SPI pins are
  not GPIO 1-4.
- **Build error about duplicate modules:** retired sources live in `gateware/archive/`; platform-gowin skips that
  folder by default.

## Support

- Issues: https://github.com/Papilio-Labs/papilio_wishbone_hdmi/issues
- Docs: https://papilio.works
