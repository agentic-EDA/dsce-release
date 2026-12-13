#pragma once

#include <algorithm>
#include <array>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <map>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

#include "chronon/Chronon.hpp"
#include "model_abi.h"
#include "config.h"
#include "frame_input.h"
#include "frame_output.h"
#include "pixel_frontend.h"
#include "subc_leaf.h"
#include "subc_tables.h"

namespace dsce_v2_generated {

using namespace chronon;
using chronon::params::Param;
using chronon::params::ParameterSet;
using chronon::sender::factory::AutoRegisteredUnit;

struct DsceUnitParams : public ParameterSet {
    Param<std::string> config_file{this, "config_file", "case.cfg", "DSC case configuration"};
    Param<std::string> rc_file{this, "rc_file", "rc.cfg", "Included RC configuration"};
    Param<std::string> input_file{this, "input_file", "input.ppm", "Input PPM raster"};
    Param<std::string> output_dir{this, "output_dir", "out", "Case output directory"};
    Param<std::string> reset_cycles{this, "reset_cycles", "", "Comma-separated mid-frame reset cycles"};
    Param<uint32_t> stall_modulus{this, "stall_modulus", 0, "Receive one of N ticks on backpressure endpoints"};
    Param<uint32_t> stall_seed{this, "stall_seed", 0, "Nonzero 16-bit LFSR backpressure seed"};
    Param<uint32_t> core_id{this, "core_id", 0, "Slice core index"};
    Param<uint64_t> max_cycles{this, "max_cycles", 3000000, "Maximum simulation cycles"};
};

inline std::string trim(std::string value) {
    const auto first = std::find_if_not(value.begin(), value.end(), [](unsigned char c) { return std::isspace(c); });
    const auto last = std::find_if_not(value.rbegin(), value.rend(), [](unsigned char c) { return std::isspace(c); }).base();
    if (first >= last) return {};
    return {first, last};
}

inline void parse_config_file(const std::filesystem::path& path, std::map<std::string, std::string>& values) {
    std::ifstream input(path);
    if (!input) throw std::runtime_error("cannot open configuration: " + path.string());
    std::string line;
    while (std::getline(input, line)) {
        line = trim(line.substr(0, line.find("//")));
        if (line.empty()) continue;
        const auto split = line.find_first_of(" \t");
        const auto key = line.substr(0, split);
        const auto value = split == std::string::npos ? std::string{} : trim(line.substr(split + 1));
        if (key == "INCLUDE") {
            auto include = std::filesystem::path(value);
            if (include.is_relative()) include = path.parent_path() / include;
            parse_config_file(include.lexically_normal(), values);
        } else {
            values[key] = value;
        }
    }
}

inline int cfg_int(const std::map<std::string, std::string>& values, const std::string& key, int fallback) {
    const auto it = values.find(key);
    return it == values.end() ? fallback : std::stoi(it->second.substr(0, it->second.find(',')));
}

inline float cfg_float(const std::map<std::string, std::string>& values, const std::string& key, float fallback) {
    const auto it = values.find(key);
    return it == values.end() ? fallback : std::strtof(it->second.c_str(), nullptr);
}

inline std::vector<int> cfg_list(const std::map<std::string, std::string>& values, const std::string& key, int count) {
    std::vector<int> result;
    const auto it = values.find(key);
    if (it == values.end()) return result;
    std::string text = it->second;
    std::replace(text.begin(), text.end(), ',', ' ');
    std::istringstream stream(text);
    int value;
    while (stream >> value) result.push_back(value);
    if (static_cast<int>(result.size()) != count) throw std::runtime_error(key + " expects " + std::to_string(count) + " values");
    return result;
}

struct ModelConfig {
    subc_dsc_cfg_t dsc{};
    subc_config_input_t input{};
    int slice_width = 0;
    int slice_height = 0;
    int internal_width = 0;
    int num_components = 3;
    int units_per_group = 3;
    int num_ssps = 3;
    int cpnt_depth[4]{};
    int unit_ctype[4]{};
    int unit_ssp[4]{};
    int ich_index_map[6]{};
    int max_se_size[4]{};
    const int* quant_luma = nullptr;
    const int* quant_chroma = nullptr;
    bool use_yuv_input = false;
};

inline ModelConfig load_model_config(const std::string& config_file, const std::string& rc_file) {
    (void)rc_file;  // case.cfg INCLUDE is the authoritative recursive RC path.
    std::map<std::string, std::string> values;
    parse_config_file(config_file, values);
    ModelConfig model;
    subc_config_set_defaults(&model.input);
    model.input.rc_model_size = cfg_int(values, "RC_MODEL_SIZE", model.input.rc_model_size);
    model.input.bits_per_pixel = cfg_float(values, "BITS_PER_PIXEL", model.input.bits_per_pixel);
    model.input.bits_per_component = cfg_int(values, "BITS_PER_COMPONENT", model.input.bits_per_component);
    model.input.enable_422 = cfg_int(values, "ENABLE_422", model.input.enable_422);
    model.input.simple_422 = cfg_int(values, "SIMPLE_422", model.input.simple_422);
    model.input.native_422 = cfg_int(values, "NATIVE_422", model.input.native_422);
    model.input.native_420 = cfg_int(values, "NATIVE_420", model.input.native_420);
    model.input.bp_enable = cfg_int(values, "BLOCK_PRED_ENABLE", model.input.bp_enable);
    model.input.line_buffer_bpc = cfg_int(values, "LINE_BUFFER_BPC", model.input.line_buffer_bpc);
    model.input.initial_delay = cfg_int(values, "INITIAL_DELAY", model.input.initial_delay);
    model.input.slice_width = cfg_int(values, "SLICE_WIDTH", model.input.slice_width);
    model.input.slice_height = cfg_int(values, "SLICE_HEIGHT", model.input.slice_height);
    model.input.first_line_bpg_ofs = cfg_int(values, "FIRST_LINE_BPG_OFFSET", model.input.first_line_bpg_ofs);
    model.input.second_line_bpg_ofs = cfg_int(values, "SECOND_LINE_BPG_OFFSET", model.input.second_line_bpg_ofs);
    model.input.second_line_ofs_adj = cfg_int(values, "SECOND_LINE_OFFSET_ADJ", model.input.second_line_ofs_adj);
    model.input.initial_fullness_ofs = cfg_int(values, "INITIAL_FULLNESS_OFFSET", model.input.initial_fullness_ofs);
    model.input.use_yuv_input = cfg_int(values, "USE_YUV_INPUT", model.input.use_yuv_input);
    model.input.bit_depth_conv_rounding = cfg_int(values, "BIT_DEPTH_CONV_ROUNDING",
                                                   model.input.bit_depth_conv_rounding);
    model.input.tgt_offset_hi = cfg_int(values, "RC_TGT_OFFSET_HI", model.input.tgt_offset_hi);
    model.input.tgt_offset_lo = cfg_int(values, "RC_TGT_OFFSET_LO", model.input.tgt_offset_lo);
    model.input.rc_edge_factor = cfg_int(values, "RC_EDGE_FACTOR", model.input.rc_edge_factor);
    model.input.quant_incr_limit0 = cfg_int(values, "RC_QUANT_INCR_LIMIT0", model.input.quant_incr_limit0);
    model.input.quant_incr_limit1 = cfg_int(values, "RC_QUANT_INCR_LIMIT1", model.input.quant_incr_limit1);
    model.input.flatness_min_qp = cfg_int(values, "FLATNESS_MIN_QP", model.input.flatness_min_qp);
    model.input.flatness_max_qp = cfg_int(values, "FLATNESS_MAX_QP", model.input.flatness_max_qp);
    model.input.flatness_det_thresh = cfg_int(values, "FLATNESS_DET_THRESH", model.input.flatness_det_thresh);
    model.input.enable_vbr = cfg_int(values, "VBR_ENABLE", model.input.enable_vbr);
    model.input.full_ich_err_precision = cfg_int(values, "FULL_ICH_ERR_PRECISION", model.input.full_ich_err_precision);
    model.input.pic_width = cfg_int(values, "PIC_WIDTH", model.input.pic_width);
    model.input.pic_height = cfg_int(values, "PIC_HEIGHT", model.input.pic_height);
    // Reference codec_main.c constrains 4:2:2 width to a multiple of two and
    // native 4:2:0 height to a multiple of two before populate_pps().
    if ((model.input.simple_422 || model.input.native_422 || model.input.native_420) &&
        (model.input.pic_width & 1)) --model.input.pic_width;
    if (model.input.native_420 && (model.input.pic_height & 1)) --model.input.pic_height;
    model.input.dsc_version_minor = cfg_int(values, "DSC_VERSION_MINOR", model.input.dsc_version_minor);
    model.input.auto_slice_height_algorithm = cfg_int(values, "AUTO_SLICE_HEIGHT_ALGORITHM", model.input.auto_slice_height_algorithm);
    model.input.generate_rc_parameters = cfg_int(values, "GENERATE_RC_PARAMETERS", model.input.generate_rc_parameters);
    const auto rc_offset = cfg_list(values, "RC_OFFSET", 15);
    const auto rc_min = cfg_list(values, "RC_MINQP", 15);
    const auto rc_max = cfg_list(values, "RC_MAXQP", 15);
    const auto rc_thresh = cfg_list(values, "RC_BUF_THRESH", 14);
    if (!rc_offset.empty()) std::copy(rc_offset.begin(), rc_offset.end(), model.input.rc_offset);
    if (!rc_min.empty()) std::copy(rc_min.begin(), rc_min.end(), model.input.rc_min_qp);
    if (!rc_max.empty()) std::copy(rc_max.begin(), rc_max.end(), model.input.rc_max_qp);
    if (!rc_thresh.empty()) std::copy(rc_thresh.begin(), rc_thresh.end(), model.input.rc_buf_thresh);
    subc_pps_result_t pps{};
    subc_error_t error{};
    const auto status = subc_populate_pps(&model.input, &pps, &error);
    if (status != SUBC_OK) throw std::runtime_error("populate_pps failed: " + std::to_string(status) + " " + error.message);
    model.dsc = pps.cfg;
    model.slice_width = pps.slice_width;
    model.slice_height = pps.slice_height;
    model.use_yuv_input = model.input.use_yuv_input;
    model.internal_width = (model.dsc.native_420 || model.dsc.native_422) ? model.slice_width / 2 : model.slice_width;
    model.num_components = model.dsc.native_422 ? 4 : 3;
    model.units_per_group = model.dsc.native_422 ? 4 : 3;
    model.num_ssps = model.dsc.native_422 ? 4 : 3;
    for (int i = 0; i < 4; ++i) {
        model.cpnt_depth[i] = model.dsc.bits_per_component +
            ((model.dsc.convert_rgb && i != 0 && i != 3 && model.dsc.bits_per_component != 16) ? 1 : 0);
        model.unit_ctype[i] = i;
        model.unit_ssp[i] = i;
        model.max_se_size[i] = model.dsc.bits_per_component == 16 ? 64 :
            (i == 0 ? model.dsc.bits_per_component * 4 + 4 : (model.dsc.bits_per_component + model.dsc.convert_rgb) * 4);
    }
    for (int i = 0; i < 6; ++i) model.ich_index_map[i] = i % 3;
    if (model.dsc.native_422) {
        model.ich_index_map[0] = 3;
        model.ich_index_map[1] = 1;
        model.ich_index_map[2] = 2;
    }
    const auto* tables = subc_quant_tables_for_bpc(model.dsc.bits_per_component);
    if (!tables) throw std::runtime_error("unsupported component bit depth");
    model.quant_luma = tables->luma;
    model.quant_chroma = tables->chroma;
    return model;
}

struct Picture {
    subc_pic_view_t view{};
    std::array<std::vector<int32_t>, 3> storage;
};

inline Picture make_picture(subc_color_t color, subc_chroma_t chroma, int width, int height, int bits) {
    Picture picture;
    picture.view.color = color;
    picture.view.chroma = chroma;
    picture.view.w = width;
    picture.view.h = height;
    picture.view.bits = bits;
    for (int cpnt = 0; cpnt < 3; ++cpnt) {
        const auto plane_width = cpnt == 0 || chroma == SUBC_CHROMA_444 ? width : width / 2;
        const auto plane_height = cpnt == 0 || chroma != SUBC_CHROMA_420 ? height : height / 2;
        picture.storage[cpnt].assign(static_cast<size_t>(plane_width) * plane_height, 1 << (bits - 1));
        picture.view.plane[cpnt].data = picture.storage[cpnt].data();
        picture.view.plane[cpnt].stride = plane_width;
    }
    return picture;
}

inline void refresh_picture_pointers(Picture& picture) {
    for (int cpnt = 0; cpnt < 3; ++cpnt) picture.view.plane[cpnt].data = picture.storage[cpnt].data();
}

inline Picture load_ppm(const std::string& path) {
    std::ifstream input(path, std::ios::binary);
    if (!input) throw std::runtime_error("cannot open PPM: " + path);
    std::string magic;
    int width = 0, height = 0, maxval = 0;
    input >> magic >> width >> height >> maxval;
    if (magic != "P6" || width < 1 || height < 1 || maxval < 1 || maxval > 65535) throw std::runtime_error("unsupported PPM: " + path);
    input.get();
    std::vector<uint8_t> raster((std::istreambuf_iterator<char>(input)), std::istreambuf_iterator<char>());
    Picture picture = make_picture(SUBC_COLOR_RGB, SUBC_CHROMA_444, width, height, maxval > 255 ? 16 : 8);
    subc_error_t error{};
    const auto status = subc_frame_unpack_p6_raster(raster.data(), raster.size(), width, height, maxval, &picture.view, &error);
    if (status != SUBC_OK) throw std::runtime_error("PPM unpack failed: " + std::to_string(status) + " " + error.message);
    return picture;
}

inline Picture prepare_input_picture(const Picture& raw, const ModelConfig& cfg) {
    Picture current = raw;
    // The reference's effective 4:2:2 input is cropped before the model's
    // color/chroma pipeline.  Keep the original storage strides while reducing
    // the view extent; every subsequent stage then sees the same cropped image
    // as the RTL testbench's cropped raster.
    if ((cfg.dsc.simple_422 || cfg.dsc.native_422 || cfg.dsc.native_420) &&
        (current.view.w & 1)) --current.view.w;
    if (cfg.dsc.native_420 && (current.view.h & 1)) --current.view.h;
    subc_error_t error{};
    if (!cfg.dsc.convert_rgb) {
        // YUV input: reference converts the RGB PPM source to YUV first.
        Picture yuv = make_picture(SUBC_COLOR_YUV_HD, SUBC_CHROMA_444,
                                   current.view.w, current.view.h, current.view.bits);
        if (subc_frontend_rgb_to_yuv(&current.view, &yuv.view, &error) != SUBC_OK)
            throw std::runtime_error("rgb2yuv failed");
        current = std::move(yuv);
        if (cfg.dsc.simple_422 || cfg.dsc.native_422 || cfg.dsc.native_420) {
            Picture y422 = make_picture(SUBC_COLOR_YUV_HD, SUBC_CHROMA_422,
                                        current.view.w, current.view.h, current.view.bits);
            if (subc_frontend_yuv_444_to_422(&current.view, &y422.view, &error) != SUBC_OK)
                throw std::runtime_error("yuv_444_422 failed");
            current = std::move(y422);
        }
        if (cfg.dsc.native_420) {
            Picture y420 = make_picture(SUBC_COLOR_YUV_HD, SUBC_CHROMA_420,
                                        current.view.w, current.view.h, current.view.bits);
            if (subc_frontend_yuv_422_to_420(&current.view, &y420.view, &error) != SUBC_OK)
                throw std::runtime_error("yuv_422_420 failed");
            current = std::move(y420);
        }
        if (cfg.dsc.bits_per_component != current.view.bits) {
            Picture scaled = make_picture(SUBC_COLOR_YUV_HD, current.view.chroma,
                                          current.view.w, current.view.h, cfg.dsc.bits_per_component);
            if (subc_frontend_convert_bits(&current.view, &scaled.view,
                                           cfg.input.bit_depth_conv_rounding, &error) != SUBC_OK)
                throw std::runtime_error("convertbits failed");
            current = std::move(scaled);
        }
        if (cfg.dsc.native_420) {
            Picture packed = make_picture(SUBC_COLOR_YUV_HD, SUBC_CHROMA_444,
                                          current.view.w / 2, current.view.h, current.view.bits);
            if (subc_frontend_native_420_pack(&current.view, &packed.view, &error) != SUBC_OK)
                throw std::runtime_error("native420_pack failed");
            current = std::move(packed);
        }
        if (cfg.dsc.simple_422) {
            // Reference codec_main.c: after yuv_444_422 and convertbits, the
            // encoder calls simple422to444() before PopulateOrigLine().  The
            // original samples therefore come from the full-width upsampled
            // chroma plane, not directly from the half-width filtered plane.
            Picture upsampled = make_picture(SUBC_COLOR_YUV_HD, SUBC_CHROMA_444,
                                             current.view.w, current.view.h, current.view.bits);
            if (subc_frontend_simple_422_to_444(&current.view, &upsampled.view, &error) != SUBC_OK)
                throw std::runtime_error("simple422to444 failed");
            current = std::move(upsampled);
        }
        refresh_picture_pointers(current);
        return current;
    }
    if (cfg.dsc.simple_422) {
        Picture converted = make_picture(SUBC_COLOR_YUV_HD, SUBC_CHROMA_422, current.view.w, current.view.h, current.view.bits);
        auto status = subc_frontend_simple_444_to_422(&current.view, &converted.view, &error);
        if (status != SUBC_OK) throw std::runtime_error("simple444to422 failed: " + std::to_string(status));
        current = std::move(converted);
    }
    if (cfg.dsc.native_420) {
        Picture packed = make_picture(SUBC_COLOR_YUV_HD, SUBC_CHROMA_444, current.view.w / 2, current.view.h, current.view.bits);
        auto status = subc_frontend_native_420_pack(&current.view, &packed.view, &error);
        if (status != SUBC_OK) throw std::runtime_error("native420_pack failed: " + std::to_string(status));
        current = std::move(packed);
    }
    if (cfg.dsc.simple_422) {
        Picture upsampled = make_picture(SUBC_COLOR_YUV_HD, SUBC_CHROMA_444,
                                         current.view.w, current.view.h, current.view.bits);
        auto status = subc_frontend_simple_422_to_444(&current.view, &upsampled.view, &error);
        if (status != SUBC_OK) throw std::runtime_error("simple422to444 failed: " + std::to_string(status));
        current = std::move(upsampled);
    }
    if (cfg.dsc.convert_rgb) {
        if (cfg.dsc.native_422) throw std::runtime_error("native422 plus RGB conversion is outside the reference-supported pipeline");
        Picture ycocg = make_picture(SUBC_COLOR_YUV_HD, current.view.chroma, current.view.w, current.view.h, current.view.bits);
        subc_error_t error{};
        subc_dsc_cfg_t frame_cfg = cfg.dsc;
        frame_cfg.xstart = 0;
        frame_cfg.ystart = 0;
        frame_cfg.slice_width = current.view.w;
        frame_cfg.slice_height = current.view.h;
        auto status = subc_frontend_rgb_to_ycocg(&current.view, &ycocg.view, &frame_cfg, &error);
        if (status != SUBC_OK) throw std::runtime_error("rgb_to_ycocg failed: " + std::to_string(status));
        current = std::move(ycocg);
    }
    refresh_picture_pointers(current);
    return current;
}

inline subc_frontend_line_cfg_t frontend_cfg(const ModelConfig& cfg, int xstart, int ystart) {
    subc_frontend_line_cfg_t result{};
    result.slice_width = cfg.internal_width;
    result.num_components = cfg.num_components;
    result.xstart = xstart;
    result.ystart = ystart;
    result.native_420 = cfg.dsc.native_420;
    result.native_422 = cfg.dsc.native_422;
    std::copy(std::begin(cfg.cpnt_depth), std::end(cfg.cpnt_depth), result.cpnt_bit_depth);
    return result;
}

inline subc_frame_grid_t frame_grid(const ModelConfig& cfg) {
    subc_frame_grid_t grid{};
    subc_error_t error{};
    const auto status = subc_frame_slice_grid(cfg.dsc.pic_width, cfg.dsc.pic_height,
                                               cfg.slice_width, cfg.slice_height, &grid, &error);
    if (status != SUBC_OK) throw std::runtime_error("slice grid failed: " + std::to_string(status));
    return grid;
}

inline std::vector<uint64_t> parse_cycles(const std::string& text) {
    std::vector<uint64_t> result;
    std::string item;
    std::istringstream stream(text);
    while (std::getline(stream, item, ',')) {
        item = trim(item);
        if (!item.empty()) result.push_back(std::stoull(item));
    }
    std::sort(result.begin(), result.end());
    return result;
}

inline uint32_t bits_u32(int value) { return static_cast<uint32_t>(value); }
inline int bits_i32(uint32_t value) { return static_cast<int32_t>(value); }

template<typename T>
struct SendSlot {
    T value{};
    bool pending = false;
};

template<typename Port>
inline void flush_port(Port& port) {
    while (port.tryReceive()) {}
}

}  // namespace dsce_v2_generated
