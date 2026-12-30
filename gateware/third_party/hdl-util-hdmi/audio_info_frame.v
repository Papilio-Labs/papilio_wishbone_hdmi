// Implementation of HDMI audio info frame
// Copyright (c) 2019 Sameer Puri https://github.com/sameer
// SPDX-License-Identifier: MIT  (see LICENSE-MIT in this folder)
//
// From hdl-util/hdmi src/audio_info_frame.sv, commit 517e21413d90affef34584c535e366be85a6b4cb.
// Converted to Verilog-2005 for papilio_wishbone_hdmi: packet_bytes and sub are flat vectors; contents unchanged.

// See Section 8.2.2
module hdlutil_audio_info_frame
#(
    parameter [2:0] AUDIO_CHANNEL_COUNT = 3'd1, // 2 channels. See CEA-861-D table 17 for details.
    parameter [7:0] CHANNEL_ALLOCATION = 8'h00, // Channel 0 = Front Left, Channel 1 = Front Right (0-indexed)
    parameter [0:0] DOWN_MIX_INHIBITED = 1'b0, // Permitted or no information about any assertion of this. The DM_INH field is to be set only for DVD-Audio applications.
    parameter [3:0] LEVEL_SHIFT_VALUE = 4'd0, // 4-bit unsigned number from 0dB up to 15dB, used for downmixing.
    parameter [1:0] LOW_FREQUENCY_EFFECTS_PLAYBACK_LEVEL = 2'b00 // No information, LFE = bass-only info < 120Hz, used in Dolby Surround.
)
(
    output wire [23:0]  header,
    output wire [223:0] sub
);

// NOTE-HDMI requires the coding type, sample size and sample frequency fields to be set to 0 ("Refer to Stream Header") as these items are carried in the audio stream
localparam [3:0] AUDIO_CODING_TYPE = 4'd0; // Refer to stream header.
localparam [2:0] SAMPLING_FREQUENCY = 3'd0; // Refer to stream header.
localparam [1:0] SAMPLE_SIZE = 2'd0; // Refer to stream header.

localparam [4:0] LENGTH = 5'd10;
localparam [7:0] VERSION = 8'd1;
localparam [6:0] TYPE = 7'd4;

assign header = {{3'b0, LENGTH}, VERSION, {1'b1, TYPE}};

wire [7:0] pb1 = {AUDIO_CODING_TYPE, 1'b0, AUDIO_CHANNEL_COUNT};
wire [7:0] pb2 = {3'd0, SAMPLING_FREQUENCY, SAMPLE_SIZE};
wire [7:0] pb3 = 8'd0;
wire [7:0] pb4 = CHANNEL_ALLOCATION;
wire [7:0] pb5 = {DOWN_MIX_INHIBITED, LEVEL_SHIFT_VALUE, 1'b0, LOW_FREQUENCY_EFFECTS_PLAYBACK_LEVEL};
wire [7:0] pb0 = 8'd1 + ~(header[23:16] + header[15:8] + header[7:0] + pb5 + pb4 + pb3 + pb2 + pb1);

// PB0 is the lowest byte: PB0-PB6 = sub0, PB7-13 = sub1, PB14-20 = sub2, PB21-27 = sub3
assign sub = {176'd0, pb5, pb4, pb3, pb2, pb1, pb0};

endmodule
