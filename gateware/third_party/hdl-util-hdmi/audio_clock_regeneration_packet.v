// Implementation of HDMI audio clock regeneration packet
// Copyright (c) 2019 Sameer Puri https://github.com/sameer
// SPDX-License-Identifier: MIT  (see LICENSE-MIT in this folder)
//
// From hdl-util/hdmi src/audio_clock_regeneration_packet.sv, commit 517e21413d90affef34584c535e366be85a6b4cb.
// Converted to Verilog-2005 for papilio_wishbone_hdmi: N and CTS are fixed parameters.
// Upstream measures CTS against a 48 kHz audio clock; here the samples come as strobes and the audio rate is derived
// from the same crystal as the pixel clock, so CTS is a constant and only the packet layout is kept.

// See HDMI 1.4b Section 5.3.3
module hdlutil_audio_clock_regeneration_packet
#(
    parameter [19:0] N = 20'd6144,
    parameter [19:0] CTS = 20'd74250
)
(
    output wire [23:0]  header,
    output wire [223:0] sub
);

// "An HDMI Sink shall ignore bytes HB1 and HB2 of the Audio Clock Regeneration Packet header."
assign header = {8'd0, 8'd0, 8'd1};

// "The four Subpackets each contain the same Audio Clock regeneration Subpacket."
assign sub = {4{N[7:0], N[15:8], {4'd0, N[19:16]}, CTS[7:0], CTS[15:8], {4'd0, CTS[19:16]}, 8'd0}};

endmodule
