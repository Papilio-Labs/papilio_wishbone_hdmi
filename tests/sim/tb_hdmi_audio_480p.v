`timescale 1ps/1ps
// papilio_hdmi_audio.v with the parameters for 720x480p60 at 27 MHz (ACR CTS 27000, negative syncs, 2 packets per line).
// Writes the TMDS words for decode_hdmi.py.
module tb_hdmi_audio_480p;
  reg pix=0; always #18518.5 pix=~pix;
  reg aclk=0; always #20000 aclk=~aclk;       // audio on an unrelated clock: exercises the clock crossing
  reg rst=1;
  reg [9:0] h=0, v=0; reg de=0, hs=1, vs=1; reg [7:0] c=0;
  always @(posedge pix) begin
    if (rst) begin h<=0; v<=0; end
    else if (h==857) begin h<=0; v <= (v==524) ? 0 : v+1; end else h<=h+1;
    de <= (h>=122 && h<842 && v>=36 && v<516); hs <= !(h<62); vs <= !(v<6); c <= h[7:0];
  end
  wire signed [15:0] l, r; wire valid;
  papilio_hdmi_tone #(.CLK_HZ(25000000)) tone(.clk(aclk),.rst(rst),.pcm_l(l),.pcm_r(r),.pcm_valid(valid));
  wire signed [15:0] right = -(r >>> 1);
  wire [9:0] tr, tg, tb;
  papilio_hdmi_audio #(.VIDEO_ID_CODE(7'd3),.ACR_CTS(20'd27000),.NUM_PACKETS(2),.SYNC_ACTIVE_LOW(1'b1)) dut(
    .clk_pixel(pix),.rst(rst),.rgb_r(c),.rgb_g(~c),.rgb_b(8'h55),.rgb_de(de),.rgb_hs(hs),.rgb_vs(vs),
    .audio_clk(aclk),.pcm_l(l),.pcm_r(right),.pcm_valid(valid),.mute(1'b0),
    .status_toggle(),.samples_sent(),.last_sample(),.audio_active(),.mute_active(),.tmds_r(tr),.tmds_g(tg),.tmds_b(tb));
  integer f; initial f=$fopen("tb_hdmi_audio_480p.txt","w");
  always @(posedge pix) if (!rst) $fdisplay(f, "%h", {tr,tg,tb});
  initial begin repeat(20) @(posedge pix); rst=0; #36000000000; $fclose(f); $display("PASSED: 480p stream written"); $finish; end
endmodule
