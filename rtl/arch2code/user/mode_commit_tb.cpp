// MODULE_LEVEL Verilator driver for the unmodified dsce_mode_commit RTL.
// Checks every accepted command/response and every drained output against the
// independent frozen sub-C oracle (subc/mode_commit.c) and records a complete
// cycle/event trace for differential comparison with Chronon ModeCommitUnit.
#include "Vmode_commit_tb_wrapper.h"
#include "verilated.h"

#include <algorithm>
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

#include "mode_commit_tb_common.hpp"

namespace {

using namespace dsce_v2_mode_commit_tb;

// SystemVerilog packed structs place the first declared member at the MSB.
// These helpers write/read fields from the LSB upward so arbitrary 32-bit
// fields crossing 32-bit Verilator VlWide word boundaries are exact.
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

void pack_pqr(VlWide<8>& words, const PqrResult& p) {
    clear_words(words);
    put_bits(words, 0, 32, p.original);
    put_bits(words, 32, 32, p.midpoint_recon);
    put_bits(words, 64, 32, p.normal_recon);
    put_bits(words, 96, 32, static_cast<uint32_t>(p.midpoint_residual));
    put_bits(words, 128, 32, static_cast<uint32_t>(p.normal_residual));
    put_bits(words, 160, 8, p.qp);
    put_bits(words, 168, 8, p.unit);
    put_bits(words, 176, 8, p.sample);
    put_bits(words, 184, 16, p.vpos);
    put_bits(words, 200, 16, p.hpos);
    put_bits(words, 216, 16, p.slice);
}

PqrResult unpack_pqr(const VlWide<8>& words) {
    PqrResult p{};
    p.original = get_bits(words, 0, 32);
    p.midpoint_recon = get_bits(words, 32, 32);
    p.normal_recon = get_bits(words, 64, 32);
    p.midpoint_residual = static_cast<int32_t>(get_bits(words, 96, 32));
    p.normal_residual = static_cast<int32_t>(get_bits(words, 128, 32));
    p.qp = get_bits(words, 160, 8);
    p.unit = get_bits(words, 168, 8);
    p.sample = get_bits(words, 176, 8);
    p.vpos = get_bits(words, 184, 16);
    p.hpos = get_bits(words, 200, 16);
    p.slice = get_bits(words, 216, 16);
    return p;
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

LineWrite unpack_line_write(const VlWide<3>& words) {
    LineWrite w{};
    w.last = get_bits(words, 0, 8);
    w.sample = get_bits(words, 8, 32);
    w.address = get_bits(words, 40, 16);
    w.component = get_bits(words, 56, 8);
    w.slice_id = get_bits(words, 64, 16);
    return w;
}

LeftRecon unpack_left_recon(const VlWide<3>& words) {
    LeftRecon l{};
    l.sample = get_bits(words, 0, 32);
    l.component = get_bits(words, 32, 8);
    l.group_id = get_bits(words, 40, 16);
    l.slice_id = get_bits(words, 56, 16);
    return l;
}

ReconSample unpack_recon(const VlWide<3>& words) {
    ReconSample r{};
    r.sample = get_bits(words, 0, 32);
    r.component = get_bits(words, 32, 8);
    r.y = get_bits(words, 40, 16);
    r.x = get_bits(words, 56, 16);
    r.slice_id = get_bits(words, 72, 16);
    return r;
}

ModeCommit unpack_commit(const VlWide<3>& words) {
    ModeCommit m{};
    m.last = get_bits(words, 0, 8);
    m.recon = get_bits(words, 8, 32);
    m.mode = get_bits(words, 40, 8);
    m.component = get_bits(words, 48, 8);
    m.sample = get_bits(words, 56, 8);
    m.group_id = get_bits(words, 64, 16);
    m.slice_id = get_bits(words, 80, 16);
    return m;
}

std::string format_write(const LineWrite& w) {
    std::ostringstream os;
    os << w.slice_id << ' ' << static_cast<unsigned>(w.component) << ' ' << w.address << ' ' << w.sample;
    return os.str();
}

std::string format_left(const LeftRecon& l) {
    std::ostringstream os;
    os << l.slice_id << ' ' << l.group_id << ' ' << static_cast<unsigned>(l.component) << ' ' << l.sample;
    return os.str();
}

std::string format_recon(const ReconSample& r) {
    std::ostringstream os;
    os << r.slice_id << ' ' << r.x << ' ' << r.y << ' ' << static_cast<unsigned>(r.component) << ' ' << r.sample;
    return os.str();
}

std::string format_commit(const ModeCommit& c) {
    std::ostringstream os;
    os << c.slice_id << ' ' << c.group_id << ' ' << static_cast<unsigned>(c.last);
    return os.str();
}

// Tracks one output's most recent stalled payload so the contract stall_rule
// (valid/payload stable while not ready) can be checked at the pin boundary.
struct HoldState {
    bool active = false;
    std::string payload;
};

class RtlModeCommitTest {
public:
    RtlModeCommitTest(const Stimulus& stim, const std::filesystem::path& trace_path,
                      const std::filesystem::path& state_path)
        : s_(stim), oracle_(stim.config_file), trace_(trace_path), state_(state_path) {
        if (!trace_ || !state_) throw std::runtime_error("cannot open RTL trace/state output");
        top_.clk = 0;
        top_.rst_n = 0;
        top_.cmd_vld = 0;
        top_.pqr_vld = 0;
        top_.resp_rdy = 1;
        top_.line_write_rdy = 1;
        top_.left_recon_rdy = 1;
        top_.recon_rdy = 1;
        top_.commit_rdy = 1;
        pack_cmd(top_.cmd_data, ModuleCommand{});
        pack_pqr(top_.pqr_data, PqrResult{});
        for (int i = 0; i < 2; ++i) raw_edge();
        top_.rst_n = 1;
        low();
    }

    void run() {
        size_t cmd_idx = 0, pqr_idx = 0, hreset_idx = 0, barrier_idx = 0;
        int cycle = 1;
        for (; cycle <= s_.max_cycles; ++cycle) {
            if (hreset_idx < s_.hard_resets.size() && s_.hard_resets[hreset_idx].cycle == cycle) {
                const auto& h = s_.hard_resets[hreset_idx++];
                // Abort inputs scheduled during the reset edges; keep future inputs.
                while (cmd_idx < s_.cmds.size() && s_.cmds[cmd_idx].offer_cycle < cycle + h.cycles)
                    ++cmd_idx;
                while (pqr_idx < s_.pqrs.size() && s_.pqrs[pqr_idx].offer_cycle < cycle + h.cycles)
                    ++pqr_idx;
                top_.rst_n = 0;
                top_.cmd_vld = 0;
                top_.pqr_vld = 0;
                for (int i = 0; i < h.cycles; ++i) {
                    state_ << "STATE " << (cycle + i) << " 0 0 0 0 0 0 0 0 0\n";
                    raw_edge();
                }
                top_.rst_n = 1;
                oracle_.reset();
                expected_resps_.clear();
                consumer_pending_ = 0;
                cmd_waiting_ = pqr_waiting_ = false;
                resp_hold_ = write_hold_ = left_hold_ = recon_hold_ = commit_hold_ = HoldState{};
                write_idx_ = left_idx_ = recon_idx_ = 0;
                ++hard_resets_;
                cycle += h.cycles - 1;
                low();
                continue;
            }

            // Group barrier: hold new inputs until all prior responses and
            // commit outputs have fully drained.  "Received" means the consumer
            // side of the elastic channel, which is where slice_ctrl observes a
            // response; a response already inside a channel still drains.
            bool barrier_hold = false;
            if (barrier_idx < s_.barriers.size() && s_.barriers[barrier_idx] <= cycle) {
                const int bat = s_.barriers[barrier_idx];
                const bool prior_inputs_done =
                    (cmd_idx >= s_.cmds.size() || s_.cmds[cmd_idx].offer_cycle > bat) &&
                    (pqr_idx >= s_.pqrs.size() || s_.pqrs[pqr_idx].offer_cycle > bat);
                if (!prior_inputs_done || cmd_waiting_ || pqr_waiting_ || consumer_pending_ != 0 ||
                    top_.dbg_state != 0 || top_.dbg_resp_pending)
                    barrier_hold = true;
                else
                    ++barrier_idx;
            }

            // Combinational settle before rising edge `cycle`.  A transfer that
            // is already offered and not yet accepted stays offered (the RTL
            // upstream holds valid/payload); only new offers obey the barrier
            // and the wait_resp discipline.
            top_.cmd_vld = 0;
            if (cmd_idx < s_.cmds.size()) {
                const CmdEvent& ev = s_.cmds[cmd_idx];
                const bool prior_resps_done =
                    consumer_pending_ == 0 && !top_.dbg_resp_pending;
                if (cmd_waiting_ || (!barrier_hold && ev.offer_cycle <= cycle &&
                                     (ev.wait_resp != 0 || prior_resps_done))) {
                    pack_cmd(top_.cmd_data, ev.cmd);
                    top_.cmd_vld = 1;
                    cmd_waiting_ = true;
                }
            }
            top_.pqr_vld = 0;
            if (pqr_idx < s_.pqrs.size() &&
                (pqr_waiting_ || (!barrier_hold && s_.pqrs[pqr_idx].offer_cycle <= cycle))) {
                pack_pqr(top_.pqr_data, s_.pqrs[pqr_idx].pqr);
                top_.pqr_vld = 1;
                pqr_waiting_ = true;
            }
            top_.resp_rdy = ready_at(s_, "resp", cycle, 1);
            top_.line_write_rdy = ready_at(s_, "line_write", cycle, 2);
            top_.left_recon_rdy = ready_at(s_, "left_recon", cycle, 3);
            top_.recon_rdy = ready_at(s_, "recon", cycle, 4);
            top_.commit_rdy = ready_at(s_, "commit", cycle, 5);
            low();

            const bool cmd_fire = top_.cmd_vld && top_.cmd_rdy;
            const bool pqr_fire = top_.pqr_vld && top_.pqr_rdy;
            // Output transfers are observed at the mode_commit pin boundary, i.e.
            // the input side of the frozen elastic channels, exactly where the
            // Chronon reference records its sent cycle.
            const bool resp_fire = top_.pin_resp_vld && top_.pin_resp_rdy;
            const bool write_fire = top_.pin_line_write_vld && top_.pin_line_write_rdy;
            const bool left_fire = top_.pin_left_recon_vld && top_.pin_left_recon_rdy;
            const bool recon_fire = top_.pin_recon_vld && top_.pin_recon_rdy;
            const bool commit_fire = top_.pin_commit_vld && top_.pin_commit_rdy;
            // Consumer side of the resp channel: this is where slice_ctrl sees
            // the response, so it is what the wait_resp=0 discipline waits for.
            const bool resp_consume = top_.resp_vld && top_.resp_rdy;
            const ModuleCommand cmd_now = unpack_cmd(top_.cmd_data);
            const PqrResult pqr_now = unpack_pqr(top_.pqr_data);
            const ModuleResponse resp_now = unpack_resp(top_.pin_resp_data);
            // Snapshot output payloads BEFORE the rising edge updates FSM indices.
            const LineWrite write_now = unpack_line_write(top_.pin_line_write_data);
            const LeftRecon left_now = unpack_left_recon(top_.pin_left_recon_data);
            const ReconSample recon_now = unpack_recon(top_.pin_recon_data);
            const ModeCommit commit_now = unpack_commit(top_.pin_commit_data);

            state_ << "STATE " << cycle << ' ' << static_cast<unsigned>(top_.dbg_state)
                   << ' ' << static_cast<unsigned>(top_.dbg_resp_pending)
                   << ' ' << static_cast<unsigned>(top_.cmd_rdy)
                   << ' ' << static_cast<unsigned>(top_.pqr_rdy)
                   << ' ' << static_cast<unsigned>(top_.pin_resp_vld)
                   << ' ' << static_cast<unsigned>(top_.pin_line_write_vld)
                   << ' ' << static_cast<unsigned>(top_.pin_left_recon_vld)
                   << ' ' << static_cast<unsigned>(top_.pin_recon_vld)
                   << ' ' << static_cast<unsigned>(top_.pin_commit_vld) << '\n';

            // Contract stall_rule: valid/payload stable while not ready, checked
            // on every output at the pin boundary.
            check_hold(cycle, "resp", top_.pin_resp_vld, top_.pin_resp_rdy,
                       format_resp(resp_now), resp_hold_);
            check_hold(cycle, "line_write", top_.pin_line_write_vld, top_.pin_line_write_rdy,
                       format_write(write_now), write_hold_);
            check_hold(cycle, "left_recon", top_.pin_left_recon_vld, top_.pin_left_recon_rdy,
                       format_left(left_now), left_hold_);
            check_hold(cycle, "recon", top_.pin_recon_vld, top_.pin_recon_rdy,
                       format_recon(recon_now), recon_hold_);
            check_hold(cycle, "commit", top_.pin_commit_vld, top_.pin_commit_rdy,
                       format_commit(commit_now), commit_hold_);
            if (top_.pin_resp_vld && !top_.pin_resp_rdy) ++resp_stall_cycles_;
            if (top_.pqr_vld && !top_.pqr_rdy) ++pqr_stall_cycles_;
            if (top_.pin_line_write_vld && !top_.pin_line_write_rdy) ++output_stall_cycles_;
            if (top_.pin_left_recon_vld && !top_.pin_left_recon_rdy) ++output_stall_cycles_;
            if (top_.pin_recon_vld && !top_.pin_recon_rdy) ++output_stall_cycles_;
            if (top_.pin_commit_vld && !top_.pin_commit_rdy) ++output_stall_cycles_;

            // Rising edge: commit handshakes in DUT order (PQR then CMD then RESP).
            top_.clk = 1;
            top_.eval();

            if (pqr_fire) {
                trace_ << "XFER pqr " << cycle << ' ' << format_pqr(pqr_now) << '\n';
                oracle_.on_pqr(pqr_now);
                ++pqr_accepts_;
                ++pqr_idx;
                pqr_waiting_ = false;
            }
            if (cmd_fire) {
                trace_ << "XFER cmd " << cycle << ' ' << format_cmd(cmd_now) << '\n';
                cmd_waiting_ = false;
                if (cmd_now.opcode == 2) {
                    const int smc = static_cast<int>(cmd_now.arg3);
                    if (pqr_fire) ++same_cycle_pqr_opcode2_;
                    if (smc < 3) ++partial_groups_;
                    if (static_cast<int>(cmd_now.arg0) >= oracle_.slice_width()) ++tail_groups_;
                }
                if (cmd_now.opcode == 1) ++soft_resets_;
                const ModuleResponse expected = oracle_.on_command(cmd_now);
                if (cmd_now.opcode == 2 && expected.status == 0) {
                    if (expected.value0) ++mpp_groups_;
                    if (expected.value1) ++ich_groups_;
                }
                if (cmd_now.opcode == 3) {
                    write_idx_ = left_idx_ = recon_idx_ = 0;
                }
                expected_resps_.push_back(expected);
                ++cmd_accepts_;
                ++cmd_idx;
            }
            if (resp_fire) {
                trace_ << "XFER resp " << cycle << ' ' << format_resp(resp_now) << '\n';
                if (expected_resps_.empty()) {
                    add_mismatch(cycle, "resp", "unexpected response: " + format_resp(resp_now));
                } else {
                    const auto expected = expected_resps_.front();
                    expected_resps_.pop_front();
                    if (!same_resp(resp_now, expected)) {
                        add_mismatch(cycle, "resp", "got " + format_resp(resp_now) +
                                     " expected " + format_resp(expected));
                    }
                    if (expected.opcode == 2 && expected.status == 1) ++opcode2_retries_;
                    if (cmd_fire && cmd_now.opcode == 2 && expected.opcode == 2 && expected.status == 0)
                        ++same_cycle_resp_opcode2_;
                    if (expected.opcode == 3 && expected.status == 1) ++opcode3_queued_;
                    if (expected.opcode == 3 && expected.status == 0) ++opcode3_completed_;
                }
                ++resp_transfers_;
                ++consumer_pending_;
            }
            if (resp_consume) --consumer_pending_;
            if (write_fire) {
                const LineWrite w = write_now;
                trace_ << "XFER line_write " << cycle << ' ' << format_write(w) << '\n';
                const auto& exp = oracle_.expected_writes();
                if (write_idx_ >= exp.size()) {
                    add_mismatch(cycle, "line_write", "extra write beyond sub-C write_count: " + format_write(w));
                } else {
                    const auto& e = exp[write_idx_];
                    if (w.slice_id != e.slice_id || w.component != e.component ||
                        w.address != e.address || w.sample != e.sample) {
                        add_mismatch(cycle, "line_write", "index " + std::to_string(write_idx_) +
                                     " got " + format_write(w) + " expected " + format_write(e));
                    }
                }
                ++write_idx_;
                ++line_writes_;
            }
            if (left_fire) {
                const LeftRecon l = left_now;
                trace_ << "XFER left_recon " << cycle << ' ' << format_left(l) << '\n';
                const auto& exp = oracle_.expected_lefts();
                if (left_idx_ >= exp.size()) {
                    add_mismatch(cycle, "left_recon", "extra left_recon: " + format_left(l));
                } else {
                    const auto& e = exp[left_idx_];
                    if (l.slice_id != e.slice_id || l.group_id != e.group_id ||
                        l.component != e.component || l.sample != e.sample) {
                        add_mismatch(cycle, "left_recon", "component " + std::to_string(left_idx_) +
                                     " got " + format_left(l) + " expected " + format_left(e));
                    }
                }
                ++left_idx_;
                ++left_recons_;
            }
            if (recon_fire) {
                const ReconSample r = recon_now;
                trace_ << "XFER recon " << cycle << ' ' << format_recon(r) << '\n';
                const auto& exp = oracle_.expected_recons();
                if (recon_idx_ >= exp.size()) {
                    add_mismatch(cycle, "recon", "extra recon: " + format_recon(r));
                } else {
                    const auto& e = exp[recon_idx_];
                    if (r.slice_id != e.slice_id || r.x != e.x || r.y != e.y ||
                        r.component != e.component || r.sample != e.sample) {
                        add_mismatch(cycle, "recon", "index " + std::to_string(recon_idx_) +
                                     " got " + format_recon(r) + " expected " + format_recon(e));
                    }
                }
                ++recon_idx_;
                ++recons_;
            }
            if (commit_fire) {
                const ModeCommit c = commit_now;
                trace_ << "XFER commit " << cycle << ' ' << format_commit(c) << '\n';
                if (!oracle_.has_commit() || c.slice_id != oracle_.expected_commit().slice_id ||
                    c.group_id != oracle_.expected_commit().group_id || c.last != 1) {
                    add_mismatch(cycle, "commit", "commit mismatch: " + format_commit(c));
                }
                ++commits_;
            }

            low();
            if (cmd_idx == s_.cmds.size() && pqr_idx == s_.pqrs.size() &&
                expected_resps_.empty() && top_.dbg_state == 0 && !top_.dbg_resp_pending &&
                !top_.line_write_vld && !top_.left_recon_vld && !top_.recon_vld && !top_.commit_vld &&
                !top_.resp_vld) {
                break;
            }
        }
        if (cycle > s_.max_cycles)
            add_mismatch(cycle - 1, "timeout", "scenario did not drain within max_cycles");
        if (cmd_idx != s_.cmds.size() || pqr_idx != s_.pqrs.size())
            add_mismatch(cycle, "stimulus", "unconsumed commands or PQR results");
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
    int cmd_accepts() const { return cmd_accepts_; }
    int pqr_accepts() const { return pqr_accepts_; }
    int resp_transfers() const { return resp_transfers_; }
    int same_cycle_pqr_opcode2() const { return same_cycle_pqr_opcode2_; }
    int same_cycle_resp_opcode2() const { return same_cycle_resp_opcode2_; }
    int opcode2_retries() const { return opcode2_retries_; }
    int opcode3_queued() const { return opcode3_queued_; }
    int opcode3_completed() const { return opcode3_completed_; }
    int resp_stall_cycles() const { return resp_stall_cycles_; }
    int pqr_stall_cycles() const { return pqr_stall_cycles_; }
    int output_stall_cycles() const { return output_stall_cycles_; }
    int line_writes() const { return line_writes_; }
    int left_recons() const { return left_recons_; }
    int recons() const { return recons_; }
    int commits() const { return commits_; }
    int mpp_groups() const { return mpp_groups_; }
    int ich_groups() const { return ich_groups_; }
    int partial_groups() const { return partial_groups_; }
    int tail_groups() const { return tail_groups_; }
    int hard_resets() const { return hard_resets_; }
    int soft_resets() const { return soft_resets_; }
    int cycles() const { return cycles_; }

private:
    void low() {
        top_.clk = 0;
        top_.eval();
    }

    void raw_edge() {
        low();
        top_.clk = 1;
        top_.eval();
        low();
    }

    void add_mismatch(int cycle, const std::string& channel, const std::string& detail) {
        if (mismatches_.size() < 100) mismatches_.push_back({cycle, channel, detail});
        if (mismatches_.size() <= 10)
            std::cerr << "RTL mismatch cycle=" << cycle << " channel=" << channel << " " << detail << "\n";
    }

    void check_hold(int cycle, const char* channel, bool vld, bool rdy,
                    const std::string& payload, HoldState& hold) {
        if (vld && !rdy) {
            if (hold.active && hold.payload != payload) {
                add_mismatch(cycle, channel, "backpressure payload changed while not ready: got " +
                             payload + " held " + hold.payload);
            }
            hold.active = true;
            hold.payload = payload;
        } else {
            hold.active = false;
            hold.payload.clear();
        }
    }

    Vmode_commit_tb_wrapper top_;
    const Stimulus& s_;
    SubcOracle oracle_;
    std::ofstream trace_, state_;
    std::deque<ModuleResponse> expected_resps_;
    int consumer_pending_ = 0;
    bool cmd_waiting_ = false;
    bool pqr_waiting_ = false;
    HoldState resp_hold_, write_hold_, left_hold_, recon_hold_, commit_hold_;
    size_t write_idx_ = 0, left_idx_ = 0, recon_idx_ = 0;
    std::vector<Mismatch> mismatches_;
    int cmd_accepts_ = 0, pqr_accepts_ = 0, resp_transfers_ = 0;
    int same_cycle_pqr_opcode2_ = 0, same_cycle_resp_opcode2_ = 0;
    int opcode2_retries_ = 0, opcode3_queued_ = 0, opcode3_completed_ = 0;
    int resp_stall_cycles_ = 0, pqr_stall_cycles_ = 0, output_stall_cycles_ = 0;
    int line_writes_ = 0, left_recons_ = 0, recons_ = 0, commits_ = 0;
    int mpp_groups_ = 0, ich_groups_ = 0, partial_groups_ = 0, tail_groups_ = 0;
    int hard_resets_ = 0, soft_resets_ = 0, cycles_ = 0;
};

}  // namespace

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    if (argc != 4) {
        std::cerr << "usage: mode_commit_tb STIMULUS TRACE STATE\n";
        return 2;
    }
    try {
        const Stimulus stim = load_stimulus(argv[1]);
        RtlModeCommitTest test(stim, argv[2], argv[3]);
        test.run();
        test.finish();
        const bool passed = test.mismatches() == 0 && test.cmd_accepts() > 0;
        std::ostringstream m;
        m << "{\"status\":\"" << (passed ? "PASS" : "FAIL") << "\",\"scope\":\"MODULE_LEVEL\""
          << ",\"scenario\":\"" << json_escape(stim.name) << "\""
          << ",\"cycles\":" << test.cycles()
          << ",\"cmd_accepts\":" << test.cmd_accepts()
          << ",\"pqr_accepts\":" << test.pqr_accepts()
          << ",\"resp_transfers\":" << test.resp_transfers()
          << ",\"same_cycle_pqr_opcode2\":" << test.same_cycle_pqr_opcode2()
          << ",\"same_cycle_resp_opcode2\":" << test.same_cycle_resp_opcode2()
          << ",\"opcode2_retries\":" << test.opcode2_retries()
          << ",\"opcode3_queued\":" << test.opcode3_queued()
          << ",\"opcode3_completed\":" << test.opcode3_completed()
          << ",\"resp_stall_cycles\":" << test.resp_stall_cycles()
          << ",\"pqr_stall_cycles\":" << test.pqr_stall_cycles()
          << ",\"output_stall_cycles\":" << test.output_stall_cycles()
          << ",\"line_writes\":" << test.line_writes()
          << ",\"left_recons\":" << test.left_recons()
          << ",\"recons\":" << test.recons()
          << ",\"commits\":" << test.commits()
          << ",\"mpp_groups\":" << test.mpp_groups()
          << ",\"ich_groups\":" << test.ich_groups()
          << ",\"partial_groups\":" << test.partial_groups()
          << ",\"tail_groups\":" << test.tail_groups()
          << ",\"hard_resets\":" << test.hard_resets()
          << ",\"soft_resets\":" << test.soft_resets()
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
        std::cerr << "mode_commit_tb error: " << error.what() << "\n";
        return 2;
    }
}
