// Implementation of HDMI audio sample packet
// Copyright (c) 2019 Sameer Puri https://github.com/sameer
// SPDX-License-Identifier: MIT  (see LICENSE-MIT in this folder)
//
// From hdl-util/hdmi src/audio_sample_packet.sv, commit 517e21413d90affef34584c535e366be85a6b4cb.
// Converted to Verilog-2005 for papilio_wishbone_hdmi: array ports are flat vectors.
// Header bits of absent samples and their subpackets are 0 instead of X; layout and channel status unchanged.

// Unless otherwise specified, all "See X" references will refer to the HDMI v1.4a specification.

// See Section 5.3.4
// 2-channel L-PCM or IEC 61937 audio in IEC 60958 frames with consumer grade IEC 60958-3.
module hdlutil_audio_sample_packet
#(
    // A thorough explanation of the below parameters can be found in IEC 60958-3 5.2, 5.3.

    // 0 = Consumer, 1 = Professional
    parameter [0:0] GRADE = 1'b0,

    // 0 = LPCM, 1 = IEC 61937 compressed
    parameter [0:0] SAMPLE_WORD_TYPE = 1'b0,

    // 0 = asserted, 1 = not asserted
    parameter [0:0] COPYRIGHT_NOT_ASSERTED = 1'b1,

    // 000 = no pre-emphasis, 001 = 50us/15us pre-emphasis
    parameter [2:0] PRE_EMPHASIS = 3'b000,

    // Only one valid value
    parameter [1:0] MODE = 2'b00,

    // Set to all 0s for general device.
    parameter [7:0] CATEGORY_CODE = 8'd0,

    // 0 = "Do no take into account"
    parameter [3:0] SOURCE_NUMBER = 4'd0,

    // 0000 = 44.1 kHz, 0010 = 48 kHz
    parameter [3:0] SAMPLING_FREQUENCY = 4'b0000,

    // Normal accuracy: +/- 1000 * 10E-6 (00), High accuracy +/- 50 * 10E-6 (01)
    parameter [1:0] CLOCK_ACCURACY = 2'b00,

    // 3-bit representation of the number of bits to subtract (except 101 is actually subtract 0) with LSB first, followed by maxmium length of 20 bits (0) or 24 bits (1)
    parameter [3:0] WORD_LENGTH = 4'd0,

    // Frequency prior to conversion in a consumer playback system. 0000 = not indicated.
    parameter [3:0] ORIGINAL_SAMPLING_FREQUENCY = 4'b0000,

    // 2-channel = 0, >= 3-channel = 1
    parameter [0:0] LAYOUT = 1'b0
)
(
    input  wire [7:0]   frame_counter,
    // See IEC 60958-1 4.4 and Annex A. 0 indicates the signal is suitable for decoding to an analog audio signal.
    input  wire [7:0]   valid_bit,     // {s3 R, s3 L, ... s0 R, s0 L}
    // See IEC 60958-3 Section 6. 0 indicates that no user data is being sent
    input  wire [7:0]   user_data_bit, // {s3 R, s3 L, ... s0 R, s0 L}
    input  wire [191:0] audio_sample_word, // {s3 R, s3 L, ... s0 R, s0 L}, 24 bits each
    input  wire [3:0]   audio_sample_word_present,
    output wire [23:0]  header,
    output wire [223:0] sub
);

// Left/right channel for stereo audio
localparam [3:0] CHANNEL_LEFT = 4'd1;
localparam [3:0] CHANNEL_RIGHT = 4'd2;

localparam [7:0] CHANNEL_STATUS_LENGTH = 8'd192;
// See IEC 60958-1 5.1, Table 2
wire [191:0] channel_status_left  = {152'd0, ORIGINAL_SAMPLING_FREQUENCY, WORD_LENGTH, 2'b00, CLOCK_ACCURACY, SAMPLING_FREQUENCY, CHANNEL_LEFT, SOURCE_NUMBER, CATEGORY_CODE, MODE, PRE_EMPHASIS, COPYRIGHT_NOT_ASSERTED, SAMPLE_WORD_TYPE, GRADE};
wire [191:0] channel_status_right = {152'd0, ORIGINAL_SAMPLING_FREQUENCY, WORD_LENGTH, 2'b00, CLOCK_ACCURACY, SAMPLING_FREQUENCY, CHANNEL_RIGHT, SOURCE_NUMBER, CATEGORY_CODE, MODE, PRE_EMPHASIS, COPYRIGHT_NOT_ASSERTED, SAMPLE_WORD_TYPE, GRADE};

// See HDMI 1.4a Table 5-12: Audio Sample Packet Header.
assign header[19:12] = {4'b0000, {3'b000, LAYOUT}};
assign header[7:0] = 8'd2;

genvar i;
generate
    for (i = 0; i < 4; i = i + 1)
    begin: sample_based_assign
        wire [8:0]  frame_sum = {1'b0, frame_counter} + i;
        wire [7:0]  aligned_frame_counter = (frame_sum >= {1'b0, CHANNEL_STATUS_LENGTH}) ? frame_sum[7:0] - CHANNEL_STATUS_LENGTH : frame_sum[7:0];
        wire [23:0] left  = audio_sample_word[i*48 +: 24];
        wire [23:0] right = audio_sample_word[i*48 + 24 +: 24];
        wire        cs_left  = channel_status_left[aligned_frame_counter];
        wire        cs_right = channel_status_right[aligned_frame_counter];
        wire        parity_left  = ^{cs_left,  user_data_bit[i*2],     valid_bit[i*2],     left};
        wire        parity_right = ^{cs_right, user_data_bit[i*2 + 1], valid_bit[i*2 + 1], right};
        assign header[20 + i] = aligned_frame_counter == 8'd0 && audio_sample_word_present[i];
        assign header[8 + i] = audio_sample_word_present[i];
        // See HDMI 1.4a Table 5-13: Audio Sample Subpacket.
        assign sub[i*56 +: 56] = audio_sample_word_present[i]
            ? {parity_right, cs_right, user_data_bit[i*2 + 1], valid_bit[i*2 + 1],
               parity_left,  cs_left,  user_data_bit[i*2],     valid_bit[i*2], right, left}
            : 56'd0;
    end
endgenerate

endmodule
