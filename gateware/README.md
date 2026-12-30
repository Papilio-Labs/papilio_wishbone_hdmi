# Gateware for papilio_wishbone_hdmi

This folder contains the HDL gateware sources for the `papilio_wishbone_hdmi` library. All files are at the top level (flat structure per Papilio Library Standards).

## Modular Video Architecture

The HDMI gateware uses a **modular architecture** — include only the video modes you need. The canonical top-level is `video_top_modular.v` which supports all modes with runtime switching via Wishbone.

## File Listing

### Core Components (Always Required)

| File | Description |
|------|-------------|
| `hdmi_phy_720p.v` | Shared HDMI physical layer: PLL, timing, TMDS, serializers |
| `tmds_encoder.v` | Open-source TMDS 8b/10b encoder with DC balance |
| `TMDS_rPLL.v` | PLL wrapper: 27MHz → 371.25MHz serial clock, 74.25MHz pixel clock |

### Video Mode Modules (Pick & Choose)

| File | Description | BRAM |
|------|-------------|------|
| `wb_video_testpattern.v` | Test patterns: color bars, grid, grayscale | None |
| `wb_video_text.v` | 80x26 text mode, 16 colors, cursor, auto-advance | ~10KB |
| `wb_video_framebuffer.v` | 160x120 RGB332 → 720p with 6× scaling | ~20KB |

### Audio (Only With `ENABLE_AUDIO = 1`)

| File | Description |
|------|-------------|
| `papilio_hdmi_audio.v` | HDMI encoder with audio: preambles, guard bands, one data island per line, clock crossing. Takes the place of the three `tmds_encoder.v` in the PHY |
| `papilio_hdmi_tone.v` | 1 kHz, 48 kHz test source for the `pcm_*` ports |
| `third_party/hdl-util-hdmi/` | Packets, BCH ECC, TMDS/TERC4 coding from hdl-util/hdmi (Sameer Puri, MIT); see `NOTICE` there |

### Support Modules

| File | Description |
|------|-------------|
| `char_ram_8x8.v` | 8×8 character font ROM (VGA-style) |
| `framebuffer_ram.v` | Framebuffer BRAM primitive |
| `text_ram_dp.v` | Dual-port text/attribute RAM |

### Canonical Top-Level

| File | Description |
|------|-------------|
| `video_top_modular.v` | **Canonical top**: all video modes, Wishbone interface, 16-bit address space |
| `papilio_hdmi_wb.v` | Papilio bus wrapper for `video_top_modular`: `EXT_CONNECT(papilio_hdmi_wb #(.BASE_ADDR(16'h2000)), ...)`. 32-bit bus to 8-bit register bus, base address removed. Window 0x2000-0x9FFF (32 KB), extended tier, clear of the large tier used by SDRAM/DDR3 |

### Constraint Files

| File | Board |
|------|-------|
| `constraints/papilio_retrocade.cst` | Papilio Retrocade (GW2A-18C) |

### Archived Modules (`archive/`)

Retired sources kept for reference only. platform-gowin skips `gateware/archive/`, so none of these reach a build. The Gowin DVI IP stays as it is:

| File | Notes |
|------|-------|
| `video_top.v` | Original single-mode top |
| `video_top_800x600.v` | 800×600 variant (not maintained) |
| `video_top_combined.v` | Combined variant using Gowin DVI IP |
| `video_top_framebuffer.v` | Framebuffer-only variant |
| `video_top_hqvga.v` | HQVGA (240×160) variant |
| `video_top_testpattern_only.v` | Minimal test-pattern-only variant |
| `video_top_wb.v` | Older Wishbone variant |
| `simple_hdmi_tx.v` | Early transmitter without the PHY (OSER10/ELVDS_OBUF only, not built with the open-source flow); superseded by `hdmi_phy_720p.v` |
| `wb_text_mode.v`, `wb_hdmi_colorbar.v`, `color_bar_generator.v`, `hdmi_timing.v`, `testpattern.v` | Earlier wrappers and generators nothing instantiates any more |
| `wb_video_ctrl.v`, `wb_char_ram.v`, `char_ram_dpb.v`, `wb_address_decoder.v` | Older register-block design (needs `video_top_wb.v`); its testbenches are in `tests/sim/archive/` |
| `TMDS_rPLL_200.v`, `TMDS_rPLL_250.v`, `gowin_rpll.v` | Other PLL variants, not used |
| `dvi_tx.v` | Gowin encrypted DVI IP (proprietary, not open-source) |
| `dvi_tx.ipc` | Gowin IP configuration |
| `dvi_tx.vo` | Gowin encrypted netlist |

## Key Features

- **Open-Source TMDS**: No proprietary Gowin IP required for `video_top_modular.v`
- **720p Output**: 1280×720 @ 60Hz
- **Wishbone Interface**: 16-bit address space, 8-bit data
- **Gowin Primitives**: Uses rPLL, CLKDIV, OSER10, ELVDS_OBUF (standard Gowin primitives, not encrypted IP)

## Audio

`ENABLE_AUDIO` is a parameter of `papilio_hdmi_wb`, `video_top_modular` and `hdmi_phy_720p` (default 0). With 0 the audio
ports may stay unconnected and there is no audio.

`HDMI_MODE` (same three modules, default 1, only matters with `ENABLE_AUDIO = 0`): 1 sends an HDMI stream without audio
samples (data islands with the AVI InfoFrame, guard bands), 0 sends DVI as v0.3.0 and earlier did. In the board test an
HDMI capture device locked onto the DVI stream on only about one load in five, with Gowin EDA builds as well as
open-source ones, and onto the HDMI stream on every load. Use `HDMI_MODE = 0` only for a sink that wants DVI.

- Input: signed 16-bit `pcm_l`, `pcm_r` with one `pcm_valid` clock per sample in the `audio_clk` domain, exactly 48 kHz on
  average and derived from the same crystal as the pixel clock (N = 6144 and CTS = 74250 are fixed).
- Per line one data island of 4 packets (720p has room for 7 after HSYNC): audio samples, clock regeneration (1000 per
  second), and per field the AVI (VIC 4, full-range RGB, IT content), audio (2 channels) and SPD ("Papilio", "Retrocade") InfoFrames.
- 480p at 27 MHz: `papilio_hdmi_audio #(.VIDEO_ID_CODE(3), .ACR_CTS(27000), .NUM_PACKETS(2), .SYNC_ACTIVE_LOW(1))`. It is
  simulated, but this library has no 480p PHY.
- The picture leaves the encoder 13 pixel clocks later than without audio, on all channels alike.
- Timing: the status words cross from the pixel clock to the bus clock behind a toggle and are stable for thousands of
  clocks when they are taken. The samples and the mute bit cross the other way in the same manner. Gowin EDA
  treats the two clocks as related and can list these paths (`last_sample_*`, `samples_sent_*` to `g_audio_regs` as hold,
  `pcm_hold_*`, `mute` to `u_audio` as setup violations); they are false paths.

## Clock Requirements

- **Input**: 27MHz reference clock (`I_clk`)
- **Generated**: 74.25MHz pixel clock, 371.25MHz serial clock (via rPLL)

## Complete Register Map (video_top_modular.v)

### Mode Control (0x0000–0x000F)

| Address | Register | Access | Description |
|---------|----------|--------|-------------|
| 0x0000 | VIDEO_MODE | R/W | Video mode: `0`=test-pattern, `1`=text, `2`=framebuffer |

### Audio (0x0004–0x000D, only with `ENABLE_AUDIO = 1`)

| Address | Register | Access | Description |
|---------|----------|--------|-------------|
| 0x0004 | AUDIO_CTRL | R/W | Bit 0: mute (silent samples, the link stays HDMI with audio) |
| 0x0005 | AUDIO_STATUS | R | Bit 7: audio is built in, bit 1: samples are being sent, bit 0: muted |
| 0x0006-0x0009 | AUDIO_COUNT | R | Stereo samples sent, 32 bits, low byte first |
| 0x000A-0x000D | AUDIO_LAST | R | Last sample sent (after mute), updated once per packet of 4 samples: left low, left high, right low, right high |

Reading 0x0006 freezes 0x0006-0x000D, so read it first and the bytes belong together. Without `ENABLE_AUDIO` the
addresses 0x0001-0x000F alias VIDEO_MODE as before: a write to 0x0004 changes the video mode, and 0x0005 reads 0-3
(bit 7 = 0). `PapilioHdmi` checks that bit before it touches the audio registers.

### Test Pattern (0x0010–0x001F)

| Address | Register | Access | Description |
|---------|----------|--------|-------------|
| 0x0010 | TP_PATTERN | R/W | Pattern: `0`=color bars, `1`=grid, `2`=grayscale |
| 0x0011 | TP_STATUS | R | Version/status byte |

### Text Mode (0x0020–0x00FF)

| Address | Register | Access | Description |
|---------|----------|--------|-------------|
| 0x0020 | TEXT_CONTROL | R/W | Bit 0: clear screen, Bit 1: cursor enable |
| 0x0021 | TEXT_CURSOR_X | R/W | Cursor X position (0–79) |
| 0x0022 | TEXT_CURSOR_Y | R/W | Cursor Y position (0–25) |
| 0x0023 | TEXT_ATTR | R/W | Attribute: `[7:4]`=bg color, `[3:0]`=fg color |
| 0x0024 | TEXT_CHAR | W | Write character at cursor (auto-advance) |
| 0x0025 | TEXT_ATTR_WR | W | Write attribute at cursor |
| 0x0026 | TEXT_ADDR_HI | R/W | High byte of direct RAM address |
| 0x0027 | TEXT_ADDR_LO | R/W | Low byte of direct RAM address |
| 0x0028 | TEXT_DATA_WR | W | Write char data to RAM address |
| 0x0029 | TEXT_ATTR_DATA | W | Write attr data to RAM address |
| 0x002A | TEXT_FONT_ADDR | W | Custom font address (0–63) |
| 0x002B | TEXT_FONT_DATA | W | Custom font data byte |

### Framebuffer (0x0100–0x4BFF)

| Address | Description |
|---------|-------------|
| 0x0100–0x4BFF | Pixel data: 160×120 RGB332, row-major |

## Text Color Values (4-bit)

| Value | Color | Value | Color |
|-------|-------|-------|-------|
| 0x0 | Black | 0x8 | Dark Gray |
| 0x1 | Blue | 0x9 | Light Blue |
| 0x2 | Green | 0xA | Light Green |
| 0x3 | Cyan | 0xB | Light Cyan |
| 0x4 | Red | 0xC | Light Red |
| 0x5 | Magenta | 0xD | Light Magenta |
| 0x6 | Brown | 0xE | Yellow |
| 0x7 | Light Gray | 0xF | White |

## Wishbone Interface (video_top_modular.v)

```verilog
module video_top_modular (
    input         I_clk,       // 27MHz system clock
    input         I_rst_n,     // Active-low reset
    input         I_wb_clk,    // Wishbone clock
    input  [15:0] I_wb_adr,    // 16-bit Wishbone address
    input  [7:0]  I_wb_dat,    // Wishbone data input
    input         I_wb_we,     // Write enable
    input         I_wb_stb,    // Wishbone strobe
    input         I_wb_cyc,    // Wishbone cycle
    output reg    O_wb_ack,    // Wishbone acknowledge
    output reg [7:0] O_wb_dat, // Wishbone data output
    output        O_tmds_clk_p,
    output        O_tmds_clk_n,
    output [2:0]  O_tmds_data_p,  // {red, green, blue}
    output [2:0]  O_tmds_data_n
);
```

## Constraint Files

### Papilio Retrocade (`constraints/papilio_retrocade.cst`)

Board: Papilio Retrocade (GW2A-18C), LVCMOS33D. One `IO_LOC` per P and N
port, `IO_PORT` on the P ports only:

```
CLK : P6 / T6    D0 (Blue) : P8 / T8
D1 (Green) : T11 / P11    D2 (Red) : R11 / T12      (P / N)
```

## Simulation

Testbenches are in `../tests/sim/`. Run with:
```bash
python ../tests/sim/run_all_sims.py
```
