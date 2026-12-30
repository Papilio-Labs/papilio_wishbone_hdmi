// papilio_hdmi_audio.v - HDMI encoder with audio (optional replacement for the three DVI encoders)
// SPDX-License-Identifier: MIT
//
// Takes the same RGB + DE/HS/VS stream that tmds_encoder.v gets and adds what turns DVI into HDMI:
// video preambles and guard bands, and one data island per line that carries the audio samples (16-bit stereo LPCM,
// 48 kHz), the audio clock regeneration packets and the AVI, audio and SPD InfoFrames.
// Packet contents, BCH ECC and TMDS/TERC4 coding come from third_party/hdl-util-hdmi (Sameer Puri, MIT).
//
// Everything is placed relative to the incoming syncs, so it does not matter how many clocks the video source needs:
//
//   HS rises (p = 0)  8..15 island preamble | 16,17 guard | 18.. 32 clocks per packet | 2 guard | control ...
//   ... video preamble (8) | video guard (2) | active video
//
// The picture comes out 13 clocks later than from tmds_encoder.v, on all channels alike.
//
// Audio: one pcm_valid strobe per stereo sample, in the audio_clk domain. The samples must average exactly 48 kHz of
// the clock the pixel clock is made from (27 MHz on the Papilio boards), because N and CTS are fixed: the monitor
// rebuilds 48 kHz from the pixel clock. Leave at least 8 pixel clocks between strobes.
//
// Other modes: 480p at 27 MHz is ACR_CTS 27000, VIDEO_ID_CODE 2 or 3, NUM_PACKETS 2, SYNC_ACTIVE_LOW 1.

`default_nettype none

module papilio_hdmi_audio #(
    parameter [6:0]   VIDEO_ID_CODE   = 7'd4,        // CEA-861: 4 = 1280x720p60
    parameter [1:0]   PICTURE_ASPECT  = 2'b10,       // 01 = 4:3, 10 = 16:9
    parameter [19:0]  ACR_N           = 20'd6144,    // 48 kHz
    parameter [19:0]  ACR_CTS         = 20'd74250,   // pixel clock / (128 * 48 kHz / N): 74.25 MHz 74250, 27 MHz 27000
    // Packets per line. Must end before the video preamble: 18 + 32 * NUM_PACKETS + 2 + 4 + 10 clocks after HS rises
    // is the first active pixel at the earliest, so 1..7 for 720p (260 clocks) and 1..2 for 480p (122 clocks).
    parameter integer NUM_PACKETS     = 4,
    parameter [0:0]   SYNC_ACTIVE_LOW = 1'b0,        // 480p has negative syncs
    parameter [63:0]  VENDOR_NAME     = {"Papilio", 8'd0},
    parameter [127:0] PRODUCT_NAME    = {"Retrocade", 56'd0},
    parameter [7:0]   SOURCE_DEVICE   = 8'h08        // SPD source device: 08 = game
) (
    input  wire        clk_pixel,
    input  wire        rst,             // active high, asynchronous assert

    // Video in, same meaning and timing as for tmds_encoder.v
    input  wire [7:0]  rgb_r,
    input  wire [7:0]  rgb_g,
    input  wire [7:0]  rgb_b,
    input  wire        rgb_de,
    input  wire        rgb_hs,
    input  wire        rgb_vs,

    // Audio in (audio_clk domain)
    input  wire        audio_clk,
    input  wire [15:0] pcm_l,           // signed
    input  wire [15:0] pcm_r,
    input  wire        pcm_valid,       // one clock per stereo sample

    // Control and status. mute may come from any clock domain. The status words change together with
    // status_toggle and then hold for thousands of clocks, so another domain can synchronise the toggle and copy them.
    input  wire        mute,            // 1 = send silent samples (the link stays HDMI with audio)
    output reg         status_toggle,
    output reg  [31:0] samples_sent,    // stereo samples put on the link
    output reg  [31:0] last_sample,     // {right, left} of the last one, after mute
    output reg         audio_active,    // audio packets are being sent (falls after a whole field without one)
    output wire        mute_active,

    // 10-bit TMDS words for the serialisers
    output wire [9:0]  tmds_r,
    output wire [9:0]  tmds_g,
    output wire [9:0]  tmds_b
);

    // A wrong NUM_PACKETS stops the build with this name in the message (18 packets is the HDMI limit per island)
    generate
        if (NUM_PACKETS < 1 || NUM_PACKETS > 18) begin : g_bad_parameter
            ERROR_papilio_hdmi_audio_NUM_PACKETS_must_be_1_to_18 bad_parameter ();
        end
    endgenerate

    // ------------------------------------------------------------------------------------------------------------
    // Audio samples and mute into the pixel clock domain
    // ------------------------------------------------------------------------------------------------------------
    // The sample is held in the audio domain and a toggle crosses; the held value is stable when the edge arrives.
    // Both sides start from 0 after a reset, or an old sample would cross without a new pcm_valid.
    reg [1:0]  audio_rst_sync = 2'b11;
    always @(posedge audio_clk or posedge rst)
        if (rst) audio_rst_sync <= 2'b11;
        else     audio_rst_sync <= {audio_rst_sync[0], 1'b0};
    wire       audio_rst = audio_rst_sync[1];

    reg [31:0] pcm_hold;
    reg        pcm_toggle;
    always @(posedge audio_clk or posedge audio_rst)
        if (audio_rst) begin
            pcm_hold   <= 32'd0;
            pcm_toggle <= 1'b0;
        end else if (pcm_valid) begin
            pcm_hold   <= {pcm_r, pcm_l};
            pcm_toggle <= ~pcm_toggle;
        end

    reg [2:0]  pcm_sync;
    reg [1:0]  mute_sync;
    reg        sample_valid;
    reg [31:0] sample;
    always @(posedge clk_pixel or posedge rst) begin
        if (rst) begin
            pcm_sync     <= 3'd0;
            mute_sync    <= 2'd0;
            sample_valid <= 1'b0;
            sample       <= 32'd0;
        end else begin
            pcm_sync     <= {pcm_sync[1:0], pcm_toggle};
            mute_sync    <= {mute_sync[0], mute};
            sample_valid <= pcm_sync[2] ^ pcm_sync[1];
            if (pcm_sync[2] ^ pcm_sync[1])
                sample   <= mute_sync[1] ? 32'd0 : pcm_hold;
        end
    end
    assign mute_active = mute_sync[1];

    // ------------------------------------------------------------------------------------------------------------
    // Video delay: the preamble has to start 10 clocks before the first active pixel
    // ------------------------------------------------------------------------------------------------------------
    localparam integer VIDEO_DELAY = 12;

    reg [VIDEO_DELAY-1:0] de_pipe, hs_pipe, vs_pipe;
    reg [3:0]  dly_wr;
    reg [23:0] dly_rgb;
    (* ram_style = "distributed" *)
    reg [23:0] dly_mem [0:15] /* synthesis syn_ramstyle = "distributed_ram" */;
    always @(posedge clk_pixel) begin
        dly_mem[dly_wr] <= {rgb_r, rgb_g, rgb_b};
        dly_rgb         <= dly_mem[dly_wr - (VIDEO_DELAY[3:0] - 4'd1)];
    end
    always @(posedge clk_pixel or posedge rst) begin
        if (rst) begin
            dly_wr  <= 4'd0;
            de_pipe <= {VIDEO_DELAY{1'b0}};
            hs_pipe <= {VIDEO_DELAY{SYNC_ACTIVE_LOW}};
            vs_pipe <= {VIDEO_DELAY{SYNC_ACTIVE_LOW}};
        end else begin
            dly_wr  <= dly_wr + 4'd1;
            de_pipe <= {de_pipe[VIDEO_DELAY-2:0], rgb_de};
            hs_pipe <= {hs_pipe[VIDEO_DELAY-2:0], rgb_hs};
            vs_pipe <= {vs_pipe[VIDEO_DELAY-2:0], rgb_vs};
        end
    end
    wire de = de_pipe[VIDEO_DELAY-1];
    wire hs = hs_pipe[VIDEO_DELAY-1];
    wire vs = vs_pipe[VIDEO_DELAY-1];

    // de rises N clocks after de_pipe[VIDEO_DELAY-1-N]: 1 or 2 clocks ahead is the guard band, 3 to 10 the preamble
    wire video_guard    = !de && |de_pipe[VIDEO_DELAY-2 -: 2];
    wire video_preamble = !de && !video_guard && |de_pipe[VIDEO_DELAY-4 -: 8];

    // ------------------------------------------------------------------------------------------------------------
    // Data island position: p counts from the rising edge of the (active) horizontal sync
    // ------------------------------------------------------------------------------------------------------------
    localparam integer P_PREAMBLE = 8;
    localparam integer P_GUARD    = P_PREAMBLE + 8;
    localparam integer P_DATA     = P_GUARD + 2;
    localparam integer P_TRAIL    = P_DATA + 32 * NUM_PACKETS;
    localparam integer P_END      = P_TRAIL + 2;
    localparam integer P_PICK     = P_PREAMBLE;      // first packet: chosen here, loaded just before P_DATA

    reg [9:0] p;                // position of the clock now at de/hs/vs; stops at P_END
    reg       vs_q;
    wire hs_start = (hs_pipe[VIDEO_DELAY-2] ^ SYNC_ACTIVE_LOW) && !(hs ^ SYNC_ACTIVE_LOW);
    reg  isl_preamble, isl_guard, isl_data, isl_first;
    reg  pick_first, load_first;
    wire [9:0] p_next = hs_start ? 10'd0 : (p == P_END[9:0]) ? p : p + 10'd1;

    always @(posedge clk_pixel or posedge rst) begin
        if (rst) begin
            p <= P_END[9:0];
            {isl_preamble, isl_guard, isl_data, isl_first, pick_first, load_first} <= 6'd0;
        end else begin
            p            <= p_next;
            isl_preamble <= (p_next >= P_PREAMBLE) && (p_next < P_GUARD);
            isl_guard    <= ((p_next >= P_GUARD) && (p_next < P_DATA)) || ((p_next >= P_TRAIL) && (p_next < P_END));
            isl_data     <= (p_next >= P_DATA) && (p_next < P_TRAIL);
            isl_first    <= (p_next == P_DATA);
            pick_first   <= (p_next == P_PICK);
            load_first   <= (p_next == P_DATA - 1);
        end
    end

    // ------------------------------------------------------------------------------------------------------------
    // Packets
    // ------------------------------------------------------------------------------------------------------------
    wire [4:0]   packet_pos;
    wire [8:0]   packet_data;
    wire [23:0]  packet_header;
    wire [223:0] packet_sub;
    wire         audio_packet_sent;

    // Not after the last packet of the line: a packet picked there would be lost
    wire more  = isl_data && (p < P_TRAIL - 32);
    wire pick  = pick_first || (more && packet_pos == 5'd8);
    wire load  = load_first || (more && packet_pos == 5'd31);
    wire field = (vs ^ SYNC_ACTIVE_LOW) && !(vs_q ^ SYNC_ACTIVE_LOW);
    always @(posedge clk_pixel or posedge rst)
        if (rst) vs_q <= SYNC_ACTIVE_LOW;
        else     vs_q <= vs;

    // The packet logic has synchronous resets; rst comes from the PLL lock
    reg [1:0] rst_sync;
    always @(posedge clk_pixel or posedge rst)
        if (rst) rst_sync <= 2'b11;
        else     rst_sync <= {rst_sync[0], 1'b0};

    hdlutil_packet_picker #(
        .VIDEO_ID_CODE(VIDEO_ID_CODE),
        .IT_CONTENT(1'b1),
        .PICTURE_ASPECT_RATIO(PICTURE_ASPECT),
        .N(ACR_N),
        .CTS(ACR_CTS),
        .VENDOR_NAME(VENDOR_NAME),
        .PRODUCT_DESCRIPTION(PRODUCT_NAME),
        .SOURCE_DEVICE_INFORMATION(SOURCE_DEVICE)
    ) u_packet_picker (
        .clk_pixel(clk_pixel),
        .reset(rst_sync[1]),
        .video_field_end(field),
        .pick(pick),
        .load(load),
        .sample_valid(sample_valid),
        .sample_l(sample[15:0]),
        .sample_r(sample[31:16]),
        .header(packet_header),
        .sub(packet_sub),
        .samples_sent(audio_packet_sent)
    );

    hdlutil_packet_assembler u_packet_assembler (
        .clk_pixel(clk_pixel),
        .reset(rst_sync[1]),
        .data_island_period(isl_data),
        .header(packet_header),
        .sub(packet_sub),
        .packet_data(packet_data),
        .counter(packet_pos)
    );

    // ------------------------------------------------------------------------------------------------------------
    // Status
    // ------------------------------------------------------------------------------------------------------------
    reg audio_seen;
    always @(posedge clk_pixel or posedge rst) begin
        if (rst) begin
            status_toggle <= 1'b0;
            samples_sent  <= 32'd0;
            last_sample   <= 32'd0;
            audio_active  <= 1'b0;
            audio_seen    <= 1'b0;
        end else begin
            if (audio_packet_sent) begin
                samples_sent  <= samples_sent + 32'd4;
                last_sample   <= {packet_sub[3*56 + 32 +: 16], packet_sub[3*56 + 8 +: 16]};
                audio_active  <= 1'b1;
                audio_seen    <= 1'b1;
                status_toggle <= ~status_toggle;
            end
            if (field) begin
                audio_active <= audio_seen || audio_packet_sent;
                audio_seen   <= audio_packet_sent;
            end
        end
    end

    // ------------------------------------------------------------------------------------------------------------
    // Mode per clock, then TMDS / TERC4 / control / guard band coding
    // ------------------------------------------------------------------------------------------------------------
    localparam [2:0] M_CONTROL = 3'd0, M_VIDEO = 3'd1, M_VIDEO_GUARD = 3'd2, M_ISLAND = 3'd3, M_ISLAND_GUARD = 3'd4;

    reg [2:0]  mode;
    reg [23:0] video_data;
    reg [5:0]  control_data;            // {ctl3, ctl2, ctl1, ctl0, vsync, hsync}
    reg [11:0] island_data;
    always @(posedge clk_pixel or posedge rst) begin
        if (rst) begin
            mode         <= M_CONTROL;
            video_data   <= 24'd0;
            control_data <= {4'd0, SYNC_ACTIVE_LOW, SYNC_ACTIVE_LOW};
            island_data  <= 12'd0;
        end else begin
            mode         <= de          ? M_VIDEO :        // the picture always wins
                            video_guard ? M_VIDEO_GUARD :
                            isl_guard   ? M_ISLAND_GUARD :
                            isl_data    ? M_ISLAND : M_CONTROL;
            video_data   <= dly_rgb;
            // Preambles (HDMI 1.4 table 5-2): video CTL0 = 1; data island CTL0 = CTL2 = 1
            control_data <= {1'b0, isl_preamble && !video_preamble, 1'b0, video_preamble || isl_preamble, vs, hs};
            // Channel 0: HSYNC, VSYNC, header bit, and 0 only in the first clock of the island
            island_data  <= {packet_data[8:1], !isl_first, packet_data[0], vs, hs};
        end
    end

    hdlutil_tmds_channel #(.CN(0)) u_ch0 (.clk_pixel(clk_pixel), .video_data(video_data[7:0]),   .data_island_data(island_data[3:0]),  .control_data(control_data[1:0]), .mode(mode), .tmds(tmds_b));
    hdlutil_tmds_channel #(.CN(1)) u_ch1 (.clk_pixel(clk_pixel), .video_data(video_data[15:8]),  .data_island_data(island_data[7:4]),  .control_data(control_data[3:2]), .mode(mode), .tmds(tmds_g));
    hdlutil_tmds_channel #(.CN(2)) u_ch2 (.clk_pixel(clk_pixel), .video_data(video_data[23:16]), .data_island_data(island_data[11:8]), .control_data(control_data[5:4]), .mode(mode), .tmds(tmds_r));

endmodule

`default_nettype wire
