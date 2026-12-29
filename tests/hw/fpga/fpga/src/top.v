// Reference design for the papilio_wishbone_hdmi hardware test:
//   slot 0 (0x0000)       wb_register_block (bridge sanity check)
//   extended tier (0x2000) papilio_hdmi_wb, 32 KB window 0x2000-0x9FFF
module top (
    input  wire clk_27mhz,
    input  wire spi_sclk,
    input  wire spi_mosi,
    output wire spi_miso,
    input  wire spi_cs_n,
    output wire O_tmds_clk_p,
    output wire O_tmds_clk_n,
    output wire [2:0] O_tmds_data_p,
    output wire [2:0] O_tmds_data_n
);
    wire clk = clk_27mhz;
    localparam NUM_SLOTS = 8;
    wire rst;
    `include "pwb_bus_wires.vh"

    pwb_wb_system #(.NUM_SLOTS(NUM_SLOTS)) bus (
        .clk(clk), .rst_o(rst),
        .spi_sclk(spi_sclk), .spi_mosi(spi_mosi), .spi_miso(spi_miso), .spi_cs_n(spi_cs_n),
        `PWB_SLOT_PORTS
        ,`PWB_EXT_PORTS
    );

    `SLOT_CONNECT(0, wb_register_block, slot0_regs));
    `EXT_CONNECT(papilio_hdmi_wb #(.BASE_ADDR(16'h2000)), ext_hdmi),
        .O_tmds_clk_p(O_tmds_clk_p),
        .O_tmds_clk_n(O_tmds_clk_n),
        .O_tmds_data_p(O_tmds_data_p),
        .O_tmds_data_n(O_tmds_data_n)
    );
endmodule
