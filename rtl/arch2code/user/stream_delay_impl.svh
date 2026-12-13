// One-cycle bounded elastic channel used by every frozen instance connection.
localparam int CHANNEL_PTR_WIDTH = CHANNEL_DEPTH <= 1 ? 1 : $clog2(CHANNEL_DEPTH);
localparam int CHANNEL_COUNT_WIDTH = $clog2(CHANNEL_DEPTH + 1);
// The payload type is provided by the generated module (DSCE_CHANNEL_DATA_T).
// $bits() of the interface port member would be a hierarchical reference,
// which strict front ends such as slang reject.
logic [$bits(`DSCE_CHANNEL_DATA_T)-1:0] channel_storage [0:CHANNEL_DEPTH-1];
logic [CHANNEL_PTR_WIDTH-1:0] channel_read_pointer, channel_write_pointer;
logic [CHANNEL_COUNT_WIDTH-1:0] channel_count;
wire channel_push = in.vld && in.rdy;
wire channel_pop = out.vld && out.rdy;

always_comb begin
    out.vld = channel_count != 0;
    out.data = channel_storage[channel_read_pointer];
    // A full queue accepts one replacement when its head is consumed.
    in.rdy = channel_count < CHANNEL_COUNT_WIDTH'(CHANNEL_DEPTH);
end

always_ff @(posedge clk) begin
    if (!rst_n) begin
        channel_read_pointer <= '0;
        channel_write_pointer <= '0;
        channel_count <= '0;
    end else begin
        if (channel_push) begin
            channel_storage[channel_write_pointer] <= in.data;
            channel_write_pointer <= channel_write_pointer == CHANNEL_PTR_WIDTH'(CHANNEL_DEPTH - 1) ?
                                     '0 : channel_write_pointer + 1'b1;
        end
        if (channel_pop) begin
            channel_read_pointer <= channel_read_pointer == CHANNEL_PTR_WIDTH'(CHANNEL_DEPTH - 1) ?
                                    '0 : channel_read_pointer + 1'b1;
        end
        case ({channel_push, channel_pop})
          2'b10: channel_count <= channel_count + 1'b1;
          2'b01: channel_count <= channel_count - 1'b1;
          default: channel_count <= channel_count;
        endcase
    end
end
