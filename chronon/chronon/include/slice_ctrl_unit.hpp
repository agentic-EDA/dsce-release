#pragma once

#include "output_units.hpp"
#include "slice_ctrl.h"

namespace dsce_v2_generated {

class SliceCtrlUnit : public AutoRegisteredUnit<SliceCtrlUnit> {
public:
    using ParameterSet = DsceUnitParams;
    static constexpr const char* unit_type_name = "SliceCtrlUnit";
    static constexpr const char* unit_description = "S0-S17 command/response slice controller";
    InPort<ConfigWord> task{this, "task", QueueDepth{2}};
    OutPort<PqrRequest> pqr_request{this, "pqr_request", SendRate{2}};
    OutPort<Status> status{this, "status", SendRate{2}};
    OutPort<ModuleCommand> cmd_pixel_frontend{this, "cmd_pixel_frontend", SendRate{2}};
    OutPort<ModuleCommand> cmd_line_store{this, "cmd_line_store", SendRate{2}};
    OutPort<ModuleCommand> cmd_block_prediction{this, "cmd_block_prediction", SendRate{2}};
    OutPort<ModuleCommand> cmd_flatness{this, "cmd_flatness", SendRate{2}};
    OutPort<ModuleCommand> cmd_ich{this, "cmd_ich", SendRate{2}};
    OutPort<ModuleCommand> cmd_mode_commit{this, "cmd_mode_commit", SendRate{2}};
    OutPort<ModuleCommand> cmd_rate_control{this, "cmd_rate_control", SendRate{2}};
    OutPort<ModuleCommand> cmd_substream_mux{this, "cmd_substream_mux", SendRate{2}};
    OutPort<ModuleCommand> cmd_slice_output{this, "cmd_slice_output", SendRate{2}};
    OutPort<ModuleCommand> cmd_entropy0{this, "cmd_entropy0", SendRate{2}};
    OutPort<ModuleCommand> cmd_entropy1{this, "cmd_entropy1", SendRate{2}};
    OutPort<ModuleCommand> cmd_entropy2{this, "cmd_entropy2", SendRate{2}};
    OutPort<ModuleCommand> cmd_entropy3{this, "cmd_entropy3", SendRate{2}};
    InPort<ModuleResponse> resp_pixel_frontend{this, "resp_pixel_frontend", QueueDepth{2}};
    InPort<ModuleResponse> resp_line_store{this, "resp_line_store", QueueDepth{2}};
    InPort<ModuleResponse> resp_block_prediction{this, "resp_block_prediction", QueueDepth{2}};
    InPort<ModuleResponse> resp_flatness{this, "resp_flatness", QueueDepth{2}};
    InPort<ModuleResponse> resp_ich{this, "resp_ich", QueueDepth{2}};
    InPort<ModuleResponse> resp_mode_commit{this, "resp_mode_commit", QueueDepth{2}};
    InPort<ModuleResponse> resp_rate_control{this, "resp_rate_control", QueueDepth{2}};
    InPort<ModuleResponse> resp_substream_mux{this, "resp_substream_mux", QueueDepth{2}};
    InPort<ModuleResponse> resp_slice_output{this, "resp_slice_output", QueueDepth{2}};
    InPort<ModuleResponse> resp_entropy0{this, "resp_entropy0", QueueDepth{2}};
    InPort<ModuleResponse> resp_entropy1{this, "resp_entropy1", QueueDepth{2}};
    InPort<ModuleResponse> resp_entropy2{this, "resp_entropy2", QueueDepth{2}};
    InPort<ModuleResponse> resp_entropy3{this, "resp_entropy3", QueueDepth{2}};

    struct DebugState {
        uint32_t stage, after, target, slice, group, hpos, vpos, opcode, error;
        bool waiting, command_pending, done;
    };

    DebugState debug_state() const {
        return {static_cast<uint32_t>(sc_.stage), static_cast<uint32_t>(sc_.after),
                static_cast<uint32_t>(sc_.target), sc_.slice, static_cast<uint32_t>(sc_.group_count),
                static_cast<uint32_t>(sc_.hpos), static_cast<uint32_t>(sc_.vpos), pending_command_.opcode,
                static_cast<uint32_t>(sc_.error), sc_.waiting != 0, sc_.command_pending != 0, sc_.done != 0};
    }

    explicit SliceCtrlUnit(const ParameterSet* params)
        : AutoRegisteredUnit("slice_ctrl"), cfg_(load_model_config(params->config_file.value(), params->rc_file.value())),
          grid_(frame_grid(cfg_)), core_(params->core_id.value()),
          output_dir_(params->output_dir.value()) {
        std::filesystem::create_directories(output_dir_);
        std::ofstream(output_dir_ / ("ctrl-c" + std::to_string(core_) + ".txt")).close();
        std::ofstream(output_dir_ / ("ctrl-c" + std::to_string(core_) + ".cmds.tsv")).close();
        std::ofstream(output_dir_ / ("ctrl-c" + std::to_string(core_) + ".events.tsv")).close();
        commands_[0] = &cmd_pixel_frontend;
        commands_[1] = &cmd_line_store;
        commands_[2] = &cmd_block_prediction;
        commands_[3] = &cmd_flatness;
        commands_[4] = &cmd_ich;
        commands_[5] = &cmd_mode_commit;
        commands_[6] = &cmd_rate_control;
        commands_[7] = &cmd_substream_mux;
        commands_[8] = &cmd_slice_output;
        commands_[9] = &cmd_entropy0;
        commands_[10] = &cmd_entropy1;
        commands_[11] = &cmd_entropy2;
        commands_[12] = &cmd_entropy3;
        responses_[0] = &resp_pixel_frontend;
        responses_[1] = &resp_line_store;
        responses_[2] = &resp_block_prediction;
        responses_[3] = &resp_flatness;
        responses_[4] = &resp_ich;
        responses_[5] = &resp_mode_commit;
        responses_[6] = &resp_rate_control;
        responses_[7] = &resp_substream_mux;
        responses_[8] = &resp_slice_output;
        responses_[9] = &resp_entropy0;
        responses_[10] = &resp_entropy1;
        responses_[11] = &resp_entropy2;
        responses_[12] = &resp_entropy3;
        make_sc_cfg();
        reset();
    }

    void reset() {
        std::ofstream(output_dir_ / ("ctrl-c" + std::to_string(core_) + ".cmds.tsv")).close();
        std::ofstream(output_dir_ / ("ctrl-c" + std::to_string(core_) + ".events.tsv")).close();
        subc_sc_init(&sc_, &sc_cfg_, core_);
        pending_command_ = {};
    }

    void tick() override {
        while (task.tryReceive()) {}
        if (sc_.done) return;
        if (sc_.command_pending) {
            auto* port = commands_[static_cast<size_t>(sc_.target)];
            if (port->send(pending_command_)) {
                sc_.command_pending = 0;
                sc_.waiting = 1;
                std::ofstream trace(output_dir_ / ("ctrl-c" + std::to_string(core_) + ".cmds.tsv"), std::ios::app);
                trace << "S " << sc_.target << ' ' << pending_command_.slice_id << ' '
                      << pending_command_.group_id << ' ' << static_cast<unsigned>(pending_command_.opcode) << ' '
                      << pending_command_.arg0 << ' ' << pending_command_.arg1 << ' '
                      << pending_command_.arg2 << ' ' << pending_command_.arg3 << '\n';
                std::ofstream event(output_dir_ / ("ctrl-c" + std::to_string(core_) + ".events.tsv"), std::ios::app);
                event << "S " << localCycle() << ' ' << sc_.target << ' ' << pending_command_.slice_id << ' '
                      << pending_command_.group_id << ' ' << static_cast<unsigned>(pending_command_.opcode) << ' '
                      << pending_command_.arg0 << ' ' << pending_command_.arg1 << ' '
                      << pending_command_.arg2 << ' ' << pending_command_.arg3 << '\n';
            }
            return;
        }
        if (sc_.waiting) {
            auto& port = responses_[static_cast<size_t>(sc_.target)];
            if (auto result = port->tryReceive()) {
                if (result->opcode != pending_command_.opcode ||
                    result->slice_id != pending_command_.slice_id ||
                    result->group_id != pending_command_.group_id) {
                    sc_.error = 2;
                    return;
                }
                sc_.waiting = 0;
                {
                    std::ofstream trace(output_dir_ / ("ctrl-c" + std::to_string(core_) + ".cmds.tsv"), std::ios::app);
                    trace << "R " << sc_.target << ' ' << result->slice_id << ' '
                          << result->group_id << ' ' << static_cast<unsigned>(result->opcode) << ' '
                          << static_cast<unsigned>(result->status) << ' ' << result->value0 << ' ' << result->value1 << ' '
                          << result->value2 << '\n';
                    std::ofstream event(output_dir_ / ("ctrl-c" + std::to_string(core_) + ".events.tsv"), std::ios::app);
                    event << "R " << localCycle() << ' ' << sc_.target << ' ' << result->slice_id << ' '
                          << result->group_id << ' ' << static_cast<unsigned>(result->opcode) << ' '
                          << static_cast<unsigned>(result->status) << ' ' << result->value0 << ' ' << result->value1 << ' '
                          << result->value2 << '\n';
                }
                subc_sc_accept(&sc_, &sc_cfg_, result->status, result->value0, result->value1, result->value2);
            }
            return;
        }
        if (sc_.stage == SUBC_SC_PQR) {
            if (send_pqr()) return;
        }
        step_once();
    }

private:
    void make_sc_cfg() {
        sc_cfg_ = {};
        sc_cfg_.slice_width = cfg_.slice_width;
        sc_cfg_.internal_width = cfg_.internal_width;
        sc_cfg_.slice_height = cfg_.slice_height;
        sc_cfg_.num_ssps = cfg_.num_ssps;
        sc_cfg_.units_per_group = cfg_.units_per_group;
        sc_cfg_.num_components = cfg_.num_components;
        sc_cfg_.slices_per_line = grid_.slices_per_line;
        sc_cfg_.slice_count = grid_.slice_count;
        std::copy(std::begin(cfg_.cpnt_depth), std::end(cfg_.cpnt_depth), sc_cfg_.cpnt_depth);
        std::copy(std::begin(cfg_.unit_ctype), std::end(cfg_.unit_ctype), sc_cfg_.unit_ctype);
        sc_cfg_.native_420 = cfg_.dsc.native_420;
        sc_cfg_.dsc_version_minor = cfg_.dsc.dsc_version_minor;
        sc_cfg_.vbr_enable = cfg_.dsc.vbr_enable;
        sc_cfg_.chunk_size = cfg_.dsc.chunk_size;
        sc_cfg_.quant_luma = cfg_.quant_luma;
        sc_cfg_.quant_chroma = cfg_.quant_chroma;
    }

    bool send_pqr() {
        subc_sc_pqr_t request{};
        if (!subc_sc_pqr_request(&sc_, &sc_cfg_, &request)) return false;
        PqrRequest pqr{};
        pqr.slice = request.slice;
        pqr.hpos = static_cast<int>(request.hpos);
        pqr.vpos = static_cast<int>(request.vpos);
        pqr.sample = static_cast<uint8_t>(request.sample);
        pqr.unit = static_cast<uint8_t>(request.unit);
        pqr.qp = static_cast<uint8_t>(request.qp);
        pqr.qlevel = request.qlevel;
        pqr.component_depth = request.component_depth;
        if (!pqr_request.send(pqr)) return true;
        {
            std::ofstream trace(output_dir_ / ("ctrl-c" + std::to_string(core_) + ".cmds.tsv"), std::ios::app);
            trace << "P " << pqr.slice << ' ' << pqr.hpos << ' ' << pqr.vpos << ' '
                  << static_cast<unsigned>(pqr.sample) << ' ' << static_cast<unsigned>(pqr.unit) << ' '
                  << static_cast<unsigned>(pqr.qp) << ' ' << static_cast<unsigned>(pqr.qlevel) << ' '
                  << static_cast<unsigned>(pqr.component_depth) << '\n';
            std::ofstream event(output_dir_ / ("ctrl-c" + std::to_string(core_) + ".events.tsv"), std::ios::app);
            event << "P " << localCycle() << ' ' << pqr.slice << ' ' << pqr.hpos << ' ' << pqr.vpos << ' '
                  << static_cast<unsigned>(pqr.sample) << ' ' << static_cast<unsigned>(pqr.unit) << ' '
                  << static_cast<unsigned>(pqr.qp) << ' ' << static_cast<unsigned>(pqr.qlevel) << ' '
                  << static_cast<unsigned>(pqr.component_depth) << '\n';
        }
        subc_sc_pqr_sent(&sc_, &sc_cfg_);
        return false;
    }

    void step_once() {
        subc_sc_command_t command{};
        const int result = subc_sc_step(&sc_, &sc_cfg_, &command);
        if (result == SUBC_SC_STEP_ISSUED) {
            pending_command_ = {};
            pending_command_.slice_id = command.slice;
            pending_command_.group_id = command.group;
            pending_command_.opcode = command.opcode;
            pending_command_.arg0 = command.arg0;
            pending_command_.arg1 = command.arg1;
            pending_command_.arg2 = command.arg2;
            pending_command_.arg3 = command.arg3;
        } else if (result == SUBC_SC_STEP_STATUS) {
            status_.slice_id = sc_.slice;
            status_.done = 1;
            status_.error = static_cast<uint32_t>(sc_.error);
            status_.post_mux_bits = static_cast<uint32_t>(sc_.post_mux_bits);
            if (status.send(status_)) subc_sc_status_sent(&sc_, &sc_cfg_);
        }
    }

    ModelConfig cfg_;
    subc_frame_grid_t grid_{};
    uint32_t core_ = 0;
    std::filesystem::path output_dir_;
    std::array<OutPort<ModuleCommand>*, 13> commands_{};
    std::array<InPort<ModuleResponse>*, 13> responses_{};
    ModuleCommand pending_command_{};
    Status status_{};
    subc_sc_cfg_t sc_cfg_{};
    subc_sc_state_t sc_{};
};

}  // namespace dsce_v2_generated
