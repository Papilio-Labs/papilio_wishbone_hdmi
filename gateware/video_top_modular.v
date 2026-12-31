// SPDX-License-Identifier: MIT
// ==============================================================================
// video_top_modular.v - Example modular HDMI video system integration
// ==============================================================================
// This example shows how to use the modular video components:
//   - hdmi_phy_720p.v   - Shared HDMI physical layer with open-source TMDS
//   - wb_video_testpattern.v - Test pattern generator (optional)
//   - wb_video_text.v   - Text mode 80x26 (optional)
//   - wb_video_framebuffer.v - 160x120 RGB332 framebuffer (optional)
//
// Users can pick and choose which video modes to include in their design.
// The video mode mux allows runtime switching between modes via Wishbone.
//
// This is an EXAMPLE - modify for your specific needs.
// ==============================================================================

module video_top_modular
#(
    // 1 = HDMI with audio from the I_pcm_* ports (papilio_hdmi_audio.v) and the audio registers at 0x0004-0x000D.
    // 0 = picture only: the audio ports are ignored.
    parameter ENABLE_AUDIO = 0,
    // With ENABLE_AUDIO = 0: 1 (default) = plain HDMI stream, 0 = DVI. See hdmi_phy_720p.v.
    parameter HDMI_MODE = 1
)
(
    // System
    input             I_clk           , // 27MHz system clock
    input             I_rst_n         ,
    
    // Wishbone slave interface (directly from SPI bridge or MCU)
    input             I_wb_clk        ,
    input      [15:0] I_wb_adr        , // 16-bit address space
    input      [7:0]  I_wb_dat        ,
    input             I_wb_we         ,
    input             I_wb_stb        ,
    input             I_wb_cyc        ,
    output            O_wb_ack        ,
    output     [7:0]  O_wb_dat        ,
    
    // Audio input, only used with ENABLE_AUDIO = 1: signed 16-bit samples, exactly 48 kHz on average
    input             I_audio_clk     ,
    input      [15:0] I_pcm_l         ,
    input      [15:0] I_pcm_r         ,
    input             I_pcm_valid     , // one clock per stereo sample
    
    // HDMI output
    output            O_tmds_clk_p    ,
    output            O_tmds_clk_n    ,
    output     [2:0]  O_tmds_data_p   ,
    output     [2:0]  O_tmds_data_n   
);

// ==============================================================================
// Address decoding for video sub-modules
// ==============================================================================
// Address map:
//   0x0000-0x000F : Mode control (this module); with ENABLE_AUDIO = 1, 0x0004-0x000D are the audio registers
//   0x0010-0x001F : Test pattern registers
//   0x0020-0x00FF : Text mode registers + char RAM
//   0x0100-0x4BFF : Framebuffer, one byte per pixel (160 x 120 = 0x4B00 bytes); 0x4C00-0x7FFF unused

localparam ADDR_MODE_CTRL   = 16'h0000;
localparam ADDR_TP_BASE     = 16'h0010;
localparam ADDR_TEXT_BASE   = 16'h0020;
localparam ADDR_FB_BASE     = 16'h0100;

// ==============================================================================
// Video mode control register
// ==============================================================================
// Mode register at 0x0000:
//   [1:0] = Video mode select:
//           0 = Test pattern
//           1 = Text mode
//           2 = Framebuffer
//           3 = Reserved

reg [1:0] video_mode;

wire wb_mode_sel = (I_wb_adr < ADDR_TP_BASE);
wire wb_tp_sel   = (I_wb_adr >= ADDR_TP_BASE) && (I_wb_adr < ADDR_TEXT_BASE);
wire wb_text_sel = (I_wb_adr >= ADDR_TEXT_BASE) && (I_wb_adr < ADDR_FB_BASE);
wire wb_fb_sel   = (I_wb_adr >= ADDR_FB_BASE);

// ==============================================================================
// Instantiate HDMI PHY (always needed)
// ==============================================================================
wire pix_clk;
wire pix_clk_5x;
wire hdmi_rst_n;
wire [11:0] h_cnt, v_cnt;
wire [11:0] active_x, active_y;
wire phy_de, phy_hs, phy_vs;

// Video input to PHY (selected by mode mux)
reg [7:0] rgb_r, rgb_g, rgb_b;
reg       rgb_de, rgb_hs, rgb_vs;

wire        audio_mute;
wire        audio_toggle_px, audio_active_px, audio_muted_px;
wire [31:0] audio_samples_px, audio_last_px;

hdmi_phy_720p #(.ENABLE_AUDIO(ENABLE_AUDIO), .HDMI_MODE(HDMI_MODE)) u_hdmi_phy
(
    .I_clk          (I_clk          ),
    .I_rst_n        (I_rst_n        ),
    
    .I_rgb_r        (rgb_r          ),
    .I_rgb_g        (rgb_g          ),
    .I_rgb_b        (rgb_b          ),
    .I_rgb_de       (rgb_de         ),
    .I_rgb_hs       (rgb_hs         ),
    .I_rgb_vs       (rgb_vs         ),
    
    .O_pix_clk      (pix_clk        ),
    .O_pix_clk_5x   (pix_clk_5x     ),
    .O_hdmi_rst_n   (hdmi_rst_n     ),
    .O_h_cnt        (h_cnt          ),
    .O_v_cnt        (v_cnt          ),
    .O_de           (phy_de         ),
    .O_hs           (phy_hs         ),
    .O_vs           (phy_vs         ),
    .O_active_x     (active_x       ),
    .O_active_y     (active_y       ),
    
    .I_audio_clk    (I_audio_clk    ),
    .I_pcm_l        (I_pcm_l        ),
    .I_pcm_r        (I_pcm_r        ),
    .I_pcm_valid    (I_pcm_valid    ),
    .I_audio_mute   (audio_mute     ),
    .O_audio_toggle (audio_toggle_px),
    .O_audio_samples(audio_samples_px),
    .O_audio_last   (audio_last_px  ),
    .O_audio_active (audio_active_px),
    .O_audio_muted  (audio_muted_px ),
    
    .O_tmds_clk_p   (O_tmds_clk_p   ),
    .O_tmds_clk_n   (O_tmds_clk_n   ),
    .O_tmds_data_p  (O_tmds_data_p  ),
    .O_tmds_data_n  (O_tmds_data_n  )
);

// ==============================================================================
// Test Pattern Generator (Mode 0)
// ==============================================================================
wire tp_ack;
wire [7:0] tp_dat;
wire [7:0] tp_rgb_r, tp_rgb_g, tp_rgb_b;
wire tp_rgb_de, tp_rgb_hs, tp_rgb_vs;

wb_video_testpattern u_testpattern
(
    .I_wb_clk       (I_wb_clk       ),
    .I_wb_rst       (~I_rst_n       ),
    .I_wb_adr       (I_wb_adr[7:0] - ADDR_TP_BASE[7:0]),
    .I_wb_dat       (I_wb_dat       ),
    .I_wb_we        (I_wb_we        ),
    .I_wb_stb       (I_wb_stb && wb_tp_sel),
    .I_wb_cyc       (I_wb_cyc       ),
    .O_wb_ack       (tp_ack         ),
    .O_wb_dat       (tp_dat         ),
    
    .I_pix_clk      (pix_clk        ),
    .I_rst_n        (hdmi_rst_n     ),
    .I_active_x     (active_x       ),
    .I_active_y     (active_y       ),
    .I_de           (phy_de         ),
    .I_hs           (phy_hs         ),
    .I_vs           (phy_vs         ),
    
    .O_rgb_r        (tp_rgb_r       ),
    .O_rgb_g        (tp_rgb_g       ),
    .O_rgb_b        (tp_rgb_b       ),
    .O_rgb_de       (tp_rgb_de      ),
    .O_rgb_hs       (tp_rgb_hs      ),
    .O_rgb_vs       (tp_rgb_vs      )
);

// ==============================================================================
// Text Mode (Mode 1)
// ==============================================================================
wire text_ack;
wire [7:0] text_dat;
wire [7:0] text_rgb_r, text_rgb_g, text_rgb_b;
wire text_rgb_de, text_rgb_hs, text_rgb_vs;

wb_video_text u_text_mode
(
    .I_wb_clk       (I_wb_clk       ),
    .I_wb_rst       (~I_rst_n       ),
    .I_wb_adr       (I_wb_adr[7:0] - ADDR_TEXT_BASE[7:0]),
    .I_wb_dat       (I_wb_dat       ),
    .I_wb_we        (I_wb_we        ),
    .I_wb_stb       (I_wb_stb && wb_text_sel),
    .I_wb_cyc       (I_wb_cyc       ),
    .O_wb_ack       (text_ack       ),
    .O_wb_dat       (text_dat       ),
    
    .I_pix_clk      (pix_clk        ),
    .I_rst_n        (hdmi_rst_n     ),
    .I_active_x     (active_x       ),
    .I_active_y     (active_y       ),
    .I_de           (phy_de         ),
    .I_hs           (phy_hs         ),
    .I_vs           (phy_vs         ),
    
    .O_rgb_r        (text_rgb_r     ),
    .O_rgb_g        (text_rgb_g     ),
    .O_rgb_b        (text_rgb_b     ),
    .O_rgb_de       (text_rgb_de    ),
    .O_rgb_hs       (text_rgb_hs    ),
    .O_rgb_vs       (text_rgb_vs    )
);

// ==============================================================================
// Framebuffer Mode (Mode 2)
// ==============================================================================
wire fb_ack;
wire [7:0] fb_dat;
wire [7:0] fb_rgb_r, fb_rgb_g, fb_rgb_b;
wire fb_rgb_de, fb_rgb_hs, fb_rgb_vs;

wb_video_framebuffer u_framebuffer
(
    .I_wb_clk       (I_wb_clk       ),
    .I_wb_rst       (~I_rst_n       ),
    .I_wb_adr       (I_wb_adr[14:0] - ADDR_FB_BASE[14:0]),
    .I_wb_dat       (I_wb_dat       ),
    .I_wb_we        (I_wb_we        ),
    .I_wb_stb       (I_wb_stb && wb_fb_sel),
    .I_wb_cyc       (I_wb_cyc       ),
    .O_wb_ack       (fb_ack         ),
    .O_wb_dat       (fb_dat         ),
    
    .I_pix_clk      (pix_clk        ),
    .I_rst_n        (hdmi_rst_n     ),
    .I_h_cnt        (h_cnt          ),
    .I_v_cnt        (v_cnt          ),
    .I_active_x     (active_x       ),
    .I_active_y     (active_y       ),
    .I_de           (phy_de         ),
    .I_hs           (phy_hs         ),
    .I_vs           (phy_vs         ),
    
    .O_rgb_r        (fb_rgb_r       ),
    .O_rgb_g        (fb_rgb_g       ),
    .O_rgb_b        (fb_rgb_b       ),
    .O_rgb_de       (fb_rgb_de      ),
    .O_rgb_hs       (fb_rgb_hs      ),
    .O_rgb_vs       (fb_rgb_vs      )
);

// ==============================================================================
// Video Mode Multiplexer
// ==============================================================================
reg [1:0] video_mode_sync;
always @(posedge pix_clk or negedge hdmi_rst_n) begin
    if (!hdmi_rst_n)
        video_mode_sync <= 2'd0;
    else
        video_mode_sync <= video_mode;
end

always @(posedge pix_clk or negedge hdmi_rst_n) begin
    if (!hdmi_rst_n) begin
        rgb_r  <= 8'd0;
        rgb_g  <= 8'd0;
        rgb_b  <= 8'd0;
        rgb_de <= 1'b0;
        rgb_hs <= 1'b0;
        rgb_vs <= 1'b0;
    end else begin
        case (video_mode_sync)
            2'd0: begin  // Test pattern
                rgb_r  <= tp_rgb_r;
                rgb_g  <= tp_rgb_g;
                rgb_b  <= tp_rgb_b;
                rgb_de <= tp_rgb_de;
                rgb_hs <= tp_rgb_hs;
                rgb_vs <= tp_rgb_vs;
            end
            2'd1: begin  // Text mode
                rgb_r  <= text_rgb_r;
                rgb_g  <= text_rgb_g;
                rgb_b  <= text_rgb_b;
                rgb_de <= text_rgb_de;
                rgb_hs <= text_rgb_hs;
                rgb_vs <= text_rgb_vs;
            end
            2'd2: begin  // Framebuffer
                rgb_r  <= fb_rgb_r;
                rgb_g  <= fb_rgb_g;
                rgb_b  <= fb_rgb_b;
                rgb_de <= fb_rgb_de;
                rgb_hs <= fb_rgb_hs;
                rgb_vs <= fb_rgb_vs;
            end
            default: begin  // Default to test pattern
                rgb_r  <= tp_rgb_r;
                rgb_g  <= tp_rgb_g;
                rgb_b  <= tp_rgb_b;
                rgb_de <= tp_rgb_de;
                rgb_hs <= tp_rgb_hs;
                rgb_vs <= tp_rgb_vs;
            end
        endcase
    end
end

// ==============================================================================
// Wishbone Response Multiplexer
// ==============================================================================
// ACK and DAT are passed through combinationally from sub-modules.
// Re-registering them (O_wb_ack <= text_ack) added an extra pipeline stage
// that caused double-writes: the SPI bridge held STB high one cycle too long,
// wb_video_text saw a new valid cycle after its own ACK went low, and wrote
// the same character twice.
//
// Mode register gets its own single-cycle ACK generator (mode_ack_r).

reg mode_ack_r;
wire       audio_reg_sel;   // 0x0004-0x000F with ENABLE_AUDIO = 1, never with ENABLE_AUDIO = 0
wire [7:0] audio_reg_dat;
reg [1:0] video_mode_reg;  // rename internal to avoid port collision

always @(posedge I_wb_clk or negedge I_rst_n) begin
    if (!I_rst_n) begin
        video_mode   <= 2'd0;
        mode_ack_r   <= 1'b0;
    end else begin
        // Single-cycle ACK for mode register; guard prevents re-firing
        mode_ack_r <= wb_mode_sel && I_wb_stb && I_wb_cyc && !mode_ack_r;
        if (wb_mode_sel && I_wb_stb && I_wb_cyc && !mode_ack_r) begin
            if (I_wb_we && !audio_reg_sel)
                video_mode <= I_wb_dat[1:0];
        end
    end
end

// Combinational ACK mux — no extra register stage
assign O_wb_ack = wb_mode_sel ? mode_ack_r :
                  wb_tp_sel   ? tp_ack     :
                  wb_text_sel ? text_ack   :
                  wb_fb_sel   ? fb_ack     : 1'b0;

// Combinational DAT mux
assign O_wb_dat = audio_reg_sel ? audio_reg_dat     :
                  wb_mode_sel ? {6'b0, video_mode} :
                  wb_tp_sel   ? tp_dat              :
                  wb_text_sel ? text_dat            :
                  wb_fb_sel   ? fb_dat              : 8'd0;

// ==============================================================================
// Audio registers (ENABLE_AUDIO = 1 only)
// ==============================================================================
//   0x0004 AUDIO_CTRL    R/W  bit 0: mute (silent samples, the link stays HDMI with audio)
//   0x0005 AUDIO_STATUS  R    bit 7: audio is built in, bit 1: samples are being sent, bit 0: muted
//   0x0006-0x0009        R    AUDIO_COUNT, stereo samples sent, low byte first
//   0x000A-0x000D        R    AUDIO_LAST, last sample sent (after mute): left low, left high, right low, right high
// Reading 0x0006 takes a snapshot of 0x0006-0x000D, so read it first and the bytes belong together.
// Without audio these addresses read the mode register (0-3), so bit 7 of 0x0005 tells the two apart.
generate
if (ENABLE_AUDIO) begin : g_audio_regs
    assign audio_reg_sel = wb_mode_sel && (I_wb_adr[3:2] != 2'd0);
    wire wb_access = audio_reg_sel && I_wb_stb && I_wb_cyc && !mode_ack_r;

    reg        mute;
    reg [2:0]  toggle_sync;
    reg [1:0]  active_sync, muted_sync;
    reg [63:0] live;            // {last sample, count} in the bus clock domain
    reg [63:0] snapshot;
    assign audio_mute = mute;

    always @(posedge I_wb_clk or negedge I_rst_n) begin
        if (!I_rst_n) begin
            mute        <= 1'b0;
            toggle_sync <= 3'd0;
            active_sync <= 2'd0;
            muted_sync  <= 2'd0;
            live        <= 64'd0;
            snapshot    <= 64'd0;
        end else begin
            // The status words hold for thousands of clocks after the toggle, so they are stable here
            toggle_sync <= {toggle_sync[1:0], audio_toggle_px};
            active_sync <= {active_sync[0], audio_active_px};
            muted_sync  <= {muted_sync[0], audio_muted_px};
            if (toggle_sync[2] ^ toggle_sync[1])
                live <= {audio_last_px, audio_samples_px};
            if (wb_access && I_wb_we && I_wb_adr[3:0] == 4'h4)
                mute <= I_wb_dat[0];
            if (wb_access && !I_wb_we && I_wb_adr[3:0] == 4'h6)
                snapshot <= live;
        end
    end

    reg [7:0] rd;
    always @* begin
        case (I_wb_adr[3:0])
            4'h4:    rd = {7'd0, mute};
            4'h5:    rd = {1'b1, 5'd0, active_sync[1], muted_sync[1]};
            4'h6:    rd = snapshot[7:0];
            4'h7:    rd = snapshot[15:8];
            4'h8:    rd = snapshot[23:16];
            4'h9:    rd = snapshot[31:24];
            4'hA:    rd = snapshot[39:32];
            4'hB:    rd = snapshot[47:40];
            4'hC:    rd = snapshot[55:48];
            4'hD:    rd = snapshot[63:56];
            default: rd = 8'd0;
        endcase
    end
    assign audio_reg_dat = rd;
end else begin : g_no_audio_regs
    assign audio_reg_sel = 1'b0;
    assign audio_reg_dat = 8'd0;
    assign audio_mute    = 1'b0;
end
endgenerate

endmodule
