#pragma once

#include <deque>

#include "full_common.hpp"
#include "block_prediction.h"
#include "subc_line_store.h"
#include "subc_pqr.h"

namespace dsce_v2_generated {

inline ModuleCommand command(uint32_t slice, uint32_t group, uint32_t opcode,
                             uint32_t arg0 = 0, uint32_t arg1 = 0, uint32_t arg2 = 0, uint32_t arg3 = 0) {
    ModuleCommand result{};
    result.slice_id = slice;
    result.group_id = group;
    result.opcode = opcode;
    result.arg0 = arg0;
    result.arg1 = arg1;
    result.arg2 = arg2;
    result.arg3 = arg3;
    return result;
}

inline ModuleResponse response(const ModuleCommand& cmd, uint32_t value0 = 0,
                               uint32_t value1 = 0, uint32_t value2 = 0, uint32_t status = 0) {
    ModuleResponse result{};
    result.slice_id = cmd.slice_id;
    result.group_id = cmd.group_id;
    result.opcode = cmd.opcode;
    result.status = status;
    result.value0 = value0;
    result.value1 = value1;
    result.value2 = value2;
    return result;
}

inline ModuleResponse retry_response(const ModuleCommand& cmd, uint32_t value0 = 0, uint32_t value1 = 0) {
    return response(cmd, value0, value1, 0, 1);
}

#define COMMAND_MEMBERS \
    InPort<ModuleCommand> cmd{this, "cmd", QueueDepth{2}}; \
    OutPort<ModuleResponse> resp{this, "resp", SendRate{2}}; \
    bool response_pending_ = false; \
    ModuleResponse response_{}

#define COMMAND_TICK \
    if (!response_pending_) { \
        if (auto request = cmd.tryReceive()) { \
            response_ = handle(*request); \
            response_pending_ = true; \
        } \
    } \
    if (response_pending_ && resp.send(response_)) response_pending_ = false

class ConfigUnit : public AutoRegisteredUnit<ConfigUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "ConfigUnit";
    static constexpr const char* unit_description = "Validated configuration and PPS distribution";
    InPort<ConfigWord> config_write{this, "config_write", QueueDepth{4}};
    OutPort<ConfigWord> config_read_response{this, "config_read_response", SendRate{2}};

    explicit ConfigUnit(const ParameterSet* params)
        : AutoRegisteredUnit("config"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          output_dir_(params->output_dir.value()) {
        std::filesystem::create_directories(output_dir_);
        subc_error_t error{};
        if (subc_write_pps(pps_.data(), &cfg_.dsc, &error) != SUBC_OK) {
            throw std::runtime_error("write_pps failed: " + std::string(error.message));
        }
        std::ofstream(output_dir_ / "pps.bin", std::ios::binary).write(
            reinterpret_cast<const char*>(pps_.data()), pps_.size());
    }

    void reset() { sent_ = false; }

    void tick() override {
        if (!sent_) {
            ConfigWord word{};
            word.config_id = cfg_.dsc.pps_identifier;
            word.field_index = 0;
            word.data = cfg_.dsc.pic_width | (cfg_.dsc.pic_height << 16);
            if (config_read_response.send(word)) sent_ = true;
        }
        while (config_write.tryReceive()) {}
    }

private:
    ModelConfig cfg_;
    std::filesystem::path output_dir_;
    std::array<uint8_t, SUBC_PPS_SIZE> pps_{};
    bool sent_ = false;
};

class FrameInputUnit : public AutoRegisteredUnit<FrameInputUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "FrameInputUnit";
    static constexpr const char* unit_description = "Raster input and coordinate stream";
    InPort<PixelSample> pixel_in{this, "pixel_in", QueueDepth{4}};
    InPort<ConfigWord> task{this, "task", QueueDepth{2}};
    OutPort<PixelSample> pixel{this, "pixel", SendRate{4}};

    explicit FrameInputUnit(const ParameterSet* params)
        : AutoRegisteredUnit("frame_input"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          picture_(load_ppm(params->input_file.value())) {}

    void reset() { index_ = 0; }

    void tick() override {
        while (task.tryReceive()) {}
        while (pixel_in.tryReceive()) {}
        const auto& cfg = cfg_.input;
        const int total = cfg.pic_width * cfg.pic_height * 3;
        if (index_ < total) {
            const int cpnt = index_ % 3;
            const int position = index_ / 3;
            const int x = position % cfg.pic_width;
            const int y = position / cfg.pic_width;
            const int slice_x = x / cfg_.slice_width;
            const int slice_y = y / cfg_.slice_height;
            PixelSample sample{};
            sample.slice_id = slice_y * ((cfg.pic_width + cfg_.slice_width - 1) / cfg_.slice_width) + slice_x;
            sample.x = x;
            sample.y = y;
            sample.component = cpnt;
            // position is in the cropped output raster; the source PPM keeps
            // its original row stride.  Index by x/y so cropping removes the
            // last column of every row instead of shifting all later rows.
            sample.sample = picture_.view.plane[cpnt].data[y * picture_.view.w + x];
            if (pixel.send(sample)) ++index_;
        }
    }

private:
    ModelConfig cfg_;
    Picture picture_;
    int index_ = 0;
};

class PixelFrontendUnit : public AutoRegisteredUnit<PixelFrontendUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "PixelFrontendUnit";
    static constexpr const char* unit_description = "Input conversion and original-line storage";
    InPort<PixelSample> pixel{this, "pixel", QueueDepth{4}};
    COMMAND_MEMBERS;
    InPort<LineReadReq> orig_req_pqr{this, "orig_req_pqr", QueueDepth{2}};
    InPort<LineReadReq> orig_req_ich{this, "orig_req_ich", QueueDepth{2}};
    InPort<LineReadReq> orig_req_flat{this, "orig_req_flat", QueueDepth{2}};
    OutPort<LineReadResp> orig_resp_pqr{this, "orig_resp_pqr", SendRate{2}};
    OutPort<LineReadResp> orig_resp_ich{this, "orig_resp_ich", SendRate{2}};
    OutPort<LineReadResp> orig_resp_flat{this, "orig_resp_flat", SendRate{2}};

    struct DebugState {
        bool pqr_pending, ich_pending, flat_pending;
        uint32_t ich_slice, ich_tag, ich_sample;
        uint64_t ich_requests, ich_responses;
    };

    DebugState debug_state() const {
        return {pqr_slot_.pending, ich_slot_.pending, flat_slot_.pending,
                ich_slot_.value.slice_id, ich_slot_.value.tag, ich_slot_.value.sample,
                ich_requests_, ich_responses_};
    }

    explicit PixelFrontendUnit(const ParameterSet* params)
        : AutoRegisteredUnit("pixel_frontend"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          raw_(make_picture(SUBC_COLOR_RGB, SUBC_CHROMA_444, cfg_.input.pic_width, cfg_.input.pic_height, cfg_.input.bits_per_component)) {
        reset();
    }

    void reset() {
        received_ = 0;
        prepared_ = false;
        for (auto& line : orig_) line.fill(0);
    }

    void tick() override {
        if (auto sample = pixel.tryReceive()) {
            if (sample->x < raw_.view.w && sample->y < raw_.view.h && sample->component < 3) {
                raw_.view.plane[sample->component].data[sample->y * raw_.view.w + sample->x] = sample->sample;
                ++received_;
            }
        }
        read_service(orig_req_pqr, orig_resp_pqr, pqr_slot_);
        read_service(orig_req_ich, orig_resp_ich, ich_slot_, &ich_requests_, &ich_responses_);
        read_service(orig_req_flat, orig_resp_flat, flat_slot_);
        COMMAND_TICK;
    }

private:
    template<typename ReqPort, typename RespPort>
    void read_service(ReqPort& req, RespPort& resp, SendSlot<LineReadResp>& slot,
                      uint64_t* requests = nullptr, uint64_t* responses = nullptr) {
        if (slot.pending) {
            if (resp.send(slot.value)) {
                slot.pending = false;
                if (responses) ++*responses;
            }
            return;
        }
        if (auto request = req.tryReceive()) {
            if (requests) ++*requests;
            slot.value = {};
            slot.value.slice_id = request->slice_id;
            slot.value.tag = request->tag;
            if (request->component < orig_.size() && request->address < orig_[0].size()) {
                slot.value.sample = orig_[request->component][request->address];
            }
            slot.pending = true;
        }
    }

    ModuleResponse handle(const ModuleCommand& request) {
        if (request.opcode == 1) {
            // Slice initialization preserves the read-only frame raster and
            // any already completed conversion; orig lines are rebuilt per line.
            for (auto& line : orig_) line.fill(0);
            return response(request);
        }
        if (request.opcode == 2) {
            if (!prepared_) {
                const int expected = raw_.view.w * raw_.view.h * 3;
                if (received_ != expected) return retry_response(request, received_, expected);
                prepared_ = true;
                picture_ = prepare_input_picture(raw_, cfg_);
            }
            const auto line_cfg = frontend_cfg(cfg_, request.arg1, request.arg2);
            subc_frontend_line_request_t line_request{&line_cfg, &picture_.view, static_cast<int>(request.arg0)};
            std::array<int32_t*, SUBC_NUM_COMPONENTS> lines{};
            for (int cpnt = 0; cpnt < cfg_.num_components; ++cpnt) lines[cpnt] = orig_[cpnt].data();
            subc_frontend_line_response_t line_response{};
            std::copy(lines.begin(), lines.end(), line_response.orig_line);
            subc_error_t error{};
            const auto status = subc_frontend_populate_orig_line(&line_request, &line_response, &error);
            return response(request, 0, 0, 0, status == SUBC_OK ? 0 : 1);
        }
        return response(request, 0, 0, 0, 2);
    }

    ModelConfig cfg_;
    Picture raw_;
    Picture picture_;
    SendSlot<LineReadResp> pqr_slot_, ich_slot_, flat_slot_;
    std::array<std::array<int32_t, 4111>, 4> orig_{};
    int received_ = 0;
    uint64_t ich_requests_ = 0, ich_responses_ = 0;
    bool prepared_ = false;
};

class LineStoreUnit : public AutoRegisteredUnit<LineStoreUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "LineStoreUnit";
    static constexpr const char* unit_description = "Unique-writer current/previous line storage";
    InPort<LineWrite> write{this, "write", QueueDepth{4}};
    InPort<LineReadReq> req_pqr{this, "req_pqr", QueueDepth{2}};
    InPort<LineReadReq> req_ich{this, "req_ich", QueueDepth{2}};
    InPort<LineReadReq> req_bp{this, "req_bp", QueueDepth{2}};
    COMMAND_MEMBERS;
    OutPort<LineReadResp> resp_pqr{this, "resp_pqr", SendRate{2}};
    OutPort<LineReadResp> resp_ich{this, "resp_ich", SendRate{2}};
    OutPort<LineReadResp> resp_bp{this, "resp_bp", SendRate{2}};

    explicit LineStoreUnit(const ParameterSet* params)
        : AutoRegisteredUnit("line_store"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          output_dir_(params->output_dir.value()), core_id_(params->core_id.value()) {
        std::filesystem::create_directories(output_dir_);
        std::ofstream(output_dir_ / ("line-c" + std::to_string(core_id_) + ".txt")).close();
        reset();
    }

    void reset() {
        subc_line_store_init(&store_);
        for (int cpnt = 0; cpnt < 4; ++cpnt) {
            for (int sample_index = 0; sample_index < SUBC_LS_CAPACITY; ++sample_index) {
                store_.curr[cpnt][sample_index] = 1 << (cfg_.cpnt_depth[cpnt] - 1);
                store_.curr_valid[cpnt][sample_index] = 1;
                for (int plane_index = 0; plane_index < 5; ++plane_index) {
                    store_.prev[plane_index][sample_index] = 1 << (cfg_.cpnt_depth[cpnt] - 1);
                    store_.prev_valid[plane_index][sample_index] = 1;
                }
            }
        }
    }

    void tick() override {
        if (auto value = write.tryReceive()) {
            std::ofstream trace(output_dir_ / ("line-c" + std::to_string(core_id_) + ".txt"), std::ios::app);
            trace << static_cast<unsigned>(value->component) << ' ' << value->address << ' ' << value->sample << '\n';
            subc_line_store_write_curr(&store_, value->component, value->address, value->sample);
        }
        read_service(req_pqr, resp_pqr, pqr_slot_);
        read_service(req_ich, resp_ich, ich_slot_);
        read_service(req_bp, resp_bp, bp_slot_);
        COMMAND_TICK;
    }

private:
    template<typename ReqPort, typename RespPort>
    void read_service(ReqPort& req, RespPort& resp, SendSlot<LineReadResp>& slot) {
        if (slot.pending) {
            if (resp.send(slot.value)) slot.pending = false;
            return;
        }
        if (auto request = req.tryReceive()) {
            slot.value = {};
            slot.value.slice_id = request->slice_id;
            slot.value.tag = request->tag;
            int value = 0, valid = 0;
            const int buffer = request->tag & 1;
            if (request->component < 4) {
                subc_line_store_read(&store_, buffer, request->component, request->address, &value, &valid);
            }
            slot.value.sample = value;
            slot.pending = true;
        }
    }

    ModuleResponse handle(const ModuleCommand& request) {
        if (request.opcode == 1) {
            reset();
            return response(request);
        }
        if (request.opcode == 2) {
            unsigned writes = 0;
            // Only the sub-C differential driver consumes the diagnostic checksum.
            const auto status = subc_line_store_commit_line(
                &store_, cfg_.num_components, cfg_.internal_width, cfg_.dsc.linebuf_depth,
                cfg_.dsc.native_420, request.arg0, cfg_.cpnt_depth, &writes, nullptr);
            return response(request, writes, 0, 0, status);
        }
        return response(request, 0, 0, 0, 2);
    }

    ModelConfig cfg_;
    std::filesystem::path output_dir_;
    uint32_t core_id_ = 0;
    subc_line_store_t store_{};
    SendSlot<LineReadResp> pqr_slot_, ich_slot_, bp_slot_;
};

class BlockPredictionUnit : public AutoRegisteredUnit<BlockPredictionUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "BlockPredictionUnit";
    static constexpr const char* unit_description = "End-of-line block prediction search";
    COMMAND_MEMBERS;
    InPort<LineReadResp> line_resp{this, "line_resp", QueueDepth{2}};
    OutPort<LineReadReq> line_req{this, "line_req", SendRate{2}};
    OutPort<PredMap> pred_map{this, "pred_map", SendRate{2}};

    explicit BlockPredictionUnit(const ParameterSet* params)
        : AutoRegisteredUnit("block_prediction"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())) {
        make_config();
        reset();
    }

    void reset() {
        subc_bp_init(&state_, &config_);
        active_ = false;
        response_pending_ = false;
        response_ = {};
        pending_.clear();
        cpnt_ = 0;
        cpnt_proc_ = 0;
        hpos_ = 0;
        read_index_ = 0;
    }

    void tick() override {
        // Predictions are emitted in block order once the interleaved search
        // for the line has produced them.
        if (!pending_.empty()) {
            if (pred_map.send(pending_.front())) pending_.pop_front();
            return;
        }
        if (!active_) {
            if (!response_pending_) {
                if (auto request = cmd.tryReceive()) {
                    if (request->opcode == 2) {
                        start(*request);
                    } else {
                        response_ = handle(*request);
                        response_pending_ = true;
                    }
                }
            }
            if (response_pending_ && resp.send(response_)) response_pending_ = false;
            return;
        }
        if (awaiting_) {
            if (auto input = line_resp.tryReceive()) {
                lines_[cpnt_][read_index_++] = input->sample;
                awaiting_ = false;
            }
            return;
        }
        const int line_size = cfg_.internal_width + SUBC_BP_PADDING_LEFT + 10;
        if (cpnt_ < cfg_.num_components) {
            if (read_index_ < line_size) {
                LineReadReq request{};
                request.slice_id = slice_id_;
                request.component = cpnt_;
                request.address = read_index_;
                request.tag = 1;
                if (line_req.send(request)) awaiting_ = true;
                return;
            }
            ++cpnt_;
            read_index_ = 0;
            if (cpnt_ < cfg_.num_components) lines_[cpnt_].fill(1 << (cfg_.cpnt_depth[cpnt_] - 1));
            return;
        }
        // Reference order: hPos outer, component inner.
        if (hpos_ < cfg_.internal_width) {
            int pred_type = 0;
            const int committed = subc_bp_process_sample(&state_, &config_, cpnt_proc_, hpos_,
                                                         lines_[cpnt_proc_].data(), &pred_type);
            if (committed) {
                PredMap prediction{};
                prediction.slice_id = slice_id_;
                prediction.block_index = hpos_ / 3;
                prediction.pred_type = pred_type;
                pending_.push_back(prediction);
            }
            if (++cpnt_proc_ >= cfg_.num_components) {
                cpnt_proc_ = 0;
                ++hpos_;
            }
            return;
        }
        active_ = false;
        response_pending_ = true;
    }

private:
    void make_config() {
        config_.block_pred_enable = cfg_.dsc.block_pred_enable;
        config_.native_420 = cfg_.dsc.native_420;
        config_.bits_per_component = cfg_.dsc.bits_per_component;
        config_.num_components = cfg_.num_components;
        config_.slice_width = cfg_.internal_width;
        std::copy(std::begin(cfg_.cpnt_depth), std::end(cfg_.cpnt_depth), config_.cpnt_bit_depth);
    }

    ModuleResponse handle(const ModuleCommand& request) {
        if (request.opcode == 1) {
            reset();
            return response(request);
        }
        return response(request, 0, 0, 0, 2);
    }

    void start(const ModuleCommand& request) {
        slice_id_ = request.slice_id;
        cpnt_ = 0;
        cpnt_proc_ = 0;
        hpos_ = 0;
        read_index_ = 0;
        for (int cpnt = 0; cpnt < 4; ++cpnt)
            lines_[cpnt].fill(1 << (cfg_.cpnt_depth[cpnt] - 1));
        active_ = true;
        response_ = response(request);
    }

    ModelConfig cfg_;
    subc_bp_cfg_t config_{};
    subc_bp_state_t state_{};
    bool active_ = false;
    bool awaiting_ = false;
    int cpnt_ = 0;
    int hpos_ = 0;
    int read_index_ = 0;
    int cpnt_proc_ = 0;
    uint32_t slice_id_ = 0;
    std::array<std::array<int, 4111>, 4> lines_{};
    std::deque<PredMap> pending_;
};

class PqrUnit : public AutoRegisteredUnit<PqrUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "PqrUnit";
    static constexpr const char* unit_description = "PQR transaction with per-tick midpoint convergence";
    InPort<PqrRequest> request{this, "request", QueueDepth{2}};
    InPort<LineReadResp> line_resp{this, "line_resp", QueueDepth{2}};
    InPort<LineReadResp> orig_resp{this, "orig_resp", QueueDepth{2}};
    InPort<PredMap> pred_map{this, "pred_map", QueueDepth{2}};
    InPort<LeftRecon> left_recon{this, "left_recon", QueueDepth{2}};
    OutPort<LineReadReq> line_req{this, "line_req", SendRate{2}};
    OutPort<LineReadReq> orig_req{this, "orig_req", SendRate{2}};
    OutPort<PqrResult> result{this, "result", SendRate{1}};

    explicit PqrUnit(const ParameterSet* params)
        : AutoRegisteredUnit("pqr"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          trace_path_(std::filesystem::path(params->output_dir.value()) /
                      ("pqr-c" + std::to_string(params->core_id.value()) + ".txt")) {
        std::filesystem::create_directories(trace_path_.parent_path());
        std::ofstream(trace_path_).close();
        std::ofstream(std::filesystem::path(params->output_dir.value()) /
                      ("pqr-c" + std::to_string(params->core_id.value()) + ".events.tsv")).close();
        reset();
    }

    void reset() {
        state_ = State::Idle;
        for (auto& values : residuals_) values = {0, 0, 0};
        predictions_.fill(0);
        left_.fill(0);
        clamp_iterations_ = 0;
    }

    void tick() override {
        if (auto prediction = pred_map.tryReceive()) predictions_[prediction->block_index] = prediction->pred_type;
        if (auto left = left_recon.tryReceive()) left_[left->component] = left->sample;
        switch (state_) {
        case State::Idle:
            if (auto input = request.tryReceive()) begin(*input);
            break;
        case State::ReadPrev:
            if (read_one(line_req, line_resp, prev_component(), prev_indices_[read_index_], 1, prev_[prev_indices_[read_index_]])) {
                if (++read_index_ == 6) {
                    read_index_ = 0;
                    state_ = State::ReadCurr;
                }
            }
            break;
        case State::ReadCurr:
            if (read_one(line_req, line_resp, component(), h_offset_ - 1, 0, curr_[h_offset_ - 1])) {
                if (pred_type_ >= 2) {
                    state_ = State::ReadBlock;
                } else {
                    state_ = State::ReadOrig;
                }
            }
            break;
        case State::ReadBlock:
            if (read_one(line_req, line_resp, component(), block_index_, 0, curr_[block_index_])) state_ = State::ReadOrig;
            break;
        case State::ReadOrig:
            if (read_one(orig_req, orig_resp, component(), request_.hpos + 5, 0, original_)) {
                compute();
            }
            break;
        case State::Clamp:
            if (subc_pqr_midpoint_clamp_done(result_.midpoint_residual,
                    subc_max_residual_size(request_.component_depth, request_.qlevel))) {
                finish();
            } else {
                result_.midpoint_residual = subc_pqr_midpoint_clamp_step(result_.midpoint_residual);
                ++clamp_iterations_;
            }
            break;
        case State::Send:
            if (result.send(result_)) {
                write_trace();
                state_ = State::Idle;
            }
            break;
        }
    }

private:
    enum class State { Idle, ReadPrev, ReadCurr, ReadBlock, ReadOrig, Clamp, Send };

    template<typename ReqPort, typename RespPort>
    bool read_one(ReqPort& req, RespPort& resp, int component, int address, int tag, int& destination) {
        if (awaiting_) {
            if (auto input = resp.tryReceive()) {
                destination = input->sample;
                awaiting_ = false;
                return true;
            }
            return false;
        }
        LineReadReq request{};
        request.slice_id = request_.slice;
        request.component = component;
        request.address = address;
        request.tag = tag;
        if (req.send(request)) {
            awaiting_ = true;
        }
        return false;
    }

    int component() const { return cfg_.unit_ctype[request_.unit]; }
    int prev_component() const {
        const int cpnt = component();
        return cpnt == 2 && cfg_.dsc.native_420 ? cpnt + (request_.vpos & 1) : cpnt;
    }

    void begin(const PqrRequest& input) {
        if (last_slice_ != input.slice) {
            reset();
            last_slice_ = input.slice;
        }
        // The reference clears quantizedResidual after every coded group, so a
        // group's first sample predicts with zero earlier residuals.
        if (input.sample == 0 && input.unit == 0) {
            for (auto& residual : residuals_) residual.fill(0);
        }
        request_ = input;
        result_ = {};
        result_.slice = input.slice;
        result_.hpos = input.hpos;
        result_.vpos = input.vpos;
        result_.sample = input.sample;
        result_.unit = input.unit;
        result_.qp = input.qp;
        result_.original = 0;
        const int cpnt = component();
        prev_.fill(1 << (request_.component_depth - 1));
        curr_.fill(1 << (request_.component_depth - 1));
        h_offset_ = (request_.hpos / 3) * 3 + 5;
        prev_indices_ = {h_offset_ - 2, h_offset_ - 1, h_offset_, h_offset_ + 1, h_offset_ + 2, h_offset_ + 3};
        pred_type_ = request_.vpos == 0 ? 1 : predictions_[request_.hpos / 3];
        if (cfg_.dsc.native_420 && cpnt == 2) pred_type_ = request_.vpos <= 1 ? 1 : 0;
        block_index_ = request_.hpos + 5 - 1 - (pred_type_ >= 2 ? pred_type_ - 2 : 0);
        read_index_ = 0;
        awaiting_ = false;
        state_ = State::ReadPrev;
    }

    template<typename ReqPort, typename RespPort>
    bool unused(ReqPort&, RespPort&);

    void compute() {
        const auto& residual = residuals_[request_.unit];
        const int predicted = subc_sample_predict(prev_.data(), curr_.data(), request_.hpos, pred_type_,
                                                  request_.qlevel, request_.component_depth, residual[0], residual[1]);
        const int midpoint = subc_find_midpoint(request_.component_depth, left_[component()], request_.qlevel);
        result_.original = original_;
        result_.normal_residual = subc_pqr_normal_residual(original_, predicted, request_.qlevel);
        result_.midpoint_residual = subc_pqr_midpoint_residual_raw(original_, midpoint, request_.qlevel);
        result_.normal_recon = subc_pqr_reconstruct(predicted, result_.normal_residual,
                                                    request_.qlevel, request_.component_depth);
        predicted_ = predicted;
        midpoint_ = midpoint;
        residuals_[request_.unit][request_.sample] = result_.normal_residual;
        state_ = State::Clamp;
    }

    void finish() {
        result_.midpoint_recon = subc_pqr_reconstruct(midpoint_, result_.midpoint_residual,
                                                      request_.qlevel, request_.component_depth);
        state_ = State::Send;
    }

    void write_trace() const {
        std::ofstream output(trace_path_, std::ios::app);
        output << result_.slice << ' ' << result_.hpos << ' ' << result_.vpos << ' '
               << static_cast<unsigned>(result_.sample) << ' ' << static_cast<unsigned>(result_.unit) << ' '
               << static_cast<unsigned>(result_.qp) << ' '
               << result_.normal_residual << ' ' << result_.midpoint_residual << ' '
               << result_.normal_recon << ' ' << result_.midpoint_recon << ' '
               << result_.original << '\n';
        const auto core = trace_path_.stem().string().substr(5);
        std::ofstream event(trace_path_.parent_path() / ("pqr-c" + core + ".events.tsv"), std::ios::app);
        event << "Q " << localCycle() << ' ' << result_.slice << ' ' << result_.hpos << ' ' << result_.vpos << ' '
              << static_cast<unsigned>(result_.sample) << ' ' << static_cast<unsigned>(result_.unit) << ' '
              << static_cast<unsigned>(result_.qp) << ' '
              << result_.normal_residual << ' ' << result_.midpoint_residual << ' '
              << result_.normal_recon << ' ' << result_.midpoint_recon << ' '
              << result_.original << '\n';
    }

    ModelConfig cfg_;
    std::filesystem::path trace_path_;
    State state_;
    PqrRequest request_{};
    PqrResult result_{};
    std::array<int, 64> prev_{};
    std::array<int, 64> curr_{};
    std::array<int, 6> prev_indices_{};
    std::array<std::array<int, 3>, 4> residuals_{};
    std::array<int, 2048> predictions_{};
    std::array<int, 4> left_{};
    int h_offset_ = 0;
    int block_index_ = 0;
    int read_index_ = 0;
    int pred_type_ = 0;
    int original_ = 0;
    int predicted_ = 0;
    int midpoint_ = 0;
    int clamp_iterations_ = 0;
    uint32_t last_slice_ = UINT32_MAX;
    bool awaiting_ = false;
};

}  // namespace dsce_v2_generated
