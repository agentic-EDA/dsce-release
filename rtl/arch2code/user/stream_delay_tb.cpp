#include <cstdint>
#include <deque>
#include <iostream>
#include <string>

#include "Vstream_delay_test_wrapper.h"
#include "verilated.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vstream_delay_test_wrapper model;
    std::deque<std::uint32_t> expected;
    std::uint32_t next = 0, received = 0;
    bool failed = false;
    model.clk = 0;
    model.in_vld = 0;
    model.out_rdy = 0;
    for (int cycle = 0; cycle < 600; ++cycle) {
        const bool reset = cycle < 2 || cycle == 100 || cycle == 101;
        model.rst_n = !reset;
        model.out_rdy = !reset && cycle % 5 != 1 && cycle % 7 != 3;
        model.in_vld = !reset && next < 160;
        model.in_data = 0x5a000000U | next;
        model.eval();
        if (reset) expected.clear();
        const bool pop = model.out_vld && model.out_rdy;
        const bool push = model.in_vld && model.in_rdy;
        if (pop) {
            if (expected.empty() || model.out_data != expected.front()) {
                std::cerr << "FAIL cycle=" << cycle << " observed=" << std::hex << model.out_data
                          << " expected=" << (expected.empty() ? 0 : expected.front()) << std::dec << "\n";
                failed = true;
            } else {
                expected.pop_front();
                ++received;
            }
        }
        if (push) expected.push_back(0x5a000000U | next++);
        model.clk = 1;
        model.eval();
        model.clk = 0;
        model.eval();
    }
    model.final();
    if (next != 160 || !expected.empty()) {
        std::cerr << "FAIL incomplete next=" << next << " queued=" << expected.size() << "\n";
        failed = true;
    }
    std::cout << "{\"status\":\"" << (failed ? "FAIL" : "PASS")
              << "\",\"received\":" << received << ",\"remaining\":" << expected.size() << "}\n";
    return failed ? 1 : 0;
}
