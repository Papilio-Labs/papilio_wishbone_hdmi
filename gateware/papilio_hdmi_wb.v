// SPDX-License-Identifier: MIT
// papilio_hdmi_wb.v — Standard Wishbone wrapper for video_top_modular
//
// Adapts video_top_modular to the standard Papilio Wishbone peripheral
// interface so it can be connected with the EXT_CONNECT macro in top.v:
//
//   `EXT_CONNECT(papilio_hdmi_wb #(.BASE_ADDR(16'h2000)), u_hdmi),
//       .O_tmds_clk_p (O_tmds_clk_p),
//       .O_tmds_clk_n (O_tmds_clk_n),
//       .O_tmds_data_p(O_tmds_data_p),
//       .O_tmds_data_n(O_tmds_data_n)
//   );
//
// Adaptations performed by this wrapper:
//   1. Port naming: I_*/O_* → clk/rst/wb_*_i/wb_*_o
//   2. Reset polarity: active-high rst → active-low I_rst_n
//   3. Data width: 32-bit wb_dat_i/o → 8-bit I/O_wb_dat (lower byte only)
//   4. Base address: BASE_ADDR is subtracted from wb_adr_i before forwarding
//   5. Window: only BASE_ADDR .. BASE_ADDR+0x7FFF (32 KB) reaches the core; other addresses
//      of the extended tier get an ack with data 0
//
// Parameters:
//   BASE_ADDR  – main-bus address of this peripheral (default 0x2000)
//                Subtracted from wb_adr_i to give video_top_modular's
//                internal 0x0000-based address space.
//   HDMI_MODE  – 1 (default): the stream is HDMI (AVI InfoFrame in data islands) even without audio. 0: plain DVI,
//                the stream of v0.3.0 and earlier with ENABLE_AUDIO = 0. Capture devices locked onto DVI on only a
//                few loads in the board test, HDMI every time. Only matters with ENABLE_AUDIO = 0.
//   ENABLE_AUDIO – 0 (default): picture only, the audio ports may stay unconnected.
//                  1: HDMI with 16-bit stereo audio at 48 kHz. Connect audio_clk, pcm_l, pcm_r and pcm_valid
//                  (one clock per stereo sample; exactly 48 kHz on average, derived from the 27 MHz clock):
//
//   `EXT_CONNECT(papilio_hdmi_wb #(.BASE_ADDR(16'h2000), .ENABLE_AUDIO(1)), u_hdmi),
//       .audio_clk(clk), .pcm_l(pcm_l), .pcm_r(pcm_r), .pcm_valid(pcm_valid),
//       .O_tmds_clk_p (O_tmds_clk_p), ...

`default_nettype none

module papilio_hdmi_wb #(
    parameter [15:0] BASE_ADDR = 16'h2000,
    parameter        ENABLE_AUDIO = 0,
    parameter        HDMI_MODE = 1
) (
    // Standard Papilio Wishbone interface (matches EXT_CONNECT macro)
    input  wire        clk,
    input  wire        rst,
    input  wire [15:0] wb_adr_i,
    input  wire [31:0] wb_dat_i,
    output wire [31:0] wb_dat_o,
    input  wire [3:0]  wb_sel_i,
    input  wire        wb_we_i,
    input  wire        wb_cyc_i,
    input  wire        wb_stb_i,
    output wire        wb_ack_o,

    // Audio input (ENABLE_AUDIO = 1), in the audio_clk domain
    input  wire        audio_clk,
    input  wire [15:0] pcm_l,          // signed
    input  wire [15:0] pcm_r,          // signed
    input  wire        pcm_valid,      // one clock per stereo sample

    // HDMI TMDS differential outputs
    output wire        O_tmds_clk_p,
    output wire        O_tmds_clk_n,
    output wire [2:0]  O_tmds_data_p,
    output wire [2:0]  O_tmds_data_n
);

    // -------------------------------------------------------------------------
    // Address: strip BASE_ADDR offset before forwarding to video_top_modular
    // -------------------------------------------------------------------------
    wire [15:0] local_adr = wb_adr_i - BASE_ADDR;

    // -------------------------------------------------------------------------
    // Window: the peripheral owns 32 KB (BASE_ADDR .. BASE_ADDR + 0x7FFF). EXT_CONNECT hands this
    // module the whole extended tier, so anything outside the window is answered here (ack, data 0)
    // and never reaches the video core, where it would alias into the framebuffer.
    // -------------------------------------------------------------------------
    wire in_window = (wb_adr_i >= BASE_ADDR) && !local_adr[15];
    reg  oob_ack;
    always @(posedge clk) begin
        if (rst) oob_ack <= 1'b0;
        else     oob_ack <= wb_cyc_i && wb_stb_i && !in_window && !oob_ack;
    end
    wire core_ack;
    assign wb_ack_o = in_window ? core_ack : oob_ack;

    // -------------------------------------------------------------------------
    // Data: video_top_modular is 8-bit; lower byte only on writes;
    //       zero-extend on reads.
    // -------------------------------------------------------------------------
    wire [7:0] dat_s2m_8;
    assign wb_dat_o = in_window ? {24'h000000, dat_s2m_8} : 32'h00000000;

    // -------------------------------------------------------------------------
    // video_top_modular instantiation
    // -------------------------------------------------------------------------
    video_top_modular #(.ENABLE_AUDIO(ENABLE_AUDIO), .HDMI_MODE(HDMI_MODE)) u_video (
        .I_clk        (clk),
        .I_rst_n      (~rst),          // active-low reset
        .I_wb_clk     (clk),
        .I_wb_adr     (local_adr),
        .I_wb_dat     (wb_dat_i[7:0]), // lower byte only
        .I_wb_we      (wb_we_i),
        .I_wb_stb     (wb_stb_i && in_window),
        .I_wb_cyc     (wb_cyc_i && in_window),
        .O_wb_ack     (core_ack),
        .O_wb_dat     (dat_s2m_8),
        .I_audio_clk  (audio_clk),
        .I_pcm_l      (pcm_l),
        .I_pcm_r      (pcm_r),
        .I_pcm_valid  (pcm_valid),
        .O_tmds_clk_p (O_tmds_clk_p),
        .O_tmds_clk_n (O_tmds_clk_n),
        .O_tmds_data_p(O_tmds_data_p),
        .O_tmds_data_n(O_tmds_data_n)
    );

endmodule

`default_nettype wire
