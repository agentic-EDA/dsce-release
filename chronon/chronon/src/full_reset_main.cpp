#include <cstdlib>
#include <algorithm>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

#include "chronon/Chronon.hpp"
#include "sender/config/SenderSimulationBuilder.hpp"
#include "slice_ctrl_unit.hpp"

namespace {
std::vector<uint64_t> parse_reset_cycles(const std::string& text) {
    std::vector<uint64_t> result;
    std::stringstream stream(text);
    std::string item;
    while (std::getline(stream, item, ',')) {
        if (!item.empty()) result.push_back(std::stoull(item));
    }
    if (result.empty() || !std::is_sorted(result.begin(), result.end()) ||
        std::adjacent_find(result.begin(), result.end()) != result.end() || result.front() == 0) {
        throw std::invalid_argument("reset cycles must be positive, increasing, and unique");
    }
    return result;
}

void preserve_attempt(std::size_t index) {
    namespace fs = std::filesystem;
    const fs::path directory = fs::path("attempt-" + std::to_string(index));
    fs::create_directories(directory);
    for (const auto& entry : fs::directory_iterator(".")) {
        if (!entry.is_regular_file()) continue;
        const auto destination = directory / entry.path().filename();
        std::error_code ec;
        fs::remove(destination, ec);
        fs::rename(entry.path(), destination);
    }
}
}  // namespace

// Run one or more aborted attempts, then rebuild from the same YAML and run to
// completion.  Every aborted attempt's event traces are preserved separately.
int main(int argc, char** argv) {
    if (argc < 3) {
        std::cerr << "usage: dsce_v2_full_reset <yaml> <reset-cycle>[,<reset-cycle>...] [total-cycles]\n";
        return 2;
    }
    const std::string yaml = argv[1];
    const auto reset_cycles = parse_reset_cycles(argv[2]);
    const uint64_t total_cycles = argc > 3 ? std::stoull(argv[3]) : 10000000;
    std::error_code ec;
    std::filesystem::remove("out.dsc", ec);

    const auto build = [&yaml]() {
        chronon::sender::config::SenderSimulationBuilder builder;
        return builder.buildFromYAML(yaml);
    };

    for (std::size_t index = 0; index < reset_cycles.size(); ++index) {
        const auto reset_cycle = reset_cycles[index];
        {
            auto attempt = build();
            attempt.simulation->initialize();
            const uint64_t executed = attempt.simulation->run(reset_cycle);
            attempt.simulation->finalize();
            std::cerr << "reset attempt " << index << " requested=" << reset_cycle
                      << " executed=" << executed << "\n";
            if (executed < reset_cycle) {
                throw std::runtime_error("attempt finished before the requested reset cycle");
            }
        }
        preserve_attempt(index);
    }
    {
        auto restarted = build();
        restarted.simulation->initialize();
        const auto executed = restarted.simulation->run(total_cycles);
        restarted.simulation->finalize();
        std::cerr << "final attempt executed=" << executed
                  << " out_dsc=" << std::filesystem::exists("out.dsc") << "\n";
        for (const char* name : {"slice_ctrl_c0_i0", "slice_ctrl_c1_i0"}) {
            const auto* controller = restarted.simulation->getUnit<dsce_v2_generated::SliceCtrlUnit>(name);
            if (controller) {
                const auto state = controller->debug_state();
                std::cerr << name << " stage=" << state.stage << " after=" << state.after
                          << " target=" << state.target << " slice=" << state.slice
                          << " group=" << state.group << " hpos=" << state.hpos
                          << " vpos=" << state.vpos << " opcode=" << state.opcode
                          << " error=" << state.error << " waiting=" << state.waiting
                          << " pending=" << state.command_pending << " done=" << state.done << "\n";
            }
        }
    }
    if (!std::filesystem::exists("out.dsc")) {
        throw std::runtime_error("reset/restart attempt terminated without out.dsc");
    }
    std::ofstream marker("reset-runtime.json");
    marker << "{\"status\": \"PASS\", \"reset_cycle\": " << reset_cycles.front()
           << ", \"reset_cycles\": [";
    for (std::size_t index = 0; index < reset_cycles.size(); ++index) {
        if (index) marker << ", ";
        marker << reset_cycles[index];
    }
    marker << "], \"reset_count\": " << reset_cycles.size()
           << ", \"restarted\": true, \"out_dsc\": true}\n";
    return 0;
}
