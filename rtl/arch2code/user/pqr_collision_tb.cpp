#include "Vpqr_tb_wrapper.h"
#include "verilated.h"

#include <cstdint>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <string>

struct Observation {
    int pred_type = -1;
    int line_reads = 0;
    int cycle = 0;
};

class PqrCollisionTest {
  public:
    explicit PqrCollisionTest(const std::string &event_path) : events(event_path) {
        top.clk = 0;
        top.req_vld = 0;
        top.rsp_rdy = 1;
        top.pred_vld = 0;
        top.left_vld = 0;
        top.line_resp_vld = 0;
        top.orig_resp_vld = 0;
        top.line_req_rdy = 1;
        top.orig_req_rdy = 1;
        reset();
    }

    void reset() {
        top.req_vld = 0;
        top.pred_vld = 0;
        top.line_resp_vld = 0;
        top.orig_resp_vld = 0;
        top.rst_n = 0;
        cycle();
        cycle();
        top.rst_n = 1;
        low();
        ++reset_count;
    }

    Observation request(uint16_t slice, int write_type, int expected_type) {
        Observation observation;
        top.line_resp_vld = 0;
        top.orig_resp_vld = 0;
        top.req_slice = slice;
        top.req_hpos = 0;
        top.req_vpos = 1;
        top.req_sample = 0;
        top.req_unit = 0;
        top.req_qp = 0;
        top.req_qlevel = 0;
        top.req_depth = 8;
        top.pred_block = 0;
        top.pred_type = write_type < 0 ? 0 : write_type;
        low();
        if (!top.req_rdy || (write_type >= 0 && !top.pred_rdy)) fail("request not ready");
        top.req_vld = 1;
        top.pred_vld = write_type >= 0;
        low();
        cycle();
        top.req_vld = 0;
        top.pred_vld = 0;
        if (write_type >= 0) ++same_cycle_writes;

        bool line_pending = false;
        bool orig_pending = false;
        bool saw_orig = false;
        bool done = false;
        for (int timeout = 0; timeout < 200 && !done; ++timeout) {
            top.line_resp_vld = line_pending;
            top.line_resp_sample = 32 + observation.line_reads;
            top.orig_resp_vld = orig_pending;
            top.orig_resp_sample = 100;
            low();
            const bool line_fire = top.line_req_vld && top.line_req_rdy;
            const bool line_rsp_fire = top.line_resp_vld && top.line_resp_rdy;
            const bool orig_fire = top.orig_req_vld && top.orig_req_rdy;
            const bool orig_rsp_fire = top.orig_resp_vld && top.orig_resp_rdy;
            const bool rsp_fire = top.rsp_vld && top.rsp_rdy;
            if (line_fire) {
                ++observation.line_reads;
                if (top.line_req_slice != slice || top.line_req_component != 0)
                    fail("line request key/component mismatch");
            }
            if (orig_fire) {
                if (saw_orig) fail("duplicate original request");
                saw_orig = true;
                observation.pred_type = top.debug_pred_type;
                observation.cycle = cycles;
                if (top.orig_req_slice != slice || top.orig_req_address != 5 ||
                    top.orig_req_component != 0 || top.orig_req_tag != 0)
                    fail("original request mismatch");
            }
            line_pending = line_fire || (line_pending && !line_rsp_fire);
            orig_pending = orig_fire || (orig_pending && !orig_rsp_fire);
            if (rsp_fire) {
                if (!saw_orig || top.rsp_slice != slice || top.rsp_hpos != 0 ||
                    top.rsp_vpos != 1 || top.rsp_original != 100)
                    fail("result mismatch");
                done = true;
            }
            cycle();
        }
        if (!done || !saw_orig) fail("transaction timeout");
        const int expected_reads = expected_type >= 2 ? 8 : 7;
        if (observation.pred_type != expected_type || observation.line_reads != expected_reads) {
            fail("prediction semantics mismatch observed_type=" + std::to_string(observation.pred_type) +
                 " expected_type=" + std::to_string(expected_type) +
                 " line_reads=" + std::to_string(observation.line_reads) +
                 " expected_reads=" + std::to_string(expected_reads));
        }
        events << "{\"slice\":" << slice << ",\"write_type\":" << write_type
               << ",\"expected_type\":" << expected_type
               << ",\"observed_type\":" << observation.pred_type
               << ",\"line_reads\":" << observation.line_reads
               << ",\"cycle\":" << observation.cycle << ",\"status\":\"PASS\"}\n";
        ++transactions;
        return observation;
    }

    void finish() {
        low();
        top.final();
        events.close();
    }

    int transactions = 0;
    int same_cycle_writes = 0;
    int reset_count = 0;

  private:
    Vpqr_tb_wrapper top;
    std::ofstream events;
    int cycles = 0;

    void low() {
        top.clk = 0;
        top.eval();
    }

    void cycle() {
        top.clk = 1;
        top.eval();
        ++cycles;
        low();
    }

    [[noreturn]] void fail(const std::string &message) {
        throw std::runtime_error(message);
    }
};

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    if (argc != 2) {
        std::cerr << "usage: pqr_collision_tb EVENTS.jsonl\n";
        return 2;
    }
    try {
        PqrCollisionTest test(argv[1]);
        test.request(20, 4, 0);   // New-slice clear follows the write and drops its valid bit.
        test.request(20, -1, 0);
        test.request(20, 4, 0);   // Same-slice write/read returns old invalid state, then commits.
        test.request(20, -1, 4);
        test.request(20, 1, 4);   // Same-address replacement still returns old data.
        test.request(20, -1, 1);
        test.request(21, -1, 0);  // Slice change clears valid, not through a bulk RAM reset.
        test.request(21, 4, 0);
        test.request(21, -1, 4);
        test.reset();
        test.request(21, -1, 0);  // Reset clears valid and pending history.
        test.finish();
        std::cout << "{\"status\":\"PASS\",\"scope\":\"MODULE_LEVEL\","
                  << "\"transactions\":" << test.transactions
                  << ",\"same_cycle_writes\":" << test.same_cycle_writes
                  << ",\"reset_count\":" << test.reset_count << "}\n";
        return 0;
    } catch (const std::exception &error) {
        std::cerr << "FAIL: " << error.what() << "\n";
        return 1;
    }
}
