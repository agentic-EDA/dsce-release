// Fixed 320x8 RGB engine. Unlike the generic command port, the group
// scheduler always completes every visible column before publishing a row.
// Thus one page bit replaces per-address live, published and valid masks.
import dsce_case_config_pkg::*;
if (MODEL_INTERNAL_WIDTH != 320 || DSC_LINEBUF_DEPTH != 9 ||
    MODEL_NUM_COMPONENTS != 3 || MODEL_CPNT_DEPTH[0] != 8 ||
    MODEL_CPNT_DEPTH[1] != 9 || MODEL_CPNT_DEPTH[2] != 9 ||
    MODEL_CPNT_DEPTH[3] != 8 || DSC_CONVERT_RGB != 1)
    $error("Row history requires 320 columns in RGB888 8/9/9 format");

logic current_page, published, cmd_pending;
module_response_st saved_response, reply;
always_comb begin
    cmd.rdy = !cmd_pending;
    reply = '0;
    reply.slice_id = cmd.data.slice_id;
    reply.group_id = cmd.data.group_id;
    reply.opcode = cmd.data.opcode;
    if (cmd.data.opcode == 2) reply.value0 = 3*(320+15);
    else if (cmd.data.opcode != 1) reply.status = 2;
    resp.vld = cmd_pending || (cmd.vld && cmd.rdy);
    resp.data = cmd_pending ? saved_response : reply;
end
always_ff @(posedge clk) begin
    if (!rst_n) begin
        published <= 0;
        current_page <= 0;
        cmd_pending <= 0;
        saved_response <= '0;
    end else if (cmd.vld && cmd.rdy) begin
        cmd_pending <= !resp.rdy;
        saved_response <= reply;
        case (cmd.data.opcode)
            1: begin current_page <= 0; published <= 0; end
            2: begin current_page <= !current_page; published <= 1; end
            default: ;
        endcase
    end else if (resp.rdy) cmd_pending <= 0;
end

// One synchronous read serves all three planes. The older ICH/BP
// clients select one plane. Keep the RAM outputs, tag and routing
// together when a response cannot transfer. ICH requests are bounded
// per group, and block prediction has exclusive use after line advance.
logic [2:0] route;
logic [1:0] component;
logic midpoint, first_line;
line_read_req_st request, saved;
wire can_issue = !(route[0] && !resp_pqr.rdy) &&
                 !(route[1] && !resp_ich.rdy) &&
                 !(route[2] && !resp_bp.rdy);
assign write.rdy = rst_n && can_issue;
wire reading = rst_n && can_issue && !write.vld;
assign req_ich.rdy = reading;
assign req_pqr.rdy = reading && !req_ich.vld;
assign req_bp.rdy = reading && !req_pqr.vld && !req_ich.vld;
wire [2:0] select_read = {req_bp.vld && req_bp.rdy, req_ich.vld && req_ich.rdy,
                           req_pqr.vld && req_pqr.rdy};
always_comb request = req_ich.vld ? req_ich.data : req_pqr.vld ? req_pqr.data : req_bp.data;
wire outside_row = request.address < 5 || request.address > 324;
wire [8:0] col = request.address < 5 ? 0 :
                 request.address > 324 ? 319 : request.address[8:0]-9'd5;
wire [9:0] read_addr = (current_page ^ request.tag[0] ? 10'd320 : 10'd0) + 10'(col);
wire [9:0] write_addr = (current_page ? 10'd320 : 10'd0) + write.data.address[9:0]-10'd5;
wire store = write.vld && write.rdy && write.data.address >= 5 && write.data.address <= 324;
wire [9:0] addr = store ? write_addr : read_addr;
wire [8:0] sample [0:2];

always_ff @(posedge clk) begin
    if (!rst_n) route <= 0;
    else if (can_issue) route <= select_read;
    if (|select_read) begin
        saved <= request;
        component <= request.component[1:0];
        first_line <= request.tag[0] && !published;
        midpoint <= !request.tag[0] && outside_row;
    end
end
`ifdef DSCE_PACK_CHROMA
// One group stores the two chroma MSBs of each of its three pixels in
// one byte. A write only changes its own bit. Group writes are contiguous,
// including ICH/midpoint overrides, so no RAM read/modify/write is needed.
// floor(x/3) = (171*x)>>9 for x<512; 171*3=513. Since 3=-1 mod 4,
// the remainder is the bottom two bits of x + floor(x/3).
wire [8:0] high_col = store ? write.data.address[8:0]-9'd5 : col;
wire [16:0] product = high_col * 17'd171;
wire [6:0] high_group = product[15:9];
wire [1:0] lane = high_col[1:0] + high_group[1:0];
wire [7:0] high_addr = {current_page ^ (!store && request.tag[0]),high_group};
wire high_wr = store && write.data.component != 0;
wire [2:0] bit_index = {lane,write.data.component == 2};
logic [5:0] high_build;
logic [1:0] returned_lane;
wire [5:0] high_mask = 6'b1 << bit_index;
wire [5:0] high_next = (high_build & ~high_mask) | ({6{write.data.sample[8]}} & high_mask);
always_ff @(posedge clk) begin
    if (high_wr) high_build <= high_next;
    if (|select_read) returned_lane <= lane;
end
`ifdef DSCE_R6
wire [7:0] high_data;
dsce_sram_256x8_1rw high_memory(
    .clk0(clk),.csb0(!(high_wr || (|select_read))),.web0(!high_wr),
    .addr0(high_addr),.din0({2'b0,high_next}),.dout0(high_data));
`else
logic [5:0] high_bits [0:255];
logic [5:0] high_data;
always_ff @(posedge clk) begin
    if (high_wr) high_bits[high_addr] <= high_next;
    else if (|select_read) high_data <= high_bits[high_addr];
end
`endif
wire [2:0] high_sample = {high_data[{returned_lane,1'b1}],high_data[{returned_lane,1'b0}],1'b0};
`ifdef VERILATOR
logic [6:0] last_group;
always_ff @(posedge clk) begin
    if (!rst_n || (cmd.vld && cmd.rdy)) last_group <= 0;
    else if (high_wr) begin
        assert (high_group >= last_group);
        last_group <= high_group;
    end
    if (rst_n && (store || (|select_read))) begin
        assert (int'(high_group) == int'(high_col)/3 && int'(lane) == int'(high_col)%3);
    end
end
`endif
`endif
for (genvar c=0; c<3; ++c) begin : plane
`ifdef DSCE_PACK_CHROMA
    localparam int BITS = 8;
`else
    localparam int BITS = c==0 ? 8 : 9;
`endif
    wire wr = store && write.data.component == c;
    wire rd = |select_read;
`ifdef DSCE_R6
    localparam int BYTES = (BITS+7)/8;
    wire [8*BYTES-1:0] data;
    dsce_row_1rw #(.DEPTH(640), .BYTES(BYTES)) memory(
        .clk,.rd,.wr,.addr,.din(write.data.sample[8*BYTES-1:0]),.q(data));
`else
    logic [BITS-1:0] samples [0:639];
    logic [BITS-1:0] data;
    always_ff @(posedge clk) begin
        if (wr) samples[addr] <= write.data.sample[BITS-1:0];
        else if (rd) data <= samples[addr];
    end
`endif
    assign sample[c] = first_line ? 9'd128 : midpoint ? (c==0 ? 9'd128 : 9'd256) :
`ifdef DSCE_PACK_CHROMA
                       {high_sample[c],data[7:0]};
`else
                       9'(data[BITS-1:0]);
`endif
end
always_comb begin
    resp_pqr.vld = route[0];
    resp_ich.vld = route[1];
    resp_bp.vld = route[2];
    resp_pqr.data = '0;
    resp_pqr.data.slice_id = saved.slice_id;
    resp_pqr.data.tag = saved.tag;
    resp_pqr.data.sample = {5'd0,sample[2],sample[1],sample[0]};
    resp_ich.data = resp_pqr.data;
`ifndef DSCE_ICH_TUPLE
    resp_ich.data.sample = 32'(sample[component]);
`endif
    resp_bp.data = resp_pqr.data;
`ifndef DSCE_BP_TUPLE
    resp_bp.data.sample = 32'(sample[component]);
`endif
end

`ifdef VERILATOR
// Check the stronger contract at every access, even with result stalls.
// A final short group may write a padded column that is never committed.
logic [319:0] covered [0:2];
wire read_tuple = select_read[0]
`ifdef DSCE_ICH_TUPLE
                  || select_read[1]
`endif
`ifdef DSCE_BP_TUPLE
                  || select_read[2]
`endif
                  ;
always_ff @(posedge clk) begin
    if (!rst_n || (cmd.vld && cmd.rdy)) begin
        for (int c=0; c<3; ++c) begin
            if (rst_n && cmd.data.opcode==2) assert (&covered[c]);
            covered[c] <= '0;
        end
    end else if (store) begin
        assert (write.data.component < 3);
        assert (write.data.sample < (write.data.component == 0 ? 256 : 512));
        covered[write.data.component[1:0]][write.data.address[8:0]-9'd5] <= 1;
    end
    if (rst_n && (|select_read)) begin
        assert (!store && addr < 640 && request.address < 335);
        if (!request.tag[0] && !outside_row)
            for (int c=0; c<3; ++c)
                if (read_tuple || int'(request.component) == c) assert (covered[c][col]);
    end
    if (rst_n && cmd.vld && cmd.rdy) assert (!store && !(|select_read));
end
`endif
