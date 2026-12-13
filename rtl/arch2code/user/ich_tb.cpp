// MODULE_LEVEL Verilator driver for the unmodified dsce_ich RTL.
// Drives the producer side of the four channels in front of the DUT and the
// consumer side of the three channels behind it, answers line/orig reads from a
// stimulus-defined line environment, checks every accepted command response and
// every read response against the independent frozen sub-C oracle
// (subc/ich.c), and records a complete cycle/event trace for differential
// comparison with the Chronon IchUnit.
#include "Vich_tb_wrapper.h"
#include "verilated.h"

#include <algorithm>
#include <array>
#include <cstdint>
#include <cstring>
#include <deque>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

#include "ich_tb_common.hpp"

namespace {

using namespace dsce_v2_ich_tb;

// SystemVerilog packed structs place the first declared member at the MSB.
// These helpers write/read fields from the LSB upward so fields crossing
// 32-bit Verilator VlWide word boundaries are exact.
template <size_t N>
void put_bits(VlWide<N>& words, int lsb, int width, uint64_t value) {
    for (int bit = 0; bit < width; ++bit) {
        const int pos = lsb + bit;
        const uint32_t mask = 1u << (pos & 31);
        if ((value >> bit) & 1ULL) words[pos >> 5] |= mask;
        else words[pos >> 5] &= ~mask;
    }
}

template <size_t N>
uint64_t get_bits(const VlWide<N>& words, int lsb, int width) {
    uint64_t value = 0;
    for (int bit = 0; bit < width; ++bit) {
        const int pos = lsb + bit;
        if ((words[pos >> 5] >> (pos & 31)) & 1u) value |= 1ULL << bit;
    }
    return value;
}

template <size_t N>
void clear_words(VlWide<N>& words) {
    for (size_t i = 0; i < N; ++i) words[i] = 0;
}

void pack_cmd(VlWide<6>& words, const ModuleCommand& c) {
    clear_words(words);
    put_bits(words, 0, 8, c.last);
    put_bits(words, 8, 32, c.arg3);
    put_bits(words, 40, 32, c.arg2);
    put_bits(words, 72, 32, c.arg1);
    put_bits(words, 104, 32, c.arg0);
    put_bits(words, 136, 8, c.opcode);
    put_bits(words, 144, 16, c.group_id);
    put_bits(words, 160, 16, c.slice_id);
}

ModuleCommand unpack_cmd(const VlWide<6>& words) {
    ModuleCommand c{};
    c.last = get_bits(words, 0, 8);
    c.arg3 = get_bits(words, 8, 32);
    c.arg2 = get_bits(words, 40, 32);
    c.arg1 = get_bits(words, 72, 32);
    c.arg0 = get_bits(words, 104, 32);
    c.opcode = get_bits(words, 136, 8);
    c.group_id = get_bits(words, 144, 16);
    c.slice_id = get_bits(words, 160, 16);
    return c;
}

void pack_commit(VlWide<3>& words, const ModeCommit& c) {
    clear_words(words);
    put_bits(words, 0, 8, c.last);
    put_bits(words, 8, 32, c.recon);
    put_bits(words, 40, 8, c.mode);
    put_bits(words, 48, 8, c.component);
    put_bits(words, 56, 8, c.sample);
    put_bits(words, 64, 16, c.group_id);
    put_bits(words, 80, 16, c.slice_id);
}

ModeCommit unpack_commit(const VlWide<3>& words) {
    ModeCommit c{};
    c.last = get_bits(words, 0, 8);
    c.recon = get_bits(words, 8, 32);
    c.mode = get_bits(words, 40, 8);
    c.component = get_bits(words, 48, 8);
    c.sample = get_bits(words, 56, 8);
    c.group_id = get_bits(words, 64, 16);
    c.slice_id = get_bits(words, 80, 16);
    return c;
}

// 56-bit and 48-bit payloads fit one Verilator QData word.
void put_bits64(QData& word, int lsb, int width, uint64_t value) {
    for (int bit = 0; bit < width; ++bit) {
        const QData mask = QData(1) << (lsb + bit);
        if ((value >> bit) & 1ULL) word |= mask;
        else word &= ~mask;
    }
}

uint64_t get_bits64(QData word, int lsb, int width) {
    uint64_t value = 0;
    for (int bit = 0; bit < width; ++bit)
        if ((word >> (lsb + bit)) & 1u) value |= 1ULL << bit;
    return value;
}

void pack_line_resp(QData& word, const LineReadResp& r) {
    word = 0;
    put_bits64(word, 0, 8, r.tag);
    put_bits64(word, 8, 32, r.sample);
    put_bits64(word, 40, 16, r.slice_id);
}

LineReadResp unpack_line_resp(QData word) {
    LineReadResp r{};
    r.tag = get_bits64(word, 0, 8);
    r.sample = get_bits64(word, 8, 32);
    r.slice_id = get_bits64(word, 40, 16);
    return r;
}

ModuleResponse unpack_resp(const VlWide<5>& words) {
    ModuleResponse r{};
    r.value2 = get_bits(words, 0, 32);
    r.value1 = get_bits(words, 32, 32);
    r.value0 = get_bits(words, 64, 32);
    r.status = get_bits(words, 96, 8);
    r.opcode = get_bits(words, 104, 8);
    r.group_id = get_bits(words, 112, 16);
    r.slice_id = get_bits(words, 128, 16);
    return r;
}

LineReadReq unpack_req(QData word) {
    LineReadReq r{};
    r.tag = get_bits64(word, 0, 8);
    r.address = get_bits64(word, 8, 16);
    r.component = get_bits64(word, 24, 8);
    r.slice_id = get_bits64(word, 32, 16);
    return r;
}

// Contract stall_rule: valid/payload stable while not ready at the pin boundary.
struct HoldState {
    bool active = false;
    std::string payload;
};

class RtlIchTest {
public:
    RtlIchTest(const Stimulus& stim, const std::filesystem::path& trace_path,
               const std::filesystem::path& state_path)
        : s_(stim), oracle_(stim.config_file, env_), trace_(trace_path), state_(state_path) {
        if (!trace_ || !state_) throw std::runtime_error("cannot open RTL trace/state output");
        const int init_value = 1 << (oracle_.model().cpnt_depth[0] - 1);
        env_.configure(oracle_.line_size(),
                       oracle_.config().native_420 ? 4 : oracle_.model().num_components,
                       init_value);
        oracle_.init_ptr();
        reset_model();
    }

    void run() {
        size_t cmd_idx = 0, commit_idx = 0, line_idx = 0, hreset_idx = 0, barrier_idx = 0;
        int cycle = 1;
        for (; cycle <= s_.max_cycles; ++cycle) {
            if (hreset_idx < s_.hard_resets.size() && s_.hard_resets[hreset_idx].cycle == cycle) {
                const auto& h = s_.hard_resets[hreset_idx++];
                if (cycle > 1) apply_lines_until(line_idx, cycle - 1, false);
                while (cmd_idx < s_.cmds.size() &&
                       s_.cmds[cmd_idx].offer_cycle < cycle + h.cycles)
                    ++cmd_idx;
                while (commit_idx < s_.commits.size() &&
                       s_.commits[commit_idx].offer_cycle < cycle + h.cycles)
                    ++commit_idx;
                while (line_idx < s_.lines.size() &&
                       s_.lines[line_idx].cycle < cycle + h.cycles)
                    ++line_idx;
                top_.rst_n = 0;
                top_.cmd_vld = 0;
                top_.commit_vld = 0;
                top_.line_resp_vld = 0;
                top_.orig_resp_vld = 0;
                for (int i = 0; i < h.cycles; ++i) {
                    low();
                    state_ << format_state(CanonicalState{}, cycle + i) << '\n';
                    top_.clk = 1;
                    top_.eval();
                    top_.clk = 0;
                    top_.eval();
                }
                top_.rst_n = 1;
                env_.reset();
                oracle_.reset();
                expected_resps_.clear();
                line_responses_.clear();
                orig_responses_.clear();
                commit_waiting_ = cmd_waiting_ = false;
                pending_cmds_ = 0;
                resp_hold_ = HoldState{};
                ++oracle_.mutable_coverage().hard_resets;
                ++hard_resets_;
                cycle += h.cycles - 1;
                low();
                continue;
            }

            bool barrier_hold = false;
            if (barrier_idx < s_.barriers.size() && s_.barriers[barrier_idx] <= cycle) {
                const int bat = s_.barriers[barrier_idx];
                const bool prior_inputs_done =
                    (cmd_idx >= s_.cmds.size() || s_.cmds[cmd_idx].offer_cycle > bat) &&
                    (commit_idx >= s_.commits.size() ||
                     s_.commits[commit_idx].offer_cycle > bat);
                if (!prior_inputs_done || cmd_waiting_ || commit_waiting_ || pending_cmds_ != 0 ||
                    !expected_resps_.empty() || top_.dbg_state != 0 ||
                    top_.dbg_resp_pending)
                    barrier_hold = true;
                else
                    ++barrier_idx;
            }

            // Line-memory schedule for this cycle, applied before the DUT can
            // sample a word. A change inside an active burst would make the
            // oracle and the DUT disagree about which words were read.
            while (line_idx < s_.lines.size() && s_.lines[line_idx].cycle <= cycle) {
                const auto& ev = s_.lines[line_idx++];
                if (top_.dbg_state != 0) {
                    add_mismatch(cycle, "line_env",
                                 "LINE record applied during an active read burst");
                }
                env_.set(ev.kind, ev.component, ev.address, ev.value);
            }

            // Producer side of the channels in front of the DUT.
            top_.commit_vld = 0;
            if (commit_idx < s_.commits.size()) {
                const auto& ev = s_.commits[commit_idx];
                if (commit_waiting_ || (!barrier_hold && ev.offer_cycle <= cycle)) {
                    pack_commit(top_.commit_data, ev.commit);
                    top_.commit_vld = 1;
                    commit_waiting_ = true;
                }
            }
            top_.cmd_vld = 0;
            if (cmd_idx < s_.cmds.size()) {
                const CmdEvent& ev = s_.cmds[cmd_idx];
                const bool prior_resps_done = pending_cmds_ == 0 && expected_resps_.empty() &&
                                              top_.dbg_state == 0 && !top_.dbg_resp_pending;
                if (cmd_waiting_ || (!barrier_hold && ev.offer_cycle <= cycle &&
                                     (ev.wait_resp != 0 || prior_resps_done))) {
                    pack_cmd(top_.cmd_data, ev.cmd);
                    top_.cmd_vld = 1;
                    cmd_waiting_ = true;
                }
            }
            top_.line_resp_vld = 0;
            if (!line_responses_.empty()) {
                pack_line_resp(top_.line_resp_data, line_responses_.front());
                top_.line_resp_vld = 1;
            }
            top_.orig_resp_vld = 0;
            if (!orig_responses_.empty()) {
                pack_line_resp(top_.orig_resp_data, orig_responses_.front());
                top_.orig_resp_vld = 1;
            }
            top_.line_req_rdy = ready_at(s_, "line_req", cycle, 1);
            top_.orig_req_rdy = ready_at(s_, "orig_req", cycle, 2);
            top_.resp_rdy = ready_at(s_, "resp", cycle, 3);
            low();

            // DUT pin handshakes (channel side), sampled before the rising edge.
            const bool commit_fire = top_.pin_commit_vld && top_.pin_commit_rdy;
            const bool cmd_fire = top_.pin_cmd_vld && top_.pin_cmd_rdy;
            const bool line_resp_fire = top_.pin_line_resp_vld && top_.pin_line_resp_rdy;
            const bool orig_resp_fire = top_.pin_orig_resp_vld && top_.pin_orig_resp_rdy;
            const bool line_req_fire = top_.pin_line_req_vld && top_.pin_line_req_rdy;
            const bool orig_req_fire = top_.pin_orig_req_vld && top_.pin_orig_req_rdy;
            const bool resp_fire = top_.pin_resp_vld && top_.pin_resp_rdy;
            // Producer-side (channel input) and consumer-side handshakes.
            const bool commit_push = top_.commit_vld && top_.commit_rdy;
            const bool cmd_push = top_.cmd_vld && top_.cmd_rdy;
            const bool line_resp_push = top_.line_resp_vld && top_.line_resp_rdy;
            const bool orig_resp_push = top_.orig_resp_vld && top_.orig_resp_rdy;
            const bool line_req_pop = top_.line_req_vld && top_.line_req_rdy;
            const bool orig_req_pop = top_.orig_req_vld && top_.orig_req_rdy;
            const bool input_pin_vld = top_.pin_commit_vld || top_.pin_cmd_vld ||
                                       top_.pin_line_resp_vld || top_.pin_orig_resp_vld;

            const ModuleCommand cmd_now = unpack_cmd(top_.pin_cmd_data);
            const ModeCommit commit_now = unpack_commit(top_.pin_commit_data);
            const LineReadResp line_resp_now = unpack_line_resp(top_.pin_line_resp_data);
            const LineReadResp orig_resp_now = unpack_line_resp(top_.pin_orig_resp_data);
            // DUT pin data (for the pin-cycle XFER) and channel output data
            // (for the environment response, which is popped one cycle later).
            const LineReadReq line_req_now = unpack_req(top_.pin_line_req_data);
            const LineReadReq orig_req_now = unpack_req(top_.pin_orig_req_data);
            const LineReadReq line_req_out = unpack_req(top_.line_req_data);
            const LineReadReq orig_req_out = unpack_req(top_.orig_req_data);
            const ModuleResponse resp_now = unpack_resp(top_.pin_resp_data);

            state_ << format_state(canonical_state(), cycle) << '\n';
            check_hold(cycle, "resp", top_.pin_resp_vld, top_.pin_resp_rdy,
                       format_resp(resp_now), resp_hold_);
            if (top_.pin_resp_vld && !top_.pin_resp_rdy) ++resp_stall_cycles_;
            if (top_.pin_line_req_vld && !top_.pin_line_req_rdy) ++line_req_stall_cycles_;
            if (top_.pin_orig_req_vld && !top_.pin_orig_req_rdy) ++orig_req_stall_cycles_;
            // Consumer-side stalls: the frozen elastic channel holds a request
            // or response while the TB rdy is low. The ICH has at most one
            // outstanding read, so this is where external backpressure shows.
            if (top_.line_req_vld && !top_.line_req_rdy) ++line_req_consumer_stall_cycles_;
            if (top_.orig_req_vld && !top_.orig_req_rdy) ++orig_req_consumer_stall_cycles_;
            if (top_.resp_vld && !top_.resp_rdy) ++resp_consumer_stall_cycles_;

            // Command acceptance is observed before the edge so a same-cycle
            // opcode 1/4 response can be checked in this cycle.
            if (commit_fire) {
                trace_ << "XFER commit " << cycle << ' ' << format_commit(commit_now) << '\n';
                ++commits_;
            }
            if (cmd_fire) {
                trace_ << "XFER cmd " << cycle << ' ' << format_cmd(cmd_now) << '\n';
                if (pending_cmds_ > 0) --pending_cmds_;
                if (auto immediate = oracle_.on_command(cmd_now)) expected_resps_.push_back(*immediate);
                ++cmd_accepts_;
            }
            if (line_resp_fire) {
                trace_ << "XFER line_resp " << cycle << ' '
                       << static_cast<unsigned>(line_resp_now.tag) << ' '
                       << line_resp_now.sample << '\n';
                oracle_.on_read_response(false);
                ++line_resp_transfers_;
            }
            if (orig_resp_fire) {
                trace_ << "XFER orig_resp " << cycle << ' '
                       << static_cast<unsigned>(orig_resp_now.tag) << ' '
                       << orig_resp_now.sample << '\n';
                oracle_.on_read_response(true);
                ++orig_resp_transfers_;
            }
            if (oracle_.has_expected()) expected_resps_.push_back(oracle_.take_expected());
            if (resp_fire) {
                trace_ << "XFER resp " << cycle << ' ' << format_resp(resp_now) << '\n';
                if (expected_resps_.empty()) {
                    add_mismatch(cycle, "resp", "unexpected response: " + format_resp(resp_now));
                } else {
                    const ModuleResponse expected = expected_resps_.front();
                    expected_resps_.pop_front();
                    if (!same_resp(resp_now, expected))
                        add_mismatch(cycle, "resp", "got " + format_resp(resp_now) +
                                     " expected " + format_resp(expected));
                }
                ++resp_transfers_;
            }
            if (line_req_fire) {
                trace_ << "XFER line_req " << cycle << ' ' << format_req(line_req_now) << '\n';
                ++line_req_transfers_;
            }
            if (orig_req_fire) {
                trace_ << "XFER orig_req " << cycle << ' ' << format_req(orig_req_now) << '\n';
                ++orig_req_transfers_;
            }

            // Rising edge.
            top_.clk = 1;
            top_.eval();

            if (commit_push) {
                ++commit_idx;
                commit_waiting_ = false;
            }
            if (cmd_push) {
                ++cmd_idx;
                cmd_waiting_ = false;
                ++pending_cmds_;
            }
            if (line_resp_push) line_responses_.pop_front();
            if (orig_resp_push) orig_responses_.pop_front();
            // The read request is popped from the channel here; its response is
            // offered from the next cycle, the same one-cycle environment
            // latency the Chronon driver applies.
            if (line_req_pop) queue_line_response(line_req_out, false, cycle);
            if (orig_req_pop) queue_line_response(orig_req_out, true, cycle);

            top_.clk = 0;
            top_.eval();
            const bool any_push = cmd_push || commit_push || line_resp_push || orig_resp_push;
            if (cmd_idx == s_.cmds.size() && commit_idx == s_.commits.size() &&
                expected_resps_.empty() && !oracle_.burst_active() &&
                top_.dbg_state == 0 && !top_.dbg_resp_pending && line_responses_.empty() &&
                orig_responses_.empty() && !any_push && !input_pin_vld &&
                !top_.line_req_vld && !top_.orig_req_vld && !top_.resp_vld) {
                finished_ = true;
                break;
            }
        }
        if (cycle > s_.max_cycles)
            add_mismatch(cycle - 1, "timeout", "scenario did not drain within max_cycles");
        if (cmd_idx != s_.cmds.size() || commit_idx != s_.commits.size())
            add_mismatch(cycle, "stimulus", "unconsumed commands or commits");
        cycles_ = cycle;
    }

    void finish() {
        low();
        top_.final();
        trace_.close();
        state_.close();
    }

    int mismatches() const { return static_cast<int>(mismatches_.size()); }
    const std::vector<Mismatch>& mismatch_list() const { return mismatches_; }
    const IchCoverage& coverage() const { return oracle_.coverage_counters(); }
    int cmd_accepts() const { return cmd_accepts_; }
    int commits() const { return commits_; }
    int line_req_transfers() const { return line_req_transfers_; }
    int orig_req_transfers() const { return orig_req_transfers_; }
    int line_resp_transfers() const { return line_resp_transfers_; }
    int orig_resp_transfers() const { return orig_resp_transfers_; }
    int resp_transfers() const { return resp_transfers_; }
    int resp_stall_cycles() const { return resp_stall_cycles_; }
    int line_req_stall_cycles() const { return line_req_stall_cycles_; }
    int orig_req_stall_cycles() const { return orig_req_stall_cycles_; }
    int line_req_consumer_stall_cycles() const { return line_req_consumer_stall_cycles_; }
    int orig_req_consumer_stall_cycles() const { return orig_req_consumer_stall_cycles_; }
    int resp_consumer_stall_cycles() const { return resp_consumer_stall_cycles_; }
    int hard_resets() const { return hard_resets_; }
    int cycles() const { return cycles_; }
    bool done() const { return finished_; }

private:
    void reset_model() {
        top_.clk = 0;
        top_.rst_n = 0;
        top_.commit_vld = 0;
        top_.line_resp_vld = 0;
        top_.orig_resp_vld = 0;
        top_.cmd_vld = 0;
        top_.line_req_rdy = 1;
        top_.orig_req_rdy = 1;
        top_.resp_rdy = 1;
        clear_words(top_.commit_data);
        top_.line_resp_data = 0;
        top_.orig_resp_data = 0;
        clear_words(top_.cmd_data);
        for (int i = 0; i < 2; ++i) {
            top_.clk = 0;
            top_.eval();
            top_.clk = 1;
            top_.eval();
        }
        top_.rst_n = 1;
        low();
    }

    void apply_lines_until(size_t& line_idx, int cycle, bool apply) {
        while (line_idx < s_.lines.size() && s_.lines[line_idx].cycle <= cycle) {
            const auto& ev = s_.lines[line_idx++];
            if (apply) env_.set(ev.kind, ev.component, ev.address, ev.value);
        }
    }

    // Canonical state: the RTL merges ADVANCE/ADVANCE_PHASE into one bucket and
    // masks component/read_index there, because the Chronon unit performs the
    // same two ticks with different register contents.
    CanonicalState canonical_state() const {
        CanonicalState out;
        const int raw = static_cast<int>(top_.dbg_state);
        out.pending = top_.dbg_resp_pending ? 1 : 0;
        out.awaiting = top_.dbg_awaiting ? 1 : 0;
        if (raw >= 1 && raw <= 3) {
            out.phase = raw;
            out.component = static_cast<int>(top_.dbg_component);
            out.read_index = static_cast<int>(top_.dbg_read_index);
        } else if (raw == 0) {
            out.phase = 0;
            out.component = static_cast<int>(top_.dbg_component);
            out.read_index = static_cast<int>(top_.dbg_read_index);
        } else {
            out.phase = 4;
            out.component = 0;
            out.read_index = 0;
            out.awaiting = 0;
        }
        return out;
    }

    void queue_line_response(const LineReadReq& req, bool orig_kind, int cycle) {
        if (orig_kind) {
            if (req.tag != 0) add_mismatch(cycle, "orig_req", "orig_req with tag!=0");
            if (!env_.in_range(2, req.component, req.address))
                add_mismatch(cycle, "orig_req", "orig_req outside the frozen line");
            LineReadResp resp{};
            resp.slice_id = req.slice_id;
            resp.sample = static_cast<uint32_t>(env_.get(2, req.component, req.address));
            resp.tag = req.tag;
            orig_responses_.push_back(resp);
        } else {
            const int kind = req.tag ? 0 : 1;
            if (req.tag > 1) add_mismatch(cycle, "line_req", "line_req with tag>1");
            if (!env_.in_range(kind, req.component, req.address))
                add_mismatch(cycle, "line_req", "line_req outside the frozen line");
            LineReadResp resp{};
            resp.slice_id = req.slice_id;
            resp.sample = static_cast<uint32_t>(env_.get(kind, req.component, req.address));
            resp.tag = req.tag;
            line_responses_.push_back(resp);
        }
    }

    void check_hold(int cycle, const std::string& channel, bool vld, bool rdy,
                    const std::string& payload, HoldState& hold) {
        if (vld && !rdy) {
            if (!hold.active) {
                hold.active = true;
                hold.payload = payload;
            } else if (hold.payload != payload) {
                add_mismatch(cycle, channel, "payload changed while stalled: " + payload +
                             " != " + hold.payload);
            }
        } else {
            hold.active = false;
        }
    }

    void low() {
        top_.clk = 0;
        top_.eval();
    }

    void add_mismatch(int cycle, const std::string& channel, const std::string& detail) {
        if (mismatches_.size() < 100) mismatches_.push_back({cycle, channel, detail});
        if (mismatches_.size() <= 10)
            std::cerr << "RTL mismatch cycle=" << cycle << " channel=" << channel << " " << detail
                      << "\n";
    }

    Stimulus s_;
    LineEnv env_;
    SubcIchOracle oracle_;
    std::ofstream trace_, state_;
    Vich_tb_wrapper top_;
    std::deque<LineReadResp> line_responses_;
    std::deque<LineReadResp> orig_responses_;
    std::deque<ModuleResponse> expected_resps_;
    bool commit_waiting_ = false;
    bool cmd_waiting_ = false;
    int pending_cmds_ = 0;
    HoldState resp_hold_{};
    bool finished_ = false;
    std::vector<Mismatch> mismatches_;
    int cmd_accepts_ = 0, commits_ = 0;
    int line_req_transfers_ = 0, orig_req_transfers_ = 0;
    int line_resp_transfers_ = 0, orig_resp_transfers_ = 0, resp_transfers_ = 0;
    int resp_stall_cycles_ = 0, line_req_stall_cycles_ = 0, orig_req_stall_cycles_ = 0;
    int line_req_consumer_stall_cycles_ = 0, orig_req_consumer_stall_cycles_ = 0;
    int resp_consumer_stall_cycles_ = 0;
    int hard_resets_ = 0, cycles_ = 0;
};

const char* coverage_json(const IchCoverage& c) {
    static std::string text;
    std::ostringstream os;
    os << "{\"opcode1\":" << c.opcode1 << ",\"opcode2\":" << c.opcode2
       << ",\"opcode3\":" << c.opcode3 << ",\"opcode4\":" << c.opcode4
       << ",\"opcode_invalid\":" << c.opcode_invalid << ",\"hit\":" << c.hit
       << ",\"miss\":" << c.miss << ",\"all_miss_pick\":" << c.all_miss_pick
       << ",\"tie_pick\":" << c.tie_pick << ",\"reserved_best\":" << c.reserved_best
       << ",\"qerr_boundary\":" << c.qerr_boundary
       << ",\"pick_without_hit\":" << c.pick_without_hit
       << ",\"clear_events\":" << c.clear_events
       << ",\"updated_samples\":" << c.updated_samples
       << ",\"first_line_query\":" << c.first_line_query
       << ",\"second_line_query\":" << c.second_line_query
       << ",\"reserved_valid_after_query\":" << c.reserved_valid_after_query
       << ",\"soft_resets\":" << c.soft_resets << ",\"hard_resets\":" << c.hard_resets
       << "}";
    text = os.str();
    return text.c_str();
}

}  // namespace

int main(int argc, char** argv) {
    if (argc != 4) {
        std::cerr << "usage: ich_tb STIMULUS TRACE STATE\n";
        return 2;
    }
    Verilated::commandArgs(argc, argv);
    try {
        const Stimulus stim = load_stimulus(argv[1]);
        RtlIchTest test(stim, argv[2], argv[3]);
        test.run();
        test.finish();
        const bool passed = test.done() && test.mismatches() == 0 && test.cmd_accepts() > 0;
        std::ostringstream m;
        m << "{\"status\":\"" << (passed ? "PASS" : "FAIL") << "\",\"scope\":\"MODULE_LEVEL\""
          << ",\"scenario\":\"" << json_escape(stim.name) << "\""
          << ",\"cycles\":" << test.cycles()
          << ",\"cmd_accepts\":" << test.cmd_accepts()
          << ",\"commits\":" << test.commits()
          << ",\"line_req_transfers\":" << test.line_req_transfers()
          << ",\"orig_req_transfers\":" << test.orig_req_transfers()
          << ",\"line_resp_transfers\":" << test.line_resp_transfers()
          << ",\"orig_resp_transfers\":" << test.orig_resp_transfers()
          << ",\"resp_transfers\":" << test.resp_transfers()
          << ",\"resp_stall_cycles\":" << test.resp_stall_cycles()
          << ",\"line_req_stall_cycles\":" << test.line_req_stall_cycles()
          << ",\"orig_req_stall_cycles\":" << test.orig_req_stall_cycles()
          << ",\"line_req_consumer_stall_cycles\":" << test.line_req_consumer_stall_cycles()
          << ",\"orig_req_consumer_stall_cycles\":" << test.orig_req_consumer_stall_cycles()
          << ",\"resp_consumer_stall_cycles\":" << test.resp_consumer_stall_cycles()
          << ",\"hard_resets\":" << test.hard_resets()
          << ",\"coverage\":" << coverage_json(test.coverage())
          << ",\"mismatch_count\":" << test.mismatches()
          << ",\"mismatches\":[";
        for (size_t i = 0; i < test.mismatch_list().size(); ++i) {
            if (i) m << ',';
            const auto& item = test.mismatch_list()[i];
            m << "{\"cycle\":" << item.cycle << ",\"channel\":\"" << json_escape(item.channel)
              << "\",\"detail\":\"" << json_escape(item.detail) << "\"}";
        }
        m << "]}";
        std::cout << m.str() << "\n";
        return passed ? 0 : 1;
    } catch (const std::exception& error) {
        std::cerr << "ich_tb error: " << error.what() << "\n";
        return 2;
    }
}
