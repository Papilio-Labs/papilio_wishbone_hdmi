`timescale 1ns/1ps
// A reset after an odd number of samples must not put a stale sample on the link: nothing may reach the packets after
// the reset until the next pcm_valid. Also checks that samples still arrive after the reset.
module tb_hdmi_audio_reset;
  reg clk_pixel=0; always #6.734 clk_pixel=~clk_pixel;   // 74.25 MHz
  reg audio_clk=0; always #18.519 audio_clk=~audio_clk;  // 27 MHz
  reg rst=1, pcm_valid=0; reg [15:0] pcm_l=0, pcm_r=0;
  papilio_hdmi_audio dut(.clk_pixel(clk_pixel),.rst(rst),.rgb_r(8'd0),.rgb_g(8'd0),.rgb_b(8'd0),.rgb_de(1'b0),.rgb_hs(1'b0),
    .rgb_vs(1'b0),.audio_clk(audio_clk),.pcm_l(pcm_l),.pcm_r(pcm_r),.pcm_valid(pcm_valid),.mute(1'b0),.status_toggle(),
    .samples_sent(),.last_sample(),.audio_active(),.mute_active(),.tmds_r(),.tmds_g(),.tmds_b());

  integer seen=0, errors=0; reg [31:0] value=0;
  always @(posedge clk_pixel) if (!rst && dut.sample_valid) begin seen=seen+1; value=dut.sample; end

  task send(input [15:0] v); begin
    @(posedge audio_clk); pcm_l<=v; pcm_r<=~v; pcm_valid<=1; @(posedge audio_clk); pcm_valid<=0; repeat(20) @(posedge audio_clk); end endtask
  task expect_seen(input integer n, input [8*32-1:0] what); if (seen !== n) begin
    errors=errors+1; $display("ERROR: %0s: %0d samples, want %0d", what, seen, n); end endtask

  integer round;
  initial begin
    for (round=1; round<=4; round=round+1) begin         // odd and even numbers of samples before the reset
      rst=1; repeat(10) @(posedge audio_clk); rst=0; seen=0;
      repeat(50) @(posedge audio_clk); expect_seen(0, "after the reset");
      repeat(round) send(16'h1234 + round);
      expect_seen(round, "samples sent");
      if (value !== {~(16'h1234 + round[15:0]), 16'h1234 + round[15:0]}) begin errors=errors+1; $display("ERROR: sample %h", value); end
    end
    if (errors==0) $display("PASSED: audio input reset"); else $display("FAILED: %0d", errors);
    $finish;
  end
endmodule
