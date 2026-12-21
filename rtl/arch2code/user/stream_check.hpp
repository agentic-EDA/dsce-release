// Compare the external stream as it retires. This path deliberately avoids
// the 26 debug-port evaluations per cycle and does not certify control events.
int stream_check(const Options& opts, const CaseConfig& cfg, const Raster& input,
                 const std::array<uint8_t, 128>& pps) {
    if (opts.only_core != -1 || opts.only_target != -1 || !opts.reset_cycles.empty() ||
        opts.stall_kind != "none")
        throw std::invalid_argument("stream check takes a single no-reset frame");
    std::ifstream ref(opts.reference, std::ios::binary);
    if (!ref) throw std::runtime_error("cannot open reference bitstream");
    std::ofstream out(opts.output / "stream.dsc", std::ios::binary);
    auto dut = std::make_unique<Vdsce_frame_tb_wrapper>();
    auto edge = [&]() { dut->clk = 1; dut->eval(); dut->clk = 0; };
    dut->rst_n = dut->clk = dut->config_vld = dut->pixel_vld = 0;
    dut->dsc_rdy = dut->status_rdy = 1;
    for (int i = 0; i < 2; ++i) { dut->eval(); edge(); }
    dut->rst_n = 1;
    dut->config_vld = 1;
    dut->config_id = pps[1];
    dut->config_field = 0;
    dut->config_data = (uint32_t(cfg.height) << 16) | cfg.width;
    size_t accepted = 0, bytes = 0;
    bool last = false, held = false;
    uint64_t data = 0;
    uint8_t mask = 0, end = 0;
    for (uint64_t cycle = 1; cycle <= opts.max_cycles; ++cycle) {
        dut->pixel_vld = accepted < input.samples.size();
        if (dut->pixel_vld) dut->pixel_sample = input.samples[accepted];
        dut->dsc_rdy = cycle % 17 != 0;
        dut->eval();
        if (held && (!dut->dsc_vld || data != dut->dsc_data ||
                     mask != dut->dsc_byte_enable || end != dut->dsc_last))
            throw std::runtime_error("output changed while stalled");
        held = dut->dsc_vld && !dut->dsc_rdy;
        data = dut->dsc_data;
        mask = dut->dsc_byte_enable;
        end = dut->dsc_last;
        if (dut->pixel_vld && dut->pixel_rdy) ++accepted;
        const bool config = dut->config_vld && dut->config_rdy;
        if (dut->dsc_vld && dut->dsc_rdy) {
            if (last || !mask) throw std::runtime_error("invalid output beat");
            for (int i = 0; i < 8; ++i) if (mask & (1u << i)) {
                const auto value = uint8_t(data >> (8*i));
                if (ref.get() != value)
                    throw std::runtime_error("DSC mismatch at byte " + std::to_string(bytes));
                out.put(char(value));
                ++bytes;
            }
            last = end;
        }
        if (cycle % 1000000 == 0 || dut->status_vld)
            std::cout << "cycle=" << cycle << " samples=" << accepted << " bytes=" << bytes << std::endl;
        if (dut->status_vld) {
            out.close();
            if (!dut->status_done || dut->status_error || !last || accepted != input.samples.size() ||
                ref.peek() != EOF || !ref.eof() || !out)
                throw std::runtime_error("invalid final status, raster or stream length");
            edge();
            std::cout << "PASS reference stream" << std::endl;
            return 0;
        }
        edge();
        if (config) dut->config_vld = 0;
    }
    throw std::runtime_error("stream check timeout");
}
