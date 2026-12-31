// SPDX-License-Identifier: MIT
// text_ram_dp.v
// Inferable true-dual-port RAM for the text-mode character / attribute stores.
//
//   Port A (clk_a): Wishbone side. Synchronous write, synchronous read.
//   Port B (clk_b): video side.     Synchronous read only.
//
// Written so that Gowin's own tool and Yosys (synth_gowin, used by the
// open-source flow in platform-gowin) both map it onto BSRAM (DPB):
//   * the array is written in a plain always @(posedge clk) block - never in
//     a block with an asynchronous reset (Yosys turns such a memory into
//     flip-flops: ~16 000 of them per RAM);
//   * exactly one write port, with one address;
//   * every read is registered (output arrives one clock after the address);
//   * no reset and no initial value on the array.
//
// Port A read-while-write returns the OLD data is not relied on: the callers
// never read and write the same cycle.

module text_ram_dp #(
    parameter DEPTH = 2400,
    parameter AW    = 12
) (
    input  wire          clk_a,
    input  wire          we_a,
    input  wire [AW-1:0] addr_a,
    input  wire [7:0]    din_a,
    output reg  [7:0]    dout_a,

    input  wire          clk_b,
    input  wire [AW-1:0] addr_b,
    output reg  [7:0]    dout_b
);

    (* ram_style = "block" *)
    reg [7:0] mem [0:DEPTH-1];

    always @(posedge clk_a) begin
        if (we_a)
            mem[addr_a] <= din_a;
        else
            dout_a <= mem[addr_a];
    end

    always @(posedge clk_b) begin
        dout_b <= mem[addr_b];
    end

endmodule
