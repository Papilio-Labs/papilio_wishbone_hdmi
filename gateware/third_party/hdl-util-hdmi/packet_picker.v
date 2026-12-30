// Implementation of HDMI packet choice logic.
// Copyright (c) 2019 Sameer Puri https://github.com/sameer
// SPDX-License-Identifier: MIT  (see LICENSE-MIT in this folder)
//
// From hdl-util/hdmi src/packet_picker.sv, commit 517e21413d90affef34584c535e366be85a6b4cb.
// Converted to Verilog-2005 for papilio_wishbone_hdmi: changes besides the types:
//   - samples arrive as a strobe that is already in the pixel clock domain (sample_valid), so upstream's audio clock
//     synchroniser is gone;
//   - ACR packets have fixed N and CTS and are sent every CTS pixel clocks;
//   - 'pick' chooses the next packet and 'load' moves it to the output registers, which keeps the long path from the
//     packet type to the output out of the BCH/TERC4 logic;
//   - the AVI InfoFrame says full-range RGB (RGB_QUANTIZATION_RANGE);
//   - NULL packets are all 0 instead of X; status outputs were added.
// The priority is upstream's: ACR, audio samples, audio InfoFrame, AVI, SPD, NULL.

module hdlutil_packet_picker
#(
    parameter [6:0] VIDEO_ID_CODE = 7'd4,
    parameter [0:0] IT_CONTENT = 1'b1,
    parameter [1:0] PICTURE_ASPECT_RATIO = 2'b10,    // 01 = 4:3, 10 = 16:9
    parameter [1:0] RGB_QUANTIZATION_RANGE = 2'b10,  // 10 = full range, 0-255 (00 would mean limited range for CE formats)
    parameter [3:0] SAMPLING_FREQUENCY = 4'b0010,    // IEC 60958-3 code, 0010 = 48 kHz
    parameter [3:0] WORD_LENGTH = 4'b0010,           // IEC 60958-3 code, 0010 = 16 bits
    parameter [19:0] N = 20'd6144,
    parameter [19:0] CTS = 20'd74250,
    parameter [8*8-1:0] VENDOR_NAME = 0,
    parameter [8*16-1:0] PRODUCT_DESCRIPTION = 0,
    parameter [7:0] SOURCE_DEVICE_INFORMATION = 0
)
(
    input  wire         clk_pixel,
    input  wire         reset,
    input  wire         video_field_end,  // one clock per field, outside the data islands
    input  wire         pick,             // choose the next packet (at least 2 clocks before load)
    input  wire         load,             // the chosen packet goes to header/sub
    input  wire         sample_valid,     // one clock per stereo sample
    input  wire [15:0]  sample_l,
    input  wire [15:0]  sample_r,
    output reg  [23:0]  header,
    output reg  [223:0] sub,
    output reg          samples_sent      // one clock per audio sample packet (4 samples) loaded
);

// Audio clock regeneration: one packet every CTS pixel clocks (= N / 128 samples)
reg [19:0] acr_counter;
reg        acr_pending;

// Two buffers of 4 stereo samples: one fills while the other one waits for its packet
reg [31:0] buffer0 [0:3];
reg [31:0] buffer1 [0:3];
reg        sample_buffer_current;
reg [1:0]  sample_index;
reg        sample_buffer_ready;

localparam [2:0] P_NULL = 3'd0, P_ACR = 3'd1, P_AUDIO = 3'd2, P_AVI = 3'd3, P_SPD = 3'd4, P_AUDIO_INFO = 3'd5;
reg [2:0] packet_type;

always @(posedge clk_pixel)
    if (sample_valid)
    begin
        if (sample_buffer_current) buffer1[sample_index] <= {sample_r, sample_l};
        else                       buffer0[sample_index] <= {sample_r, sample_l};
    end

wire [191:0] audio_sample_word;
genvar i;
generate
    for (i = 0; i < 4; i = i + 1)
    begin: packet_samples
        wire [31:0] s = sample_buffer_current ? buffer0[i] : buffer1[i];
        assign audio_sample_word[i*48 +: 48] = {s[31:16], 8'd0, s[15:0], 8'd0};
    end
endgenerate

reg [7:0] frame_counter; // Keep track of current IEC 60958 frame

wire [23:0]  acr_header, audio_header, avi_header, spd_header, audio_info_header;
wire [223:0] acr_sub, audio_sub, avi_sub, spd_sub, audio_info_sub;

hdlutil_audio_clock_regeneration_packet #(.N(N), .CTS(CTS)) audio_clock_regeneration_packet (.header(acr_header), .sub(acr_sub));

hdlutil_audio_sample_packet #(.SAMPLING_FREQUENCY(SAMPLING_FREQUENCY), .WORD_LENGTH(WORD_LENGTH)) audio_sample_packet (
    .frame_counter(frame_counter), .valid_bit(8'd0), .user_data_bit(8'd0),
    .audio_sample_word(audio_sample_word), .audio_sample_word_present(4'b1111),
    .header(audio_header), .sub(audio_sub));

hdlutil_auxiliary_video_information_info_frame #(.VIDEO_ID_CODE(VIDEO_ID_CODE), .IT_CONTENT(IT_CONTENT), .PICTURE_ASPECT_RATIO(PICTURE_ASPECT_RATIO), .RGB_QUANTIZATION_RANGE(RGB_QUANTIZATION_RANGE))
    auxiliary_video_information_info_frame (.header(avi_header), .sub(avi_sub));

hdlutil_source_product_description_info_frame #(.VENDOR_NAME(VENDOR_NAME), .PRODUCT_DESCRIPTION(PRODUCT_DESCRIPTION), .SOURCE_DEVICE_INFORMATION(SOURCE_DEVICE_INFORMATION))
    source_product_description_info_frame (.header(spd_header), .sub(spd_sub));

hdlutil_audio_info_frame audio_info_frame (.header(audio_info_header), .sub(audio_info_sub));

// "A Source shall always transmit... [an InfoFrame] at least once per two Video Fields"
reg audio_info_frame_sent;
reg auxiliary_video_information_info_frame_sent;
reg source_product_description_info_frame_sent;

always @(posedge clk_pixel)
begin
    if (reset)
    begin
        acr_counter <= 20'd0;
        acr_pending <= 1'b0;
        sample_buffer_current <= 1'b0;
        sample_index <= 2'd0;
        sample_buffer_ready <= 1'b0;
        packet_type <= P_NULL;
        frame_counter <= 8'd0;
        header <= 24'd0;
        sub <= 224'd0;
        samples_sent <= 1'b0;
        audio_info_frame_sent <= 1'b0;
        auxiliary_video_information_info_frame_sent <= 1'b0;
        source_product_description_info_frame_sent <= 1'b0;
    end
    else
    begin
        samples_sent <= 1'b0;

        if (video_field_end)
        begin
            audio_info_frame_sent <= 1'b0;
            auxiliary_video_information_info_frame_sent <= 1'b0;
            source_product_description_info_frame_sent <= 1'b0;
        end

        if (pick)
        begin
            if (acr_pending)
            begin
                packet_type <= P_ACR;
                acr_pending <= 1'b0;
            end
            else if (sample_buffer_ready)
            begin
                packet_type <= P_AUDIO;
                sample_buffer_ready <= 1'b0;
            end
            else if (!audio_info_frame_sent)
            begin
                packet_type <= P_AUDIO_INFO;
                audio_info_frame_sent <= 1'b1;
            end
            else if (!auxiliary_video_information_info_frame_sent)
            begin
                packet_type <= P_AVI;
                auxiliary_video_information_info_frame_sent <= 1'b1;
            end
            else if (!source_product_description_info_frame_sent)
            begin
                packet_type <= P_SPD;
                source_product_description_info_frame_sent <= 1'b1;
            end
            else
                packet_type <= P_NULL;
        end

        if (load)
        begin
            case (packet_type)
                P_ACR:        begin header <= acr_header;        sub <= acr_sub;        end
                P_AUDIO:      begin header <= audio_header;      sub <= audio_sub;      end
                P_AVI:        begin header <= avi_header;        sub <= avi_sub;        end
                P_SPD:        begin header <= spd_header;        sub <= spd_sub;        end
                P_AUDIO_INFO: begin header <= audio_info_header; sub <= audio_info_sub; end
                default:      begin header <= 24'd0;             sub <= 224'd0;         end
            endcase
            if (packet_type == P_AUDIO)
            begin
                samples_sent <= 1'b1;
                frame_counter <= (frame_counter == 8'd188) ? 8'd0 : frame_counter + 8'd4;
            end
            packet_type <= P_NULL;
        end

        // After pick/load: a new event in the same clock wins over the clear above
        if (acr_counter == CTS - 20'd1)
        begin
            acr_counter <= 20'd0;
            acr_pending <= 1'b1;
        end
        else
            acr_counter <= acr_counter + 20'd1;

        if (sample_valid)
        begin
            sample_index <= sample_index + 2'd1;
            if (sample_index == 2'd3)
            begin
                sample_buffer_ready <= 1'b1;
                sample_buffer_current <= !sample_buffer_current;
            end
        end
    end
end

endmodule
