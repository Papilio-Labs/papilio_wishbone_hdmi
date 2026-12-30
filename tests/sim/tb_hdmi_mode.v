`timescale 1ps/1ps
// Without audio (ENABLE_AUDIO = 0) the stream is HDMI by default and DVI with HDMI_MODE = 0. Guard bands are the
// words 10'h133 on the red and green channels while the picture is not active; the DVI encoder never makes them there.
// Some HDMI capture devices lock onto DVI on only a few loads of a bitstream, so the default has to be HDMI.
module tb_hdmi_mode;
  reg clk=0; always #18518.5 clk=~clk;
  reg rst=1;
  wire [15:0] adr=0; wire [31:0] dat=0;
  wire ack0, ack1; wire [31:0] rd0, rd1;
  papilio_hdmi_wb hdmi_dut(.clk(clk),.rst(rst),.wb_adr_i(adr),.wb_dat_i(dat),.wb_dat_o(rd0),.wb_sel_i(4'hF),
    .wb_we_i(1'b0),.wb_cyc_i(1'b0),.wb_stb_i(1'b0),.wb_ack_o(ack0),
    .O_tmds_clk_p(),.O_tmds_clk_n(),.O_tmds_data_p(),.O_tmds_data_n());
  papilio_hdmi_wb #(.HDMI_MODE(0)) dvi_dut(.clk(clk),.rst(rst),.wb_adr_i(adr),.wb_dat_i(dat),.wb_dat_o(rd1),.wb_sel_i(4'hF),
    .wb_we_i(1'b0),.wb_cyc_i(1'b0),.wb_stb_i(1'b0),.wb_ack_o(ack1),
    .O_tmds_clk_p(),.O_tmds_clk_n(),.O_tmds_data_p(),.O_tmds_data_n());

  `define PHY(x) x.u_video.u_hdmi_phy
  integer guard_hdmi=0, guard_dvi=0, words=0, errors=0;
  always @(posedge `PHY(hdmi_dut).pix_clk) if (`PHY(hdmi_dut).hdmi_rst_n) begin
    words = words + 1;
    if (!`PHY(hdmi_dut).hdmi_de && `PHY(hdmi_dut).tmds_r == 10'h133 && `PHY(hdmi_dut).tmds_g == 10'h133) guard_hdmi = guard_hdmi + 1;
  end
  always @(posedge `PHY(dvi_dut).pix_clk) if (`PHY(dvi_dut).hdmi_rst_n)
    if (!`PHY(dvi_dut).hdmi_de && `PHY(dvi_dut).tmds_r == 10'h133 && `PHY(dvi_dut).tmds_g == 10'h133) guard_dvi = guard_dvi + 1;

  initial begin
    repeat(20) @(posedge clk); rst=0;
    #40000000000;                                                    // 40 ms: two frames
    $display("words=%0d guard words: HDMI default=%0d, HDMI_MODE=0=%0d", words, guard_hdmi, guard_dvi);
    if (words < 100000) begin errors=errors+1; $display("ERROR: the stream did not run"); end
    if (guard_hdmi < 100) begin errors=errors+1; $display("ERROR: no guard bands in the default stream, it is not HDMI"); end
    if (guard_dvi != 0)   begin errors=errors+1; $display("ERROR: HDMI_MODE = 0 stream has guard band words"); end
    if (errors==0) $display("PASSED: ENABLE_AUDIO = 0 sends HDMI by default and DVI with HDMI_MODE = 0"); else $display("FAILED: %0d", errors);
    $finish;
  end
endmodule
