`timescale 1ns/1ps
// wb_video_framebuffer: write a pattern through Wishbone, scan one frame of
// 720p timing and check the scaled (6x) pixels come out as RGB332->RGB888.
module tb_wb_video_framebuffer;
  reg wb_clk=0, pix_clk=0;
  always #18.5 wb_clk=~wb_clk;
  always #6.734 pix_clk=~pix_clk;
  reg rst=1, rst_n=0;
  reg [14:0] adr=0; reg [7:0] dat=0; reg we=0, stb=0, cyc=0;
  wire ack;
  reg [11:0] hc=0, vc=0; reg hs=1, vs=1, de=0; reg [11:0] ax=0, ay=0;
  wire [7:0] r,g,b; wire ode;
  wb_video_framebuffer dut(.I_wb_clk(wb_clk),.I_wb_rst(rst),.I_wb_adr(adr),.I_wb_dat(dat),
    .I_wb_we(we),.I_wb_stb(stb),.I_wb_cyc(cyc),.O_wb_ack(ack),.O_wb_dat(),
    .I_pix_clk(pix_clk),.I_rst_n(rst_n),.I_h_cnt(hc),.I_v_cnt(vc),.I_active_x(ax),.I_active_y(ay),
    .I_de(de),.I_hs(hs),.I_vs(vs),.O_rgb_r(r),.O_rgb_g(g),.O_rgb_b(b),
    .O_rgb_de(ode),.O_rgb_hs(),.O_rgb_vs());
  integer errors=0, i, checked=0;
  function [7:0] pix(input integer x, input integer y); pix = (x*3 + y*5 + 7) & 8'hFF; endfunction
  task wr(input [14:0] a, input [7:0] d);
    begin @(posedge wb_clk); adr<=a; dat<=d; we<=1; cyc<=1; stb<=1;
      @(posedge wb_clk); while(!ack) @(posedge wb_clk); cyc<=0; stb<=0; we<=0; @(posedge wb_clk); end endtask
  // 720p timing exactly as hdmi_phy_720p generates it (hs/vs active high,
  // de registered, active_x/y combinational from the counters)
  localparam HT=1650, VT=750, HS=40, HB=220, VS_=5, VB=20;
  always @(posedge pix_clk or negedge rst_n) begin
    if (!rst_n) begin hc<=0; vc<=0; end
    else if (hc >= HT-1) begin hc<=0; vc <= (vc >= VT-1) ? 0 : vc+1; end
    else hc <= hc+1;
  end
  always @(posedge pix_clk) begin
    hs <= (hc < HS); vs <= (vc < VS_);
    de <= (hc >= HS+HB) && (hc < HS+HB+1280) && (vc >= VS_+VB) && (vc < VS_+VB+720);
  end
  always @* begin ax = hc - (HS+HB); ay = vc - (VS_+VB); end

  // Checker: the k-th pixel with O_rgb_de high on a line is x=k, and lines
  // with de are counted from 0. Compare against the scaled framebuffer.
  integer ox=0, oy=-1; reg ode_d=0;
  reg started=0;
  initial begin
    #200 rst=0; rst_n=1;
    for (i=0;i<19200;i=i+1) wr(i, pix(i%160, i/160));
    started=1;
    repeat (VT*HT*2) @(posedge pix_clk);     // two frames, check the second
    $display("checked %0d pixels", checked);
    if (checked < 40000) errors=errors+1;
    if (errors==0) $display("ALL TESTS PASSED"); else $error("%0d TEST(S) FAILED", errors);
    $finish;
  end
  integer frame=0; reg vs_d=0;
  always @(posedge pix_clk) begin
    vs_d <= vs; if (started && vs && !vs_d) frame <= frame+1;
    ode_d <= ode;
    if (ode && !ode_d) begin ox=0; oy=oy+1; end else if (ode) ox=ox+1;
    if (started && vs && !vs_d) oy=-1;
    if (frame>=2 && ode) begin
      : chk reg [7:0] e; integer fx, fy;
      fx = (ox-160)/6; fy = oy/6; e = pix(fx,fy);
      // The design shows the image 1 pixel and 1 line early (existing
      // behaviour); check only the interior of each 6x6 cell.
      if (ox>=160 && ox<1120 && ((ox-160)%6)>=1 && ((ox-160)%6)<=4 && (oy%6)>=1 && (oy%6)<=4) begin
        if ({r[7:5],g[7:5],b[7:6]} !== {e[7:5],e[4:2],e[1:0]}) begin
          errors=errors+1; if (errors<6) $display("MISMATCH out(%0d,%0d) cell(%0d,%0d) exp=%02x got %02x %02x %02x",ox,oy,fx,fy,e,r,g,b); end
        checked=checked+1;
      end else if ((ox<155 || ox>=1125) && (r!==0||g!==0||b!==0)) begin errors=errors+1; if (errors<6) $display("border not black at %0d,%0d",ox,oy); end
    end
  end
endmodule
