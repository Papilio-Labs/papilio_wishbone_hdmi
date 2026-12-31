// SPDX-License-Identifier: MIT
// FPGA design for the HdmiAudioTone example: HDMI picture with a 1 kHz test tone in the HDMI audio.
//   slot 0 (0x0000)        wb_register_block (bridge sanity check)
//   extended tier (0x2000) papilio_hdmi_wb with ENABLE_AUDIO = 1, 32 KB window 0x2000-0x9FFF
module top (
    input  wire clk_27mhz,
    input  wire spi_sclk,
    input  wire spi_mosi,
    output wire spi_miso,
    input  wire spi_cs_n,
    output wire O_tmds_clk_p,
    output wire O_tmds_clk_n,
    output wire [2:0] O_tmds_data_p,
    output wire [2:0] O_tmds_data_n
);
    wire clk = clk_27mhz;
    localparam NUM_SLOTS = 8;
    wire rst;
    `include "pwb_bus_wires.vh"

    pwb_wb_system #(.NUM_SLOTS(NUM_SLOTS)) bus (
        .clk(clk), .rst_o(rst),
        .spi_sclk(spi_sclk), .spi_mosi(spi_mosi), .spi_miso(spi_miso), .spi_cs_n(spi_cs_n),
        `PWB_SLOT_PORTS
        ,`PWB_EXT_PORTS
    );

    // Test tone: 48 kHz samples made from the 27 MHz clock. Replace it with your own sound source:
    // signed 16-bit left and right, one pcm_valid clock per sample, exactly 48 kHz on average.
    wire signed [15:0] pcm_l, pcm_r;
    wire               pcm_valid;
    papilio_hdmi_tone tone (.clk(clk), .rst(rst), .pcm_l(pcm_l), .pcm_r(pcm_r), .pcm_valid(pcm_valid));

    `SLOT_CONNECT(0, wb_register_block, slot0_regs));
    `EXT_CONNECT(papilio_hdmi_wb #(.BASE_ADDR(16'h2000), .ENABLE_AUDIO(1)), ext_hdmi),
        .audio_clk(clk),
        .pcm_l(pcm_l),
        .pcm_r(pcm_r),
        .pcm_valid(pcm_valid),
        .O_tmds_clk_p(O_tmds_clk_p),
        .O_tmds_clk_n(O_tmds_clk_n),
        .O_tmds_data_p(O_tmds_data_p),
        .O_tmds_data_n(O_tmds_data_n)
    );
endmodule
