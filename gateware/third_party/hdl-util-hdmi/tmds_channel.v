// Implementation of HDMI Spec v1.4a Section 5.4: Encoding, 5.2.2.1: Video Guard Band, 5.2.3.3: Data Island Guard Bands.
// Copyright (c) 2019 Sameer Puri https://github.com/sameer
// SPDX-License-Identifier: MIT  (see LICENSE-MIT in this folder)
//
// From hdl-util/hdmi src/tmds_channel.sv, commit 517e21413d90affef34584c535e366be85a6b4cb.
// Converted to Verilog-2005 for papilio_wishbone_hdmi: types and loops only, logic unchanged.

module hdlutil_tmds_channel
#(
    // TMDS Channel number.
    // There are only 3 possible channel numbers in HDMI 1.4a: 0, 1, 2.
    parameter CN = 0
)
(
    input  wire       clk_pixel,
    input  wire [7:0] video_data,
    input  wire [3:0] data_island_data,
    input  wire [1:0] control_data,
    input  wire [2:0] mode,  // Mode select (0 = control, 1 = video, 2 = video guard, 3 = island, 4 = island guard)
    output reg  [9:0] tmds
);
initial tmds = 10'b1101010100;

// See Section 5.4.4.1
// Below is a direct implementation of Figure 5-7, using the same variable names.

reg signed [4:0] acc;
initial acc = 5'sd0;

reg [8:0] q_m;
reg [9:0] q_out;
wire [9:0] video_coding = q_out;

reg [3:0] N1D;
reg [3:0] N1q_m07_count;
reg signed [4:0] N1q_m07;
reg signed [4:0] N0q_m07;
reg signed [4:0] acc_add;
integer i;

always @*
begin
    N1D = {3'd0, video_data[0]} + {3'd0, video_data[1]} + {3'd0, video_data[2]} + {3'd0, video_data[3]}
        + {3'd0, video_data[4]} + {3'd0, video_data[5]} + {3'd0, video_data[6]} + {3'd0, video_data[7]};
    q_m[0] = video_data[0];
    if (N1D > 4'd4 || (N1D == 4'd4 && video_data[0] == 1'd0))
    begin
        for (i = 0; i < 7; i = i + 1)
            q_m[i + 1] = q_m[i] ~^ video_data[i + 1];
        q_m[8] = 1'b0;
    end
    else
    begin
        for (i = 0; i < 7; i = i + 1)
            q_m[i + 1] = q_m[i] ^ video_data[i + 1];
        q_m[8] = 1'b1;
    end
end

always @*
begin
    N1q_m07_count = {3'd0, q_m[0]} + {3'd0, q_m[1]} + {3'd0, q_m[2]} + {3'd0, q_m[3]}
                  + {3'd0, q_m[4]} + {3'd0, q_m[5]} + {3'd0, q_m[6]} + {3'd0, q_m[7]};
    N1q_m07 = $signed({1'b0, N1q_m07_count});
    N0q_m07 = 5'sd8 - N1q_m07;
end

always @*
begin
    if (acc == 5'sd0 || (N1q_m07 == N0q_m07))
    begin
        if (q_m[8])
        begin
            acc_add = N1q_m07 - N0q_m07;
            q_out = {~q_m[8], q_m[8], q_m[7:0]};
        end
        else
        begin
            acc_add = N0q_m07 - N1q_m07;
            q_out = {~q_m[8], q_m[8], ~q_m[7:0]};
        end
    end
    else
    begin
        if ((acc > 5'sd0 && N1q_m07 > N0q_m07) || (acc < 5'sd0 && N1q_m07 < N0q_m07))
        begin
            q_out = {1'b1, q_m[8], ~q_m[7:0]};
            acc_add = (N0q_m07 - N1q_m07) + (q_m[8] ? 5'sd2 : 5'sd0);
        end
        else
        begin
            q_out = {1'b0, q_m[8], q_m[7:0]};
            acc_add = (N1q_m07 - N0q_m07) - (~q_m[8] ? 5'sd2 : 5'sd0);
        end
    end
end

always @(posedge clk_pixel) acc <= mode != 3'd1 ? 5'sd0 : acc + acc_add;

// See Section 5.4.2
reg [9:0] control_coding;
always @*
begin
    case (control_data)
        2'b00: control_coding = 10'b1101010100;
        2'b01: control_coding = 10'b0010101011;
        2'b10: control_coding = 10'b0101010100;
        default: control_coding = 10'b1010101011;
    endcase
end

// See Section 5.4.3
reg [9:0] terc4_coding;
always @*
begin
    case (data_island_data)
        4'b0000 : terc4_coding = 10'b1010011100;
        4'b0001 : terc4_coding = 10'b1001100011;
        4'b0010 : terc4_coding = 10'b1011100100;
        4'b0011 : terc4_coding = 10'b1011100010;
        4'b0100 : terc4_coding = 10'b0101110001;
        4'b0101 : terc4_coding = 10'b0100011110;
        4'b0110 : terc4_coding = 10'b0110001110;
        4'b0111 : terc4_coding = 10'b0100111100;
        4'b1000 : terc4_coding = 10'b1011001100;
        4'b1001 : terc4_coding = 10'b0100111001;
        4'b1010 : terc4_coding = 10'b0110011100;
        4'b1011 : terc4_coding = 10'b1011000110;
        4'b1100 : terc4_coding = 10'b1010001110;
        4'b1101 : terc4_coding = 10'b1001110001;
        4'b1110 : terc4_coding = 10'b0101100011;
        default : terc4_coding = 10'b1011000011;
    endcase
end

// See Section 5.2.2.1
wire [9:0] video_guard_band = (CN == 0 || CN == 2) ? 10'b1011001100 : 10'b0100110011;

// See Section 5.2.3.3
wire [9:0] data_guard_band = (CN == 1 || CN == 2) ? 10'b0100110011
    : control_data == 2'b00 ? 10'b1010001110
    : control_data == 2'b01 ? 10'b1001110001
    : control_data == 2'b10 ? 10'b0101100011
    : 10'b1011000011;

// Apply selected mode.
always @(posedge clk_pixel)
begin
    case (mode)
        3'd0: tmds <= control_coding;
        3'd1: tmds <= video_coding;
        3'd2: tmds <= video_guard_band;
        3'd3: tmds <= terc4_coding;
        3'd4: tmds <= data_guard_band;
        default: tmds <= control_coding;
    endcase
end

endmodule
