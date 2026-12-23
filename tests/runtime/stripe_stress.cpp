#include "Vdsce_runtime.h"
#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <iostream>
#include <stdexcept>
#include <string>

static uint32_t rgb(int x, int y) {
    // The first byte identifies the band and pair to the stall injector.
    return (uint8_t(x*7 + y/8 + x/640) << 16) |
           (uint8_t(y*11 + x/2) << 8) | uint8_t(x*19 + y*31);
}

static void require_at(int line, bool ok) {
    if (!ok) throw std::runtime_error("stripe transport check failed at line "+std::to_string(line));
}

#define check(expr) require_at(__LINE__, (expr))

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vdsce_runtime dut;
    auto tick = [&]() {dut.clk=1; dut.eval(); dut.clk=0; dut.eval();};
    dut.clk=0; dut.rst_n=0; dut.config_vld=0; dut.pixel_vld=0;
    dut.status_rdy=0; dut.dsc_rdy=0; dut.config_id=0;
    tick(); tick(); dut.rst_n=1;
    auto frame = [&](int w, int h) {
        dut.config_data=(h<<16)|w;
        dut.config_vld=1;
        dut.eval();
        check(dut.config_rdy);
        tick(); dut.config_vld=0;
        const int stride=((w+319)/320)*320;
        const int total=stride*((h+7)/8)*8;
        const bool short_pause = std::getenv("DSCE_SHORT_PAUSE") != nullptr;
        int pixels=0, bytes=0, header=0, stalls=0;
        bool held=false;
        uint64_t word=0;
        for(int cycle=0; cycle<20000000; ++cycle) {
            dut.pixel_vld=pixels < w*h;
            dut.pixel_sample=rgb(pixels%w,pixels/w);
            // Force simultaneous backpressure for longer than a whole band.
            bool resume=short_pause ? cycle%110000>=35000 : cycle%500000>=250000;
            dut.dsc_rdy=resume && cycle%13!=3;
            dut.eval();
            if (held) check(dut.dsc_vld && word==dut.dsc_data);
            held=dut.dsc_vld && !dut.dsc_rdy;
            word=dut.dsc_data;
            if (dut.pixel_vld && dut.pixel_rdy) ++pixels;
            if (dut.pixel_vld && !dut.pixel_rdy && held) ++stalls;
            if (dut.dsc_vld && dut.dsc_rdy) {
                if (header<17) {
                    check(dut.dsc_keep==(header==16 ? 15 : 255));
                    ++header;
                } else {
                    check(dut.dsc_keep==255);
                    for(int i=0; i<8; ++i,++bytes) {
                        int y=bytes/stride, x=std::min(bytes%stride,w-1);
                        uint32_t v=y<h ? rgb(x,y) : 0x808080;
                        uint8_t expected=(v>>16)+3*(v>>8)+5*v;
                        check(uint8_t(word>>(8*i))==expected);
                    }
                }
                check(bool(dut.dsc_last)==(bytes==total));
            }
            if (dut.status_vld) {
                check(!dut.status_error && pixels==w*h && bytes==total);
                if (!short_pause) check(stalls>0);
                dut.status_rdy=1; tick(); dut.status_rdy=0;
                std::cout<<"PASS "<<w<<"x"<<h<<" backpressure="<<stalls<<std::endl;
                return;
            }
            tick();
        }
        throw std::runtime_error("stripe transport timeout");
    };
    frame(800,600);
    frame(1920,1080);
    frame(640,481);
}
