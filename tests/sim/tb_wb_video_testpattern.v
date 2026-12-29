`timescale 1ns/1ps
// wb_video_testpattern: write each pattern through Wishbone, scan frames of 720p timing,
// and check what comes out on one line: colour bars, grid lines, grayscale ramp.
module tb_wb_video_testpattern;
  reg wb_clk=0, pix_clk=0;
  always #18.5 wb_clk=~wb_clk;
  always #6.734 pix_clk=~pix_clk;
  reg rst=1, rst_n=0;
  reg [7:0] adr=0; reg [7:0] dat=0; reg we=0, stb=0, cyc=0;
  wire ack; wire [7:0] rd;
  reg [11:0] hc=0, vc=0; reg hs=1, vs=1, de=0; reg [11:0] ax=0, ay=0;
  wire [7:0] r,g,b; wire ode;
  wb_video_testpattern dut(.I_wb_clk(wb_clk),.I_wb_rst(rst),.I_wb_adr(adr),.I_wb_dat(dat),
    .I_wb_we(we),.I_wb_stb(stb),.I_wb_cyc(cyc),.O_wb_ack(ack),.O_wb_dat(rd),
    .I_pix_clk(pix_clk),.I_rst_n(rst_n),.I_active_x(ax),.I_active_y(ay),
    .I_de(de),.I_hs(hs),.I_vs(vs),.O_rgb_r(r),.O_rgb_g(g),.O_rgb_b(b),
    .O_rgb_de(ode),.O_rgb_hs(),.O_rgb_vs());
  integer errors=0;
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

  task wr(input [7:0] a, input [7:0] d);
    begin @(posedge wb_clk); adr<=a; dat<=d; we<=1; cyc<=1; stb<=1;
      @(posedge wb_clk); while(!ack) @(posedge wb_clk); cyc<=0; stb<=0; we<=0; @(posedge wb_clk); end endtask
  task rdreg(input [7:0] a, output [7:0] d);
    begin @(posedge wb_clk); adr<=a; we<=0; cyc<=1; stb<=1;
      @(posedge wb_clk); while(!ack) @(posedge wb_clk); d = rd; cyc<=0; stb<=0; @(posedge wb_clk); end endtask

  // One captured line (output pixels with de high, line 100 of the frame)
  reg [23:0] line [0:1279];     // row 100: not a grid row (100 % 32 = 4)
  reg [23:0] row96 [0:1279];    // row 96: a grid row (96 % 32 = 0), solid red
  integer ox=0, oy=-1; reg ode_d=0, vs_d=0, capture=0;
  always @(posedge pix_clk) begin
    vs_d <= vs; ode_d <= ode;
    if (vs && !vs_d) oy = -1;
    if (ode && !ode_d) begin ox=0; oy=oy+1; end else if (ode) ox=ox+1;
    if (capture && ode && oy==100 && ox<1280) line[ox] = {r,g,b};
    if (capture && ode && oy==96  && ox<1280) row96[ox] = {r,g,b};
  end

  task grab; begin
    capture=0; @(posedge vs); @(posedge vs);   // let the new pattern reach the pixel clock
    capture=1; @(posedge vs); @(posedge vs); capture=0; end endtask

  function bar_ok(input integer x, input [23:0] c);
    integer d; begin bar_ok = 1; for (d=-4; d<=4; d=d+1) if (line[x+d] !== c) bar_ok = 0; end endfunction

  integer x, off; reg [7:0] rb;
  initial begin
    #200 rst=0; rst_n=1; #1000;
    // Pattern 0: colour bars
    wr(0, 8'h00); rdreg(0, rb); if (rb !== 8'h00) begin errors=errors+1; $display("ERROR: pattern readback %h", rb); end
    grab;
    if (!bar_ok(80,24'hFFFFFF)  || !bar_ok(240,24'hFFFF00) || !bar_ok(400,24'h00FFFF) || !bar_ok(560,24'h00FF00) ||
        !bar_ok(720,24'hFF00FF) || !bar_ok(880,24'hFF0000) || !bar_ok(1040,24'h0000FF) || !bar_ok(1200,24'h000000)) begin
      errors=errors+1; $display("ERROR: colour bars wrong"); end
    // Pattern 1: grid (line 100 is not a grid row, so only the vertical lines are red)
    wr(0, 8'h01); rdreg(0, rb); if (rb !== 8'h01) begin errors=errors+1; $display("ERROR: pattern readback %h", rb); end
    grab;
    // Row 100: red only in the vertical lines (every 32 pixels, at x = 31, 63, ...), black between. The
    // output may be one pixel early or late, so find the first red pixel (30..32) and check every column.
    off = -1; for (x=40; x>=0; x=x-1) if (line[x] === 24'hFF0000) off = x;
    if (off < 30 || off > 32) begin errors=errors+1; $display("ERROR: first grid line at %0d, expected 30..32", off); end
    else begin
      for (x=2; x<1278; x=x+1) begin
        if (((x-off) % 32) == 0) begin
          if (line[x] !== 24'hFF0000) begin errors=errors+1; if (errors<8) $display("ERROR: row 100 x=%0d should be red, is %h", x, line[x]); end
        end else begin
          if (line[x] !== 24'h000000) begin errors=errors+1; if (errors<8) $display("ERROR: row 100 x=%0d should be black, is %h", x, line[x]); end
        end
      end
      // Row 96 is a horizontal line: red all along
      for (x=2; x<1278; x=x+1)
        if (row96[x] !== 24'hFF0000) begin errors=errors+1; if (errors<8) $display("ERROR: row 96 x=%0d should be red, is %h", x, row96[x]); end
    end
    // Pattern 2: grayscale ramp (x>>2), white after x=1020
    wr(0, 8'h02); rdreg(0, rb); if (rb !== 8'h02) begin errors=errors+1; $display("ERROR: pattern readback %h", rb); end
    grab;
    for (x=8; x<1000; x=x+97)
      if ((^line[x]) === 1'bx || line[x][23:16] !== line[x][15:8] || line[x][15:8] !== line[x][7:0] ||
          line[x][7:0] < (x/4)-1 || line[x][7:0] > (x/4)+1) begin errors=errors+1; $display("ERROR: gray at x=%0d is %h", x, line[x]); end
    if ((^line[1200]) === 1'bx || line[1200] !== 24'hFFFFFF) begin errors=errors+1; $display("ERROR: gray end is %h", line[1200]); end
    if (errors==0) $display("tb_wb_video_testpattern: ALL TESTS PASSED"); else $display("tb_wb_video_testpattern: %0d ERRORS", errors);
    $finish;
  end
  initial begin #400000000; $display("tb_wb_video_testpattern: TIMEOUT"); $finish; end
endmodule
