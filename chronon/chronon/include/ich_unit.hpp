#pragma once

#include "core_units.hpp"
#include "ich.h"

namespace dsce_v2_generated {

inline subc_ich_cfg_t make_ich_config(const ModelConfig& cfg) {
    subc_ich_cfg_t result{};
    result.native_420 = cfg.dsc.native_420;
    result.native_422 = cfg.dsc.native_422;
    result.dsc_version_minor = cfg.dsc.dsc_version_minor;
    result.num_components = cfg.num_components;
    result.slice_width = cfg.internal_width;
    result.multi_slice_per_line = cfg.slice_width != cfg.dsc.pic_width;
    result.bits_per_component = cfg.dsc.bits_per_component;
    std::copy(std::begin(cfg.cpnt_depth), std::end(cfg.cpnt_depth), result.cpnt_bit_depth);
    result.quant_table_luma = cfg.quant_luma;
    result.quant_table_chroma = cfg.quant_chroma;
    result.pixels_in_group = 3;
    return result;
}

class IchUnit : public AutoRegisteredUnit<IchUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "IchUnit";
    static constexpr const char* unit_description = "Tagged-line ICH lookup and MRU history";
    InPort<ModeCommit> commit{this, "commit", QueueDepth{4}};
    COMMAND_MEMBERS;
    InPort<LineReadResp> orig_resp{this, "orig_resp", QueueDepth{2}};
    InPort<LineReadResp> line_resp{this, "line_resp", QueueDepth{2}};
    OutPort<LineReadReq> orig_req{this, "orig_req", SendRate{2}};
    OutPort<LineReadReq> line_req{this, "line_req", SendRate{2}};

    struct DebugState {
        uint32_t phase, component, read_index, opcode;
        bool active, awaiting, response_pending;
        uint64_t orig_sends, orig_receives;
    };

    DebugState debug_state() const {
        return {static_cast<uint32_t>(phase_), static_cast<uint32_t>(cpnt_),
                static_cast<uint32_t>(read_index_), request_.opcode,
                active_, awaiting_, response_pending_, orig_sends_, orig_receives_};
    }

    bool debug_read_complete() const { return read_index_ >= read_end(); }

    explicit IchUnit(const ParameterSet* params)
        : AutoRegisteredUnit("ich"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          config_(make_ich_config(cfg_)), output_dir_(params->output_dir.value()),
          core_id_(params->core_id.value()) {
        std::filesystem::create_directories(output_dir_);
        std::ofstream(output_dir_ / ("ich-c" + std::to_string(core_id_) + ".txt")).close();
        reset();
    }

    void reset() {
        const int init_values[4] = {1 << (cfg_.cpnt_depth[0] - 1), 1 << (cfg_.cpnt_depth[1] - 1),
                                    1 << (cfg_.cpnt_depth[2] - 1), 1 << (cfg_.cpnt_depth[3] - 1)};
        subc_ich_init(&state_, &config_, init_values);
        subc_ich_begin_group(&state_);
        active_ = false;
        awaiting_ = false;
        response_pending_ = false;
        response_ = {};
        hit_ = 0;
        lookup_ = 0;
        pixels_.fill(0);
        // The RTL reset also returns the read pointer and phase to their idle
        // values (ich_component/ich_read_index/ich_state <= 0/IDLE).
        phase_ = Phase::Done;
        cpnt_ = 0;
        read_index_ = 0;
    }

    void tick() override {
        while (commit.tryReceive()) {}
        if (!active_) {
            bool created_this_tick = false;
            bool same_cycle_response = false;
            if (!response_pending_) {
                if (auto request = cmd.tryReceive()) {
                    if (request->opcode == 2 || request->opcode == 3) {
                        start(*request);
                    } else {
                        response_ = handle(*request);
                        response_pending_ = true;
                        created_this_tick = true;
                        // The RTL drives the response combinationally only for
                        // opcodes 1 and 4; every other command stores a
                        // registered pending response that can be sent from the
                        // following tick.
                        same_cycle_response = request->opcode == 1 || request->opcode == 4;
                    }
                }
            }
            if (response_pending_ && (!created_this_tick || same_cycle_response)) {
                if (resp.send(response_)) response_pending_ = false;
            }
            return;
        }
        if (awaiting_) {
            if (phase_ == Phase::Orig) {
                if (auto input = orig_resp.tryReceive()) {
                    ++orig_receives_;
                    orig_[cpnt_][read_index_++] = input->sample;
                    awaiting_ = false;
                }
            } else if (auto input = line_resp.tryReceive()) {
                if (phase_ == Phase::Prev) prev_[cpnt_][read_index_++] = input->sample;
                else curr_[cpnt_][read_index_++] = input->sample;
                awaiting_ = false;
            }
            return;
        }
        const int components = phase_ == Phase::Prev && cfg_.dsc.native_420 ? 4 : cfg_.num_components;
        if (cpnt_ >= components) {
            next_phase();
            return;
        }
        if (read_index_ < read_end()) {
            LineReadReq request{};
            request.slice_id = request_.slice_id;
            request.component = cpnt_;
            request.address = read_index_;
            request.tag = phase_ == Phase::Prev ? 1 : 0;
            if (phase_ == Phase::Orig) {
                if (orig_req.send(request)) {
                    awaiting_ = true;
                    ++orig_sends_;
                }
            } else if (line_req.send(request)) {
                awaiting_ = true;
            }
            return;
        }
        ++cpnt_;
        read_index_ = read_start();
    }

private:
    enum class Phase { Prev, Curr, Orig, Done };

    int read_start() const {
        const int x = request_.arg0;
        if (phase_ == Phase::Curr) return x + 2;
        if (phase_ == Phase::Orig) return x + 5;
        // The final advance leaves the last window base on the idle address bus.
        if (phase_ == Phase::Done) return x + (request_.opcode == 2 ? 2 : 5);
        const int radius = cfg_.dsc.native_420 || cfg_.dsc.native_422 ? 2 : 3;
        const int center = std::min(std::max((x / 3) * 3 + 1, radius),
                                    cfg_.internal_width - radius - 1);
        return center + 2;
    }

    int read_end() const {
        return read_start() + (phase_ == Phase::Prev ? 7 : phase_ == Phase::Curr ? 3 : 1);
    }

    void next_phase() {
        if (phase_ == Phase::Prev) {
            phase_ = request_.opcode == 2 ? Phase::Curr : Phase::Orig;
        } else {
            phase_ = Phase::Done;
        }
        cpnt_ = 0;
        read_index_ = read_start();
        if (phase_ == Phase::Done) finish();
    }

    void finish() {
        active_ = false;
        response_pending_ = true;
        if (request_.opcode == 2) {
            int cleared = 0, updated = 0;
            subc_ich_update(&state_, &config_, request_.arg0, request_.arg1,
                            request_.arg2, request_.arg3, curr_ptr_.data(), prev_ptr_.data(),
                            &cleared, &updated);
            subc_ich_begin_group(&state_);
            response_ = response(request_, cleared, updated);
            std::ofstream history(output_dir_ / ("ich-c" + std::to_string(core_id_) + ".txt"), std::ios::app);
            history << "update " << request_.slice_id << ' ' << request_.group_id << ' '
                    << request_.arg0 << ' ' << request_.arg1 << ' ' << request_.arg2 << ' ' << request_.arg3
                    << " curr " << curr_[0][5] << ' ' << curr_[0][6] << ' ' << curr_[0][7];
            for (int index = 0; index < 4; ++index) {
                history << ' ' << state_.valid[index] << ':' << state_.pixels[0][index];
            }
            history << '\n';
            return;
        }
        const int hpos = request_.arg0;
        const int vpos = request_.arg1;
        hit_ = subc_ich_orig_within_qerr(&state_, &config_, hpos, vpos, request_.arg2,
                                         request_.arg3, orig_ptr_.data(), prev_ptr_.data());
        if (hit_) {
            unsigned orig[4];
            for (int cpnt = 0; cpnt < cfg_.num_components; ++cpnt) orig[cpnt] = orig_[cpnt][5 + hpos];
            lookup_ = subc_ich_pick_best(&state_, &config_, hpos, orig, prev_ptr_.data(), vpos);
            unsigned pixels[4] = {0, 0, 0, 0};
            subc_ich_lookup(&state_, &config_, lookup_, pixels, hpos,
                            vpos == 0 || (vpos == 1 && cfg_.dsc.native_420), vpos & 1,
                            prev_ptr_.data());
            std::copy(pixels, pixels + 4, pixels_.begin());
        }
        response_ = response(request_, hit_, lookup_, pixels_[0]);
        std::ofstream trace(output_dir_ / ("ich-c" + std::to_string(core_id_) + ".txt"), std::ios::app);
        trace << request_.slice_id << ' ' << request_.group_id << ' ' << request_.arg0 << ' ' << request_.arg1 << ' '
              << hit_ << ' ' << lookup_ << ' ' << pixels_[0] << ' ' << pixels_[1] << ' ' << pixels_[2] << ' ' << pixels_[3] << '\n';
    }

    ModuleResponse handle(const ModuleCommand& request) {
        if (request.opcode == 1) {
            reset();
            return response(request);
        }
        if (request.opcode == 4) return response(request, pixels_[1], pixels_[2], pixels_[3]);
        return response(request, 0, 0, 0, 2);
    }

    void start(const ModuleCommand& request) {
        request_ = request;
        active_ = true;
        awaiting_ = false;
        phase_ = Phase::Prev;
        cpnt_ = 0;
        read_index_ = read_start();
        for (auto& line : prev_) line.fill(1 << (cfg_.cpnt_depth[0] - 1));
        for (auto& line : curr_) line.fill(1 << (cfg_.cpnt_depth[0] - 1));
        for (auto& line : orig_) line.fill(1 << (cfg_.cpnt_depth[0] - 1));
        prev_ptr_ = {prev_[0].data(), prev_[1].data(), prev_[2].data(), prev_[3].data()};
        curr_ptr_ = {curr_[0].data(), curr_[1].data(), curr_[2].data(), curr_[3].data()};
        orig_ptr_ = {orig_[0].data(), orig_[1].data(), orig_[2].data(), orig_[3].data()};
    }

    ModelConfig cfg_;
    std::filesystem::path output_dir_;
    uint32_t core_id_ = 0;
    subc_ich_cfg_t config_{};
    subc_ich_state_t state_{};
    ModuleCommand request_{};
    Phase phase_ = Phase::Done;
    std::array<std::array<int, 4111>, 4> prev_{};
    std::array<std::array<int, 4111>, 4> curr_{};
    std::array<std::array<int, 4111>, 4> orig_{};
    std::array<const int*, 4> prev_ptr_{};
    std::array<const int*, 4> curr_ptr_{};
    std::array<const int*, 4> orig_ptr_{};
    bool active_ = false;
    bool awaiting_ = false;
    uint64_t orig_sends_ = 0, orig_receives_ = 0;
    int cpnt_ = 0;
    int read_index_ = 0;
    int hit_ = 0;
    int lookup_ = 0;
    std::array<int, 4> pixels_{};
};

}  // namespace dsce_v2_generated
