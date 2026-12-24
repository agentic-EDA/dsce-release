#include "Vdsce_runtime.h"
#include <algorithm>
#include <chrono>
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
    uint64_t now=0, origin=0, previous=0;
    const bool raster=std::getenv("DSCE_RASTER")!=nullptr;
    const bool paced=raster || std::getenv("DSCE_PACED")!=nullptr;
    const char* block=std::getenv("DSCE_BLOCK");
    const unsigned blocked=block ? std::stoul(block) : 0;
    check(blocked<4096,"invalid blocked cycles");
    const bool payload_reset=std::getenv("DSCE_PAYLOAD_RESET")!=nullptr;
    bool interrupt=payload_reset || std::getenv("DSCE_INTERRUPT")!=nullptr;
    auto tick = [&]() { ++now; d.clk=1; d.eval(); d.clk=0; d.eval(); };
    d.clk=0; d.rst_n=0; d.config_vld=0; d.pixel_vld=0; d.status_rdy=0; d.dsc_rdy=0;
    d.eval(); tick(); tick(); d.rst_n=1;
    const bool sync_probe=std::getenv("DSCE_SYNC_RESET_CHECK")!=nullptr;
    auto configure = [&](int w,int h) {
        d.config_data=(h<<16)|w; d.config_id=0; d.config_vld=1; d.eval();
        check(d.config_rdy, "configuration blocked"); tick(); d.config_vld=0;
        d.config_data=0; d.config_id=255;
    };
    configure(1921,1080); tick();
    check(d.status_vld && d.status_error && !d.dsc_vld && !d.pixel_rdy, "bad dimensions accepted");
    if (sync_probe) {
        // A pending error may remain visible up to the synchronous reset edge.
        d.rst_n=0; d.status_rdy=1; d.eval();
        check(d.status_vld && d.status_error,"combinational status reset");
        tick();
        check(!d.status_vld && !d.status_error && d.config_rdy && !d.pixel_rdy && !d.dsc_vld,
              "reset did not clear status");
        d.status_rdy=0; d.config_vld=1; tick();
        check(d.config_rdy && !d.status_vld,"accepted configuration in reset");
        d.config_vld=0; d.rst_n=1;
    } else {
        d.status_rdy=1; tick(); d.status_rdy=0;
    }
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
        if (paced) check(w==1920 && h==1080 && !interrupt && !std::getenv("DSCE_INPUT_GAPS"),"paced FHD only");
        const auto start=std::chrono::steady_clock::now();
        configure(w,h);
        if (!origin) origin=now;
        uint64_t peak=0, stalls=0, pauses=0, beats=0, longest=0, run=0;
        const uint64_t offset=uint64_t(arg-2)*1920*1080;
        auto backlog=[&](size_t accepted) {
            // Uniform active pixels, one arrival at t=0. Count queued pixels
            // across frame boundaries, including the head presented to RTL.
            uint64_t arrivals=(now-origin)*124416000/250000000+1;
            if (raster) {
                // 2200 clocks per row, 1125 rows. Active region comes first.
                uint64_t pixels=(now-origin)*148500000/250000000;
                uint64_t line=pixels/2200;
                arrivals=line/1125*2073600+std::min<uint64_t>(line%1125,1080)*1920;
                if (line%1125<1080) arrivals+=std::min<uint64_t>(pixels%2200+1,1920);
            }
            check(arrivals>=offset+accepted,"source underflow");
            return arrivals-offset-accepted;
        };
        size_t pos=0, bytes=0;
        bool last=false, held=false;
        const bool gaps=std::getenv("DSCE_INPUT_GAPS")!=nullptr;
        bool pending=false;
        uint64_t data=0; unsigned mask=0, end=0;
        for (uint64_t cycle=1; ; ++cycle) {
            check(cycle < 1500000000 && !d.config_rdy, "timeout or config overwritten");
            d.pixel_vld=pos<input.size() && (pending || !gaps || cycle%7==0);
#ifdef DSCE_RGB24
            if (paced) {
                const auto queue=backlog(pos/3);
                peak=std::max(peak,queue);
                d.pixel_vld=d.pixel_vld && queue>0;
            }
            constexpr int step=3;
            if (d.pixel_vld) d.pixel_sample=(unsigned(input[pos])<<16) |
                                            (unsigned(input[pos+1])<<8) | input[pos+2];
#else
            check(!paced,"paced source needs RGB24");
            constexpr int step=1;
            if (d.pixel_vld) d.pixel_sample=input[pos];
#endif
            d.dsc_rdy=interrupt ? (payload_reset && bytes<1024)
                                : (blocked ? now%4096>=blocked : cycle%17!=0);
            d.eval();
            if (held) check(d.dsc_vld && data==d.dsc_data && mask==d.dsc_keep && end==d.dsc_last,"unstable");
            held=d.dsc_vld && !d.dsc_rdy;
            data=d.dsc_data; mask=d.dsc_keep; end=d.dsc_last;
            pending=d.pixel_vld && !d.pixel_rdy;
            if (pending) { ++stalls; longest=std::max(longest,++run); }
            else run=0;
            if (held) ++pauses;
            if (interrupt && pauses==16) {
                check(held && !d.status_vld,"expected stalled stream");
                d.rst_n=0;
                if (sync_probe) {
                    bool ready = d.pixel_rdy;
                    d.pixel_vld=1; d.dsc_rdy=1; d.eval();
                    check(d.dsc_vld && d.pixel_rdy==ready,"combinational stream reset");
                } else d.pixel_vld=0;
                tick();
                check(!d.status_vld && !d.dsc_vld && !d.pixel_rdy,"stale transfer after reset edge");
                d.pixel_vld=0; d.dsc_rdy=0; tick();
                d.rst_n=1; d.eval();
                check(!d.status_vld && !d.dsc_vld && d.config_rdy,"stale frame after reset");
                std::cout<<"RESET "<<id<<" partial="<<pos<<" held="<<pauses<<std::endl;
                if (payload_reset) {
                    check(bytes>=1024,"payload reset missed");
                    std::cout<<"ABORT bytes="<<bytes<<std::endl;
                    origin=0;
                }
                interrupt=false;
                --arg;
                break;
            }
            if (d.pixel_rdy && d.pixel_vld) pos+=step;
            if (d.dsc_vld && d.dsc_rdy) {
                ++beats;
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
                check(!interrupt,"interrupt missed");
                const uint64_t finish=now-origin+1;
                const double elapsed=std::chrono::duration<double>(std::chrono::steady_clock::now()-start).count();
                tick(); check(d.status_vld && !d.config_rdy, "lost status");
                d.status_rdy=1; tick(); d.status_rdy=0;
                if (std::getenv("DSCE_METRICS")) {
                    std::cout<<"FRAME,"<<id<<","<<arg-1<<","<<cycle<<","<<finish<<","
                             <<finish-previous<<","<<bytes<<","<<beats<<","<<stalls<<","
                             <<longest<<","<<pauses<<","<<peak<<","<<elapsed<<std::endl;
                }
                previous=finish;
                std::cout<<"PASS "<<id<<" samples="<<pos<<" bytes="<<bytes<<" cycles="<<cycle<<std::endl;
                break;
            }
            if (cycle%10000000==0) std::cout<<id<<" "<<cycle<<" bytes="<<bytes<<std::endl;
            tick();
        }
    }
}
