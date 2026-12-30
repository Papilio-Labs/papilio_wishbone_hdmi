// Implementation of HDMI Auxiliary Video InfoFrame packet.
// Copyright (c) 2019 Sameer Puri https://github.com/sameer
// SPDX-License-Identifier: MIT  (see LICENSE-MIT in this folder)
//
// From hdl-util/hdmi src/auxiliary_video_information_info_frame.sv, commit 517e21413d90affef34584c535e366be85a6b4cb.
// Converted to Verilog-2005 for papilio_wishbone_hdmi: packet_bytes and sub are flat vectors; the bar data (BAR_INFO != 0) is left out.

// See Section 8.2.1
module hdlutil_auxiliary_video_information_info_frame
#(
    parameter [1:0] VIDEO_FORMAT = 2'b00, // 00 = RGB, 01 = YCbCr 4:2:2, 10 = YCbCr 4:4:4
    parameter [0:0] ACTIVE_FORMAT_INFO_PRESENT = 1'b0, // Not valid
    parameter [1:0] SCAN_INFO = 2'b00, // No data
    parameter [1:0] COLORIMETRY = 2'b00, // No data
    parameter [1:0] PICTURE_ASPECT_RATIO = 2'b00, // No data, See CEA-CEB16 for more information about Active Format Description processing.
    parameter [3:0] ACTIVE_FORMAT_ASPECT_RATIO = 4'b1000, // Not valid unless ACTIVE_FORMAT_INFO_PRESENT = 1'b1, then Same as picture aspect ratio
    parameter [0:0] IT_CONTENT = 1'b0, //  The IT content bit indicates when picture content is composed according to common IT practice (i.e. without regard to Nyquist criterion) and is unsuitable for analog reconstruction or filtering. When the IT content bit is set to 1, downstream processors should pass pixel data unfiltered and without analog reconstruction.
    parameter [2:0] EXTENDED_COLORIMETRY = 3'b000, // Not valid unless COLORIMETRY = 2'b11.
    parameter [1:0] RGB_QUANTIZATION_RANGE = 2'b00, // Default. By default, RGB pixel data values should be assumed to have the limited range when receiving a CE video format, and the full range when receiving an IT format.
    parameter [1:0] NON_UNIFORM_PICTURE_SCALING = 2'b00, // None.
    parameter [6:0] VIDEO_ID_CODE = 7'd4,
    parameter [1:0] YCC_QUANTIZATION_RANGE = 2'b00, // 00 = Limited, 01 = Full
    parameter [1:0] CONTENT_TYPE = 2'b00, // No data, becomes Graphics if IT_CONTENT = 1'b1.
    parameter [3:0] PIXEL_REPETITION = 4'b0000 // None
)
(
    output wire [23:0]  header,
    output wire [223:0] sub
);

localparam [4:0] LENGTH = 5'd13;
localparam [7:0] VERSION = 8'd2;
localparam [6:0] TYPE = 7'd2;
localparam [1:0] BAR_INFO = 2'b00; // Not valid

assign header = {{3'b0, LENGTH}, VERSION, {1'b1, TYPE}};

wire [7:0] pb1 = {1'b0, VIDEO_FORMAT, ACTIVE_FORMAT_INFO_PRESENT, BAR_INFO, SCAN_INFO};
wire [7:0] pb2 = {COLORIMETRY, PICTURE_ASPECT_RATIO, ACTIVE_FORMAT_ASPECT_RATIO};
wire [7:0] pb3 = {IT_CONTENT, EXTENDED_COLORIMETRY, RGB_QUANTIZATION_RANGE, NON_UNIFORM_PICTURE_SCALING};
wire [7:0] pb4 = {1'b0, VIDEO_ID_CODE};
wire [7:0] pb5 = {YCC_QUANTIZATION_RANGE, CONTENT_TYPE, PIXEL_REPETITION};
wire [7:0] pb0 = 8'd1 + ~(header[23:16] + header[15:8] + header[7:0] + pb5 + pb4 + pb3 + pb2 + pb1);

// PB0 is the lowest byte: PB0-PB6 = sub0, PB7-13 = sub1, PB14-20 = sub2, PB21-27 = sub3. PB6-PB13 (bars) are 0.
assign sub = {176'd0, pb5, pb4, pb3, pb2, pb1, pb0};

endmodule
