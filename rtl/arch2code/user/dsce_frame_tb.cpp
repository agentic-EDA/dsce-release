#include <algorithm>
#include <array>
#include <cctype>
#include <cstdint>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <iterator>
#include <map>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

#include "Vdsce_frame_tb_wrapper.h"
#include "verilated.h"

namespace fs = std::filesystem;

namespace {

struct Options {
    fs::path case_cfg, ppm, pps, output;
    uint32_t config_id = 0;
    uint64_t max_cycles = 10000000;
    std::string stall_kind = "none";
    uint32_t stall_modulus = 0;
    uint32_t seed = 20261206;
    int only_core = -1, only_target = -1;
    std::vector<uint64_t> reset_cycles;
};

struct CaseConfig {
    int width = 0, height = 0, slice_width = 0, slice_height = 0;
    int simple_422 = 0, native_422 = 0, native_420 = 0, convert_rgb = 0, bits_per_component = 8;
};

struct Raster {
    int width = 0, height = 0, max_value = 0;
    std::vector<uint16_t> samples;
};

[[noreturn]] void usage(const char* program) {
    std::cerr << "usage: " << program
              << " --case case.cfg --ppm input.ppm --pps pps.bin --config-id N --output DIR"
              << " [--max-cycles N] [--stall-kind none|modulus|lfsr]"
              << " [--stall-modulus N] [--seed N] [--reset-cycles A,B,C]"
              << " [--only-core N] [--only-target N]\n";
    throw std::invalid_argument("invalid command line");
}

std::string argument_value(int& index, int argc, char** argv) {
    if (index + 1 >= argc) usage(argv[0]);
    return argv[++index];
}

std::vector<uint64_t> parse_cycles(const std::string& text) {
    std::vector<uint64_t> result;
    std::stringstream stream(text);
    std::string item;
    while (std::getline(stream, item, ',')) {
        if (!item.empty()) result.push_back(std::stoull(item));
    }
    if (!std::is_sorted(result.begin(), result.end()) ||
        std::adjacent_find(result.begin(), result.end()) != result.end() ||
        (!result.empty() && result.front() == 0)) {
        throw std::invalid_argument("reset cycles must be positive, increasing, and unique");
    }
    return result;
}

Options parse_options(int argc, char** argv) {
    Options options;
    for (int index = 1; index < argc; ++index) {
        const std::string name = argv[index];
        if (name == "--case") options.case_cfg = argument_value(index, argc, argv);
        else if (name == "--ppm") options.ppm = argument_value(index, argc, argv);
        else if (name == "--pps") options.pps = argument_value(index, argc, argv);
        else if (name == "--output") options.output = argument_value(index, argc, argv);
        else if (name == "--config-id") options.config_id = std::stoul(argument_value(index, argc, argv));
        else if (name == "--max-cycles") options.max_cycles = std::stoull(argument_value(index, argc, argv));
        else if (name == "--stall-kind") options.stall_kind = argument_value(index, argc, argv);
        else if (name == "--stall-modulus") options.stall_modulus = std::stoul(argument_value(index, argc, argv));
        else if (name == "--seed") options.seed = std::stoul(argument_value(index, argc, argv));
        else if (name == "--only-core") options.only_core = std::stoi(argument_value(index, argc, argv));
        else if (name == "--only-target") options.only_target = std::stoi(argument_value(index, argc, argv));
        else if (name == "--reset-cycles") options.reset_cycles = parse_cycles(argument_value(index, argc, argv));
        else usage(argv[0]);
    }
    if (options.case_cfg.empty() || options.ppm.empty() || options.pps.empty() || options.output.empty() ||
        options.config_id > 255 || options.max_cycles == 0 ||
        options.only_core < -1 || options.only_core > 1 ||
        options.only_target < -1 || options.only_target > 12 ||
        (options.stall_kind != "none" && options.stall_kind != "modulus" && options.stall_kind != "lfsr") ||
        (options.stall_kind == "modulus" && options.stall_modulus < 2) ||
        (options.stall_kind == "lfsr" && !(options.seed & 0xffff))) {
        usage(argv[0]);
    }
    return options;
}

CaseConfig load_case(const fs::path& path) {
    std::ifstream input(path);
    if (!input) throw std::runtime_error("cannot open case.cfg: " + path.string());
    std::map<std::string, int> values;
    std::string raw;
    while (std::getline(input, raw)) {
        raw = raw.substr(0, raw.find("//"));
        std::istringstream line(raw);
        std::string key;
        int value;
        if (line >> key >> value) values[key] = value;
    }
    CaseConfig config;
    config.width = values.at("PIC_WIDTH");
    config.height = values.at("PIC_HEIGHT");
    config.slice_width = values.at("SLICE_WIDTH");
    config.slice_height = values.at("SLICE_HEIGHT");
    config.native_422 = values["NATIVE_422"];
    config.native_420 = values["NATIVE_420"];
    config.simple_422 = values["SIMPLE_422"];
    config.convert_rgb = !values["USE_YUV_INPUT"];
    config.bits_per_component = values["BITS_PER_COMPONENT"];
    // Match reference codec_main.c: 4:2:2 requires even width and native
    // 4:2:0 also requires even height before PPS/grid generation.
    if ((config.simple_422 || config.native_422 || config.native_420) && (config.width & 1))
        --config.width;
    if (config.native_420 && (config.height & 1)) --config.height;
    if (config.width <= 0 || config.height <= 0 || config.slice_width <= 0 || config.slice_height <= 0)
        throw std::runtime_error("invalid case geometry");
    return config;
}

std::string ppm_token(std::ifstream& input) {
    int value = input.get();
    while (value != EOF) {
        if (std::isspace(value)) {
            value = input.get();
        } else if (value == '#') {
            input.ignore(1 << 20, '\n');
            value = input.get();
        } else {
            break;
        }
    }
    std::string token;
    while (value != EOF && !std::isspace(value)) {
        token.push_back(static_cast<char>(value));
        value = input.get();
    }
    return token;
}

Raster load_ppm(const fs::path& path) {
    std::ifstream input(path, std::ios::binary);
    if (!input) throw std::runtime_error("cannot open PPM: " + path.string());
    if (ppm_token(input) != "P6") throw std::runtime_error("only binary P6 PPM is supported");
    Raster raster;
    raster.width = std::stoi(ppm_token(input));
    raster.height = std::stoi(ppm_token(input));
    raster.max_value = std::stoi(ppm_token(input));
    if (raster.width <= 0 || raster.height <= 0 || raster.max_value <= 0 || raster.max_value > 65535)
        throw std::runtime_error("invalid PPM geometry or sample depth");
    // ppm_token consumed the single header delimiter. No arbitrary whitespace
    // is skipped here because every byte after the delimiter is raster data.
    std::vector<uint8_t> bytes((std::istreambuf_iterator<char>(input)), std::istreambuf_iterator<char>());
    const size_t count = static_cast<size_t>(raster.width) * raster.height * 3;
    const size_t bytes_per_sample = raster.max_value > 255 ? 2 : 1;
    if (bytes.size() != count * bytes_per_sample)
        throw std::runtime_error("PPM raster size does not match its header");
    raster.samples.resize(count);
    for (size_t index = 0; index < count; ++index) {
        if (bytes_per_sample == 1) raster.samples[index] = bytes[index];
        else raster.samples[index] = static_cast<uint16_t>((bytes[2 * index] << 8) | bytes[2 * index + 1]);
    }
    return raster;
}

Raster crop_raster(const Raster& source, const CaseConfig& config) {
    if (source.width == config.width && source.height == config.height) return source;
    if (source.width < config.width || source.height < config.height)
        throw std::runtime_error("case geometry exceeds source raster");
    Raster result;
    result.width = config.width;
    result.height = config.height;
    result.max_value = source.max_value;
    result.samples.resize(static_cast<size_t>(result.width) * result.height * 3);
    for (int y = 0; y < result.height; ++y)
        for (int x = 0; x < result.width; ++x)
            for (int component = 0; component < 3; ++component)
                result.samples[(static_cast<size_t>(y) * result.width + x) * 3 + component] =
                    source.samples[(static_cast<size_t>(y) * source.width + x) * 3 + component];
    return result;
}

std::array<uint8_t, 128> load_pps(const fs::path& path) {
    std::ifstream input(path, std::ios::binary);
    if (!input) throw std::runtime_error("cannot open PPS: " + path.string());
    std::array<uint8_t, 128> pps{};
    input.read(reinterpret_cast<char*>(pps.data()), pps.size());
    if (input.gcount() != static_cast<std::streamsize>(pps.size()) || input.peek() != EOF)
        throw std::runtime_error("PPS must contain exactly 128 bytes");
    return pps;
}

struct AttemptTrace {
    fs::path directory;
    std::ofstream ctrl, pqr, recon, chunks, syntax;
    std::vector<uint8_t> payload;

    AttemptTrace(const fs::path& pass, int attempt, int core, int target) {
        const bool data_events = target == 0;
        directory = pass / ("attempt-" + std::to_string(attempt));
        fs::create_directories(directory);
        ctrl.open(directory / ("ctrl-c" + std::to_string(core) + ".events.tsv"));
        chunks.open(directory / "dsc-chunks.tsv");
        if (target >= 9) syntax.open(directory / ("syntax-c" + std::to_string(core) + ".events.tsv"));
        if (data_events) {
            pqr.open(directory / ("pqr-c" + std::to_string(core) + ".events.tsv"));
            recon.open(directory / ("recon-c" + std::to_string(core) + ".events.tsv"));
        }
        if (!ctrl || !chunks || (data_events && (!pqr || !recon)) || (target >= 9 && !syntax))
            throw std::runtime_error("failed to create RTL trace files");
    }

    void write_dsc(const std::array<uint8_t, 128>& pps) {
        static_cast<void>(pps);
        std::ofstream raw(directory / "dsc-payload.bin", std::ios::binary);
        raw.write(reinterpret_cast<const char*>(payload.data()), payload.size());
        // frame_output already emits DSCF and the 128-byte PPS as payload.
        std::ofstream output(directory / "out.dsc", std::ios::binary);
        output.write(reinterpret_cast<const char*>(payload.data()), payload.size());
        if (!raw || !output) throw std::runtime_error("failed to write RTL DSC output");
    }
};

struct PassResult {
    int core = 0, target = 0, attempts = 0;
    bool completed = false, error = false;
    uint64_t cycles = 0, pixels = 0;
    std::string pass_directory;
};

class PassRunner {
public:
    PassRunner(const Options& options, const CaseConfig& config, const Raster& raster,
               const std::array<uint8_t, 128>& pps, int core, int target)
        : options_(options), config_(config), raster_(raster), pps_(pps), core_(core), target_(target),
          pass_dir_(options.output / ("pass-c" + std::to_string(core) + "-t" + (target < 10 ? "0" : "") + std::to_string(target))) {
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
                std::cerr << "RTL timeout debug: stage=" << model_->debug_sc_stage
                          << " target=" << model_->debug_sc_target
                          << " entropy_index=" << model_->debug_sc_entropy_index
                          << " sample_index=" << model_->debug_sc_sample_index
                          << " command_pending=" << model_->debug_sc_command_pending
                          << " waiting=" << model_->debug_sc_waiting
                          << " done=" << model_->debug_sc_done
                          << " ent_results=" << model_->debug_ent_result_count
                          << " ent_done=" << model_->debug_ent_done_sent
                          << " ent_response=" << model_->debug_ent_response_pending
                          << " ent_events=" << model_->debug_ent_event_index << '/'
                          << model_->debug_ent_event_count
                          << " flat=" << model_->debug_flat_active << '/'
                          << model_->debug_flat_cpnt << '/' << model_->debug_flat_read_index
                          << " awaiting=" << model_->debug_flat_awaiting
                          << " mc_count=" << model_->debug_mc_result_count
                          << " mc_state=" << model_->debug_mc_state
                          << " mc_vld=" << model_->debug_mc_pqr_valid
                          << " mc_rdy=" << model_->debug_mc_pqr_ready
                          << " fanout=" << model_->debug_fanout_input_valid << '/'
                          << model_->debug_fanout_input_ready << '/'
                          << model_->debug_fanout_output_ready << '/'
                          << model_->debug_fanout_output_valid
                          << " ent0123=" << model_->debug_ent_result_count << ','
                          << model_->debug_ent1_result_count << ','
                          << model_->debug_ent2_result_count << ','
                          << model_->debug_ent3_result_count
                          << " ich=" << model_->debug_ich_active << '/'
                          << model_->debug_ich_phase << '/' << model_->debug_ich_cpnt << '/'
                          << model_->debug_ich_read_index << '/'
                          << model_->debug_ich_awaiting
                          << " orig=" << model_->debug_ich_orig_req_valid << '/'
                          << model_->debug_ich_orig_req_ready << '/'
                          << model_->debug_ich_orig_resp_valid << '/'
                          << model_->debug_ich_response_pending
                          << " line=" << model_->debug_ich_line_req_valid << '/'
                          << model_->debug_ich_line_req_ready << '/'
                          << model_->debug_ich_line_resp_valid << '/'
                          << model_->debug_ls_ich_pending
                          << " hist=" << model_->debug_ich_history0_c0 << ','
                          << model_->debug_ich_history1_c0 << ','
                          << model_->debug_ich_history2_c0
                          << " orig8=" << model_->debug_ich_orig_c0_at8
                          << " curr8=" << model_->debug_ich_curr_c0_at8
                          << " ls567=" << model_->debug_ls_curr_c0_at5 << ','
                          << model_->debug_ls_curr_c0_at6 << ','
                          << model_->debug_ls_curr_c0_at7
                          << " pf=" << model_->debug_pf_state << '/'
                          << model_->debug_pf_received << '/'
                          << model_->debug_pf_convert_component << '/'
                          << model_->debug_pf_convert_x << '/'
                          << model_->debug_pf_convert_y << '/'
                          << model_->debug_pf_populate_component << '/'
                          << model_->debug_pf_populate_index << '/'
                          << model_->debug_pf_is_prepared
                          << " orig29=" << model_->debug_pf_orig_at29
                          << " prepared24=" << model_->debug_pf_prepared_y_at24
                          << " rgb24=" << model_->debug_pf_raw_r_at24 << ','
                          << model_->debug_pf_raw_g_at24 << ','
                          << model_->debug_pf_raw_b_at24 << "\n";
                break;
            }
            final_complete = tick();
        }
        const bool reset_missing = next_reset_ != options_.reset_cycles.size();
        error = error || reset_missing || !final_complete;
        finish_attempt(final_complete && !error);
        PassResult result;
        result.core = core_;
        result.target = target_;
        result.attempts = attempt_ + 1;
        result.completed = final_complete && !error;
        result.error = error || status_error_;
        result.cycles = cycle_;
        result.pixels = pixel_index_;
        result.pass_directory = pass_dir_.string();
        write_runtime(result);
        return result;
    }

private:
    void initialize_inputs() {
        model_->clk = 0;
        model_->rst_n = 0;
        model_->pixel_vld = 0;
        model_->config_vld = 0;
        model_->dsc_rdy = 0;
        model_->status_rdy = 0;
        model_->trace_core = core_;
        model_->trace_target = target_;
        model_->trace_ssp = target_ >= 9 ? target_ - 9 : 0;
        model_->pixel_slice = model_->pixel_x = model_->pixel_y = 0;
        model_->pixel_component = model_->pixel_sample = 0;
        model_->config_id = model_->config_field = 0;
        model_->config_data = 0;
    }

    void start_attempt() {
        trace_.reset();
        model_ = std::make_unique<Vdsce_frame_tb_wrapper>();
        initialize_inputs();
        // The two low edges establish a known state. cycle_ is deliberately
        // zero for the first eval after rst_n is released.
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
        trace_ = std::make_unique<AttemptTrace>(pass_dir_, attempt_, core_, target_);
    }

    void dump_reconstruction(std::uint16_t slice) {
        if (!trace_) return;
        const auto path = trace_->directory / ("recon-slice-" + std::to_string(slice) + ".txt");
        std::ofstream output(path);
        model_->debug_recon_core = core_;
        for (int component = 0; component < 3; ++component) {
            model_->debug_recon_component = component;
            const int xstart = model_->debug_recon_xstart;
            int luma_count = config_.slice_width;
            if (xstart + luma_count > config_.width) luma_count = config_.width - xstart;
            if (luma_count < 0) luma_count = 0;
            int count = luma_count;
            int gx0 = xstart;
            if (config_.native_422 && component != 0) {
                count = luma_count / 2;
                gx0 = xstart >> 1;
            } else if (config_.native_420) {
                count = luma_count / 2;
                gx0 = xstart >> 1;
            }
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

    bool ready() {
        // STALL_MODULUS/STALL_SEED already inject the same receive-side stall in
        // Chronon and RTL.  Keep external completion streams ready to avoid
        // applying the stimulus twice.
        return true;
    }

    bool tick() {
        const bool accept_ready = ready();
        const size_t total = raster_.samples.size();
        model_->config_vld = !config_sent_;
        model_->config_id = options_.config_id;
        model_->config_field = 0;
        model_->config_data = static_cast<uint32_t>(config_.width) | (static_cast<uint32_t>(config_.height) << 16);
        model_->pixel_vld = pixel_index_ < total;
        if (pixel_index_ < total) {
            const int component = static_cast<int>(pixel_index_ % 3);
            const size_t position = pixel_index_ / 3;
            const int x = static_cast<int>(position % config_.width);
            const int y = static_cast<int>(position / config_.width);
            const int slice_x = x / config_.slice_width;
            const int slice_y = y / config_.slice_height;
            model_->pixel_slice = slice_y * ((config_.width + config_.slice_width - 1) / config_.slice_width) + slice_x;
            model_->pixel_x = x;
            model_->pixel_y = y;
            model_->pixel_component = component;
            model_->pixel_sample = raster_.samples[pixel_index_];
        }
        model_->dsc_rdy = accept_ready;
        model_->status_rdy = accept_ready;
        model_->clk = 0;
        model_->eval();
        if (options_.only_target >= 0 && model_->debug_mc_state == 1) {
            std::cerr << "MC BUILD debug cycle=" << cycle_
                      << " index=" << model_->debug_mc_build_index
                      << " unit=" << model_->debug_mc_build_unit
                      << " sample=" << model_->debug_mc_build_sample
                      << " group_mid=" << model_->debug_mc_group_mid0 << ','
                      << model_->debug_mc_group_mid1 << ',' << model_->debug_mc_group_mid2 << "\n";
        }
        if (options_.only_target >= 0 && model_->debug_lw_valid && model_->debug_lw_ready) {
            std::cerr << "LINE WRITE debug cycle=" << cycle_
                      << " base=" << model_->debug_mc_base_index
                      << " component=" << model_->debug_lw_component
                      << " address=" << model_->debug_lw_address
                      << " sample=" << model_->debug_lw_sample
                      << " mid=" << model_->debug_mc_group_mid0 << ','
                      << model_->debug_mc_group_mid1 << ',' << model_->debug_mc_group_mid2
                      << " result=" << model_->debug_mc_result_ich << ','
                      << model_->debug_mc_result_midpoint0 << ','
                      << model_->debug_mc_result_write_count
                      << " committed=" << model_->debug_mc_committed_mid0 << ','
                      << model_->debug_mc_committed_mid1 << ','
                      << model_->debug_mc_committed_mid2 << "\n";
        }
        if (options_.only_target == 4 && cycle_ + 40 >= options_.max_cycles) {
            std::cerr << "ICH cycle debug=" << cycle_
                      << " state=" << model_->debug_ich_phase
                      << " cpnt=" << model_->debug_ich_cpnt
                      << " index=" << model_->debug_ich_read_index
                      << " awaiting=" << model_->debug_ich_awaiting
                      << " req=" << model_->debug_ich_line_req_valid
                      << " ready=" << model_->debug_ich_line_req_ready
                      << " resp=" << model_->debug_ich_line_resp_valid
                      << " pending=" << model_->debug_ls_ich_pending << "\n";
        }

        const bool config_fire = model_->config_vld && model_->config_rdy;
        const bool pixel_fire = model_->pixel_vld && model_->pixel_rdy;
        const bool command_fire = model_->trace_cmd_vld && model_->trace_cmd_rdy;
        const bool response_fire = model_->trace_resp_vld && model_->trace_resp_rdy;
        const bool pqr_request_fire = model_->trace_pqr_req_vld && model_->trace_pqr_req_rdy;
        const bool pqr_result_fire = model_->trace_pqr_result_vld && model_->trace_pqr_result_rdy;
        const bool recon_fire = model_->trace_recon_vld && model_->trace_recon_rdy;
        const bool syntax_fire = model_->trace_syntax_vld && model_->trace_syntax_rdy;
        const bool dsc_fire = model_->dsc_vld && model_->dsc_rdy;
        const bool status_fire = model_->status_vld && model_->status_rdy;
        const bool slice_status_fire = model_->trace_slice_status_vld && model_->trace_slice_status_rdy;
        const bool status_done = model_->status_done;
        const bool status_error = model_->status_error;

        if (command_fire) {
            trace_->ctrl << "S " << cycle_ << ' ' << target_ << ' ' << model_->trace_cmd_slice << ' '
                         << model_->trace_cmd_group << ' ' << static_cast<unsigned>(model_->trace_cmd_opcode) << ' '
                         << model_->trace_cmd_arg0 << ' ' << model_->trace_cmd_arg1 << ' '
                         << model_->trace_cmd_arg2 << ' ' << model_->trace_cmd_arg3 << '\n';
        }
        if (response_fire) {
            trace_->ctrl << "R " << cycle_ << ' ' << target_ << ' ' << model_->trace_resp_slice << ' '
                         << model_->trace_resp_group << ' ' << static_cast<unsigned>(model_->trace_resp_opcode) << ' '
                         << static_cast<unsigned>(model_->trace_resp_status) << ' '
                         << model_->trace_resp_value0 << ' ' << model_->trace_resp_value1 << ' '
                         << model_->trace_resp_value2 << '\n';
        }
        if (target_ == 0 && pqr_request_fire) {
            trace_->ctrl << "P " << cycle_ << ' ' << model_->trace_pqr_req_slice << ' '
                         << model_->trace_pqr_req_hpos << ' ' << model_->trace_pqr_req_vpos << ' '
                         << static_cast<unsigned>(model_->trace_pqr_req_sample) << ' '
                         << static_cast<unsigned>(model_->trace_pqr_req_unit) << ' '
                         << static_cast<unsigned>(model_->trace_pqr_req_qp) << ' '
                         << static_cast<unsigned>(model_->trace_pqr_req_qlevel) << ' '
                         << static_cast<unsigned>(model_->trace_pqr_req_depth) << '\n';
        }
        if (pqr_result_fire && options_.only_target >= 0) {
            std::cerr << "PQR debug cycle=" << cycle_
                      << " mc_count=" << model_->debug_mc_result_count
                      << " mc_state=" << model_->debug_mc_state
                      << " mc_vld=" << model_->debug_mc_pqr_valid
                      << " mc_rdy=" << model_->debug_mc_pqr_ready << "\n";
        }
        if (target_ == 0 && pqr_result_fire) {
            trace_->pqr << "Q " << cycle_ << ' ' << model_->trace_pqr_result_slice << ' '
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
        if (target_ == 0 && recon_fire) {
            trace_->recon << "E " << cycle_ << ' ' << model_->trace_recon_slice << ' '
                          << model_->trace_recon_x << ' ' << model_->trace_recon_y << ' '
                          << static_cast<unsigned>(model_->trace_recon_component) << ' '
                          << model_->trace_recon_sample << '\n';
        }
        if (target_ >= 9 && syntax_fire) {
            trace_->syntax << "Y " << cycle_ << ' ' << model_->trace_syntax_slice << ' '
                           << model_->trace_syntax_group << ' '
                           << static_cast<unsigned>(model_->trace_syntax_ssp) << ' '
                           << model_->trace_syntax_data << ' '
                           << static_cast<unsigned>(model_->trace_syntax_nbits) << '\n';
        }
        if (dsc_fire) {
            trace_->chunks << cycle_ << ' ' << model_->dsc_slice << ' ' << model_->dsc_band << ' '
                           << model_->dsc_x << ' ' << model_->dsc_y << ' ' << std::hex << model_->dsc_data
                           << std::dec << ' ' << static_cast<unsigned>(model_->dsc_byte_enable) << ' '
                           << static_cast<unsigned>(model_->dsc_last) << '\n';
            for (int byte = 0; byte < 8; ++byte) {
                if (model_->dsc_byte_enable & (1u << byte))
                    trace_->payload.push_back(static_cast<uint8_t>(model_->dsc_data >> (byte * 8)));
            }
        }
        if (slice_status_fire) dump_reconstruction(model_->trace_slice_status_slice);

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
        if (!trace_) return;
        trace_->write_dsc(pps_);
        trace_->ctrl.close();
        trace_->pqr.close();
        trace_->recon.close();
        trace_->chunks.close();
        trace_->syntax.close();
        std::ofstream marker(trace_->directory / "attempt.json");
        marker << "{\"completed\":" << (completed ? "true" : "false")
               << ",\"cycles\":" << cycle_ << ",\"pixels_accepted\":" << pixel_index_ << "}\n";
        model_->final();
        model_.reset();
        trace_.reset();
    }

    void write_runtime(const PassResult& result) const {
        fs::create_directories(pass_dir_);
        std::ofstream runtime(pass_dir_ / "runtime.json");
        runtime << "{\"core\":" << core_ << ",\"target\":" << target_
                << ",\"attempts\":" << result.attempts
                << ",\"completed\":" << (result.completed ? "true" : "false")
                << ",\"error\":" << (result.error ? "true" : "false")
                << ",\"cycles\":" << cycle_ << ",\"pixels_accepted\":" << pixel_index_ << "}\n";
    }

    const Options& options_;
    CaseConfig config_;
    const Raster& raster_;
    const std::array<uint8_t, 128>& pps_;
    int core_, target_;
    fs::path pass_dir_;
    std::unique_ptr<Vdsce_frame_tb_wrapper> model_;
    std::unique_ptr<AttemptTrace> trace_;
    int attempt_ = 0;
    size_t next_reset_ = 0;
    uint64_t cycle_ = 0, pixel_index_ = 0;
    bool config_sent_ = false, status_error_ = false;
};

}  // namespace

#include "all_channel_runner.hpp"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    try {
        const Options options = parse_options(argc, argv);
        const CaseConfig config = load_case(options.case_cfg);
        const Raster raster = crop_raster(load_ppm(options.ppm), config);
        const auto pps = load_pps(options.pps);
        fs::create_directories(options.output);
        std::vector<PassResult> results;
        bool passed = true;
        if (options.only_core >= 0 || options.only_target >= 0) {
            for (int core = 0; core < 2; ++core) {
                if (options.only_core >= 0 && core != options.only_core) continue;
                for (int target = 0; target < 13; ++target) {
                    if (options.only_target >= 0 && target != options.only_target) continue;
                    PassRunner runner(options, config, raster, pps, core, target);
                    const auto result = runner.run();
                    passed = passed && result.completed && !result.error;
                    results.push_back(result);
                    if (!result.completed || result.error) {
                        std::cerr << "RTL pass incomplete: core=" << core << " target=" << target
                                  << " cycles=" << result.cycles << "\n";
                        break;
                    }
                }
                if (!passed) break;
            }
        } else {
            AllChannelRunner runner(options, config, raster, pps);
            const auto result = runner.run();
            passed = result.completed && !result.error;
            results.push_back(result);
            if (!passed) std::cerr << "RTL all-channel run incomplete: cycles=" << result.cycles << "\n";
        }
        std::ofstream runtime(options.output / "rtl-runtime.json");
        runtime << "{\"status\":\"" << (passed ? "PASS" : "FAIL") << "\",\"passes_completed\":"
                << results.size() << ",\"control_channels\":26,\"reset_count\":"
                << options.reset_cycles.size() << ",\"resets_in_single_run\":"
                << (options.reset_cycles.empty() ? "false" : "true") << "}\n";
        return passed ? 0 : 1;
    } catch (const std::exception& error) {
        std::cerr << "dsce_frame_tb: " << error.what() << "\n";
        return 2;
    }
}
