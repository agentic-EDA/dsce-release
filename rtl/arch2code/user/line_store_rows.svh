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

// One synchronous read of the three planes serves a whole PQR tuple
// or one scalar ICH/BP sample. Keep the RAM outputs, tag and routing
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
for (genvar c=0; c<3; ++c) begin : plane
    localparam int BITS = c==0 ? 8 : 9;
    wire wr = store && write.data.component == c;
    wire rd = |select_read;
`ifdef DSCE_R6
    localparam int BYTES = c==0 ? 1 : 2;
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
                       9'(data[BITS-1:0]);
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
    resp_ich.data.sample = 32'(sample[component]);
    resp_bp.data = resp_ich.data;
end

`ifdef VERILATOR
// Check the stronger contract at every access, even with result stalls.
// A final short group may write a padded column that is never committed.
logic [319:0] covered [0:2];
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
                if (select_read[0] || int'(request.component) == c) assert (covered[c][col]);
    end
    if (rst_n && cmd.vld && cmd.rdy) assert (!store && !(|select_read));
end
`endif
