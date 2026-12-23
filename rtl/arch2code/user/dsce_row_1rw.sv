// Byte-lane binding for the R6 256x8 single-port macro. Read data is
// sampled at the next rising edge. Select the bank of the issued read,
// even when the address changes or the consumer stalls.
module dsce_row_1rw #(parameter int DEPTH=320, BYTES=3)(
    input logic clk, wr, rd,
    input logic [$clog2(DEPTH)-1:0] addr,
    input logic [8*BYTES-1:0] din,
    output logic [8*BYTES-1:0] q
);
localparam int BANKS=(DEPTH+255)/256;
logic [$clog2(BANKS)-1:0] returned;
wire [8*BYTES-1:0] data [0:BANKS-1];
always_ff @(posedge clk) if (rd) returned <= addr[$clog2(DEPTH)-1:8];
for (genvar b=0; b<BANKS; ++b) begin : pages
    wire enable = (rd || wr) && addr[$clog2(DEPTH)-1:8]==b;
    for (genvar c=0; c<BYTES; ++c) begin : lanes
        dsce_sram_256x8_1rw cell_1rw(
            .clk0(clk), .csb0(!enable), .web0(!wr), .addr0(addr[7:0]),
            .din0(din[8*c+:8]), .dout0(data[b][8*c+:8]));
    end
end
assign q = data[returned];
endmodule
