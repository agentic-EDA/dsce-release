class AllChannelRunner {
public:
    AllChannelRunner(const Options& options, const CaseConfig& config, const Raster& raster,
                     const std::array<uint8_t, 128>& pps)
        : options_(options), config_(config), raster_(raster), pps_(pps) {
        if (raster.width != config.width || raster.height != config.height)
            throw std::runtime_error("PPM and case.cfg geometry differ");
    }

    PassResult run() {
        start_attempt();
        bool final_complete = false;
        bool error = false;
        while (!final_complete && !error) {
            if (next_reset_ < options_.reset_cycles.size() && cycle_ == options_.reset_cycles[next_reset_]) {
                finish_attempt(false);
                ++attempt_;
                ++next_reset_;
                start_attempt();
                continue;
            }
            if (cycle_ >= options_.max_cycles) {
                error = true;
                break;
            }
            final_complete = tick();
        }
        const bool reset_missing = next_reset_ != options_.reset_cycles.size();
        error = error || reset_missing || !final_complete;
        finish_attempt(final_complete && !error);
        PassResult result;
        result.core = -1;
        result.target = -1;
        result.attempts = attempt_ + 1;
        result.completed = final_complete && !error;
        result.error = error || status_error_;
        result.cycles = cycle_;
        result.pixels = pixel_index_;
        result.pass_directory = options_.output.string();
        write_runtime(result);
        return result;
    }

private:
    static fs::path pass_directory(const fs::path& root, int core, int target) {
        return root / ("pass-c" + std::to_string(core) + "-t" +
                       (target < 10 ? "0" : "") + std::to_string(target));
    }

    void initialize_inputs() {
        model_->clk = 0;
        model_->rst_n = 0;
        model_->pixel_vld = 0;
        model_->config_vld = 0;
        model_->dsc_rdy = 0;
        model_->status_rdy = 0;
        model_->trace_core = 0;
        model_->trace_target = 0;
        model_->trace_ssp = 0;
        model_->pixel_slice = model_->pixel_x = model_->pixel_y = 0;
        model_->pixel_component = model_->pixel_sample = 0;
        model_->config_id = model_->config_field = 0;
        model_->config_data = 0;
    }

    void start_attempt() {
        model_ = std::make_unique<Vdsce_frame_tb_wrapper>();
        initialize_inputs();
        for (int edge = 0; edge < 2; ++edge) {
            model_->clk = 0;
            model_->eval();
            model_->clk = 1;
            model_->eval();
        }
        model_->clk = 0;
        model_->rst_n = 1;
        model_->eval();
        cycle_ = 0;
        pixel_index_ = 0;
        config_sent_ = false;
        status_error_ = false;
        for (int core = 0; core < 2; ++core) {
            for (int target = 0; target < 13; ++target) {
                const auto index = core * 13 + target;
                traces_[index] = std::make_unique<AttemptTrace>(
                    pass_directory(options_.output, core, target), attempt_, core, target);
            }
        }
    }

    void dump_reconstruction(int core, std::uint16_t slice) {
        static_cast<void>(core);
        const auto directory = options_.output / "reconstruction";
        fs::create_directories(directory);
        const auto path = directory / ("recon-slice-" + std::to_string(slice) + ".txt");
        std::ofstream output(path);
        model_->debug_recon_core = core;
        for (int component = 0; component < 3; ++component) {
            // Clamp to the real picture width: the final slice of a line can be
            // narrower than slice_width.  The reconstruction store is indexed
            // by the per-slice sample position, while the file is compared in
            // picture coordinates.
            const int xstart = model_->debug_recon_xstart;
            int luma_count = config_.slice_width;
            if (xstart + luma_count > config_.width) luma_count = config_.width - xstart;
            if (luma_count < 0) luma_count = 0;
            int count = luma_count;
            int gx0 = xstart;
            if (config_.native_422) {
                if (component != 0) {
                    count = luma_count / 2;
                    gx0 = xstart >> 1;
                }
            } else if (config_.native_420) {
                count = luma_count / 2;
                gx0 = xstart >> 1;
            }
            model_->debug_recon_component = component;
            for (int y = 0; y < config_.slice_height; ++y) {
                model_->debug_recon_y = y;
                for (int x = 0; x < count; ++x) {
                    model_->debug_recon_x = x;
                    model_->eval();
                    output << slice << ' ' << component << ' '
                           << gx0 + x << ' '
                           << model_->debug_recon_ystart + y << ' '
                           << model_->debug_recon_data << '\n';
                }
            }
        }
        if (!output) throw std::runtime_error("failed to write reconstruction slice");
    }

    bool tick() {
        const size_t total = raster_.samples.size();
        model_->config_vld = !config_sent_;
        model_->config_id = options_.config_id;
        model_->config_field = 0;
        model_->config_data = static_cast<uint32_t>(config_.width) |
                              (static_cast<uint32_t>(config_.height) << 16);
        model_->pixel_vld = pixel_index_ < total;
        if (pixel_index_ < total) {
            const int component = static_cast<int>(pixel_index_ % 3);
            const size_t position = pixel_index_ / 3;
            const int x = static_cast<int>(position % config_.width);
            const int y = static_cast<int>(position / config_.width);
            const int slice_x = x / config_.slice_width;
            const int slice_y = y / config_.slice_height;
            model_->pixel_slice = slice_y *
                ((config_.width + config_.slice_width - 1) / config_.slice_width) + slice_x;
            model_->pixel_x = x;
            model_->pixel_y = y;
            model_->pixel_component = component;
            model_->pixel_sample = raster_.samples[pixel_index_];
        }
        model_->dsc_rdy = 1;
        model_->status_rdy = 1;
        model_->clk = 0;
        model_->eval();

        const bool config_fire = model_->config_vld && model_->config_rdy;
        const bool pixel_fire = model_->pixel_vld && model_->pixel_rdy;
        const bool dsc_fire = model_->dsc_vld && model_->dsc_rdy;
        const bool status_fire = model_->status_vld && model_->status_rdy;
        const bool status_done = model_->status_done;
        const bool status_error = model_->status_error;

        for (int core = 0; core < 2; ++core) {
            for (int target = 0; target < 13; ++target) {
                model_->trace_core = core;
                model_->trace_target = target;
                model_->trace_ssp = target >= 9 ? target - 9 : 0;
                model_->eval();
                auto* trace = traces_[core * 13 + target].get();
                if (model_->trace_cmd_vld && model_->trace_cmd_rdy) {
                    trace->ctrl << "S " << cycle_ << ' ' << target << ' '
                                << model_->trace_cmd_slice << ' ' << model_->trace_cmd_group << ' '
                                << static_cast<unsigned>(model_->trace_cmd_opcode) << ' '
                                << model_->trace_cmd_arg0 << ' ' << model_->trace_cmd_arg1 << ' '
                                << model_->trace_cmd_arg2 << ' ' << model_->trace_cmd_arg3 << '\n';
                }
                if (model_->trace_resp_vld && model_->trace_resp_rdy) {
                    trace->ctrl << "R " << cycle_ << ' ' << target << ' '
                                << model_->trace_resp_slice << ' ' << model_->trace_resp_group << ' '
                                << static_cast<unsigned>(model_->trace_resp_opcode) << ' '
                                << static_cast<unsigned>(model_->trace_resp_status) << ' '
                                << model_->trace_resp_value0 << ' ' << model_->trace_resp_value1 << ' '
                                << model_->trace_resp_value2 << '\n';
                }
                if (target == 0 && model_->trace_pqr_req_vld && model_->trace_pqr_req_rdy) {
                    trace->ctrl << "P " << cycle_ << ' ' << model_->trace_pqr_req_slice << ' '
                                << model_->trace_pqr_req_hpos << ' ' << model_->trace_pqr_req_vpos << ' '
                                << static_cast<unsigned>(model_->trace_pqr_req_sample) << ' '
                                << static_cast<unsigned>(model_->trace_pqr_req_unit) << ' '
                                << static_cast<unsigned>(model_->trace_pqr_req_qp) << ' '
                                << static_cast<unsigned>(model_->trace_pqr_req_qlevel) << ' '
                                << static_cast<unsigned>(model_->trace_pqr_req_depth) << '\n';
                }
                if (target == 0 && model_->trace_pqr_result_vld && model_->trace_pqr_result_rdy) {
                    trace->pqr << "Q " << cycle_ << ' ' << model_->trace_pqr_result_slice << ' '
                               << model_->trace_pqr_result_hpos << ' ' << model_->trace_pqr_result_vpos << ' '
                               << static_cast<unsigned>(model_->trace_pqr_result_sample) << ' '
                               << static_cast<unsigned>(model_->trace_pqr_result_unit) << ' '
                               << static_cast<unsigned>(model_->trace_pqr_result_qp) << ' '
                               << static_cast<int32_t>(model_->trace_pqr_result_normal_residual) << ' '
                               << static_cast<int32_t>(model_->trace_pqr_result_midpoint_residual) << ' '
                               << static_cast<int32_t>(model_->trace_pqr_result_normal_recon) << ' '
                               << static_cast<int32_t>(model_->trace_pqr_result_midpoint_recon) << ' '
                               << model_->trace_pqr_result_original << '\n';
                }
                if (target == 0 && model_->trace_recon_vld && model_->trace_recon_rdy) {
                    trace->recon << "E " << cycle_ << ' ' << model_->trace_recon_slice << ' '
                                 << model_->trace_recon_x << ' ' << model_->trace_recon_y << ' '
                                 << static_cast<unsigned>(model_->trace_recon_component) << ' '
                                 << model_->trace_recon_sample << '\n';
                }
                if (target >= 9 && model_->trace_syntax_vld && model_->trace_syntax_rdy) {
                    trace->syntax << "Y " << cycle_ << ' ' << model_->trace_syntax_slice << ' '
                                  << model_->trace_syntax_group << ' '
                                  << static_cast<unsigned>(model_->trace_syntax_ssp) << ' '
                                  << model_->trace_syntax_data << ' '
                                  << static_cast<unsigned>(model_->trace_syntax_nbits) << '\n';
                }
                if (target == 0 && model_->trace_slice_status_vld && model_->trace_slice_status_rdy)
                    dump_reconstruction(core, model_->trace_slice_status_slice);
            }
        }
        if (dsc_fire) {
            auto* trace = traces_[0].get();
            trace->chunks << cycle_ << ' ' << model_->dsc_slice << ' ' << model_->dsc_band << ' '
                          << model_->dsc_x << ' ' << model_->dsc_y << ' ' << std::hex << model_->dsc_data
                          << std::dec << ' ' << static_cast<unsigned>(model_->dsc_byte_enable) << ' '
                          << static_cast<unsigned>(model_->dsc_last) << '\n';
            for (int byte = 0; byte < 8; ++byte) {
                if (model_->dsc_byte_enable & (1u << byte))
                    trace->payload.push_back(static_cast<uint8_t>(model_->dsc_data >> (byte * 8)));
            }
        }

        model_->clk = 1;
        model_->eval();
        if (config_fire) config_sent_ = true;
        if (pixel_fire) ++pixel_index_;
        if (status_fire && status_error) status_error_ = true;
        model_->clk = 0;
        model_->eval();
        ++cycle_;
        return status_fire && status_done && !status_error_;
    }

    void finish_attempt(bool completed) {
        for (auto& trace : traces_) {
            if (!trace) continue;
            trace->write_dsc(pps_);
            trace->ctrl.close();
            trace->pqr.close();
            trace->recon.close();
            trace->chunks.close();
            trace->syntax.close();
            std::ofstream marker(trace->directory / "attempt.json");
            marker << "{\"completed\":" << (completed ? "true" : "false")
                   << ",\"cycles\":" << cycle_ << ",\"pixels_accepted\":" << pixel_index_ << "}\n";
        }
        model_->final();
        model_.reset();
        for (auto& trace : traces_) trace.reset();
    }

    void write_runtime(const PassResult& result) const {
        std::ofstream runtime(options_.output / "all-channel-runtime.json");
        runtime << "{\"attempts\":" << result.attempts
                << ",\"completed\":" << (result.completed ? "true" : "false")
                << ",\"error\":" << (result.error ? "true" : "false")
                << ",\"cycles\":" << result.cycles << ",\"pixels_accepted\":" << result.pixels
                << ",\"control_channels\":26}\n";
    }

    const Options& options_;
    CaseConfig config_;
    const Raster& raster_;
    const std::array<uint8_t, 128>& pps_;
    std::unique_ptr<Vdsce_frame_tb_wrapper> model_;
    std::array<std::unique_ptr<AttemptTrace>, 26> traces_{};
    int attempt_ = 0;
    size_t next_reset_ = 0;
    uint64_t cycle_ = 0, pixel_index_ = 0;
    bool config_sent_ = false, status_error_ = false;
};
