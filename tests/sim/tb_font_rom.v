`timescale 1ns/1ps
// font_rom_8x8: every printable ASCII character (32-126) has a glyph: none falls through to the
// solid "unknown character" block, and every character except space has at least one set pixel.
module tb_font_rom;
  reg clk = 0; always #5 clk = ~clk;
  reg [7:0] code = 0; reg [2:0] row = 0;
  wire [7:0] pixels;
  font_rom_8x8 dut(.clk(clk), .char_code(code), .row(row), .pixels(pixels),
                   .custom_font_we(1'b0), .custom_font_addr(6'd0), .custom_font_data(8'd0));
  integer c, r, errors = 0, ink, solid;
  initial begin
    for (c = 32; c < 127; c = c + 1) begin
      ink = 0; solid = 0;
      for (r = 0; r < 8; r = r + 1) begin
        code = c; row = r; @(posedge clk); @(posedge clk); #1;
        if (pixels != 0) ink = ink + 1;
        if (pixels == 8'hFF) solid = solid + 1;
      end
      if (c != 32 && ink == 0) begin errors = errors + 1; $display("ERROR: char %0d (%c) is blank", c, c); end
      if (solid == 8) begin errors = errors + 1; $display("ERROR: char %0d (%c) is the unknown-character block", c, c); end
    end
    if (errors == 0) $display("tb_font_rom: ALL TESTS PASSED"); else $display("tb_font_rom: %0d ERRORS", errors);
    $finish;
  end
endmodule
