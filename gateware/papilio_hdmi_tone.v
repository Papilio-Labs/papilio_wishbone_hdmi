// papilio_hdmi_tone.v - 1 kHz test tone for the HDMI audio input
// SPDX-License-Identifier: MIT
//
// 48 kHz sample strobes made from the system clock and a 48-step sine: exactly 1 kHz, peak 8231 (-12 dBFS), the same
// on both channels. Connect it to the pcm_* ports of papilio_hdmi_wb to check a monitor or a new design.

`default_nettype none

module papilio_hdmi_tone #(
    parameter integer CLK_HZ      = 27000000,
    parameter integer SAMPLE_RATE = 48000
) (
    input  wire               clk,
    input  wire               rst,
    output reg  signed [15:0] pcm_l,
    output reg  signed [15:0] pcm_r,
    output reg                pcm_valid
);
    // Fractional divider: SAMPLE_RATE strobes per CLK_HZ clocks, exact on average
    reg [31:0] acc;
    wire       wrap = acc >= CLK_HZ - SAMPLE_RATE;

    reg  [5:0] step;                                    // 0..47
    wire       negative = step >= 6'd24;
    wire [5:0] half     = negative ? step - 6'd24 : step;           // 0..23
    wire [3:0] idx      = (half > 6'd12) ? 6'd24 - half : half;     // 0..12
    reg  [13:0] quarter;
    always @*
        case (idx)
            4'd0: quarter = 14'd0;
            4'd1: quarter = 14'd1074;
            4'd2: quarter = 14'd2130;
            4'd3: quarter = 14'd3150;
            4'd4: quarter = 14'd4115;
            4'd5: quarter = 14'd5011;
            4'd6: quarter = 14'd5820;
            4'd7: quarter = 14'd6530;
            4'd8: quarter = 14'd7128;
            4'd9: quarter = 14'd7604;
            4'd10: quarter = 14'd7951;
            4'd11: quarter = 14'd8161;
            default: quarter = 14'd8231;
        endcase
    wire signed [15:0] sine = negative ? -$signed({2'b00, quarter}) : $signed({2'b00, quarter});

    always @(posedge clk) begin
        if (rst) begin
            acc       <= 32'd0;
            step      <= 6'd0;
            pcm_l     <= 16'sd0;
            pcm_r     <= 16'sd0;
            pcm_valid <= 1'b0;
        end else begin
            acc       <= wrap ? acc - (CLK_HZ - SAMPLE_RATE) : acc + SAMPLE_RATE;
            pcm_valid <= wrap;
            if (wrap) begin
                pcm_l <= sine;
                pcm_r <= sine;
                step  <= (step == 6'd47) ? 6'd0 : step + 6'd1;
            end
        end
    end
endmodule

`default_nettype wire
