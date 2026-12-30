`timescale 1ps/1ps
// The complete HDMI block with audio and the 1 kHz test tone. Checks the audio registers here and writes the TMDS words
// (audio on, and the same design with audio off) to files; decode_hdmi.py then takes the stream apart.
module tb_hdmi_audio;
  reg clk=0; always #18518.5 clk=~clk;        // 27 MHz
  reg rst=1;
  reg [15:0] adr=0; reg [31:0] dat=0; reg we=0, stb=0, cyc=0; wire ack, ack0; wire [31:0] rd, rd0;
  wire signed [15:0] pcm_l, pcm_r; wire pcm_valid;
  papilio_hdmi_tone tone(.clk(clk),.rst(rst),.pcm_l(pcm_l),.pcm_r(pcm_r),.pcm_valid(pcm_valid));
  // Right = -left/2 here, so swapped channels show up
  wire signed [15:0] right = -(pcm_r >>> 1);

  papilio_hdmi_wb #(.ENABLE_AUDIO(1)) dut(.clk(clk),.rst(rst),.wb_adr_i(adr),.wb_dat_i(dat),.wb_dat_o(rd),.wb_sel_i(4'hF),
    .wb_we_i(we),.wb_cyc_i(cyc),.wb_stb_i(stb),.wb_ack_o(ack),
    .audio_clk(clk),.pcm_l(pcm_l),.pcm_r(right),.pcm_valid(pcm_valid),
    .O_tmds_clk_p(),.O_tmds_clk_n(),.O_tmds_data_p(),.O_tmds_data_n());
  // Without audio 0x0004-0x000F alias the mode register, so the audio register accesses stop here
  papilio_hdmi_wb #(.HDMI_MODE(0)) off(.clk(clk),.rst(rst),.wb_adr_i(adr),.wb_dat_i(dat),.wb_dat_o(rd0),.wb_sel_i(4'hF),
    .wb_we_i(we),.wb_cyc_i(cyc),.wb_stb_i(stb && adr < 16'h2004 | stb && adr >= 16'h2010),.wb_ack_o(ack0),
    .O_tmds_clk_p(),.O_tmds_clk_n(),.O_tmds_data_p(),.O_tmds_data_n());

`define PHY(x) x.u_video.u_hdmi_phy
  integer fon, foff;
  initial begin fon=$fopen("tb_hdmi_audio_on.txt","w"); foff=$fopen("tb_hdmi_audio_off.txt","w"); end
  always @(posedge `PHY(dut).pix_clk) if (`PHY(dut).hdmi_rst_n)
    $fdisplay(fon,  "%h", {`PHY(dut).tmds_r, `PHY(dut).tmds_g, `PHY(dut).tmds_b});
  always @(posedge `PHY(off).pix_clk) if (`PHY(off).hdmi_rst_n)
    $fdisplay(foff, "%h", {`PHY(off).tmds_r, `PHY(off).tmds_g, `PHY(off).tmds_b});

  task wr(input [15:0] a, input [7:0] d); begin
    @(posedge clk); adr<=a; dat<=d; we<=1; cyc<=1; stb<=1; @(posedge clk); while(!ack) @(posedge clk);
    cyc<=0; stb<=0; we<=0; @(posedge clk); end endtask
  task rdreg(input [15:0] a, output [7:0] d); begin
    @(posedge clk); adr<=a; we<=0; cyc<=1; stb<=1; @(posedge clk); while(!ack) @(posedge clk);
    d=rd[7:0]; cyc<=0; stb<=0; @(posedge clk); end endtask
  integer errors=0;
  task check(input [8*40-1:0] what, input [31:0] got, input [31:0] want); if (got !== want) begin
    errors=errors+1; $display("ERROR: %0s: got %h want %h", what, got, want); end endtask
  reg [31:0] count, last; reg [7:0] v;
  integer k;
  task rdstatus; begin for (k=0;k<4;k=k+1) begin rdreg(16'h2006+k, v); count[k*8 +: 8]=v; end
    for (k=0;k<4;k=k+1) begin rdreg(16'h200A+k, v); last[k*8 +: 8]=v; end end endtask
  reg [31:0] c1, l1;

  initial begin
    repeat(20) @(posedge clk); rst=0;
    #6000000;
    wr(16'h2010, 8'd2);                       // grayscale ramp: every video code group
    rdreg(16'h2004, v); check("AUDIO_CTRL after reset", v, 0);
    #12000000000;                             // 12 ms
    rdreg(16'h2005, v); check("AUDIO_STATUS, playing", v, 8'h82);
    rdstatus; c1=count; l1=last;
    if (count < 556 || count > 580) begin errors=errors+1; $display("ERROR: %0d samples after 12 ms", count); end
    rdreg(16'h2007, v); check("snapshot holds", v, c1[15:8]);
    wr(16'h2004, 8'd1);                       // mute
    rdreg(16'h2000, v); check("AUDIO_CTRL leaves VIDEO_MODE alone", v, 0);
    #11000000000;                             // 11 ms more
    rdreg(16'h2004, v); check("AUDIO_CTRL muted", v, 1);
    rdreg(16'h2005, v); check("AUDIO_STATUS, muted", v, 8'h83);
    rdstatus; check("last sample when muted", last, 0);
    if (count-c1 < 518 || count-c1 > 538) begin errors=errors+1; $display("ERROR: %0d samples in 11 ms while muted", count-c1); end
    $fclose(fon); $fclose(foff);
    if (errors==0) $display("PASSED: audio registers"); else $display("FAILED: %0d", errors);
    $finish;
  end
endmodule
