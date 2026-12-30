# Simulation Tests for papilio_wishbone_hdmi

Verilog testbenches (Icarus Verilog) for the three video modes. They drive 720p timing into the real mode modules and
check the pixels that come out.

| File | DUT | What it checks |
|------|-----|----------------|
| `tb_wb_video_testpattern.v` | `wb_video_testpattern.v` | Mode 0: pattern register, colour bars, grid, grayscale ramp |
| `tb_wb_video_text.v` | `wb_video_text.v` | Mode 1: text characters and cursor |
| `tb_wb_video_framebuffer.v` | `wb_video_framebuffer.v` | Mode 2: RGB332 pixels scaled 6x |
| `tb_font_rom.v` | `char_ram_8x8.v` | Every printable ASCII character has a glyph (none is the solid unknown-character block) |
| `tb_hdmi_audio.v` | `papilio_hdmi_wb.v`, audio on and off | Audio registers and mute; writes the TMDS words for `decode_hdmi.py` |
| `tb_hdmi_audio_480p.v` | `papilio_hdmi_audio.v` | 480p parameters (CTS 27000), audio on an unrelated clock |
| `tb_hdmi_audio_reset.v` | `papilio_hdmi_audio.v` | No stale sample after a reset |
| `tb_hdmi_audio_off.v` | `papilio_hdmi_wb.v`, audio off | Hash of the TMDS words in all three modes equals the one from before audio was added |

`decode_hdmi.py` decodes the TMDS words independently of the gateware: preambles, guard bands, TERC4 codes, BCH ECC, N/CTS,
InfoFrame checksums, channel status, and the samples, which must be the 1 kHz sine without a gap. It also compares the
picture with the audio-off one. `hdmi_primitives_stub.v` stands in for the Gowin PLL, divider and serialisers.

The testbenches of the retired register-block modules are in `archive/` (they need modules in `gateware/archive/`).

## Running

Needs OSS CAD Suite (`iverilog`, `vvp`) and `papilio_dev_tools` next to this library:

```bash
python run_all_sims.py
```

or from `papilio_dev_tools`: `python tests/sim/run_all_sims.py --libraries papilio_wishbone_hdmi --root <folder with the clone>`.

A testbench passes when it prints `PASSED` and no `ERROR`. The frame-based testbenches take a few minutes each.
