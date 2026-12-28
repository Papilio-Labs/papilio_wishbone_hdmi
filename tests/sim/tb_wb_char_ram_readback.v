`timescale 1ns/1ps
`ifndef LOGFILE
`define LOGFILE "tb_wb_char_ram_readback.log"
`endif
module tb_wb_char_ram_readback;
  reg clk=0; always #5 clk=~clk;
  reg rst_n=0; reg [7:0] adr=0, dat=0; reg we=0,stb=0,cyc=0;
  wire [7:0] dout; wire ack;
  reg [11:0] va=0; wire [7:0] vc, vat;
  wire cfw; wire [5:0] cfa; wire [7:0] cfd;
  wb_char_ram dut(.clk(clk),.rst_n(rst_n),.wb_adr_i(adr),.wb_dat_i(dat),.wb_dat_o(dout),
    .wb_cyc_i(cyc),.wb_stb_i(stb),.wb_we_i(we),.wb_ack_o(ack),
    .video_char_addr(va),.video_char_data(vc),.video_attr_data(vat),
    .custom_font_we(cfw),.custom_font_addr(cfa),.custom_font_data(cfd));
  integer fd,i,lat,errors=0; reg [7:0] v;
  task wr(input [7:0] a, input [7:0] d);
    begin @(posedge clk); adr<=a; dat<=d; we<=1; cyc<=1; stb<=1;
      @(posedge clk); while(!ack) @(posedge clk); cyc<=0; stb<=0; we<=0; @(posedge clk); end endtask
  task rd(input [7:0] a, output [7:0] d);
    begin @(posedge clk); adr<=a; we<=0; cyc<=1; stb<=1; lat=0;
      @(posedge clk); while(!ack) begin @(posedge clk); lat=lat+1; end d=dout; cyc<=0; stb<=0; @(posedge clk); end endtask
  initial begin
    fd=$fopen(`LOGFILE,"w");
    #50 rst_n=1; #30;
    wr(8'h23,8'h5A);
    wr(8'h21,5); wr(8'h22,3);
    for(i=0;i<10;i=i+1) wr(8'h24,8'h30+i);        // char+attr at cursor
    wr(8'h26,0); wr(8'h27,8'd200);
    for(i=0;i<10;i=i+1) wr(8'h28,8'h50+i);        // direct char
    wr(8'h26,0); wr(8'h27,8'd200);
    for(i=0;i<10;i=i+1) wr(8'h29,8'hA0+i);        // direct attr
    wr(8'h21,5); wr(8'h22,3); wr(8'h25,8'hC3);    // attr at cursor
    // readbacks: cursor char/attr
    for(i=0;i<10;i=i+1) begin wr(8'h21,5+i); rd(8'h24,v); $fdisplay(fd,"C %0d %02x lat=%0d",i,v,lat); if (v!==8'h30+i) errors=errors+1;
                                              rd(8'h25,v); $fdisplay(fd,"A %0d %02x lat=%0d",i,v,lat); if (v!==((i==0)?8'hC3:8'h5A)) errors=errors+1; end
    // pointer reads with auto increment
    wr(8'h26,0); wr(8'h27,8'd200);
    for(i=0;i<10;i=i+1) begin rd(8'h28,v); $fdisplay(fd,"PC %0d %02x lat=%0d",i,v,lat); if (v!==8'h50+i) errors=errors+1; end
    wr(8'h26,0); wr(8'h27,8'd200);
    for(i=0;i<10;i=i+1) begin rd(8'h29,v); $fdisplay(fd,"PA %0d %02x lat=%0d",i,v,lat); if (v!==8'hA0+i) errors=errors+1; end
    rd(8'h27,v); $fdisplay(fd,"ptr %02x",v);
    // video port sweep (registered read -> compare per cycle)
    for(i=0;i<2410;i=i+1) begin @(posedge clk); va<=i; #1; $fdisplay(fd,"V %0d %02x %02x",i,vc,vat); end
    $fclose(fd);
    if (errors==0) $display("ALL TESTS PASSED"); else $error("%0d TEST(S) FAILED", errors);
    $finish;
  end
endmodule
