`timescale 1ps/1ps
// ENABLE_AUDIO = 0 with HDMI_MODE = 0 (the DVI stream) must give the TMDS words of the release before audio was added. The testbench hashes
// every 30-bit word of a run through all three modes; GOLDEN is the hash of the same run on v0.2.1 + PR #4/#5 (d945473).
// The audio ports stay unconnected on purpose, like in existing designs.
module tb_hdmi_audio_off;
  localparam [31:0] GOLDEN = 32'hEE0B8717;
  reg clk=0; always #18518.5 clk=~clk;
  reg rst=1;
  reg [15:0] adr=0; reg [31:0] dat=0; reg we=0, stb=0, cyc=0; wire ack; wire [31:0] rd;
  papilio_hdmi_wb #(.HDMI_MODE(0)) dut(.clk(clk),.rst(rst),.wb_adr_i(adr),.wb_dat_i(dat),.wb_dat_o(rd),.wb_sel_i(4'hF),
    .wb_we_i(we),.wb_cyc_i(cyc),.wb_stb_i(stb),.wb_ack_o(ack),
    .O_tmds_clk_p(),.O_tmds_clk_n(),.O_tmds_data_p(),.O_tmds_data_n());

  wire pix = dut.u_video.u_hdmi_phy.pix_clk;
  wire rst_n = dut.u_video.u_hdmi_phy.hdmi_rst_n;
  wire [29:0] w = {dut.u_video.u_hdmi_phy.tmds_r, dut.u_video.u_hdmi_phy.tmds_g, dut.u_video.u_hdmi_phy.tmds_b};
  // The RAMs are filled below before their mode is shown; an undefined word would be an error
  reg [31:0] hash=32'h811C9DC5; integer words=0, undefined=0;
  always @(posedge pix) if (rst_n) begin
    if (^w === 1'bx) undefined=undefined+1;
    else hash <= ({hash[26:0],hash[31:27]} ^ {2'b00,w}) + 32'h9E3779B9;
    words=words+1; end

  task wr(input [15:0] a, input [7:0] d); begin
    @(posedge clk); adr<=a; dat<=d; we<=1; cyc<=1; stb<=1; @(posedge clk); while(!ack) @(posedge clk);
    cyc<=0; stb<=0; we<=0; @(posedge clk); end endtask
  task rdreg(input [15:0] a, output [7:0] d); begin
    @(posedge clk); adr<=a; we<=0; cyc<=1; stb<=1; @(posedge clk); while(!ack) @(posedge clk);
    d=rd[7:0]; cyc<=0; stb<=0; @(posedge clk); end endtask

  integer i, errors=0; reg [7:0] v;
  initial begin
    repeat(20) @(posedge clk); rst=0;
    #6000000;
    wr(16'h2010, 8'd2);                                              // grayscale
    for (i=0;i<19200;i=i+1) wr(16'h2100+i, i ^ (i>>7));               // framebuffer pixels, about 3 ms
    wr(16'h202A, 8'd1);                                              // clear the text screen
    #2000000000;
    wr(16'h2000, 8'd1);                                              // text
    wr(16'h2023, 8'h1E); for (i=0;i<200;i=i+1) wr(16'h2024, 8'h21+(i%90));
    #6000000000;
    wr(16'h2000, 8'd2);                                              // framebuffer
    #6000000000;
    rdreg(16'h2005, v);
    if (v !== 8'd2) begin errors=errors+1; $display("ERROR: 0x0005 without audio reads %h, want the mode register", v); end
    wr(16'h2004, 8'd1); rdreg(16'h2000, v);                          // aliases of the mode register, as before
    if (v !== 8'd1) begin errors=errors+1; $display("ERROR: 0x0004 without audio no longer aliases the mode register"); end
    @(posedge pix);
    if (undefined != 0) begin errors=errors+1; $display("ERROR: %0d undefined words", undefined); end
    $display("words=%0d hash=%h golden=%h", words, hash, GOLDEN);
    if (hash !== GOLDEN) begin errors=errors+1; $display("ERROR: the TMDS output changed with ENABLE_AUDIO = 0"); end
    if (errors==0) $display("PASSED: ENABLE_AUDIO = 0 output is the same as before"); else $display("FAILED: %0d", errors);
    $finish;
  end
endmodule
