// Implementation of HDMI packet ECC calculation.
// Copyright (c) 2019 Sameer Puri https://github.com/sameer
// SPDX-License-Identifier: MIT  (see LICENSE-MIT in this folder)
//
// From hdl-util/hdmi src/packet_assembler.sv, commit 517e21413d90affef34584c535e366be85a6b4cb.
// Converted to Verilog-2005 for papilio_wishbone_hdmi: sub[3:0] is one 224-bit vector {sub3, sub2, sub1, sub0}; logic unchanged.

module hdlutil_packet_assembler (
    input  wire         clk_pixel,
    input  wire         reset,
    input  wire         data_island_period,
    input  wire [23:0]  header, // See Table 5-8 Packet Types
    input  wire [223:0] sub,    // {sub3, sub2, sub1, sub0}, 56 bits each
    output wire [8:0]   packet_data, // See Figure 5-4 Data Island Packet and ECC Structure
    output reg  [4:0]   counter
);
initial counter = 5'd0;

// 32 pixel wrap-around counter. See Section 5.2.3.4 for further information.
always @(posedge clk_pixel)
begin
    if (reset)
        counter <= 5'd0;
    else if (data_island_period)
        counter <= counter + 5'd1;
end
// BCH packets 0 to 3 are transferred two bits at a time, see Section 5.2.3.4 for further information.
wire [5:0] counter_t2 = {counter, 1'b0};
wire [5:0] counter_t2_p1 = {counter, 1'b1};

// See Figure 5-5 Error Correction Code generator. Generalization of a CRC with binary BCH.
// See https://web.archive.org/web/20190520020602/http://hamsterworks.co.nz/mediawiki/index.php/Minimal_HDMI#Computing_the_ECC for an explanation of the implementation.
// See https://en.wikipedia.org/wiki/BCH_code#Systematic_encoding:_The_message_as_a_prefix for further information.
function [7:0] next_ecc;
    input [7:0] ecc;
    input       next_bch_bit;
    begin
        next_ecc = (ecc >> 1) ^ ((ecc[0] ^ next_bch_bit) ? 8'b10000011 : 8'd0);
    end
endfunction

genvar i;
generate
    // The parity needs to be calculated 2 bits at a time for blocks 0 to 3.
    // There's 56 bits being sent 2 bits at a time over TMDS channels 1 & 2, so the parity bits wouldn't be ready in time otherwise.
    for (i = 0; i < 4; i = i + 1)
    begin: block
        reg  [7:0]  parity;
        wire [63:0] bch = {parity, sub[i*56 +: 56]};
        wire        bit0 = bch[counter_t2];
        wire        bit1 = bch[counter_t2_p1];
        assign packet_data[1 + i] = bit0;
        assign packet_data[5 + i] = bit1;
        initial parity = 8'd0;
        always @(posedge clk_pixel)
        begin
            if (reset || !data_island_period || counter == 5'd31)
                parity <= 8'd0;      // Reset ECC for next packet
            else if (counter < 5'd28) // Compute ECC only on subpacket data, not on itself
                parity <= next_ecc(next_ecc(parity, bit0), bit1);
        end
    end
endgenerate

reg  [7:0]  parity4;
wire [31:0] bch4 = {parity4, header};
assign packet_data[0] = bch4[counter];
initial parity4 = 8'd0;
always @(posedge clk_pixel)
begin
    if (reset || !data_island_period || counter == 5'd31)
        parity4 <= 8'd0;
    else if (counter < 5'd24) // Header only has 24 bits, whereas subpackets have 56 and 56 / 2 = 28.
        parity4 <= next_ecc(parity4, bch4[counter]);
end

endmodule
