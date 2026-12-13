#include <fstream>
#include <stdexcept>
#include "chronon/Chronon.hpp"
#include "dsce_v2_generated/config_unit.hpp"
#include "dsce_v2_generated/frame_input_unit.hpp"
#include "dsce_v2_generated/frame_output_unit.hpp"
#include "dsce_v2_generated/slice_ctrl_unit.hpp"
#include "dsce_v2_generated/pixel_frontend_unit.hpp"
#include "dsce_v2_generated/line_store_unit.hpp"
#include "dsce_v2_generated/block_prediction_unit.hpp"
#include "dsce_v2_generated/pqr_unit.hpp"
#include "dsce_v2_generated/flatness_unit.hpp"
#include "dsce_v2_generated/ich_unit.hpp"
#include "dsce_v2_generated/mode_commit_unit.hpp"
#include "dsce_v2_generated/entropy_unit.hpp"
#include "dsce_v2_generated/rate_control_unit.hpp"
#include "dsce_v2_generated/substream_mux_unit.hpp"
#include "dsce_v2_generated/slice_output_unit.hpp"
using namespace dsce_v2_generated;
int main(int argc, char** argv) {
    return chronon::SimulationApp("dsce_v2_frontend structure", "YAML structure smoke; no functional claim")
        .setDefaultConfig("model.yaml")
        .setConfigSearchPaths({".", "chronon/yaml", "../chronon/yaml"})
        .onPostBuild([](chronon::SimulationApp::Result& result) {
            if (result.units_created != 33 || result.ports_registered != 238 ||
                result.connections_made != 124)
                throw std::runtime_error("YAML structure count mismatch");
            auto* unit_config = result.getUnit<ConfigUnit>("config");
            if (!unit_config) throw std::runtime_error("YAML unit lookup failed: config");
            auto* unit_frame_input = result.getUnit<FrameInputUnit>("frame_input");
            if (!unit_frame_input) throw std::runtime_error("YAML unit lookup failed: frame_input");
            auto* unit_frame_output = result.getUnit<FrameOutputUnit>("frame_output");
            if (!unit_frame_output) throw std::runtime_error("YAML unit lookup failed: frame_output");
            auto* unit_slice_ctrl_c0_i0 = result.getUnit<SliceCtrlUnit>("slice_ctrl_c0_i0");
            if (!unit_slice_ctrl_c0_i0) throw std::runtime_error("YAML unit lookup failed: slice_ctrl_c0_i0");
            auto* unit_slice_ctrl_c1_i0 = result.getUnit<SliceCtrlUnit>("slice_ctrl_c1_i0");
            if (!unit_slice_ctrl_c1_i0) throw std::runtime_error("YAML unit lookup failed: slice_ctrl_c1_i0");
            auto* unit_pixel_frontend_c0_i0 = result.getUnit<PixelFrontendUnit>("pixel_frontend_c0_i0");
            if (!unit_pixel_frontend_c0_i0) throw std::runtime_error("YAML unit lookup failed: pixel_frontend_c0_i0");
            auto* unit_pixel_frontend_c1_i0 = result.getUnit<PixelFrontendUnit>("pixel_frontend_c1_i0");
            if (!unit_pixel_frontend_c1_i0) throw std::runtime_error("YAML unit lookup failed: pixel_frontend_c1_i0");
            auto* unit_line_store_c0_i0 = result.getUnit<LineStoreUnit>("line_store_c0_i0");
            if (!unit_line_store_c0_i0) throw std::runtime_error("YAML unit lookup failed: line_store_c0_i0");
            auto* unit_line_store_c1_i0 = result.getUnit<LineStoreUnit>("line_store_c1_i0");
            if (!unit_line_store_c1_i0) throw std::runtime_error("YAML unit lookup failed: line_store_c1_i0");
            auto* unit_block_prediction_c0_i0 = result.getUnit<BlockPredictionUnit>("block_prediction_c0_i0");
            if (!unit_block_prediction_c0_i0) throw std::runtime_error("YAML unit lookup failed: block_prediction_c0_i0");
            auto* unit_block_prediction_c1_i0 = result.getUnit<BlockPredictionUnit>("block_prediction_c1_i0");
            if (!unit_block_prediction_c1_i0) throw std::runtime_error("YAML unit lookup failed: block_prediction_c1_i0");
            auto* unit_pqr_c0_i0 = result.getUnit<PqrUnit>("pqr_c0_i0");
            if (!unit_pqr_c0_i0) throw std::runtime_error("YAML unit lookup failed: pqr_c0_i0");
            auto* unit_pqr_c1_i0 = result.getUnit<PqrUnit>("pqr_c1_i0");
            if (!unit_pqr_c1_i0) throw std::runtime_error("YAML unit lookup failed: pqr_c1_i0");
            auto* unit_flatness_c0_i0 = result.getUnit<FlatnessUnit>("flatness_c0_i0");
            if (!unit_flatness_c0_i0) throw std::runtime_error("YAML unit lookup failed: flatness_c0_i0");
            auto* unit_flatness_c1_i0 = result.getUnit<FlatnessUnit>("flatness_c1_i0");
            if (!unit_flatness_c1_i0) throw std::runtime_error("YAML unit lookup failed: flatness_c1_i0");
            auto* unit_ich_c0_i0 = result.getUnit<IchUnit>("ich_c0_i0");
            if (!unit_ich_c0_i0) throw std::runtime_error("YAML unit lookup failed: ich_c0_i0");
            auto* unit_ich_c1_i0 = result.getUnit<IchUnit>("ich_c1_i0");
            if (!unit_ich_c1_i0) throw std::runtime_error("YAML unit lookup failed: ich_c1_i0");
            auto* unit_mode_commit_c0_i0 = result.getUnit<ModeCommitUnit>("mode_commit_c0_i0");
            if (!unit_mode_commit_c0_i0) throw std::runtime_error("YAML unit lookup failed: mode_commit_c0_i0");
            auto* unit_mode_commit_c1_i0 = result.getUnit<ModeCommitUnit>("mode_commit_c1_i0");
            if (!unit_mode_commit_c1_i0) throw std::runtime_error("YAML unit lookup failed: mode_commit_c1_i0");
            auto* unit_entropy_c0_i0 = result.getUnit<EntropyUnit>("entropy_c0_i0");
            if (!unit_entropy_c0_i0) throw std::runtime_error("YAML unit lookup failed: entropy_c0_i0");
            auto* unit_entropy_c0_i1 = result.getUnit<EntropyUnit>("entropy_c0_i1");
            if (!unit_entropy_c0_i1) throw std::runtime_error("YAML unit lookup failed: entropy_c0_i1");
            auto* unit_entropy_c0_i2 = result.getUnit<EntropyUnit>("entropy_c0_i2");
            if (!unit_entropy_c0_i2) throw std::runtime_error("YAML unit lookup failed: entropy_c0_i2");
            auto* unit_entropy_c0_i3 = result.getUnit<EntropyUnit>("entropy_c0_i3");
            if (!unit_entropy_c0_i3) throw std::runtime_error("YAML unit lookup failed: entropy_c0_i3");
            auto* unit_entropy_c1_i0 = result.getUnit<EntropyUnit>("entropy_c1_i0");
            if (!unit_entropy_c1_i0) throw std::runtime_error("YAML unit lookup failed: entropy_c1_i0");
            auto* unit_entropy_c1_i1 = result.getUnit<EntropyUnit>("entropy_c1_i1");
            if (!unit_entropy_c1_i1) throw std::runtime_error("YAML unit lookup failed: entropy_c1_i1");
            auto* unit_entropy_c1_i2 = result.getUnit<EntropyUnit>("entropy_c1_i2");
            if (!unit_entropy_c1_i2) throw std::runtime_error("YAML unit lookup failed: entropy_c1_i2");
            auto* unit_entropy_c1_i3 = result.getUnit<EntropyUnit>("entropy_c1_i3");
            if (!unit_entropy_c1_i3) throw std::runtime_error("YAML unit lookup failed: entropy_c1_i3");
            auto* unit_rate_control_c0_i0 = result.getUnit<RateControlUnit>("rate_control_c0_i0");
            if (!unit_rate_control_c0_i0) throw std::runtime_error("YAML unit lookup failed: rate_control_c0_i0");
            auto* unit_rate_control_c1_i0 = result.getUnit<RateControlUnit>("rate_control_c1_i0");
            if (!unit_rate_control_c1_i0) throw std::runtime_error("YAML unit lookup failed: rate_control_c1_i0");
            auto* unit_substream_mux_c0_i0 = result.getUnit<SubstreamMuxUnit>("substream_mux_c0_i0");
            if (!unit_substream_mux_c0_i0) throw std::runtime_error("YAML unit lookup failed: substream_mux_c0_i0");
            auto* unit_substream_mux_c1_i0 = result.getUnit<SubstreamMuxUnit>("substream_mux_c1_i0");
            if (!unit_substream_mux_c1_i0) throw std::runtime_error("YAML unit lookup failed: substream_mux_c1_i0");
            auto* unit_slice_output_c0_i0 = result.getUnit<SliceOutputUnit>("slice_output_c0_i0");
            if (!unit_slice_output_c0_i0) throw std::runtime_error("YAML unit lookup failed: slice_output_c0_i0");
            auto* unit_slice_output_c1_i0 = result.getUnit<SliceOutputUnit>("slice_output_c1_i0");
            if (!unit_slice_output_c1_i0) throw std::runtime_error("YAML unit lookup failed: slice_output_c1_i0");
            if (!unit_config->config_read_response.isConnected()) throw std::runtime_error("unconnected output: config.config_read_response");
            if (!unit_frame_input->pixel.isConnected()) throw std::runtime_error("unconnected output: frame_input.pixel");
            if (!unit_slice_ctrl_c0_i0->pqr_request.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.pqr_request");
            if (!unit_slice_ctrl_c0_i0->cmd_pixel_frontend.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_pixel_frontend");
            if (!unit_slice_ctrl_c0_i0->cmd_line_store.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_line_store");
            if (!unit_slice_ctrl_c0_i0->cmd_block_prediction.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_block_prediction");
            if (!unit_slice_ctrl_c0_i0->cmd_flatness.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_flatness");
            if (!unit_slice_ctrl_c0_i0->cmd_ich.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_ich");
            if (!unit_slice_ctrl_c0_i0->cmd_mode_commit.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_mode_commit");
            if (!unit_slice_ctrl_c0_i0->cmd_rate_control.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_rate_control");
            if (!unit_slice_ctrl_c0_i0->cmd_substream_mux.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_substream_mux");
            if (!unit_slice_ctrl_c0_i0->cmd_slice_output.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_slice_output");
            if (!unit_slice_ctrl_c0_i0->cmd_entropy0.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_entropy0");
            if (!unit_slice_ctrl_c0_i0->cmd_entropy1.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_entropy1");
            if (!unit_slice_ctrl_c0_i0->cmd_entropy2.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_entropy2");
            if (!unit_slice_ctrl_c0_i0->cmd_entropy3.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c0_i0.cmd_entropy3");
            if (!unit_slice_ctrl_c1_i0->pqr_request.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.pqr_request");
            if (!unit_slice_ctrl_c1_i0->cmd_pixel_frontend.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_pixel_frontend");
            if (!unit_slice_ctrl_c1_i0->cmd_line_store.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_line_store");
            if (!unit_slice_ctrl_c1_i0->cmd_block_prediction.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_block_prediction");
            if (!unit_slice_ctrl_c1_i0->cmd_flatness.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_flatness");
            if (!unit_slice_ctrl_c1_i0->cmd_ich.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_ich");
            if (!unit_slice_ctrl_c1_i0->cmd_mode_commit.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_mode_commit");
            if (!unit_slice_ctrl_c1_i0->cmd_rate_control.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_rate_control");
            if (!unit_slice_ctrl_c1_i0->cmd_substream_mux.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_substream_mux");
            if (!unit_slice_ctrl_c1_i0->cmd_slice_output.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_slice_output");
            if (!unit_slice_ctrl_c1_i0->cmd_entropy0.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_entropy0");
            if (!unit_slice_ctrl_c1_i0->cmd_entropy1.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_entropy1");
            if (!unit_slice_ctrl_c1_i0->cmd_entropy2.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_entropy2");
            if (!unit_slice_ctrl_c1_i0->cmd_entropy3.isConnected()) throw std::runtime_error("unconnected output: slice_ctrl_c1_i0.cmd_entropy3");
            if (!unit_pixel_frontend_c0_i0->orig_resp_pqr.isConnected()) throw std::runtime_error("unconnected output: pixel_frontend_c0_i0.orig_resp_pqr");
            if (!unit_pixel_frontend_c0_i0->orig_resp_ich.isConnected()) throw std::runtime_error("unconnected output: pixel_frontend_c0_i0.orig_resp_ich");
            if (!unit_pixel_frontend_c0_i0->orig_resp_flat.isConnected()) throw std::runtime_error("unconnected output: pixel_frontend_c0_i0.orig_resp_flat");
            if (!unit_pixel_frontend_c0_i0->resp.isConnected()) throw std::runtime_error("unconnected output: pixel_frontend_c0_i0.resp");
            if (!unit_pixel_frontend_c1_i0->orig_resp_pqr.isConnected()) throw std::runtime_error("unconnected output: pixel_frontend_c1_i0.orig_resp_pqr");
            if (!unit_pixel_frontend_c1_i0->orig_resp_ich.isConnected()) throw std::runtime_error("unconnected output: pixel_frontend_c1_i0.orig_resp_ich");
            if (!unit_pixel_frontend_c1_i0->orig_resp_flat.isConnected()) throw std::runtime_error("unconnected output: pixel_frontend_c1_i0.orig_resp_flat");
            if (!unit_pixel_frontend_c1_i0->resp.isConnected()) throw std::runtime_error("unconnected output: pixel_frontend_c1_i0.resp");
            if (!unit_line_store_c0_i0->resp_pqr.isConnected()) throw std::runtime_error("unconnected output: line_store_c0_i0.resp_pqr");
            if (!unit_line_store_c0_i0->resp_ich.isConnected()) throw std::runtime_error("unconnected output: line_store_c0_i0.resp_ich");
            if (!unit_line_store_c0_i0->resp_bp.isConnected()) throw std::runtime_error("unconnected output: line_store_c0_i0.resp_bp");
            if (!unit_line_store_c0_i0->resp.isConnected()) throw std::runtime_error("unconnected output: line_store_c0_i0.resp");
            if (!unit_line_store_c1_i0->resp_pqr.isConnected()) throw std::runtime_error("unconnected output: line_store_c1_i0.resp_pqr");
            if (!unit_line_store_c1_i0->resp_ich.isConnected()) throw std::runtime_error("unconnected output: line_store_c1_i0.resp_ich");
            if (!unit_line_store_c1_i0->resp_bp.isConnected()) throw std::runtime_error("unconnected output: line_store_c1_i0.resp_bp");
            if (!unit_line_store_c1_i0->resp.isConnected()) throw std::runtime_error("unconnected output: line_store_c1_i0.resp");
            if (!unit_block_prediction_c0_i0->line_req.isConnected()) throw std::runtime_error("unconnected output: block_prediction_c0_i0.line_req");
            if (!unit_block_prediction_c0_i0->pred_map.isConnected()) throw std::runtime_error("unconnected output: block_prediction_c0_i0.pred_map");
            if (!unit_block_prediction_c0_i0->resp.isConnected()) throw std::runtime_error("unconnected output: block_prediction_c0_i0.resp");
            if (!unit_block_prediction_c1_i0->line_req.isConnected()) throw std::runtime_error("unconnected output: block_prediction_c1_i0.line_req");
            if (!unit_block_prediction_c1_i0->pred_map.isConnected()) throw std::runtime_error("unconnected output: block_prediction_c1_i0.pred_map");
            if (!unit_block_prediction_c1_i0->resp.isConnected()) throw std::runtime_error("unconnected output: block_prediction_c1_i0.resp");
            if (!unit_pqr_c0_i0->line_req.isConnected()) throw std::runtime_error("unconnected output: pqr_c0_i0.line_req");
            if (!unit_pqr_c0_i0->orig_req.isConnected()) throw std::runtime_error("unconnected output: pqr_c0_i0.orig_req");
            if (!unit_pqr_c0_i0->result.isConnected()) throw std::runtime_error("unconnected output: pqr_c0_i0.result");
            if (!unit_pqr_c1_i0->line_req.isConnected()) throw std::runtime_error("unconnected output: pqr_c1_i0.line_req");
            if (!unit_pqr_c1_i0->orig_req.isConnected()) throw std::runtime_error("unconnected output: pqr_c1_i0.orig_req");
            if (!unit_pqr_c1_i0->result.isConnected()) throw std::runtime_error("unconnected output: pqr_c1_i0.result");
            if (!unit_flatness_c0_i0->orig_req.isConnected()) throw std::runtime_error("unconnected output: flatness_c0_i0.orig_req");
            if (!unit_flatness_c0_i0->resp.isConnected()) throw std::runtime_error("unconnected output: flatness_c0_i0.resp");
            if (!unit_flatness_c1_i0->orig_req.isConnected()) throw std::runtime_error("unconnected output: flatness_c1_i0.orig_req");
            if (!unit_flatness_c1_i0->resp.isConnected()) throw std::runtime_error("unconnected output: flatness_c1_i0.resp");
            if (!unit_ich_c0_i0->orig_req.isConnected()) throw std::runtime_error("unconnected output: ich_c0_i0.orig_req");
            if (!unit_ich_c0_i0->line_req.isConnected()) throw std::runtime_error("unconnected output: ich_c0_i0.line_req");
            if (!unit_ich_c0_i0->resp.isConnected()) throw std::runtime_error("unconnected output: ich_c0_i0.resp");
            if (!unit_ich_c1_i0->orig_req.isConnected()) throw std::runtime_error("unconnected output: ich_c1_i0.orig_req");
            if (!unit_ich_c1_i0->line_req.isConnected()) throw std::runtime_error("unconnected output: ich_c1_i0.line_req");
            if (!unit_ich_c1_i0->resp.isConnected()) throw std::runtime_error("unconnected output: ich_c1_i0.resp");
            if (!unit_mode_commit_c0_i0->commit.isConnected()) throw std::runtime_error("unconnected output: mode_commit_c0_i0.commit");
            if (!unit_mode_commit_c0_i0->recon.isConnected()) throw std::runtime_error("unconnected output: mode_commit_c0_i0.recon");
            if (!unit_mode_commit_c0_i0->line_write.isConnected()) throw std::runtime_error("unconnected output: mode_commit_c0_i0.line_write");
            if (!unit_mode_commit_c0_i0->left_recon.isConnected()) throw std::runtime_error("unconnected output: mode_commit_c0_i0.left_recon");
            if (!unit_mode_commit_c0_i0->resp.isConnected()) throw std::runtime_error("unconnected output: mode_commit_c0_i0.resp");
            if (!unit_mode_commit_c1_i0->commit.isConnected()) throw std::runtime_error("unconnected output: mode_commit_c1_i0.commit");
            if (!unit_mode_commit_c1_i0->recon.isConnected()) throw std::runtime_error("unconnected output: mode_commit_c1_i0.recon");
            if (!unit_mode_commit_c1_i0->line_write.isConnected()) throw std::runtime_error("unconnected output: mode_commit_c1_i0.line_write");
            if (!unit_mode_commit_c1_i0->left_recon.isConnected()) throw std::runtime_error("unconnected output: mode_commit_c1_i0.left_recon");
            if (!unit_mode_commit_c1_i0->resp.isConnected()) throw std::runtime_error("unconnected output: mode_commit_c1_i0.resp");
            if (!unit_entropy_c0_i0->syntax.isConnected()) throw std::runtime_error("unconnected output: entropy_c0_i0.syntax");
            if (!unit_entropy_c0_i0->resp.isConnected()) throw std::runtime_error("unconnected output: entropy_c0_i0.resp");
            if (!unit_entropy_c0_i1->syntax.isConnected()) throw std::runtime_error("unconnected output: entropy_c0_i1.syntax");
            if (!unit_entropy_c0_i1->resp.isConnected()) throw std::runtime_error("unconnected output: entropy_c0_i1.resp");
            if (!unit_entropy_c0_i2->syntax.isConnected()) throw std::runtime_error("unconnected output: entropy_c0_i2.syntax");
            if (!unit_entropy_c0_i2->resp.isConnected()) throw std::runtime_error("unconnected output: entropy_c0_i2.resp");
            if (!unit_entropy_c0_i3->syntax.isConnected()) throw std::runtime_error("unconnected output: entropy_c0_i3.syntax");
            if (!unit_entropy_c0_i3->resp.isConnected()) throw std::runtime_error("unconnected output: entropy_c0_i3.resp");
            if (!unit_entropy_c1_i0->syntax.isConnected()) throw std::runtime_error("unconnected output: entropy_c1_i0.syntax");
            if (!unit_entropy_c1_i0->resp.isConnected()) throw std::runtime_error("unconnected output: entropy_c1_i0.resp");
            if (!unit_entropy_c1_i1->syntax.isConnected()) throw std::runtime_error("unconnected output: entropy_c1_i1.syntax");
            if (!unit_entropy_c1_i1->resp.isConnected()) throw std::runtime_error("unconnected output: entropy_c1_i1.resp");
            if (!unit_entropy_c1_i2->syntax.isConnected()) throw std::runtime_error("unconnected output: entropy_c1_i2.syntax");
            if (!unit_entropy_c1_i2->resp.isConnected()) throw std::runtime_error("unconnected output: entropy_c1_i2.resp");
            if (!unit_entropy_c1_i3->syntax.isConnected()) throw std::runtime_error("unconnected output: entropy_c1_i3.syntax");
            if (!unit_entropy_c1_i3->resp.isConnected()) throw std::runtime_error("unconnected output: entropy_c1_i3.resp");
            if (!unit_rate_control_c0_i0->qp.isConnected()) throw std::runtime_error("unconnected output: rate_control_c0_i0.qp");
            if (!unit_rate_control_c0_i0->resp.isConnected()) throw std::runtime_error("unconnected output: rate_control_c0_i0.resp");
            if (!unit_rate_control_c1_i0->qp.isConnected()) throw std::runtime_error("unconnected output: rate_control_c1_i0.qp");
            if (!unit_rate_control_c1_i0->resp.isConnected()) throw std::runtime_error("unconnected output: rate_control_c1_i0.resp");
            if (!unit_substream_mux_c0_i0->chunk.isConnected()) throw std::runtime_error("unconnected output: substream_mux_c0_i0.chunk");
            if (!unit_substream_mux_c0_i0->metadata.isConnected()) throw std::runtime_error("unconnected output: substream_mux_c0_i0.metadata");
            if (!unit_substream_mux_c0_i0->resp.isConnected()) throw std::runtime_error("unconnected output: substream_mux_c0_i0.resp");
            if (!unit_substream_mux_c1_i0->chunk.isConnected()) throw std::runtime_error("unconnected output: substream_mux_c1_i0.chunk");
            if (!unit_substream_mux_c1_i0->metadata.isConnected()) throw std::runtime_error("unconnected output: substream_mux_c1_i0.metadata");
            if (!unit_substream_mux_c1_i0->resp.isConnected()) throw std::runtime_error("unconnected output: substream_mux_c1_i0.resp");
            if (!unit_slice_output_c0_i0->status.isConnected()) throw std::runtime_error("unconnected output: slice_output_c0_i0.status");
            if (!unit_slice_output_c0_i0->resp.isConnected()) throw std::runtime_error("unconnected output: slice_output_c0_i0.resp");
            if (!unit_slice_output_c1_i0->status.isConnected()) throw std::runtime_error("unconnected output: slice_output_c1_i0.status");
            if (!unit_slice_output_c1_i0->resp.isConnected()) throw std::runtime_error("unconnected output: slice_output_c1_i0.resp");
            unit_config->reset();
            unit_frame_input->reset();
            unit_frame_output->reset();
            unit_slice_ctrl_c0_i0->reset();
            unit_slice_ctrl_c1_i0->reset();
            unit_pixel_frontend_c0_i0->reset();
            unit_pixel_frontend_c1_i0->reset();
            unit_line_store_c0_i0->reset();
            unit_line_store_c1_i0->reset();
            unit_block_prediction_c0_i0->reset();
            unit_block_prediction_c1_i0->reset();
            unit_pqr_c0_i0->reset();
            unit_pqr_c1_i0->reset();
            unit_flatness_c0_i0->reset();
            unit_flatness_c1_i0->reset();
            unit_ich_c0_i0->reset();
            unit_ich_c1_i0->reset();
            unit_mode_commit_c0_i0->reset();
            unit_mode_commit_c1_i0->reset();
            unit_entropy_c0_i0->reset();
            unit_entropy_c0_i1->reset();
            unit_entropy_c0_i2->reset();
            unit_entropy_c0_i3->reset();
            unit_entropy_c1_i0->reset();
            unit_entropy_c1_i1->reset();
            unit_entropy_c1_i2->reset();
            unit_entropy_c1_i3->reset();
            unit_rate_control_c0_i0->reset();
            unit_rate_control_c1_i0->reset();
            unit_substream_mux_c0_i0->reset();
            unit_substream_mux_c1_i0->reset();
            unit_slice_output_c0_i0->reset();
            unit_slice_output_c1_i0->reset();
        })
        .onPostRun([](chronon::SimulationApp::Result& result) {
            std::ofstream output("yaml-structure-runtime.json");
            output << "{\n  \"status\": \"" << (result.cycles_executed > 0 ? "PASS" : "FAIL")
                   << "\",\n  \"scope\": \"STRUCTURE_ONLY\","
                   << "\n  \"units_created\": " << result.units_created
                   << ",\n  \"ports_registered\": " << result.ports_registered
                   << ",\n  \"connections_made\": " << result.connections_made
                   << ",\n  \"cycles_executed\": " << result.cycles_executed
                   << ",\n  \"exit_code\": " << result.exit_code << "\n}\n";
            if (!result.cycles_executed) throw std::runtime_error("YAML structure smoke executed zero cycles");
        })
        .run(argc, argv);
}
