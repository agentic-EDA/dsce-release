#include <filesystem>
#include <fstream>
#include <stdexcept>

#include "chronon/Chronon.hpp"
#include "slice_ctrl_unit.hpp"

using namespace dsce_v2_generated;

int main(int argc, char** argv) {
    return chronon::SimulationApp("DSCE v2 full generated model", "Functional sub-C plus Chronon cycle units")
        .setDefaultConfig("model.yaml")
        .setConfigSearchPaths({".", "chronon/yaml", "../chronon/yaml"})
        .onPostBuild([](chronon::SimulationApp::Result& result) {
            if (result.units_created != 33 || result.ports_registered != 238 || result.connections_made != 124) {
                throw std::runtime_error("full DSCE YAML structure mismatch");
            }
            if (!result.getUnit<FrameOutputUnit>("frame_output")) {
                throw std::runtime_error("frame_output was not created by YAML");
            }
        })
        .onPostRun([](chronon::SimulationApp::Result& result) {
            std::ofstream output("yaml-runtime.json");
            const auto* c0 = result.getUnit<SliceCtrlUnit>("slice_ctrl_c0_i0");
            const auto* c1 = result.getUnit<SliceCtrlUnit>("slice_ctrl_c1_i0");
            if (!c0 || !c1) throw std::runtime_error("slice controllers missing from YAML result");
            const auto write_controller = [&output](const char* name, const SliceCtrlUnit* controller, bool last) {
                const auto state = controller->debug_state();
                output << "    {\"name\": \"" << name << "\", \"stage\": " << state.stage
                       << ", \"after\": " << state.after << ", \"target\": " << state.target
                       << ", \"slice\": " << state.slice << ", \"group\": " << state.group
                       << ", \"hpos\": " << state.hpos << ", \"vpos\": " << state.vpos
                       << ", \"opcode\": " << state.opcode << ", \"error\": " << state.error
                       << ", \"waiting\": " << state.waiting << ", \"command_pending\": " << state.command_pending
                       << ", \"done\": " << state.done << "}" << (last ? "\n" : ",\n");
            };
            output << "{\n"
                   << "  \"units_created\": " << result.units_created << ",\n"
                   << "  \"ports_registered\": " << result.ports_registered << ",\n"
                   << "  \"connections_made\": " << result.connections_made << ",\n"
                   << "  \"cycles_executed\": " << result.cycles_executed << ",\n"
                   << "  \"exit_code\": " << result.exit_code << ",\n"
                   << "  \"controllers\": [\n";
            write_controller("slice_ctrl_c0_i0", c0, false);
            write_controller("slice_ctrl_c1_i0", c1, true);
            const auto* i0 = result.getUnit<IchUnit>("ich_c0_i0");
            const auto* i1 = result.getUnit<IchUnit>("ich_c1_i0");
            if (!i0 || !i1) throw std::runtime_error("ICH units missing from YAML result");
            const auto write_ich = [&output](const char* name, const IchUnit* unit, bool last) {
                const auto state = unit->debug_state();
                output << "    {\"name\": \"" << name << "\", \"phase\": " << state.phase
                       << ", \"component\": " << state.component << ", \"read_index\": " << state.read_index
                       << ", \"opcode\": " << state.opcode << ", \"active\": " << state.active
                       << ", \"awaiting\": " << state.awaiting
                       << ", \"response_pending\": " << state.response_pending
                       << ", \"orig_sends\": " << state.orig_sends
                       << ", \"orig_receives\": " << state.orig_receives << "}" << (last ? "\n" : ",\n");
            };
            output << "  ],\n  \"ich\": [\n";
            write_ich("ich_c0_i0", i0, false);
            write_ich("ich_c1_i0", i1, true);
            const auto* p0 = result.getUnit<PixelFrontendUnit>("pixel_frontend_c0_i0");
            const auto* p1 = result.getUnit<PixelFrontendUnit>("pixel_frontend_c1_i0");
            if (!p0 || !p1) throw std::runtime_error("pixel frontends missing from YAML result");
            const auto write_frontend = [&output](const char* name, const PixelFrontendUnit* unit, bool last) {
                const auto state = unit->debug_state();
                output << "    {\"name\": \"" << name << "\", \"pqr_pending\": " << state.pqr_pending
                       << ", \"ich_pending\": " << state.ich_pending << ", \"flat_pending\": " << state.flat_pending
                       << ", \"ich_slice\": " << state.ich_slice << ", \"ich_tag\": " << state.ich_tag
                       << ", \"ich_sample\": " << state.ich_sample
                       << ", \"ich_requests\": " << state.ich_requests
                       << ", \"ich_responses\": " << state.ich_responses << "}" << (last ? "\n" : ",\n");
            };
            output << "  ],\n  \"pixel_frontends\": [\n";
            write_frontend("pixel_frontend_c0_i0", p0, false);
            write_frontend("pixel_frontend_c1_i0", p1, true);
            const auto* m0 = result.getUnit<SubstreamMuxUnit>("substream_mux_c0_i0");
            const auto* m1 = result.getUnit<SubstreamMuxUnit>("substream_mux_c1_i0");
            if (!m0 || !m1) throw std::runtime_error("substream muxes missing from YAML result");
            const auto write_mux = [&output](const char* name, const SubstreamMuxUnit* unit, bool last) {
                const auto state = unit->debug_state();
                const auto array = [&output](const auto& values) {
                    output << "[";
                    for (size_t index = 0; index < values.size(); ++index) {
                        if (index) output << ",";
                        output << values[index];
                    }
                    output << "]";
                };
                output << "    {\"name\": \"" << name << "\", \"post_mux_bits\": " << state.post_mux_bits
                       << ", \"error\": " << state.error << ", \"balance\": ";
                array(state.balance);
                output << ", \"shifter\": ";
                array(state.shifter);
                output << ", \"se_size\": ";
                array(state.se_size);
                output << ", \"group_begins\": " << state.group_begins
                       << ", \"group_ends\": " << state.group_ends << "}" << (last ? "\n" : ",\n");
            };
            output << "  ],\n  \"substream_muxes\": [\n";
            write_mux("substream_mux_c0_i0", m0, false);
            write_mux("substream_mux_c1_i0", m1, true);
            output << "  ]\n}\n";
            if (!std::filesystem::exists("out.dsc")) {
                throw std::runtime_error("full model terminated without out.dsc");
            }
        })
        .run(argc, argv);
}
