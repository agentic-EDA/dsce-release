#include <array>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>

#include "Vpqr_tb_wrapper.h"
#include "verilated.h"

extern "C" {
#include "subc_leaf.h"
#include "subc_pqr.h"
}

#ifndef PQR_NATIVE_420
#define PQR_NATIVE_420 0
#endif

namespace {
struct Stimulus {
    std::string name;
    int slice = 0, hpos = 0, vpos = 0, sample = 0, unit = 0, qp = 0;
    int qlevel = 0, depth = 8, original = 0, line_seed = 0, line_step = 0;
    int pred_type = -1, left = -1, reset_before = 0, cancel = 0;
    int rsp_stall = 0, req_stall = 0;
};

struct PendingRead {
    bool valid = false;
    uint32_t sample = 0;
};

struct Expected {
    int predicted = 0, midpoint = 0, normal = 0, mid = 0;
    int normal_recon = 0, mid_recon = 0, clamp = 0;
};

std::vector<Stimulus> load_stimulus(const char* path) {
    std::ifstream input(path);
    if (!input) throw std::runtime_error("cannot open stimulus");
    std::vector<Stimulus> rows;
    Stimulus s;
    while (input >> s.name) {
        if (!(input >> s.slice >> s.hpos >> s.vpos >> s.sample >> s.unit >> s.qp
              >> s.qlevel >> s.depth >> s.original >> s.line_seed >> s.line_step
              >> s.pred_type >> s.left >> s.reset_before >> s.cancel
              >> s.rsp_stall >> s.req_stall))
            throw std::runtime_error(" malformed stimulus row for " + s.name);
        if (s.depth < 1 || s.depth > 16 || s.unit < 0 || s.unit > 3 ||
            s.sample < 0 || s.sample > 2 || s.hpos < 0)
            throw std::runtime_error("unsupported stimulus domain for " + s.name);
        rows.push_back(s);
    }
    if (rows.empty()) throw std::runtime_error("empty stimulus");
    return rows;
}

uint32_t line_value(const Stimulus& s, int component, int address, int tag) {
    const int64_t value = static_cast<int64_t>(s.line_seed) +
                          static_cast<int64_t>(s.line_step) * address +
                          11LL * component + 17LL * tag;
    const uint64_t mask = (1ULL << s.depth) - 1ULL;
    return static_cast<uint32_t>(static_cast<uint64_t>(value) & mask);
}

std::string key_string(const Stimulus& s) {
    return std::to_string(s.slice) + "/" + std::to_string(s.hpos) + "/" +
           std::to_string(s.vpos) + "/" + std::to_string(s.sample) + "/" +
           std::to_string(s.unit) + "/" + std::to_string(s.qp);
}
}  // namespace

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    if (argc != 5) {
        std::cerr << "usage: pqr_tb stimulus trace results metrics\n";
        return 2;
    }
    const auto requests = load_stimulus(argv[1]);
    std::ofstream trace(argv[2]), results_file(argv[3]), metrics_file(argv[4]);
    if (!trace || !results_file || !metrics_file) return 2;
    Vpqr_tb_wrapper model;
    model.clk = 0;

    enum class Phase { Start, Pred, Left, Request, Wait, Done };
    Phase phase = Phase::Start;
    size_t index = 0;
    int cycle = 0, reset_left = 2, attempts = 0, aborted = 0, completed = 0;
    int last_slice = 0xffff, read_step = 0, selected_pred = 0;
    int first_error = 0, request_stalls = 0, response_stalls = 0;
    int reset_events = 1, total_clamp = 0;
    bool cancel_done = false, reset_done = false, expected_valid = false;
    std::array<std::array<int, 3>, 4> residuals{};
    std::array<int, 4> left_values{};
    std::array<int, 2048> predictions{};
    std::array<int, 64> prev{}, curr{};
    Expected expected;
    PendingRead line_pending, orig_pending;

    auto clear_expected_state = [&] {
        residuals = {};
        left_values = {};
        predictions = {};
        last_slice = 0xffff;
        expected_valid = false;
    };
    auto fail = [&](const std::string& message) {
        if (!first_error) {
            std::cerr << "PQR FAIL cycle=" << cycle;
            if (index < requests.size()) std::cerr << " case=" << requests[index].name;
            std::cerr << " " << message << "\n";
        }
        first_error = 1;
    };
    auto current = [&]() -> const Stimulus& { return requests[index]; };

    bool line_stalled = false, orig_stalled = false, result_stalled = false;
    uint16_t line_address_old = 0, orig_address_old = 0, line_slice_old = 0, orig_slice_old = 0;
    uint8_t line_component_old = 0, line_tag_old = 0, orig_component_old = 0, orig_tag_old = 0;
    uint32_t result_old[11]{};

    for (cycle = 0; cycle < 200000 && phase != Phase::Done; ++cycle) {
        const bool in_reset = reset_left > 0;
        const Stimulus idle{};
        const auto& s = index < requests.size() ? current() : idle;
        model.rst_n = !in_reset;
        model.req_vld = !in_reset && phase == Phase::Request;
        // Deliberately scramble the external payload outside Request.  The DUT
        // must use its accepted request copy, not these later values.
        model.req_slice = phase == Phase::Request ? s.slice : 0xdead;
        model.req_hpos = phase == Phase::Request ? s.hpos : 0xbeef;
        model.req_vpos = phase == Phase::Request ? s.vpos : 0xcafe;
        model.req_sample = phase == Phase::Request ? s.sample : 0xa5;
        model.req_unit = phase == Phase::Request ? s.unit : 0x5a;
        model.req_qp = phase == Phase::Request ? s.qp : 0xcc;
        model.req_qlevel = phase == Phase::Request ? s.qlevel : 0xee;
        model.req_depth = phase == Phase::Request ? s.depth : 0xdd;
        model.pred_vld = !in_reset && phase == Phase::Pred;
        model.pred_block = s.hpos / 3;
        model.pred_type = s.pred_type < 0 ? 0 : s.pred_type;
        model.left_vld = !in_reset && phase == Phase::Left;
        model.left_component = s.unit;
        model.left_sample = s.left < 0 ? 0 : s.left;
        model.line_resp_vld = !in_reset && line_pending.valid;
        model.line_resp_sample = line_pending.sample;
        model.orig_resp_vld = !in_reset && orig_pending.valid;
        model.orig_resp_sample = orig_pending.sample;
        model.line_req_rdy = !in_reset &&
            (s.req_stall == 0 || cycle % (s.req_stall + 1) == 0);
        model.orig_req_rdy = model.line_req_rdy;
        model.rsp_rdy = !in_reset &&
            (s.rsp_stall == 0 || cycle % (s.rsp_stall + 1) == 0);
        model.eval();

        if (in_reset) {
            if (model.req_rdy || model.rsp_vld || model.line_req_vld || model.orig_req_vld ||
                model.pred_rdy || model.left_rdy || model.line_resp_rdy || model.orig_resp_rdy)
                fail("handshake active while rst_n=0");
        }
        if (line_stalled && !in_reset) {
            if (!model.line_req_vld || model.line_req_address != line_address_old ||
                model.line_req_component != line_component_old || model.line_req_tag != line_tag_old)
                fail("line request changed while backpressured");
        }
        if (orig_stalled && !in_reset) {
            if (!model.orig_req_vld || model.orig_req_address != orig_address_old ||
                model.orig_req_component != orig_component_old || model.orig_req_tag != orig_tag_old)
                fail("original request changed while backpressured");
        }
        const uint32_t result_now[11] = {
            model.rsp_slice, model.rsp_hpos, model.rsp_vpos, model.rsp_sample,
            model.rsp_unit, model.rsp_qp, model.rsp_normal_residual,
            model.rsp_midpoint_residual, model.rsp_normal_recon,
            model.rsp_midpoint_recon, model.rsp_original};
        if (result_stalled && !in_reset) {
            if (!model.rsp_vld) fail("result valid dropped while backpressured");
            for (int field = 0; field < 11; ++field)
                if (result_now[field] != result_old[field]) fail("result payload changed while backpressured");
        }

        const bool req_fire = model.req_vld && model.req_rdy;
        const bool pred_fire = model.pred_vld && model.pred_rdy;
        const bool left_fire = model.left_vld && model.left_rdy;
        const bool line_fire = model.line_req_vld && model.line_req_rdy;
        const bool orig_fire = model.orig_req_vld && model.orig_req_rdy;
        const bool line_resp_fire = model.line_resp_vld && model.line_resp_rdy;
        const bool orig_resp_fire = model.orig_resp_vld && model.orig_resp_rdy;
        const bool rsp_fire = model.rsp_vld && model.rsp_rdy;
        if (model.line_req_vld && !model.line_req_rdy) ++request_stalls;
        if (model.orig_req_vld && !model.orig_req_rdy) ++request_stalls;
        if (model.rsp_vld && !model.rsp_rdy) ++response_stalls;
        line_stalled = model.line_req_vld && !model.line_req_rdy;
        orig_stalled = model.orig_req_vld && !model.orig_req_rdy;
        result_stalled = model.rsp_vld && !model.rsp_rdy;
        line_address_old = model.line_req_address;
        line_slice_old = model.line_req_slice;
        line_component_old = model.line_req_component;
        line_tag_old = model.line_req_tag;
        orig_address_old = model.orig_req_address;
        orig_slice_old = model.orig_req_slice;
        orig_component_old = model.orig_req_component;
        orig_tag_old = model.orig_req_tag;
        for (int field = 0; field < 11; ++field) result_old[field] = result_now[field];

        model.clk = 1;
        model.eval();

        if (in_reset) {
            line_pending.valid = false;
            orig_pending.valid = false;
            clear_expected_state();
            line_stalled = orig_stalled = result_stalled = false;
            --reset_left;
            if (reset_left == 0) trace << "RESET_END " << cycle << "\n";
            model.clk = 0;
            model.eval();
            continue;
        }

        if (phase == Phase::Start) {
            if (s.reset_before && !reset_done) {
                reset_done = true;
                reset_left = 2;
                ++reset_events;
                trace << "RESET_BEGIN " << cycle << ' ' << s.name << "\n";
            } else {
                phase = s.pred_type >= 0 ? Phase::Pred : (s.left >= 0 ? Phase::Left : Phase::Request);
            }
        }
        if (pred_fire) {
            if (s.hpos / 3 < 0 || s.hpos / 3 >= 2048) fail("prediction index out of range");
            else predictions[s.hpos / 3] = s.pred_type;
            trace << "PRED " << cycle << ' ' << s.name << ' ' << s.pred_type << "\n";
            phase = s.left >= 0 ? Phase::Left : Phase::Request;
        }
        if (left_fire) {
            left_values[s.unit] = s.left;
            trace << "LEFT " << cycle << ' ' << s.name << ' ' << s.left << "\n";
            phase = Phase::Request;
        }
        if (req_fire) {
            if (phase != Phase::Request) fail("duplicate request while outstanding");
            ++attempts;
            if (last_slice != s.slice || (s.sample == 0 && s.unit == 0)) residuals = {};
            if (last_slice != s.slice) {
                predictions = {};
                left_values = {};
            }
            last_slice = s.slice;
            prev.fill(1 << (s.depth - 1));
            curr.fill(1 << (s.depth - 1));
            const int group = s.hpos / 3;
            selected_pred = s.vpos == 0 ? 1 : (group >= 0 && group < 2048 ? predictions[group] : 0);
            if (PQR_NATIVE_420 && s.unit == 2) selected_pred = s.vpos <= 1 ? 1 : 0;
            read_step = 0;
            expected_valid = false;
            phase = Phase::Wait;
            trace << "REQ " << cycle << ' ' << s.name << " attempt=" << attempts << "\n";
        }
        if (line_fire) {
            const int h_offset = (s.hpos / 3) * 3 + 5;
            const int expected_component = read_step < 6 && PQR_NATIVE_420 && s.unit == 2
                ? 2 + (s.vpos & 1) : s.unit;
            int expected_address = 0, expected_tag = 0;
            if (read_step < 6) {
                expected_address = h_offset - 2 + read_step;
                expected_tag = 1;
            } else if (read_step == 6) {
                expected_address = h_offset - 1;
            } else if (read_step == 7 && selected_pred >= 2) {
                expected_address = s.hpos + 4 - (selected_pred - 2);
                if (expected_address < 0) expected_address = 0;
            } else {
                fail("unexpected line request");
            }
            if (line_component_old != expected_component ||
                line_address_old != expected_address || line_tag_old != expected_tag ||
                line_slice_old != s.slice) {
                fail("line request mismatch component=" + std::to_string(line_component_old) +
                     " expected=" + std::to_string(expected_component) +
                     " address=" + std::to_string(line_address_old) +
                     " expected=" + std::to_string(expected_address) +
                     " tag=" + std::to_string(line_tag_old) +
                     " expected=" + std::to_string(expected_tag));
            }
            const int address = line_address_old;
            const uint32_t sample = line_value(s, line_component_old, address, line_tag_old);
            if (address >= 0 && address < 64) {
                if (read_step < 6) prev[address] = sample;
                else curr[address] = sample;
            }
            line_pending = {true, sample};
            trace << "LINE " << cycle << ' ' << s.name << ' ' << line_component_old
                  << ' ' << address << ' ' << line_tag_old << "\n";
            ++read_step;
        }
        if (orig_fire) {
            const int expected_reads = selected_pred >= 2 ? 8 : 7;
            if (read_step != expected_reads || orig_address_old != s.hpos + 5 ||
                orig_component_old != s.unit || orig_tag_old != 0 ||
                orig_slice_old != s.slice)
                fail("original request mismatch");
            if (s.cancel && !cancel_done) {
                cancel_done = true;
                ++aborted;
                reset_left = 2;
                ++reset_events;
                line_pending.valid = false;
                orig_pending.valid = false;
                phase = Phase::Start;
                trace << "CANCEL " << cycle << ' ' << s.name << "\n";
                trace << "RESET_BEGIN " << cycle << ' ' << s.name << "\n";
                model.clk = 0;
                model.eval();
                continue;
            }
            orig_pending = {true, static_cast<uint32_t>(s.original)};
            expected.predicted = subc_sample_predict(prev.data(), curr.data(), s.hpos, selected_pred,
                                                      s.qlevel, s.depth, residuals[s.unit][0], residuals[s.unit][1]);
            expected.midpoint = subc_find_midpoint(s.depth, left_values[s.unit], s.qlevel);
            expected.normal = subc_pqr_normal_residual(s.original, expected.predicted, s.qlevel);
            expected.mid = subc_pqr_midpoint_residual_raw(s.original, expected.midpoint, s.qlevel);
            expected.clamp = 0;
            while (!subc_pqr_midpoint_clamp_done(expected.mid, s.depth - s.qlevel)) {
                expected.mid = subc_pqr_midpoint_clamp_step(expected.mid);
                ++expected.clamp;
                if (expected.clamp > 200000) {
                    fail("reference clamp did not converge");
                    break;
                }
            }
            expected.normal_recon = subc_pqr_reconstruct(expected.predicted, expected.normal, s.qlevel, s.depth);
            expected.mid_recon = subc_pqr_reconstruct(expected.midpoint, expected.mid, s.qlevel, s.depth);
            expected_valid = true;
            trace << "ORIG " << cycle << ' ' << s.name << ' ' << orig_address_old
                  << " pred=" << expected.predicted << " mid=" << expected.midpoint << "\n";
        }
        if (line_resp_fire) line_pending.valid = false;
        if (orig_resp_fire) orig_pending.valid = false;
        if (rsp_fire) {
            if (!expected_valid || phase != Phase::Wait) fail("unexpected or duplicate result");
            const int observed_key[6] = {static_cast<int>(result_now[0]), static_cast<int>(result_now[1]),
                static_cast<int>(result_now[2]), static_cast<int>(result_now[3]),
                static_cast<int>(result_now[4]), static_cast<int>(result_now[5])};
            const int expected_key[6] = {s.slice, s.hpos, s.vpos, s.sample, s.unit, s.qp};
            for (int field = 0; field < 6; ++field)
                if (observed_key[field] != expected_key[field])
                    fail("result key field=" + std::to_string(field) + " observed=" +
                         std::to_string(observed_key[field]) + " expected=" + std::to_string(expected_key[field]));
            const int observed[5] = {static_cast<int32_t>(result_now[6]),
                static_cast<int32_t>(result_now[7]), static_cast<int32_t>(result_now[8]),
                static_cast<int32_t>(result_now[9]), static_cast<int32_t>(result_now[10])};
            const int wanted[5] = {expected.normal, expected.mid, expected.normal_recon,
                                   expected.mid_recon, s.original};
            for (int field = 0; field < 5; ++field)
                if (observed[field] != wanted[field])
                    fail("value field=" + std::to_string(field) + " observed=" +
                         std::to_string(observed[field]) + " expected=" + std::to_string(wanted[field]) +
                         " key=" + key_string(s));
            if (model.debug_clamp_iterations != expected.clamp)
                fail("clamp iterations observed=" + std::to_string(model.debug_clamp_iterations) +
                     " expected=" + std::to_string(expected.clamp));
            total_clamp += model.debug_clamp_iterations;
            results_file << s.name << ' ' << s.slice << ' ' << s.hpos << ' ' << s.vpos << ' '
                         << s.sample << ' ' << s.unit << ' ' << s.qp << ' '
                         << observed[0] << ' ' << observed[1] << ' ' << observed[2] << ' '
                         << observed[3] << ' ' << observed[4] << ' ' << attempts << ' ' << aborted
                         << ' ' << model.debug_clamp_iterations << "\n";
            trace << "RESULT " << cycle << ' ' << s.name << ' ' << observed[0] << ' '
                  << observed[1] << ' ' << observed[2] << ' ' << observed[3] << ' ' << observed[4]
                  << " clamp=" << model.debug_clamp_iterations << "\n";
            residuals[s.unit][s.sample] = expected.normal;
            ++completed;
            ++index;
            attempts = 0;
            aborted = 0;
            cancel_done = false;
            reset_done = false;
            expected_valid = false;
            phase = index == requests.size() ? Phase::Done : Phase::Start;
        }
        model.clk = 0;
        model.eval();
    }
    model.final();
    if (phase != Phase::Done) fail("timeout");
    const bool passed = !first_error && completed == static_cast<int>(requests.size());
    metrics_file << "{\"status\":\"" << (passed ? "PASS" : "FAIL")
                 << "\",\"scope\":\"MODULE_LEVEL\",\"native_420\":" << PQR_NATIVE_420
                 << ",\"transactions\":" << completed << ",\"reset_events\":" << reset_events
                 << ",\"request_stall_cycles\":" << request_stalls
                 << ",\"response_stall_cycles\":" << response_stalls
                 << ",\"clamp_iterations\":" << total_clamp
                 << ",\"cycles\":" << cycle << "}\n";
    std::cout << "{\"status\":\"" << (passed ? "PASS" : "FAIL")
              << "\",\"scope\":\"MODULE_LEVEL\",\"transactions\":" << completed
              << ",\"clamp_iterations\":" << total_clamp << "}\n";
    return passed ? 0 : 1;
}
