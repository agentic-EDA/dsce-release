#include <cstdint>
#include <iostream>

#include "Vfanout_test_wrapper.h"
#include "verilated.h"

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vfanout_test_wrapper model;
    std::uint32_t next = 0, accepted = 0;
    bool failed = false;
    model.clk = 0;
    model.rst_n = 0;
    model.in_vld = 0;
    model.out_rdy = 0;
    for (int cycle = 0; cycle < 1200; ++cycle) {
        model.rst_n = cycle >= 2 && cycle != 100 && cycle != 101;
        model.in_vld = model.rst_n && next < 120;
        model.in_original = 0xc0000000U | next;
        model.out_rdy = model.rst_n ? (cycle % 7 == 0 ? 0x1f : ((cycle * 13 + cycle / 3) & 0x1f)) : 0;
        model.eval();
        const bool input_fire = model.in_vld && model.in_rdy;
        if (input_fire) {
            if (model.out_vld != 0x1f) {
                std::cerr << "FAIL partial valid cycle=" << cycle << " vld=" << model.out_vld << "\n";
                failed = true;
            }
            for (int port = 0; port < 5; ++port) {
                if (!(model.out_rdy & (1 << port)) || model.out_original[port] != model.in_original) {
                    std::cerr << "FAIL payload/ready cycle=" << cycle << " port=" << port << "\n";
                    failed = true;
                }
            }
            ++next;
            ++accepted;
        } else if (model.out_vld != 0) {
            std::cerr << "FAIL partial acceptance cycle=" << cycle << " vld=" << model.out_vld << "\n";
            failed = true;
        }
        model.clk = 1;
        model.eval();
        model.clk = 0;
        model.eval();
    }
    model.final();
    if (accepted != 120) {
        std::cerr << "FAIL accepted=" << accepted << "\n";
        failed = true;
    }
    std::cout << "{\"status\":\"" << (failed ? "FAIL" : "PASS")
              << "\",\"atomic_transactions\":" << accepted << "}\n";
    return failed ? 1 : 0;
}
