// Implementation of HDMI SPD InfoFrame packet.
// Copyright (c) 2019 Sameer Puri https://github.com/sameer
// SPDX-License-Identifier: MIT  (see LICENSE-MIT in this folder)
//
// From hdl-util/hdmi src/source_product_description_info_frame.sv, commit 517e21413d90affef34584c535e366be85a6b4cb.
// Converted to Verilog-2005 for papilio_wishbone_hdmi: packet_bytes and sub are flat vectors.
// Upstream turns ASCII '0' into NUL; dropped here, pad the names with 8'd0 instead.

// See CEA-861-D Section 6.5 page 72 (84 in PDF)
module hdlutil_source_product_description_info_frame
#(
    parameter [8*8-1:0]  VENDOR_NAME = 0,         // first character in the top byte, pad the end with 8'd0
    parameter [8*16-1:0] PRODUCT_DESCRIPTION = 0, // same
    parameter [7:0]      SOURCE_DEVICE_INFORMATION = 0
)
(
    output wire [23:0]  header,
    output reg  [223:0] sub
);

localparam [4:0] LENGTH = 5'd25;
localparam [7:0] VERSION = 8'd1;
localparam [6:0] TYPE = 7'd3;

assign header = {{3'b0, LENGTH}, VERSION, {1'b1, TYPE}};

// PB0 is the lowest byte: PB0-PB6 = sub0, PB7-13 = sub1, PB14-20 = sub2, PB21-27 = sub3
integer i;
reg [7:0] sum;
always @*
begin
    sub = 224'd0;
    for (i = 0; i < 8; i = i + 1)
        sub[(1 + i)*8 +: 8] = VENDOR_NAME[(7 - i)*8 +: 8];
    for (i = 0; i < 16; i = i + 1)
        sub[(9 + i)*8 +: 8] = PRODUCT_DESCRIPTION[(15 - i)*8 +: 8];
    sub[25*8 +: 8] = SOURCE_DEVICE_INFORMATION;
    sum = header[23:16] + header[15:8] + header[7:0];
    for (i = 1; i < 26; i = i + 1)
        sum = sum + sub[i*8 +: 8];
    sub[7:0] = 8'd1 + ~sum;
end

endmodule
