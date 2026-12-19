#pragma once

#include "core_units.hpp"
#include "flatness.h"
#include "mode_commit.h"
#include "entropy.h"
#include "rate_control.h"
#include "substream_mux.h"
#include "slice_output.h"

namespace dsce_v2_generated {

inline subc_flat_cfg_t make_flat_config(const ModelConfig& cfg) {
    subc_flat_cfg_t result{};
    result.dsc_version_minor = cfg.dsc.dsc_version_minor;
    result.native_420 = cfg.dsc.native_420;
    result.num_components = cfg.num_components;
    result.slice_width = cfg.internal_width;
    result.bits_per_component = cfg.dsc.bits_per_component;
    std::copy(std::begin(cfg.cpnt_depth), std::end(cfg.cpnt_depth), result.cpnt_bit_depth);
    result.quant_table_luma = cfg.quant_luma;
    result.quant_table_chroma = cfg.quant_chroma;
    result.flatness_min_qp = cfg.dsc.flatness_min_qp;
    result.flatness_max_qp = cfg.dsc.flatness_max_qp;
    result.flatness_det_thresh = cfg.dsc.flatness_det_thresh;
    result.very_flat_qp = cfg.dsc.very_flat_qp;
    result.somewhat_flat_qp_delta = cfg.dsc.somewhat_flat_qp_delta;
    result.somewhat_flat_qp_thresh = cfg.dsc.somewhat_flat_qp_thresh;
    result.rc_last_range_max_qp = cfg.dsc.rc_range_parameters[14].range_max_qp;
    return result;
}

class FlatnessUnit : public AutoRegisteredUnit<FlatnessUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "FlatnessUnit";
    static constexpr const char* unit_description = "Flatness analysis and explicit QP suggestions";
    InPort<QpBroadcast> qp{this, "qp", QueueDepth{2}};
    COMMAND_MEMBERS;
    InPort<LineReadResp> orig_resp{this, "orig_resp", QueueDepth{2}};
    OutPort<LineReadReq> orig_req{this, "orig_req", SendRate{2}};

    explicit FlatnessUnit(const ParameterSet* params)
        : AutoRegisteredUnit("flatness"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          config_(make_flat_config(cfg_)) { reset(); }

    void reset() {
        subc_flat_init(&state_);
        active_ = false;
        awaiting_ = false;
        response_pending_ = false;
        response_ = {};
    }

    void tick() override {
        while (qp.tryReceive()) {}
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
            if (auto input = orig_resp.tryReceive()) {
                orig_[cpnt_][read_index_++] = input->sample;
                awaiting_ = false;
            }
            return;
        }
        const int size = std::min(cfg_.internal_width + 15, int(request_.arg0) + 5 + 19);
        if (read_index_ < size) {
            LineReadReq request{};
            request.slice_id = request_.slice_id;
            request.component = cpnt_;
            request.address = read_index_;
            request.tag = 0;
            if (orig_req.send(request)) awaiting_ = true;
            return;
        }
        if (++cpnt_ < cfg_.num_components) {
            read_index_ = request_.arg0 + 5;
            return;
        }
        subc_flat_qp_suggestion_t suggestion{};
        subc_flat_adjust(&state_, &config_, orig_ptr_.data(), request_.arg0, request_.arg1,
                         request_.arg1, group_, request_.arg2, previous_qp_, &suggestion);
        // VLCUnit's fpos branch side effect: at a supergroup-first group the
        // latched flatness type is clamped to 0 below the QP threshold.
        subc_flat_latch_syntax(&state_, &config_, request_.arg1, group_, nullptr, nullptr, nullptr);
        const int very_flat = subc_flat_check_orig(&config_, request_.arg1, orig_ptr_.data(), request_.arg0);
        const uint32_t prev_flat = (static_cast<uint32_t>(state_.prev_flatness_type & 0xff) << 8) |
                                   static_cast<uint32_t>(state_.prev_first_flat + 1);
        // QP suggestion is packed as (prev_qp << 8) | st_qp; the controller
        // applies it to RC state before rate control, as the reference does.
        response_ = response(request_, bits_u32(((suggestion.prev_qp & 0xff) << 8) |
                                                (suggestion.st_qp & 0xff)),
                             prev_flat, bits_u32(very_flat));
        active_ = false;
        response_pending_ = true;
    }

private:
    ModuleResponse handle(const ModuleCommand& request) {
        if (request.opcode == 1) {
            reset();
            return response(request);
        }
        return response(request, 0, 0, 0, 2);
    }

    void start(const ModuleCommand& request) {
        request_ = request;
        group_ = request.group_id;
        previous_qp_ = request.arg3;
        cpnt_ = 0;
        read_index_ = request_.arg0 + 5;
        awaiting_ = false;
        active_ = true;
        for (auto& line : orig_) line.fill(0);
        orig_ptr_ = {orig_[0].data(), orig_[1].data(), orig_[2].data(), orig_[3].data()};
    }

    ModelConfig cfg_;
    subc_flat_cfg_t config_{};
    subc_flat_state_t state_{};
    ModuleCommand request_{};
    std::array<std::array<int, 4111>, 4> orig_{};
    std::array<const int*, 4> orig_ptr_{};
    bool active_ = false;
    bool awaiting_ = false;
    int cpnt_ = 0;
    int read_index_ = 0;
    int group_ = 0;
    int previous_qp_ = 0;
};

class ModeCommitUnit : public AutoRegisteredUnit<ModeCommitUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "ModeCommitUnit";
    static constexpr const char* unit_description = "MPP/ICH decision and final reconstruction commit";
    // Largest group is 4 units x 3 samples; matches RTL MC_MAX_RESULTS.
    static constexpr std::size_t kMaxBufferedResults = 12;
    InPort<PqrResult> pqr_result{this, "pqr_result", QueueDepth{2}};
    COMMAND_MEMBERS;
    OutPort<ModeCommit> commit{this, "commit", SendRate{2}};
    OutPort<ReconSample> recon{this, "recon", SendRate{16}};
    OutPort<LineWrite> line_write{this, "line_write", SendRate{4}};
    OutPort<LeftRecon> left_recon{this, "left_recon", SendRate{2}};

    explicit ModeCommitUnit(const ParameterSet* params)
        : AutoRegisteredUnit("mode_commit"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          flat_config_(make_flat_config(cfg_)), output_dir_(params->output_dir.value()),
          core_id_(params->core_id.value()) {
        std::filesystem::create_directories(output_dir_);
        std::ofstream(output_dir_ / ("mode-c" + std::to_string(core_id_) + ".txt")).close();
        std::ofstream(output_dir_ / ("recon-c" + std::to_string(core_id_) + ".events.tsv")).close();
        make_config();
        reset();
    }

    void reset() {
        subc_mc_init(&state_);
        results_.clear();
        committed_results_.clear();
        writes_.clear();
        recon_.clear();
        for (int cpnt = 0; cpnt < 4; ++cpnt) {
            curr_[cpnt].fill(1 << (cfg_.cpnt_depth[cpnt] - 1));
            orig_[cpnt].fill(1 << (cfg_.cpnt_depth[cpnt] - 1));
        }
        response_pending_ = false;
        commit_index_ = cfg_.num_components;
        commit_done_ = true;
        commit_queued_ = false;
        group_ = {};
        group_.use_orig_is_flat = 1;
        group_.orig_is_flat = 0;
    }

    void tick() override {
        // RTL: pqr_result.rdy = mc_result_count < MC_MAX_RESULTS, i.e. the
        // 12-entry group accumulator (4 units x 3 samples) gates the pin.
        if (results_.size() < kMaxBufferedResults) {
            if (auto result = pqr_result.tryReceive()) results_.push_back(*result);
        }
        // RTL retries a pending response on every edge, including while commit
        // outputs drain; only a new command needs the idle shell.
        const bool was_pending = response_pending_;
        if (was_pending && resp.send(response_)) response_pending_ = false;
        if (!writes_.empty()) {
            if (line_write.send(writes_.front())) writes_.pop_front();
            return;
        }
        if (commit_index_ < cfg_.num_components) {
            LeftRecon left{};
            left.slice_id = slice_id_;
            left.group_id = group_id_;
            left.component = commit_index_;
            left.sample = result_.left_recon[commit_index_];
            if (left_recon.send(left)) ++commit_index_;
            return;
        }
        if (!recon_.empty()) {
            if (recon.send(recon_.front())) {
                const auto sample = recon_.front();
                std::ofstream event(output_dir_ / ("recon-c" + std::to_string(core_id_) + ".events.tsv"), std::ios::app);
                event << "E " << localCycle() << ' ' << sample.slice_id << ' ' << sample.x << ' ' << sample.y << ' '
                      << static_cast<unsigned>(sample.component) << ' ' << sample.sample << '\n';
                recon_.pop_front();
            }
            return;
        }
        if (!commit_done_) {
            ModeCommit done{};
            done.slice_id = slice_id_;
            done.group_id = group_id_;
            done.last = 1;
            if (commit.send(done)) commit_done_ = true;
            return;
        }
        if (!was_pending) {
            if (auto request = cmd.tryReceive()) {
                response_ = handle(*request);
                response_pending_ = true;
            }
            if (response_pending_ && resp.send(response_)) response_pending_ = false;
        }
    }

private:
    void make_config() {
        config_.dsc_version_minor = cfg_.dsc.dsc_version_minor;
        config_.native_420 = cfg_.dsc.native_420;
        config_.native_422 = cfg_.dsc.native_422;
        config_.bits_per_component = cfg_.dsc.bits_per_component;
        config_.bits_per_pixel = cfg_.dsc.bits_per_pixel;
        config_.chunk_size = cfg_.dsc.chunk_size;
        config_.vbr_enable = cfg_.dsc.vbr_enable;
        config_.initial_xmit_delay = cfg_.dsc.initial_xmit_delay;
        config_.slice_width = cfg_.internal_width;
        config_.num_components = cfg_.num_components;
        config_.units_per_group = cfg_.units_per_group;
        std::copy(std::begin(cfg_.unit_ctype), std::end(cfg_.unit_ctype), config_.unit_ctype);
        std::copy(std::begin(cfg_.cpnt_depth), std::end(cfg_.cpnt_depth), config_.cpnt_bit_depth);
        config_.pixels_in_group = 3;
        config_.ich_indices_in_group = 3;
        config_.quant_table_luma = cfg_.quant_luma;
        config_.quant_table_chroma = cfg_.quant_chroma;
        config_.flatness = &flat_config_;
    }

    ModuleResponse handle(const ModuleCommand& request) {
        if (request.opcode == 1) {
            reset();
            return response(request);
        }
        if (request.opcode == 5) {
            for (int unit = 0; unit < 4; ++unit) {
                group_.predicted_size[unit] = (request.arg0 >> (unit * 8)) & 0xff;
            }
            return response(request);
        }
        if (request.opcode == 6) {
            group_.orig_within_qerr[request.arg0] = request.arg1;
            ich_lookup_[request.arg0] = request.arg2;
            return response(request);
        }
        if (request.opcode == 7) {
            group_.ich_pixels[request.arg0][0] = request.arg1;
            group_.ich_pixels[request.arg0][1] = request.arg2;
            return response(request);
        }
        if (request.opcode == 8) {
            group_.ich_pixels[request.arg0][2] = request.arg1;
            group_.ich_pixels[request.arg0][3] = request.arg2;
            return response(request);
        }
        if (request.opcode == 9) {
            group_.buffer_fullness = bits_i32(request.arg0);
            group_.num_bits_chunk = bits_i32(request.arg1);
            group_.pixel_count = bits_i32(request.arg2);
            return response(request);
        }
        if (request.opcode == 10) {
            group_.orig_is_flat = bits_i32(request.arg0);
            return response(request);
        }
        if (request.opcode == 11) {
            vpos_ = request.arg0;
            return response(request);
        }
        if (request.opcode == 2) {
            const int expected = cfg_.units_per_group * request.arg3;
            if (static_cast<int>(results_.size()) < expected) return retry_response(request, results_.size(), expected);
            commit_queued_ = false;
            group_.hpos = request.arg0;
            group_.samp_mod_cnt = request.arg3;
            group_.qp = request.arg1;
            group_.prev_primary_qp = request.arg2;
            group_.group_count = request.group_id;
            group_.force_p1_ich2 = 0;
            // Reference initializes origWithinQerr for every pixel in the
            // group; a partial end-of-line group's missing samples stay 1.
            for (int sample = static_cast<int>(request.arg3); sample < 3; ++sample) {
                group_.orig_within_qerr[sample] = 1;
            }
            group_.curr_line = curr_ptr_.data();
            group_.orig_line = orig_ptr_.data();
            for (int unit = 0; unit < 4; ++unit) {
                for (int sample = 0; sample < 3; ++sample) {
                    group_.quantized_residual[unit][sample] = 0;
                    group_.midpoint_recon[unit][sample] = 0;
                }
                group_.max_error[unit] = 0;
                group_.max_mid_error[unit] = 0;
                group_.max_ich_error[unit] = 0;
            }
            build_group();
            std::ofstream trace(output_dir_ / ("mode-c" + std::to_string(core_id_) + ".txt"), std::ios::app);
            trace << request.slice_id << ' ' << request.group_id << ' ' << group_.orig_is_flat;
            for (int unit = 0; unit < cfg_.units_per_group; ++unit) {
                trace << ' ' << group_.predicted_size[unit] << ' ' << group_.orig_within_qerr[unit]
                      << ' ' << group_.max_error[unit] << ' ' << group_.max_mid_error[unit] << ' ' << group_.max_ich_error[unit];
            }
            trace << '\n';
            if (subc_mc_commit_group(&state_, &config_, &group_, &result_) != 0) {
                return response(request, 0, 0, 0, 2);
            }
            slice_id_ = request.slice_id;
            group_id_ = request.group_id;
            return response(request, result_.force_mpp, result_.ich_selected, result_.write_count);
        }
        if (request.opcode == 3) {
            if (!commit_queued_) {
                queue_commit();
                commit_queued_ = true;
            }
            if (!writes_.empty() || !recon_.empty() || commit_index_ < cfg_.num_components || !commit_done_) {
                return retry_response(request, writes_.size(), commit_index_);
            }
            return response(request, result_.force_mpp, result_.ich_selected, result_.write_count);
        }
        return response(request, 0, 0, 0, 2);
    }

    void build_group() {
        committed_results_ = results_;
        const auto sorted = results_;
        for (const auto& result : sorted) {
            const int unit = result.unit;
            const int sample = result.sample;
            if (unit >= cfg_.units_per_group || sample >= 3) continue;
            const int cpnt = cfg_.unit_ctype[unit];
            group_.quantized_residual[unit][sample] = result.normal_residual;
            group_.midpoint_recon[unit][sample] = result.midpoint_recon;
            const int index = 5 + result.hpos;
            curr_[cpnt][index] = result.normal_recon;
            orig_[cpnt][index] = result.original;
            const int original = static_cast<int>(result.original);
            const auto adjust = [&](int recon) {
                const int error = std::abs(original - recon);
                return cfg_.dsc.full_ich_err_precision ? error : error >> (cfg_.dsc.bits_per_component - 8);
            };
            group_.max_error[unit] = std::max(group_.max_error[unit], adjust(result.normal_recon));
            group_.max_mid_error[unit] = std::max(group_.max_mid_error[unit], adjust(result.midpoint_recon));
            // The reference accumulates ICH error only for samples that hit,
            // pairing that sample's original with its own ICH candidate.
            if (!group_.orig_within_qerr[sample]) continue;
            const int candidate = static_cast<int>(group_.ich_pixels[sample][cpnt]);
            const int error = std::abs(original - candidate);
            const int scaled = cfg_.dsc.full_ich_err_precision ? error : error >> (cfg_.dsc.bits_per_component - 8);
            group_.max_ich_error[unit] = std::max(group_.max_ich_error[unit], scaled);
        }
        results_.clear();
    }

    void queue_commit() {
        writes_.clear();
        recon_.clear();
        // Base reconstruction is followed by MPP/ICH writes, preserving the
        // original PQR -> MPP -> ICH commit order.
        for (const auto& result : committed_results_) {
            LineWrite write{};
            write.slice_id = slice_id_;
            write.component = cfg_.unit_ctype[result.unit];
            write.address = result.hpos + 5;
            write.sample = result.normal_recon;
            writes_.push_back(write);
        }
        for (int index = 0; index < result_.write_count; ++index) {
            const auto& source = result_.writes[index];
            curr_[source.cpnt][source.index] = source.value;
            LineWrite write{};
            write.slice_id = slice_id_;
            write.component = source.cpnt;
            write.address = source.index;
            write.sample = source.value;
            writes_.push_back(write);
        }
        if (group_.hpos >= cfg_.internal_width - 1) {
            for (int cpnt = 0; cpnt < cfg_.num_components; ++cpnt) {
                for (int hpos = 0; hpos < cfg_.internal_width; ++hpos) {
                    ReconSample sample{};
                    sample.slice_id = slice_id_;
                    sample.x = hpos;
                    sample.y = vpos_;
                    sample.component = cpnt;
                    sample.sample = curr_[cpnt][hpos + 5];
                    recon_.push_back(sample);
                }
            }
        }
        committed_results_.clear();
        commit_index_ = 0;
        commit_done_ = false;
    }

    ModelConfig cfg_;
    std::filesystem::path output_dir_;
    uint32_t core_id_ = 0;
    subc_flat_cfg_t flat_config_{};
    subc_mc_cfg_t config_{};
    subc_mc_state_t state_{};
    subc_mc_group_t group_{};
    subc_mc_result_t result_{};
    std::vector<PqrResult> results_;
    std::vector<PqrResult> committed_results_;
    std::array<std::array<int, 4111>, 4> curr_{};
    std::array<std::array<int, 4111>, 4> orig_{};
    std::array<const int*, 4> curr_ptr_{curr_[0].data(), curr_[1].data(), curr_[2].data(), curr_[3].data()};
    std::array<const int*, 4> orig_ptr_{orig_[0].data(), orig_[1].data(), orig_[2].data(), orig_[3].data()};
    std::array<int, 3> ich_lookup_{};
    std::deque<LineWrite> writes_;
    std::deque<ReconSample> recon_;
    uint32_t slice_id_ = 0;
    uint32_t group_id_ = 0;
    int vpos_ = 0;
    int commit_index_ = 0;
    bool commit_done_ = false;
    bool commit_queued_ = false;
};

}  // namespace dsce_v2_generated

#include "ich_unit.hpp"
