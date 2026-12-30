`timescale 1ps/1ps
// Simulation stand-ins for the Gowin primitives in hdmi_phy_720p.v / TMDS_rPLL.v. The testbenches read the 10-bit
// TMDS words in front of the serialisers, so nothing is serialised here and the 371.25 MHz clock stays quiet.
module rPLL (output CLKOUT, output reg LOCK, output CLKOUTP, output CLKOUTD, output CLKOUTD3,
             input RESET, input RESET_P, input CLKIN, input CLKFB, input [5:0] FBDSEL, input [5:0] IDSEL,
             input [5:0] ODSEL, input [3:0] PSDA, input [3:0] DUTYDA, input [3:0] FDLY);
  parameter FCLKIN="27", DYN_IDIV_SEL="false", DYN_FBDIV_SEL="false", DYN_ODIV_SEL="false", PSDA_SEL="0000";
  parameter DYN_DA_EN="false", DUTYDA_SEL="1000", CLKOUT_FT_DIR=1'b1, CLKOUTP_FT_DIR=1'b1, CLKFB_SEL="internal";
  parameter CLKOUT_BYPASS="false", CLKOUTP_BYPASS="false", CLKOUTD_BYPASS="false", CLKOUTD_SRC="CLKOUT";
  parameter CLKOUTD3_SRC="CLKOUT", DEVICE="GW2A-18C";
  parameter IDIV_SEL=0, FBDIV_SEL=0, ODIV_SEL=8, CLKOUT_DLY_STEP=0, CLKOUTP_DLY_STEP=0, DYN_SDIV_SEL=2;
  assign CLKOUT=1'b0, CLKOUTP=1'b0, CLKOUTD=1'b0, CLKOUTD3=1'b0;
  initial begin LOCK=0; #5000000 LOCK=1; end
endmodule
module CLKDIV (input RESETN, input HCLKIN, output reg CLKOUT, input CALIB);
  parameter DIV_MODE="5", GSREN="false";
  initial CLKOUT=0;
  always #6734 CLKOUT = ~CLKOUT;     // 74.25 MHz: 13468 ps is 1/2.75 of the testbenches' 37037 ps (27 MHz)
endmodule
module OSER10 (input D0,D1,D2,D3,D4,D5,D6,D7,D8,D9, input PCLK, input FCLK, input RESET, output Q);
  assign Q=1'b0;
endmodule
module ELVDS_OBUF (input I, output O, output OB); assign O=I, OB=~I; endmodule
