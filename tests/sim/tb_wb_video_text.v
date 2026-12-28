`timescale 1ns/1ps
`ifndef LOGFILE
`define LOGFILE "tb_wb_video_text.log"
`endif
// wb_video_text: Wishbone writes, character readback (registered RAM, one
// extra ack clock) and a rendered pixel stream written to a log (used to
// diff against a reference version when changing the RAM structure).
module tb_wb_video_text;
  reg wb_clk=0, pix_clk=0;
  always #5 wb_clk=~wb_clk;
  always #6.734 pix_clk=~pix_clk;
  reg rst=1, rst_n=0;
  reg [7:0] adr=0, dat=0; reg we=0, stb=0, cyc=0;
  wire ack; wire [7:0] dout;
  reg [11:0] ax=0, ay=0; reg de=0;
  wire [7:0] r,g,b; wire ode,ohs,ovs;
  wb_video_text dut(.I_wb_clk(wb_clk),.I_wb_rst(rst),.I_wb_adr(adr),.I_wb_dat(dat),
    .I_wb_we(we),.I_wb_stb(stb),.I_wb_cyc(cyc),.O_wb_ack(ack),.O_wb_dat(dout),
    .I_pix_clk(pix_clk),.I_rst_n(rst_n),.I_active_x(ax),.I_active_y(ay),.I_de(de),.I_hs(1'b0),.I_vs(1'b0),
    .O_rgb_r(r),.O_rgb_g(g),.O_rgb_b(b),.O_rgb_de(ode),.O_rgb_hs(ohs),.O_rgb_vs(ovs));
  integer errors=0, fd, lat;
  task wr(input [7:0] a, input [7:0] d);
    begin @(posedge wb_clk); adr<=a; dat<=d; we<=1; cyc<=1; stb<=1;
      @(posedge wb_clk); while(!ack) @(posedge wb_clk);
      cyc<=0; stb<=0; we<=0; @(posedge wb_clk); end
  endtask
  task rd(input [7:0] a, output [7:0] d);
    begin @(posedge wb_clk); adr<=a; we<=0; cyc<=1; stb<=1; lat=0;
      @(posedge wb_clk); while(!ack) begin @(posedge wb_clk); lat=lat+1; end
      d=dout; cyc<=0; stb<=0; @(posedge wb_clk); end
  endtask
  reg [7:0] v; integer i, x, y;
  initial begin
    fd=$fopen(`LOGFILE,"w");
    #100 rst=0; rst_n=1; #50;
    wr(8'h03,8'h1E);              // default attr
    wr(8'h0A,8'h00);              // clear screen
    #30000;                        // let clear finish (2080 clocks)
    // cursor writes
    wr(8'h01,8'd3); wr(8'h02,8'd2);
    for(i=0;i<20;i=i+1) wr(8'h04,8'h41+i);
    // direct writes via pointer
    wr(8'h06,8'h00); wr(8'h07,8'd160);
    for(i=0;i<20;i=i+1) wr(8'h08,8'h61+i);
    wr(8'h06,8'h00); wr(8'h07,8'd160);
    for(i=0;i<20;i=i+1) wr(8'h09,i[3:0]*16+4'hF);
    // end-of-row wrap and end-of-screen
    wr(8'h01,8'd79); wr(8'h02,8'd25); wr(8'h04,8'h5A); wr(8'h04,8'h59);
    // readback at cursor
    wr(8'h01,8'd3); wr(8'h02,8'd2);
    for(i=0;i<20;i=i+1) begin
      wr(8'h01,3+i); rd(8'h04,v);
      $fdisplay(fd,"RB %0d %02x lat=%0d", i, v, lat);
      if (v !== ((3+i<20) ? (8'h61+3+i) : (8'h41+i))) begin errors=errors+1; $display("FAIL rb %0d got %02x", i, v); end
    end
    rd(8'h01,v); $fdisplay(fd,"cx %02x",v);
    rd(8'h02,v); $fdisplay(fd,"cy %02x",v);
    rd(8'h03,v); $fdisplay(fd,"attr %02x",v);
    // pixel stream: scan rows 150..330, x 0..1279
    for (y=150; y<330; y=y+1) begin
      for (x=0; x<1280; x=x+1) begin
        @(posedge pix_clk); ax<=x; ay<=y; de<=1;
        $fdisplay(fd,"P %0d %0d %02x%02x%02x %b", x, y, r,g,b, ode);
      end
    end
    $fdisplay(fd,"DONE errors=%0d", errors);
    if (errors==0) $display("ALL TESTS PASSED"); else $error("%0d TEST(S) FAILED", errors);
    $display("tb_wb_video_text errors=%0d", errors);
    $fclose(fd); $finish;
  end
  initial begin #200000000; $display("TIMEOUT"); $finish; end
endmodule
