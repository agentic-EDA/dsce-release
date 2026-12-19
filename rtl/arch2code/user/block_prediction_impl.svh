// User-owned BlockPrediction implementation; included after generated declarations.
// Algorithm source: chronon/full/include/core_units.hpp BlockPredictionUnit and
// subc/block_prediction.c.  One line request, response, or reconstructed sample
// is processed per active tick, with pred_map draining at highest priority.
import dsce_case_config_pkg::*;

// The controller reads precisely one padded line before processing it.
localparam int unsigned BP_CAPACITY = MODEL_INTERNAL_WIDTH + 15;
localparam int unsigned BP_RANGE = 13;
localparam int unsigned BP_SIZE = 3;
localparam int unsigned BP_PRED_BLK_SIZE = 3;
localparam int unsigned BP_PADDING_LEFT = 5;
localparam int unsigned BP_NUM_COMPONENTS = MODEL_NUM_COMPONENTS;
localparam logic [2:0] BP_NUM_COMPONENTS_3 = 3'(MODEL_NUM_COMPONENTS);
localparam logic [12:0] BP_LINE_SIZE_13 = 13'(BP_CAPACITY);
localparam logic [12:0] BP_WIDTH_13 = 13'(MODEL_INTERNAL_WIDTH);
localparam logic [1:0] BP_LAST_CPNT = 2'(MODEL_NUM_COMPONENTS - 1);
localparam logic [1:0] BP_MAX_CPNT = DSC_NATIVE_420 != 0 ? 2'd1 : 2'(MODEL_NUM_COMPONENTS - 1);

logic active, awaiting, response_pending, pred_pending;
logic [2:0] cpnt_read;
logic [1:0] cpnt_proc;
logic [12:0] read_index, hpos;
logic [15:0] slice_id;
// Process only visible columns. One scalar read advances a per-component
// shift register; hpos gates stale taps at the beginning of each line.
localparam int BP_PLANES = DSC_NATIVE_420 != 0 ? 2 : BP_NUM_COMPONENTS;
logic [31:0] lines [0:BP_PLANES*MODEL_INTERNAL_WIDTH-1];
logic [31:0] history [0:BP_PLANES-1][0:BP_RANGE-1];
module_response_st command_response;
module_response_st init_response;
pred_map_st prediction;

logic [7:0] pred_err [0:3][0:BP_RANGE-1];
logic [7:0] last_err [0:3][0:BP_SIZE-1][0:BP_RANGE-1];
integer bp_count, last_edge_count;
logic edge_detected;

integer pred_err_next [0:BP_RANGE-1];
integer bp_sads [0:BP_RANGE-1];
integer recon_value, previous_value, pred_value, diff_value;
integer modified_abs_diff;
integer cursamp, pixel_mod_cnt;
integer sad3x1, min_err, min_pred;
integer bp_count_next, last_edge_next;
logic edge_next;
logic [7:0] selected_pred;
logic process_commit;


always_comb begin : bp_arithmetic_comb
    integer cv, block_pos, component_pos;
    recon_value = lines[int'(cpnt_proc) * MODEL_INTERNAL_WIDTH + int'(hpos)];
    previous_value = 32'd1 << (MODEL_CPNT_DEPTH[cpnt_proc] - 1);
    if (hpos > 0)
        previous_value = history[cpnt_proc][0];

    diff_value = recon_value - previous_value;
    if (diff_value < 0)
        diff_value = -diff_value;
    edge_next = cpnt_proc == 0 ? 1'b0 : edge_detected;
    if (diff_value > (32 << (DSC_BITS_PER_COMPONENT - 8)))
        edge_next = 1'b1;

    last_edge_next = hpos == 0 ? 10 : last_edge_count;
    if (cpnt_proc == BP_MAX_CPNT)
        last_edge_next = edge_next ? 0 : last_edge_next + 1;

    cursamp = (int'(hpos) / BP_PRED_BLK_SIZE) % BP_SIZE;
    pixel_mod_cnt = int'(hpos) % BP_PRED_BLK_SIZE;
    for (cv = 0; cv < BP_RANGE; ++cv) begin
        pred_value = 32'd1 << (MODEL_CPNT_DEPTH[cpnt_proc] - 1);
        if (int'(hpos) > cv)
            pred_value = history[cpnt_proc][cv];
        diff_value = recon_value - pred_value;
        if (diff_value < 0)
            diff_value = -diff_value;
        modified_abs_diff = diff_value >> (MODEL_CPNT_DEPTH[cpnt_proc] - 7);
        if (modified_abs_diff > 63)
            modified_abs_diff = 63;
        pred_err_next[cv] = (pixel_mod_cnt == 0 ? 0 : int'(pred_err[cpnt_proc][cv])) +
                            modified_abs_diff;
    end

    // Use pred_err_next for the just-completed component/block.  This models
    // the sub-C last_err update occurring before the cross-component SAD.
    for (cv = 0; cv < BP_RANGE; ++cv) begin
        bp_sads[cv] = 0;
        for (block_pos = 0; block_pos < BP_SIZE; ++block_pos) begin
            sad3x1 = 0;
            for (component_pos = 0; component_pos < BP_NUM_COMPONENTS; ++component_pos) begin
                if (component_pos == int'(cpnt_proc) && block_pos == cursamp)
                    sad3x1 = sad3x1 + pred_err_next[cv];
                else
                    sad3x1 = sad3x1 + int'(last_err[component_pos][block_pos][cv]);
            end
            if (sad3x1 > 511)
                sad3x1 = 511;
            bp_sads[cv] = bp_sads[cv] + sad3x1;
        end
        bp_sads[cv] = bp_sads[cv] >> 3;
    end

    min_err = bp_sads[0];
    min_pred = 0;
    for (cv = 2; cv <= 9; ++cv) begin
        if (min_err > bp_sads[cv]) begin
            min_err = bp_sads[cv];
            min_pred = cv + 2;
        end
    end

    process_commit = pixel_mod_cnt == BP_PRED_BLK_SIZE - 1 &&
                     cpnt_proc == BP_MAX_CPNT &&
                     (DSC_NATIVE_420 == 0 || cpnt_proc <= 1);
    bp_count_next = hpos == 0 ? 0 : bp_count;
    if (process_commit && DSC_BLOCK_PRED_ENABLE != 0 && hpos >= 9) begin
        if (min_pred > 2)
            bp_count_next = bp_count_next + 1;
        else
            bp_count_next = 0;
    end
    selected_pred = 8'd0;
    if (bp_count_next >= 3 && last_edge_next < 3)
        selected_pred = min_pred[7:0];
end

always_comb begin
    pred_map.vld = pred_pending;
    pred_map.data = prediction;
    resp.vld = (!active && response_pending && !pred_pending) ||
               (cmd.vld && cmd.rdy && cmd.data.opcode == 8'd1);
    init_response = '0;
    init_response.slice_id = cmd.data.slice_id;
    init_response.group_id = cmd.data.group_id;
    init_response.opcode = cmd.data.opcode;
    resp.data = response_pending ? command_response : init_response;
    cmd.rdy = !active && !response_pending && !pred_pending;

    line_req.vld = active && !awaiting && !pred_pending &&
                   cpnt_read < BP_NUM_COMPONENTS_3 && read_index < BP_LINE_SIZE_13;
    line_req.data = '0;
    line_req.data.slice_id = slice_id;
    line_req.data.component = {5'd0, cpnt_read};
    line_req.data.address = {3'd0, read_index};
    line_req.data.tag = 8'd1;
    line_resp.rdy = active && awaiting && !pred_pending;
end

always_ff @(posedge clk) begin : bp_sequential
    integer cv;
    integer init_component, init_block, init_vector;
    if (!rst_n) begin
        active <= 1'b0;
        awaiting <= 1'b0;
        response_pending <= 1'b0;
        pred_pending <= 1'b0;
        cpnt_read <= '0;
        cpnt_proc <= '0;
        read_index <= '0;
        hpos <= '0;
        slice_id <= '0;
        command_response <= '0;
        prediction <= '0;
        bp_count <= 0;
        last_edge_count <= 0;
        edge_detected <= 1'b0;
        for (init_component = 0; init_component < 4; ++init_component) begin
            for (init_vector = 0; init_vector < BP_RANGE; ++init_vector) begin
                pred_err[init_component][init_vector] <= '0;
                for (init_block = 0; init_block < BP_SIZE; ++init_block)
                    last_err[init_component][init_block][init_vector] <= '0;
            end
        end
    end else begin
        // 1. A queued prediction drains before any other unit activity.
        if (pred_pending) begin
            if (pred_map.rdy)
                pred_pending <= 1'b0;
        end else if (!active) begin
            // 2. Idle command/response handling.  A response send and a new
            // command accept are deliberately not combined in one tick.
            if (response_pending) begin
                if (resp.rdy)
                    response_pending <= 1'b0;
            end else if (cmd.vld && cmd.rdy) begin
                command_response <= '0;
                command_response.slice_id <= cmd.data.slice_id;
                command_response.group_id <= cmd.data.group_id;
                command_response.opcode <= cmd.data.opcode;
                if (cmd.data.opcode == 2) begin
                    slice_id <= cmd.data.slice_id;
                    cpnt_read <= '0;
                    cpnt_proc <= '0;
                    hpos <= '0;
                    read_index <= '0;
                    awaiting <= 1'b0;
                    active <= 1'b1;
                    // C++ fills lines with midpoints here.  Every element later
                    // consumed by processing is overwritten by the full bounded
                    // line-read phase, so resetting the data RAM is unnecessary.
                end else begin
                    response_pending <= !resp.rdy;
                    if (cmd.data.opcode == 1) begin
                        cpnt_read <= '0;
                        cpnt_proc <= '0;
                        hpos <= '0;
                        read_index <= '0;
                        awaiting <= 1'b0;
                        bp_count <= 0;
                        last_edge_count <= 0;
                        edge_detected <= 1'b0;
                        for (init_component = 0; init_component < 4; ++init_component) begin
                            for (init_vector = 0; init_vector < BP_RANGE; ++init_vector) begin
                                pred_err[init_component][init_vector] <= '0;
                                for (init_block = 0; init_block < BP_SIZE; ++init_block)
                                    last_err[init_component][init_block][init_vector] <= '0;
                            end
                        end
                    end else begin
                        command_response.status <= 8'd2;
                    end
                end
            end
        end else if (awaiting) begin
            // 3. A request is outstanding: only its response can advance state.
            if (line_resp.vld && line_resp.rdy) begin
                if (int'(cpnt_read) < BP_PLANES && int'(read_index) >= BP_PADDING_LEFT &&
                    int'(read_index) < BP_PADDING_LEFT + MODEL_INTERNAL_WIDTH)
                    lines[int'(cpnt_read)*MODEL_INTERNAL_WIDTH + int'(read_index) - BP_PADDING_LEFT]
                        <= line_resp.data.sample;
                read_index <= read_index + 1'b1;
                awaiting <= 1'b0;
            end
        end else if (cpnt_read < BP_NUM_COMPONENTS_3) begin
            // 4. Component-major, address-minor previous-line reads.
            if (read_index < BP_LINE_SIZE_13) begin
                if (line_req.vld && line_req.rdy)
                    awaiting <= 1'b1;
            end else begin
                cpnt_read <= cpnt_read + 1'b1;
                read_index <= '0;
            end
        end else if (hpos < BP_WIDTH_13) begin
            // 5. Reference processing order is hpos outer, component inner.
            if (DSC_NATIVE_420 == 0 || cpnt_proc <= 1) begin
                if (hpos == 0) begin
                    bp_count <= 0;
                    for (init_component = 0; init_component < BP_NUM_COMPONENTS; ++init_component)
                        for (init_block = 0; init_block < BP_SIZE; ++init_block)
                            for (init_vector = 0; init_vector < BP_RANGE; ++init_vector)
                                last_err[init_component][init_block][init_vector] <= '0;
                end
                for (cv = BP_RANGE-1; cv > 0; --cv)
                    history[cpnt_proc][cv] <= history[cpnt_proc][cv-1];
                history[cpnt_proc][0] <= recon_value;
                edge_detected <= edge_next;
                last_edge_count <= last_edge_next;
                for (cv = 0; cv < BP_RANGE; ++cv)
                    pred_err[cpnt_proc][cv] <= pred_err_next[cv][7:0];
                if (pixel_mod_cnt == BP_PRED_BLK_SIZE - 1) begin
                    for (cv = 0; cv < BP_RANGE; ++cv)
                        last_err[cpnt_proc][cursamp][cv] <= pred_err_next[cv][7:0];
                end
                if (process_commit) begin
                    bp_count <= bp_count_next;
                    prediction <= '0;
                    prediction.slice_id <= slice_id;
                    prediction.block_index <= 16'(int'(hpos) / BP_PRED_BLK_SIZE);
                    prediction.pred_type <= selected_pred;
                    pred_pending <= 1'b1;
                end
            end
            if (cpnt_proc == BP_LAST_CPNT) begin
                cpnt_proc <= '0;
                hpos <= hpos + 1'b1;
            end else begin
                cpnt_proc <= cpnt_proc + 1'b1;
            end
        end else begin
            // Completion follows the last pred_map drain, never precedes it.
            active <= 1'b0;
            response_pending <= 1'b1;
        end
    end
end
