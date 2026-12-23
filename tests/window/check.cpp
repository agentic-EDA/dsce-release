#include "Vprobe.h"
#include <fstream>
#include <cstdlib>
#include <iostream>
#include <stdexcept>
#include <vector>
#include <string>
int main(int argc,char** argv) {
    Verilated::commandArgs(argc,argv);
    const bool no_stalls = std::getenv("DSCE_NO_STALLS") != nullptr;
    Vprobe d;
    for(int a=1;a<argc;a++) {
        if(argv[a][0]=='+') continue;
        std::string id=argv[a],p;
        std::ifstream src("inputs/"+id+"/input.ppm",std::ios::binary);
        std::ifstream ref("cases/"+id+"/reference/input.dsc",std::ios::binary);
        int w,h,m;
        if(!(src>>p>>w>>h>>m)||w!=640||h!=8||m!=255||p!="P6"||!ref) return 1;
        src.get();
        std::vector<unsigned char> pixels(w*h*3);
        if(!src.read((char*)pixels.data(),pixels.size())) return 2;
        auto tick=[&](){ d.clk=1; d.eval(); d.clk=0; };
        d.clk=0;d.rst_n=0;d.pixel_vld=0;d.ready=0;
        for(int i=0;i<3;i++){d.eval();tick();}
        d.rst_n=1;
        // Replay the same input after interrupting the first group in flight.
        // Use a separate no-trace run so the aborted prefix is not compared.
        if (std::getenv("DSCE_RESTART")) {
            for (int stage : {10, 24, 27}) {
                size_t offset=0;
                for (int c=0;;++c) {
                    if (c>200000) throw std::runtime_error("restart target missed");
                    d.ready=1;
                    d.pixel_vld=offset<pixels.size();
                    if (d.pixel_vld) d.sample=pixels[offset];
                    d.eval();
                    if (d.pixel_rdy && d.pixel_vld) ++offset;
                    bool interrupt=d.stage==stage && d.waiting;
                    tick();
                    if (interrupt) break;
                }
                d.rst_n=0;
                d.pixel_vld=0;
                for (int i=0;i<3;i++) { d.eval(); tick(); }
                d.rst_n=1;
            }
        }
        size_t pos=0,n=0;
        bool last=false;
        int cycles[41]={}, waits[41]={};
        for(int c=1;;c++) {
            if(c>2000000) throw std::runtime_error("timeout");
            d.pixel_vld=pos<pixels.size();
            if(d.pixel_vld)d.sample=pixels[pos];
            d.ready=no_stalls || c%17!=0;
            d.eval();
            if(d.stage>=41)return 5;
            cycles[d.stage]++; waits[d.stage]+=d.waiting;
            if(d.pixel_vld && d.pixel_rdy)pos++;
            if(d.valid && d.ready){
                if(last || !d.keep)return 3;
                for(int i=0;i<8;i++)if(d.keep&(1<<i)){
                    if(ref.get()!=int((d.data>>(8*i))&255))throw std::runtime_error(id+" mismatch "+std::to_string(n));
                    n++;
                }
                last=d.last;
            }
            if(d.done){
                if(d.failed || !last || pos!=pixels.size() || n!=5252 || ref.peek()!=EOF)return 4;
                tick(); // exercise final transfer assertions
                for(int i=0;i<41;i++)std::cerr<<id<<","<<i<<","<<cycles[i]<<","<<waits[i]<<"\n";
                std::cout<<id<<","<<c<<","<<d.prev_reads<<","<<d.flat_reads<<","<<d.ich_busy<<","<<d.flat_busy<<","<<n<<std::endl;
                break;
            }
            tick();
        }
    }
    d.final();
}
