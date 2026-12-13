#pragma once

#include <set>
#include <iostream>

#include "stream_units.hpp"

namespace dsce_v2_generated {

inline subc_ent_config_t make_entropy_config(const ModelConfig& cfg) {
    subc_ent_config_t result{};
    result.bits_per_component = cfg.dsc.bits_per_component;
    result.dsc_version_minor = cfg.dsc.dsc_version_minor;
    result.convert_rgb = cfg.dsc.convert_rgb;
    result.native_420 = cfg.dsc.native_420;
    result.native_422 = cfg.dsc.native_422;
    result.flatness_min_qp = cfg.dsc.flatness_min_qp;
    result.flatness_max_qp = cfg.dsc.flatness_max_qp;
    result.somewhat_flat_qp_thresh = cfg.dsc.somewhat_flat_qp_thresh;
    result.units_per_group = cfg.units_per_group;
    std::copy(std::begin(cfg.unit_ctype), std::end(cfg.unit_ctype), result.unit_cpnt);
    std::copy(std::begin(cfg.unit_ssp), std::end(cfg.unit_ssp), result.unit_ssp);
    std::copy(std::begin(cfg.cpnt_depth), std::end(cfg.cpnt_depth), result.cpnt_bit_depth);
    std::copy(std::begin(cfg.ich_index_map), std::end(cfg.ich_index_map), result.ich_index_unit_map);
    result.quant_table_luma = cfg.quant_luma;
    result.quant_table_chroma = cfg.quant_chroma;
    return result;
}

class EntropyUnit : public AutoRegisteredUnit<EntropyUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "EntropyUnit";
    static constexpr const char* unit_description = "Per-SSP VLC group syntax";
    InPort<PqrResult> pqr_result{this, "pqr_result", QueueDepth{2}};
    COMMAND_MEMBERS;
    OutPort<SyntaxElement> syntax{this, "syntax", SendRate{2}};

    explicit EntropyUnit(const ParameterSet* params)
        : AutoRegisteredUnit("entropy"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          config_(make_entropy_config(cfg_)), ssp_id_(params->core_id.value()),
          output_dir_(params->output_dir.value()) {
        std::filesystem::create_directories(output_dir_);
        std::ofstream(output_dir_ / ("entropy-" + std::to_string(ssp_id_) + ".txt")).close();
        reset();
    }

    void reset() {
        subc_ent_init(&state_);
        results_.clear();
        events_.clear();
        event_index_ = 0;
        done_sent_ = true;
        group_ = {};
        result_ = {};
    }

    void tick() override {
        if (auto result = pqr_result.tryReceive()) {
            // Each SSP owns the full group decision state (ICH, predicted
            // sizes); only its own syntax events are emitted downstream.
            if (result->unit < cfg_.units_per_group) results_.push_back(*result);
        }
        if (event_index_ < events_.size()) {
            const auto& event = events_[event_index_];
            SyntaxElement output{};
            output.slice_id = slice_id_;
            output.group_id = group_id_;
            output.ssp = event.ssp;
            output.data = event.value;
            output.nbits = event.nbits;
            if (syntax.send(output)) ++event_index_;
            return;
        }
        if (!done_sent_) {
            // End-of-group marker on the same stream: the mux must not finalize
            // the group before every SSP's events have been received.
            SyntaxElement marker{};
            marker.slice_id = slice_id_;
            marker.group_id = group_id_;
            marker.ssp = static_cast<uint8_t>(ssp_id_);
            marker.data = static_cast<uint32_t>(events_.size());
            marker.nbits = 0xFF;
            if (syntax.send(marker)) done_sent_ = true;
            return;
        }
        COMMAND_TICK;
    }

private:
    ModuleResponse handle(const ModuleCommand& request) {
        if (request.opcode == 1) {
            reset();
            return response(request);
        }
        if (request.opcode == 6) {
            group_.orig_within_qerr[request.arg0] = request.arg1;
            group_.ich_lookup[request.arg0] = request.arg2;
            return response(request);
        }
        if (request.opcode == 7) {
            subc_ent_set_prev_flatness(&state_, static_cast<int>(request.arg0) - 1, request.arg1);
            return response(request);
        }
        if (request.opcode == 2) {
            if (static_cast<int>(results_.size()) < static_cast<int>(request.arg3)) {
                return retry_response(request, results_.size(), request.arg3);
            }
            group_.group_index = request.group_id;
            group_.primary_qp = request.arg1;
            group_.force_mpp = request.arg0 & 1;
            group_.force_p1_ich2 = 0;
            group_.ich_decision = (request.arg0 >> 1) & 1;
            group_.ich_indices_in_group = 3;
            // The reference clears the residual arrays after coding each group;
            // a partial last group therefore codes zeros for samples that were
            // never predicted instead of stale values from the previous group.
            for (int unit_ = 0; unit_ < SUBC_ENT_MAX_UNITS; ++unit_) {
                for (int sample_ = 0; sample_ < SUBC_ENT_SAMPLES_PER_UNIT; ++sample_) {
                    group_.quantized_residual[unit_][sample_] = 0;
                    group_.quantized_residual_mid[unit_][sample_] = 0;
                }
            }
            for (const auto& result : results_) {
                if (result.unit >= 4 || result.sample >= 3) continue;
                group_.quantized_residual[result.unit][result.sample] = result.normal_residual;
                group_.quantized_residual_mid[result.unit][result.sample] = result.midpoint_residual;
            }
            // Reference pads a partial end-of-line group: ICH lookup repeats the
            // rightmost real sample and the missing samples count as within qerr.
            for (int sample_ = static_cast<int>(request.arg3); sample_ < 3; ++sample_) {
                group_.ich_lookup[sample_] = static_cast<int>(request.arg3) > 0
                    ? group_.ich_lookup[static_cast<int>(request.arg3) - 1] : 0;
                group_.orig_within_qerr[sample_] = 1;
            }
            results_.clear();
            if (subc_ent_code_group(&config_, &state_, &group_, &result_) != SUBC_ENT_OK) {
                return response(request, 0, 0, 0, 2);
            }
            events_.clear();
            ssp_bits_ = 0;
            std::ofstream trace(output_dir_ / ("entropy-" + std::to_string(ssp_id_) + ".txt"), std::ios::app);
            trace << request.slice_id << ' ' << request.group_id << ' ' << ssp_id_ << ' '
                  << group_.primary_qp << ' ' << group_.force_mpp << ' ' << group_.ich_decision << ' '
                  << state_.first_flat << ' ' << state_.prev_ich_selected << ' ' << state_.ich_selected << ' '
                  << result_.predicted_size[0] << ' ' << result_.predicted_size[1]
                  << ' ' << result_.predicted_size[2] << ' ' << result_.rc_size_unit[0] << ' '
                  << result_.rc_size_unit[1] << ' ' << result_.rc_size_unit[2] << '\n';
            for (int index = 0; index < result_.event_count; ++index) {
                if (result_.events[index].ssp == ssp_id_) {
                    events_.push_back(result_.events[index]);
                    ssp_bits_ += result_.events[index].nbits;
                }
            }
            event_index_ = 0;
            slice_id_ = request.slice_id;
            group_id_ = request.group_id;
            done_sent_ = false;
            uint32_t packed_rc = 0, packed_predicted = 0;
            for (int unit = 0; unit < 4; ++unit) {
                packed_rc |= static_cast<uint32_t>(result_.rc_size_unit[unit] & 0xff) << (unit * 8);
                uint32_t predicted = static_cast<uint32_t>(result_.predicted_size[unit] & 0x7f);
                // Bit 7 carries this unit's midpoint flag; each SSP only packs
                // the unit it owns, and the controller gathers the full mask.
                if (result_.midpoint_selected[unit]) predicted |= 0x80u;
                packed_predicted |= predicted << (unit * 8);
            }
            trace << "packed " << packed_rc << ' ' << packed_predicted << '\n';
            return response(request, ssp_bits_, packed_rc, packed_predicted);
        }
        if (request.opcode == 3) {
            uint32_t midpoint = 0;
            for (int unit = 0; unit < 4; ++unit) midpoint |= (result_.midpoint_selected[unit] & 1) << unit;
            return response(request, midpoint, bits_u32(state_.first_flat), result_.ich_selected);
        }
        if (request.opcode == 4) {
            const int unit = request.arg0;
            if (unit < 0 || unit >= 4) return response(request, 0, 0, 0, 2);
            return response(request, result_.rc_size_unit[unit], result_.predicted_size[unit],
                            result_.midpoint_selected[unit]);
        }
        return response(request, 0, 0, 0, 2);
    }

    ModelConfig cfg_;
    subc_ent_config_t config_{};
    subc_ent_state_t state_{};
    subc_ent_group_t group_{};
    subc_ent_result_t result_{};
    uint32_t ssp_id_ = 0;
    std::filesystem::path output_dir_;
    uint32_t slice_id_ = 0;
    uint32_t group_id_ = 0;
    int ssp_bits_ = 0;
    std::vector<PqrResult> results_;
    std::vector<subc_ent_bit_event_t> events_;
    size_t event_index_ = 0;
    bool done_sent_ = true;
};

inline subc_rc_config_t make_rc_config(const ModelConfig& cfg) {
    subc_rc_config_t result{};
    result.slice_width = cfg.internal_width;
    result.dsc_version_minor = cfg.dsc.dsc_version_minor;
    result.native_420 = cfg.dsc.native_420;
    result.native_422 = cfg.dsc.native_422;
    result.bits_per_component = cfg.dsc.bits_per_component;
    result.convert_rgb = cfg.dsc.convert_rgb;
    result.vbr_enable = cfg.dsc.vbr_enable;
    result.bits_per_pixel = cfg.dsc.bits_per_pixel;
    result.chunk_size = cfg.dsc.chunk_size;
    result.rcb_bits = cfg.dsc.rcb_bits;
    result.initial_xmit_delay = cfg.dsc.initial_xmit_delay;
    result.rc_model_size = cfg.dsc.rc_model_size;
    result.rc_tgt_offset_hi = cfg.dsc.rc_tgt_offset_hi;
    result.rc_tgt_offset_lo = cfg.dsc.rc_tgt_offset_lo;
    result.rc_edge_factor = cfg.dsc.rc_edge_factor;
    result.rc_quant_incr_limit0 = cfg.dsc.rc_quant_incr_limit0;
    result.rc_quant_incr_limit1 = cfg.dsc.rc_quant_incr_limit1;
    result.initial_scale_value = cfg.dsc.initial_scale_value;
    result.scale_decrement_interval = cfg.dsc.scale_decrement_interval;
    result.scale_increment_interval = cfg.dsc.scale_increment_interval;
    result.first_line_bpg_ofs = cfg.dsc.first_line_bpg_ofs;
    result.second_line_bpg_ofs = cfg.dsc.second_line_bpg_ofs;
    result.nfl_bpg_offset = cfg.dsc.nfl_bpg_offset;
    result.nsl_bpg_offset = cfg.dsc.nsl_bpg_offset;
    result.slice_bpg_offset = cfg.dsc.slice_bpg_offset;
    result.initial_offset = cfg.dsc.initial_offset;
    result.final_offset = cfg.dsc.final_offset;
    result.second_line_ofs_adj = cfg.dsc.second_line_ofs_adj;
    result.units_per_group = cfg.units_per_group;
    std::copy(std::begin(cfg.dsc.rc_buf_thresh), std::end(cfg.dsc.rc_buf_thresh), result.rc_buf_thresh);
    for (int i = 0; i < SUBC_RC_NUM_RANGES; ++i) {
        result.range[i].min_qp = cfg.dsc.rc_range_parameters[i].range_min_qp;
        result.range[i].max_qp = cfg.dsc.rc_range_parameters[i].range_max_qp;
        result.range[i].bpg_offset = cfg.dsc.rc_range_parameters[i].range_bpg_offset;
    }
    return result;
}

class RateControlUnit : public AutoRegisteredUnit<RateControlUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "RateControlUnit";
    static constexpr const char* unit_description = "RC buffer, group credit and next-group QP";
    COMMAND_MEMBERS;
    OutPort<QpBroadcast> qp{this, "qp", SendRate{2}};

    explicit RateControlUnit(const ParameterSet* params)
        : AutoRegisteredUnit("rate_control"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          config_(make_rc_config(cfg_)), output_dir_(params->output_dir.value()),
          core_id_(params->core_id.value()) {
        std::filesystem::create_directories(output_dir_);
        std::ofstream(output_dir_ / ("rc-c" + std::to_string(core_id_) + ".txt")).close();
        reset();
    }

    void reset() {
        subc_rc_init(&state_, &config_);
        events_.clear();
        group_ = {};
    }

    void tick() override {
        // RC events (chunk completions, clamps, offset flags) are delivered to
        // the controller through opcode 4; they must not be consumed locally.
        COMMAND_TICK;
    }

private:
    void collect(const subc_rc_result_t& result) {
        for (int index = 0; index < result.event_count; ++index) events_.push_back(result.events[index]);
    }

    ModuleResponse handle(const ModuleCommand& request) {
        if (request.opcode == 1) {
            reset();
            return response(request);
        }
        if (request.opcode == 8) {
            return response(request, bits_u32(state_.buffer_fullness), bits_u32(state_.num_bits_chunk),
                            bits_u32(state_.pixel_count));
        }
        if (request.opcode == 9) {
            return response(request, subc_rc_force_mpp(&config_, &state_), state_.st_qp, state_.prev_qp);
        }
        if (request.opcode == 10) {
            state_.st_qp = bits_i32(request.arg0);
            state_.prev_qp = bits_i32(request.arg1);
            return response(request);
        }
        if (request.opcode == 5) {
            for (int unit = 0; unit < 4; ++unit) {
                group_.rc_size_unit[unit] = (request.arg0 >> (unit * 8)) & 0xff;
                group_.predicted_size[unit] = (request.arg1 >> (unit * 8)) & 0xff;
                group_.midpoint_selected[unit] = (request.arg2 >> unit) & 1;
            }
            group_.ich_selected = request.arg3 & 1;
            group_.first_flat = bits_i32(request.arg3 >> 1) - 1;
            return response(request);
        }
        if (request.opcode == 2) {
            subc_rc_result_t result{};
            const auto status = subc_rc_credit_group(&config_, &state_, request.arg0, &result);
            collect(result);
            slice_id_ = request.slice_id;
            group_id_ = request.group_id;
            return response(request, state_.buffer_fullness, result.event_count, 0, status);
        }
        if (request.opcode == 3) {
            subc_rc_result_t offsets{};
            subc_rc_calc_fullness_offset(&config_, &state_, request.arg0, request.group_id,
                                         &group_.scale, &group_.bpg_offset, &offsets);
            collect(offsets);
            group_.vpos = request.arg0;
            group_.group_size = request.arg1;
            group_.throttle_offset = state_.rc_xform_offset;
            subc_rc_result_t result{};
            const auto status = subc_rc_update(&config_, &state_, &group_, &result);
            collect(result);
            slice_id_ = request.slice_id;
            group_id_ = request.group_id;
            std::ofstream trace(output_dir_ / ("rc-c" + std::to_string(core_id_) + ".txt"), std::ios::app);
            trace << request.slice_id << ' ' << request.group_id << ' ' << group_.throttle_offset << ' '
                  << group_.bpg_offset << ' ' << group_.scale << ' ' << group_.group_size << ' '
                  << state_.coded_group_size << ' ' << state_.rc_size_group << ' ' << state_.st_qp << ' '
                  << state_.prev_qp << ' ' << group_.predicted_size[0] << ' ' << group_.ich_selected << ' '
                  << group_.rc_size_unit[0] << ' ' << group_.rc_size_unit[1] << ' ' << group_.rc_size_unit[2] << '\n';
            return response(request, state_.st_qp, state_.prev_qp, result.event_count, status);
        }
        if (request.opcode == 7) {
            subc_rc_result_t result{};
            const auto status = subc_rc_remove_bits(&config_, &state_, &result);
            collect(result);
            slice_id_ = request.slice_id;
            group_id_ = request.group_id;
            return response(request, state_.chunk_count, result.event_count, 0, status);
        }
        if (request.opcode == 4) {
            if (events_.empty()) return retry_response(request);
            const auto event = events_.front();
            events_.pop_front();
            return response(request, event.type, event.value);
        }
        return response(request, 0, 0, 0, 2);
    }

    ModelConfig cfg_;
    std::filesystem::path output_dir_;
    uint32_t core_id_ = 0;
    subc_rc_config_t config_{};
    subc_rc_state_t state_{};
    subc_rc_group_t group_{};
    std::deque<subc_rc_event_t> events_;
    uint32_t slice_id_ = 0;
    uint32_t group_id_ = 0;
};

class SubstreamMuxUnit : public AutoRegisteredUnit<SubstreamMuxUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "SubstreamMuxUnit";
    static constexpr const char* unit_description = "Encoder FIFO/shifter and chunk emission";
    InPort<SyntaxElement> syntax0{this, "syntax0", QueueDepth{4}};
    InPort<SyntaxElement> syntax1{this, "syntax1", QueueDepth{4}};
    InPort<SyntaxElement> syntax2{this, "syntax2", QueueDepth{4}};
    InPort<SyntaxElement> syntax3{this, "syntax3", QueueDepth{4}};
    COMMAND_MEMBERS;
    OutPort<Chunk> chunk{this, "chunk", SendRate{4}};
    OutPort<ChunkMetadata> metadata{this, "metadata", SendRate{2}};

    struct DebugState {
        int post_mux_bits, error;
        std::array<int, 4> balance, shifter, se_size;
        uint64_t group_begins, group_ends;
    };

    DebugState debug_state() const {
        return {subc_mux_postmux_numbits(&mux_), subc_mux_error(&mux_),
                {subc_mux_balance_fullness(&mux_, 0), subc_mux_balance_fullness(&mux_, 1),
                 subc_mux_balance_fullness(&mux_, 2), subc_mux_balance_fullness(&mux_, 3)},
                {subc_mux_shifter_fullness(&mux_, 0), subc_mux_shifter_fullness(&mux_, 1),
                 subc_mux_shifter_fullness(&mux_, 2), subc_mux_shifter_fullness(&mux_, 3)},
                {subc_mux_se_size_fullness(&mux_, 0), subc_mux_se_size_fullness(&mux_, 1),
                 subc_mux_se_size_fullness(&mux_, 2), subc_mux_se_size_fullness(&mux_, 3)},
                group_begins_, group_ends_};
    }

    explicit SubstreamMuxUnit(const ParameterSet* params)
        : AutoRegisteredUnit("substream_mux"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          output_dir_(params->output_dir.value()), core_id_(params->core_id.value()) {
        std::filesystem::create_directories(output_dir_);
        std::ofstream(output_dir_ / ("syntax-c" + std::to_string(core_id_) + ".txt")).close();
        config_.num_ssps = cfg_.num_ssps;
        config_.mux_word_size = cfg_.dsc.mux_word_size;
        config_.max_se_size_macro = 4 * cfg_.dsc.bits_per_component + 4;
        std::copy(std::begin(cfg_.max_se_size), std::end(cfg_.max_se_size), config_.max_se_size);
        int shifter = 0, balance = 0, se_size = 0;
        subc_mux_required_buffer_bytes(&config_, &shifter, &balance, &se_size);
        for (int ssp = 0; ssp < 4; ++ssp) {
            shifter_[ssp].assign(shifter, 0);
            balance_[ssp].assign(balance, 0);
            se_size_[ssp].assign(se_size, 0);
            buffers_.shifter[ssp] = shifter_[ssp].data();
            buffers_.balance[ssp] = balance_[ssp].data();
            buffers_.se_size[ssp] = se_size_[ssp].data();
        }
        postmux_.assign(cfg_.dsc.chunk_size * cfg_.slice_height + 64, 0);
        buffers_.shifter_bytes = shifter;
        buffers_.balance_bytes = balance;
        buffers_.se_size_bytes = se_size;
        buffers_.postmux = postmux_.data();
        buffers_.postmux_bytes = postmux_.size();
        if (subc_mux_init(&mux_, &config_, &buffers_) != SUBC_MUX_OK) throw std::runtime_error("mux init failed");
    }

    void reset() {
        subc_mux_reset(&mux_);
        chunk_rows_.clear();
        chunks_.clear();
        emit_index_ = 0;
        metadata_index_ = 0;
        metadata_pending_ = false;
        group_begins_ = group_ends_ = 0;
        seen_.fill(0);
        expected_.fill(-1);
    }

    void tick() override {
        receive(syntax0);
        receive(syntax1);
        receive(syntax2);
        receive(syntax3);
        if (emit_index_ < chunks_.size()) {
            auto& item = chunks_[emit_index_];
            Chunk output{};
            output.slice_id = item.slice;
            output.band = item.band;
            output.x = item.x;
            output.y = item.y;
            output.data = item.data;
            output.byte_enable = item.enable;
            output.last = item.last;
            if (chunk.send(output)) ++emit_index_;
            return;
        }
        if (metadata_pending_) {
            const auto& row = chunk_rows_[metadata_index_];
            ChunkMetadata output{};
            output.slice_id = slice_id_;
            output.size = cfg_.dsc.vbr_enable ? row.size : cfg_.dsc.chunk_size;
            output.post_mux_bits = subc_mux_postmux_numbits(&mux_);
            output.last = metadata_index_ + 1 == chunk_rows_.size();
            if (metadata.send(output)) {
                if (++metadata_index_ == chunk_rows_.size()) metadata_pending_ = false;
            }
            return;
        }
        COMMAND_TICK;
    }

private:
    template<typename Port>
    void receive(Port& port) {
        if (auto event = port.tryReceive()) {
            const int ssp = event->ssp;
            if (event->nbits == 0xFF) {
                // Zero-width end-of-group marker carrying the event count.
                if (ssp >= 0 && ssp < 4) expected_[ssp] = static_cast<int>(event->data);
                return;
            }
            if (event->nbits > 32) return;
            std::ofstream trace(output_dir_ / ("syntax-c" + std::to_string(core_id_) + ".txt"), std::ios::app);
            trace << event->slice_id << ' ' << event->group_id << ' ' << static_cast<unsigned>(event->ssp)
                  << ' ' << event->data << ' ' << static_cast<unsigned>(event->nbits) << '\n';
            subc_mux_add_bits(&mux_, event->ssp, event->data, event->nbits);
            if (ssp >= 0 && ssp < 4) ++seen_[ssp];
        }
    }

    ModuleResponse handle(const ModuleCommand& request) {
        if (request.opcode == 1) {
            reset();
            return response(request);
        }
        if (request.opcode == 2) {
            ++group_begins_;
            seen_.fill(0);
            expected_.fill(-1);
            const auto status = subc_mux_group_begin(&mux_);
            return response(request, 0, 0, 0, status);
        }
        if (request.opcode == 3) {
            for (int ssp = 0; ssp < cfg_.num_ssps && ssp < 4; ++ssp) {
                if (expected_[ssp] < 0 || seen_[ssp] != expected_[ssp])
                    return retry_response(request, seen_[ssp], expected_[ssp]);
            }
            ++group_ends_;
            const auto status = subc_mux_group_end(&mux_, request.group_id);
            return response(request, 0, 0, 0, status);
        }
        if (request.opcode == 4) {
            const auto pending = subc_mux_se_size_pending(&mux_);
            if (pending) subc_mux_process_group(&mux_);
            return response(request, pending, subc_mux_postmux_numbits(&mux_), 0, subc_mux_error(&mux_));
        }
        if (request.opcode == 5) {
            slice_id_ = request.slice_id;
            const int row = request.arg0;
            const int size = request.arg1;
            const int x = request.arg2;
            const int band = request.arg3;
            if (row < 0 || size < 0) return response(request, 0, 0, 0, 2);
            chunk_rows_.push_back({row, size, x, band});
            return response(request);
        }
        if (request.opcode == 6) {
            make_chunks();
            slice_id_ = request.slice_id;
            metadata_pending_ = true;
            return response(request, chunks_.size(), subc_mux_postmux_numbits(&mux_));
        }
        return response(request, 0, 0, 0, 2);
    }

    void make_chunks() {
        chunks_.clear();
        emit_index_ = 0;
        const auto* data = subc_mux_postmux_data(&mux_);
        int total_bytes = cfg_.dsc.chunk_size * cfg_.slice_height;
        if (cfg_.dsc.vbr_enable) {
            // VBR: the emitted bytes are exactly the per-row chunk sizes.
            total_bytes = 0;
            for (const auto& row : chunk_rows_) total_bytes += row.size;
        }
        int offset = 0;
        const int columns = (cfg_.dsc.pic_width + cfg_.slice_width - 1) / cfg_.slice_width;
        for (const auto& row : chunk_rows_) {
            const int size = cfg_.dsc.vbr_enable ? row.size : cfg_.dsc.chunk_size;
            for (int position = 0; position < size; position += 8) {
                if (offset >= total_bytes) break;
                ChunkItem item{};
                item.slice = slice_id_;
                item.band = row.band;
                item.x = slice_id_ % columns;
                item.y = row.row;
                const int count = std::min(8, size - position);
                for (int index = 0; index < count && offset + index < total_bytes; ++index) {
                    item.data |= static_cast<uint64_t>(data[offset + index]) << (index * 8);
                    item.enable |= 1u << index;
                }
                item.last = offset + count >= total_bytes;
                chunks_.push_back(item);
                offset += count;
            }
        }
    }

    ModelConfig cfg_;
    std::filesystem::path output_dir_;
    uint32_t core_id_ = 0;
    subc_mux_config_t config_{};
    subc_mux_t mux_{};
    subc_mux_buffers_t buffers_{};
    std::array<std::vector<unsigned char>, 4> shifter_, balance_, se_size_;
    std::vector<unsigned char> postmux_;
    struct ChunkRow { int row, size, x, band; };
    std::vector<ChunkRow> chunk_rows_;
    struct ChunkItem {
        uint32_t slice = 0, band = 0, x = 0, y = 0;
        uint64_t data = 0;
        uint32_t enable = 0;
        bool last = false;
    };
    std::vector<ChunkItem> chunks_;
    size_t emit_index_ = 0;
    size_t metadata_index_ = 0;
    uint32_t slice_id_ = 0;
    bool metadata_pending_ = false;
    uint64_t group_begins_ = 0, group_ends_ = 0;
    std::array<int, 4> seen_{}, expected_{};
};

class SliceOutputUnit : public AutoRegisteredUnit<SliceOutputUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "SliceOutputUnit";
    static constexpr const char* unit_description = "Reconstruction and slice/chunk accounting";
    InPort<Chunk> chunk{this, "chunk", QueueDepth{4}};
    InPort<ChunkMetadata> metadata{this, "metadata", QueueDepth{2}};
    InPort<ReconSample> recon{this, "recon", QueueDepth{16}};
    COMMAND_MEMBERS;
    OutPort<Status> status{this, "status", SendRate{2}};

    explicit SliceOutputUnit(const ParameterSet* params)
        : AutoRegisteredUnit("slice_output"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          output_dir_(params->output_dir.value()) {
        const int width = cfg_.dsc.native_420 ? cfg_.dsc.pic_width / 2 : cfg_.dsc.pic_width;
        const auto chroma = cfg_.dsc.native_420 || cfg_.dsc.native_422 ? SUBC_CHROMA_444 : SUBC_CHROMA_444;
        picture_ = make_picture(SUBC_COLOR_YUV_HD, chroma, width, cfg_.dsc.pic_height, cfg_.dsc.bits_per_component);
        reset();
    }

    void reset() {
        for (auto& line : lines_) line.fill(0);
        chunk_sizes_.clear();
        compressed_.clear();
        response_pending_ = false;
        response_ = {};
        slice_id_ = 0;
        xstart_ = ystart_ = 0;
        post_mux_bits_ = 0;
        error_ = 0;
        done_ = true;
        initialized_ = false;
        completion_finalized_ = false;
    }

    void tick() override {
        if (auto input = chunk.tryReceive()) {
            for (int index = 0; index < 8; ++index) {
                if (input->byte_enable & (1u << index)) compressed_.push_back((input->data >> (index * 8)) & 0xff);
            }
        }
        if (auto input = metadata.tryReceive()) {
            chunk_sizes_.push_back(input->size);
        }
        if (auto input = recon.tryReceive()) {
            if (input->component < 4 && input->x < cfg_.internal_width) {
                lines_[input->component][input->x + 5] = input->sample;
            }
        }
        if (!done_) {
            Status done_status{};
            done_status.slice_id = slice_id_;
            done_status.done = 1;
            done_status.error = error_;
            done_status.post_mux_bits = post_mux_bits_;
            if (status.send(done_status)) done_ = true;
        }
        if (!response_pending_) {
            if (auto request = cmd.tryReceive()) {
                response_ = handle(*request);
                response_pending_ = true;
            }
        }
        if (response_pending_ && resp.send(response_)) {
            response_pending_ = false;
        }
    }

private:
    ModuleResponse handle(const ModuleCommand& request) {
        if (request.opcode == 1) {
            if (!done_) return retry_response(request);
            reset();
            slice_id_ = request.slice_id;
            xstart_ = request.arg0;
            ystart_ = request.arg1;
            initialized_ = true;
            return response(request);
        }
        if (!initialized_) return response(request, 0, 0, 0, 2);
        if (request.opcode == 2) {
            subc_slice_output_cfg_t cfg{};
            cfg.slice_width = cfg_.internal_width;
            cfg.num_components = cfg_.num_components;
            cfg.xstart = xstart_;
            cfg.ystart = ystart_;
            cfg.native_420 = cfg_.dsc.native_420;
            cfg.native_422 = cfg_.dsc.native_422;
            std::array<const int32_t*, 4> lines{lines_[0].data(), lines_[1].data(), lines_[2].data(), lines_[3].data()};
            subc_slice_recon_request_t line_request{&cfg, static_cast<int>(request.arg0), lines.data()};
            subc_slice_recon_response_t line_response{&picture_.view};
            subc_error_t error{};
            const auto status = subc_slice_write_recon_line(&line_request, &line_response, &error);
            return response(request, 0, 0, 0, status);
        }
        if (request.opcode == 3) {
            if (completion_finalized_) {
                if (request.slice_id == slice_id_ && request.arg0 == post_mux_bits_) {
                    return response(request, chunk_sizes_.size(), post_mux_bits_);
                }
                return !done_ ? retry_response(request) : response(request, 0, 0, 0, 2);
            }
            const size_t expected_bytes = (request.arg0 + 7) / 8;
            if (compressed_.size() < expected_bytes || chunk_sizes_.size() < static_cast<size_t>(cfg_.slice_height)) {
                return retry_response(request, compressed_.size(), chunk_sizes_.size());
            }
            if (cfg_.dsc.vbr_enable) {
                chunk_sizes_.resize(cfg_.slice_height, 0);
                subc_error_t error{};
                const auto status = subc_slice_finalize_vbr_chunk_sizes(
                    chunk_sizes_.data(), cfg_.slice_height, cfg_.slice_height - 1,
                    request.arg0, &error);
                if (status != SUBC_OK) return response(request, 0, 0, 0, status);
            }
            post_mux_bits_ = request.arg0;
            write_slice_files();
            completion_finalized_ = true;
            done_ = false;
            return response(request, chunk_sizes_.size(), post_mux_bits_);
        }
        return response(request, 0, 0, 0, 2);
    }

    void write_slice_files() const {
        std::filesystem::create_directories(output_dir_);
        const subc_pic_view_t* output_view = &picture_.view;
        Picture converted;
        if (cfg_.dsc.convert_rgb) {
            converted = make_picture(SUBC_COLOR_RGB, SUBC_CHROMA_444,
                                     picture_.view.w, picture_.view.h, picture_.view.bits);
            auto frame_cfg = cfg_.dsc;
            frame_cfg.xstart = 0;
            frame_cfg.ystart = 0;
            frame_cfg.slice_width = picture_.view.w;
            frame_cfg.slice_height = picture_.view.h;
            subc_error_t error{};
            if (subc_frontend_ycocg_to_rgb(&picture_.view, &converted.view, &frame_cfg, &error) != SUBC_OK)
                throw std::runtime_error("ycocg_to_rgb reconstruction conversion failed");
            output_view = &converted.view;
        }
        std::ofstream recon(output_dir_ / ("recon-slice-" + std::to_string(slice_id_) + ".txt"));
        for (int cpnt = 0; cpnt < 3; ++cpnt) {
            for (int y = 0; y < output_view->h; ++y) {
                for (int x = 0; x < output_view->plane[cpnt].stride; ++x) {
                    recon << slice_id_ << ' ' << cpnt << ' ' << x << ' ' << y << ' '
                          << output_view->plane[cpnt].data[y * output_view->plane[cpnt].stride + x] << '\n';
                }
            }
        }
        std::ofstream chunks(output_dir_ / ("slice-" + std::to_string(slice_id_) + "-chunks.txt"));
        for (const auto size : chunk_sizes_) chunks << size << '\n';
        std::ofstream bytes(output_dir_ / ("slice-" + std::to_string(slice_id_) + ".bin"), std::ios::binary);
        bytes.write(reinterpret_cast<const char*>(compressed_.data()), compressed_.size());
    }

    ModelConfig cfg_;
    std::filesystem::path output_dir_;
    Picture picture_;
    std::array<std::array<int32_t, 4111>, 4> lines_{};
    std::vector<int> chunk_sizes_;
    std::vector<uint8_t> compressed_;
    uint32_t slice_id_ = 0;
    int xstart_ = 0, ystart_ = 0;
    uint32_t post_mux_bits_ = 0;
    uint32_t error_ = 0;
    bool done_ = true;
    bool initialized_ = false;
    bool completion_finalized_ = false;
};

class FrameOutputUnit : public AutoRegisteredUnit<FrameOutputUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "FrameOutputUnit";
    static constexpr const char* unit_description = "Ordered DSCF/VBR frame output";
    InPort<ConfigWord> task{this, "task", QueueDepth{2}};
    InPort<Chunk> chunk_c0{this, "chunk_c0", QueueDepth{16}};
    InPort<Chunk> chunk_c1{this, "chunk_c1", QueueDepth{16}};
    InPort<ChunkMetadata> metadata_c0{this, "metadata_c0", QueueDepth{4}};
    InPort<ChunkMetadata> metadata_c1{this, "metadata_c1", QueueDepth{4}};
    InPort<Status> status_c0{this, "status_c0", QueueDepth{2}};
    InPort<Status> status_c1{this, "status_c1", QueueDepth{2}};
    OutPort<Status> status{this, "status", SendRate{1}};
    OutPort<Chunk> dsc_out{this, "dsc_out", SendRate{16}};

    explicit FrameOutputUnit(const ParameterSet* params)
        : AutoRegisteredUnit("frame_output"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          output_dir_(params->output_dir.value()), grid_(frame_grid(cfg_)),
          stall_modulus_(params->stall_modulus.value()), stall_seed_(params->stall_seed.value()) {
        reset();
    }

    void reset() {
        buffers_.clear();
        sizes_.clear();
        completed_.clear();
        chunk_last_.clear();
        metadata_last_.clear();
        finalized_ = false;
        status_pending_ = false;
        error_ = 0;
        cycle_ = 0;
        lfsr_state_ = stall_seed_ & 0xffff;
        if (stall_seed_ && !lfsr_state_) throw std::runtime_error("LFSR seed must be nonzero");
    }

    void tick() override {
        const bool stalled = stall_seed_ ? ((lfsr_state_ & 3) == 0)
                                         : (stall_modulus_ && cycle_ % stall_modulus_ == 0);
        ++cycle_;
        if (stall_seed_) {
            const auto bit = ((lfsr_state_ >> 15) ^ (lfsr_state_ >> 13) ^
                              (lfsr_state_ >> 12) ^ (lfsr_state_ >> 10)) & 1;
            lfsr_state_ = ((lfsr_state_ >> 1) | (bit << 15)) & 0xffff;
        }
        while (task.tryReceive()) {}
        if (!stalled) {
            receive_chunk(chunk_c0);
            receive_chunk(chunk_c1);
            receive_metadata(metadata_c0);
            receive_metadata(metadata_c1);
            receive_status(status_c0);
            receive_status(status_c1);
        }
        if (!finalized_ && completed_.size() == static_cast<size_t>(grid_.slice_count) && all_slices_ready()) {
            finalize_frame();
            status_pending_ = true;
        }
        if (status_pending_) {
            Status result{};
            result.done = 1;
            result.error = error_;
            if (status.send(result)) status_pending_ = false;
        }
    }

private:
    void receive_chunk(InPort<Chunk>& port) {
        if (auto input = port.tryReceive()) {
            if (input->slice_id >= grid_.slice_count) {
                error_ = 2;
                return;
            }
            for (int index = 0; index < 8; ++index) {
                if (input->byte_enable & (1u << index)) buffers_[input->slice_id].push_back((input->data >> (index * 8)) & 0xff);
            }
            if (input->last) chunk_last_.insert(input->slice_id);
        }
    }

    void receive_metadata(InPort<ChunkMetadata>& port) {
        if (auto input = port.tryReceive()) {
            if (input->slice_id >= grid_.slice_count) {
                error_ = 2;
                return;
            }
            sizes_[input->slice_id].push_back(input->size);
            if (input->last) metadata_last_.insert(input->slice_id);
        }
    }

    void receive_status(InPort<Status>& port) {
        if (auto input = port.tryReceive()) {
            if (input->slice_id >= grid_.slice_count || !input->done || input->error) {
                error_ = input->error ? input->error : 2;
                return;
            }
            completed_.insert(input->slice_id);
        }
    }

    bool slice_ready(int slice) const {
        const auto sizes = sizes_.find(slice);
        const auto buffer = buffers_.find(slice);
        if (sizes == sizes_.end() || sizes->second.size() != static_cast<size_t>(cfg_.slice_height) ||
            !metadata_last_.contains(slice)) {
            return false;
        }
        size_t expected = 0;
        if (cfg_.dsc.vbr_enable) {
            for (const auto size : sizes->second) expected += static_cast<size_t>(size);
        } else {
            expected = static_cast<size_t>(cfg_.slice_height) * cfg_.dsc.chunk_size;
            for (const auto size : sizes->second) {
                if (size != cfg_.dsc.chunk_size) return false;
            }
        }
        const size_t actual = buffer == buffers_.end() ? 0 : buffer->second.size();
        return actual == expected && (expected == 0 || chunk_last_.contains(slice));
    }

    bool all_slices_ready() const {
        if (error_) return false;
        for (int slice = 0; slice < grid_.slice_count; ++slice) {
            if (!completed_.contains(slice) || !slice_ready(slice)) return false;
        }
        return true;
    }

    void finalize_frame() {
        std::filesystem::create_directories(output_dir_);
        std::ofstream output(output_dir_ / "out.dsc", std::ios::binary);
        std::array<uint8_t, SUBC_DSCF_HEADER_SIZE> header{};
        std::ifstream pps(output_dir_ / "pps.bin", std::ios::binary);
        pps.read(reinterpret_cast<char*>(header.data() + 4), SUBC_PPS_SIZE);
        std::memcpy(header.data(), "DSCF", 4);
        output.write(reinterpret_cast<const char*>(header.data()), header.size());
        const int bands = (grid_.slice_count + grid_.slices_per_line - 1) / grid_.slices_per_line;
        for (int band = 0; band < bands; ++band) {
            std::vector<const uint8_t*> slices;
            std::vector<const int*> chunk_sizes;
            std::vector<std::vector<int>> default_sizes;
            const int first = band * grid_.slices_per_line;
            const int count = std::min(grid_.slices_per_line, grid_.slice_count - first);
            for (int index = 0; index < count; ++index) {
                const int slice = first + index;
                slices.push_back(buffers_[slice].data());
                if (cfg_.dsc.vbr_enable) {
                    chunk_sizes.push_back(sizes_[slice].data());
                } else {
                    default_sizes.emplace_back(cfg_.slice_height, cfg_.dsc.chunk_size);
                }
            }
            if (!cfg_.dsc.vbr_enable) {
                for (const auto& sizes : default_sizes) chunk_sizes.push_back(sizes.data());
            }
            std::vector<uint8_t> payload(1024 * 1024);
            subc_frame_mux_request_t request{};
            request.slices_per_line = count;
            request.slice_height = cfg_.slice_height;
            request.chunk_size = cfg_.dsc.chunk_size;
            request.vbr_enable = cfg_.dsc.vbr_enable;
            request.slice_buffers = slices.data();
            request.chunk_sizes = chunk_sizes.data();
            subc_frame_mux_response_t response{payload.data(), payload.size(), 0};
            subc_error_t error{};
            const auto status = subc_frame_mux_chunks(&request, &response, &error);
            if (status != SUBC_OK) {
                std::cerr << "frame mux status=" << status << " message=" << error.message
                          << " columns=" << request.slices_per_line << " rows=" << request.slice_height
                          << " chunk_size=" << request.chunk_size << " vbr=" << request.vbr_enable << '\n';
            }
            if (status != SUBC_OK) throw std::runtime_error("frame mux failed: " + std::to_string(status));
            output.write(reinterpret_cast<const char*>(payload.data()), response.bytes_written);
        }
        if (!output) throw std::runtime_error("failed writing out.dsc");
        finalized_ = true;
        requestTermination(chronon::TerminationReason::Completed, 0, "DSCE frame output complete");
    }

    ModelConfig cfg_;
    std::filesystem::path output_dir_;
    subc_frame_grid_t grid_{};
    uint32_t stall_modulus_ = 0;
    uint32_t stall_seed_ = 0;
    uint32_t lfsr_state_ = 0;
    uint64_t cycle_ = 0;
    std::map<int, std::vector<uint8_t>> buffers_;
    std::map<int, std::vector<int>> sizes_;
    std::set<int> completed_;
    std::set<int> chunk_last_;
    std::set<int> metadata_last_;
    bool finalized_ = false;
    bool status_pending_ = false;
    uint32_t error_ = 0;
};

}  // namespace dsce_v2_generated
