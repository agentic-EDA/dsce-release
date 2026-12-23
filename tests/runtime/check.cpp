#include "Vdsce_runtime.h"
#include <fstream>
#include <cstdlib>
#include <iostream>
#include <stdexcept>
#include <string>
#include <filesystem>
#include <vector>

void check(bool ok, const std::string& msg) {
    if (!ok) throw std::runtime_error(msg);
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    check(argc >= 3, "usage: Vdsce_runtime vectors widthxheight ...");
    Vdsce_runtime d;
    auto tick = [&]() { d.clk=1; d.eval(); d.clk=0; d.eval(); };
    d.clk=0; d.rst_n=0; d.config_vld=0; d.pixel_vld=0; d.status_rdy=0; d.dsc_rdy=0;
    d.eval(); tick(); tick(); d.rst_n=1;
    auto configure = [&](int w,int h) {
        d.config_data=(h<<16)|w; d.config_id=0; d.config_vld=1; d.eval();
        check(d.config_rdy, "configuration blocked"); tick(); d.config_vld=0;
        d.config_data=0; d.config_id=255;
    };
    configure(1921,1080); tick();
    check(d.status_vld && d.status_error && !d.dsc_vld && !d.pixel_rdy, "bad dimensions accepted");
    d.status_rdy=1; tick(); d.status_rdy=0;
    const std::filesystem::path root(argv[1]);
    for (int arg=2; arg<argc; arg++) {
        std::string id(argv[arg]), magic;
        std::ifstream ppm(root/"inputs"/id/"input.ppm",std::ios::binary);
        std::ifstream ref(root/"cases"/id/"reference"/"input.dsc",std::ios::binary);
        int w,h,max;
        check(bool(ppm>>magic>>w>>h>>max) && magic=="P6" && max==255 && ref.good(),"bad vector");
        ppm.get();
        std::vector<unsigned char> input(w*h*3);
        check(bool(ppm.read(reinterpret_cast<char*>(input.data()),input.size())),"short raster");
        configure(w,h);
        size_t pos=0, bytes=0;
        bool last=false, held=false;
        const bool gaps=std::getenv("DSCE_INPUT_GAPS")!=nullptr;
        bool pending=false;
        uint64_t data=0; unsigned mask=0, end=0;
        for (uint64_t cycle=1; ; ++cycle) {
            check(cycle < 1500000000 && !d.config_rdy, "timeout or config overwritten");
            d.pixel_vld=pos<input.size() && (pending || !gaps || cycle%7==0);
#ifdef DSCE_RGB24
            constexpr int step=3;
            if (d.pixel_vld) d.pixel_sample=(unsigned(input[pos])<<16) |
                                            (unsigned(input[pos+1])<<8) | input[pos+2];
#else
            constexpr int step=1;
            if (d.pixel_vld) d.pixel_sample=input[pos];
#endif
            d.dsc_rdy=cycle%17!=0;
            d.eval();
            if (held) check(d.dsc_vld && data==d.dsc_data && mask==d.dsc_keep && end==d.dsc_last,"unstable");
            held=d.dsc_vld && !d.dsc_rdy;
            data=d.dsc_data; mask=d.dsc_keep; end=d.dsc_last;
            pending=d.pixel_vld && !d.pixel_rdy;
            if (d.pixel_rdy && d.pixel_vld) pos+=step;
            if (d.dsc_vld && d.dsc_rdy) {
                check(!last && mask==(bytes==128 ? 15u : 255u),"invalid beat");
                for (int i=0;i<8;i++) if (mask&(1u<<i)) {
                    if (ref.get()!=int((data>>(8*i))&255))
                        throw std::runtime_error(id+" byte mismatch at "+std::to_string(bytes));
                    ++bytes;
                }
                last=end;
            }
            if (d.status_vld) {
                check(!d.status_error && last && ref.peek()==EOF && pos==input.size(),"bad status");
                tick(); check(d.status_vld && !d.config_rdy, "lost status");
                d.status_rdy=1; tick(); d.status_rdy=0;
                std::cout<<"PASS "<<id<<" samples="<<pos<<" bytes="<<bytes<<" cycles="<<cycle<<std::endl;
                break;
            }
            if (cycle%10000000==0) std::cout<<id<<" "<<cycle<<" bytes="<<bytes<<std::endl;
            tick();
        }
    }
}
