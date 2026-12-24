import dsce_dsce_frame_package::*;
module probe(input logic clk,rst_n,pixel_vld,ready,input logic [7:0] sample,
    output logic pixel_rdy,valid,done,failed,output logic [63:0] data,
    output logic [7:0] keep,last, output int stage, output logic waiting, output int prev_reads, flat_reads, ich_busy, flat_busy);
pixel_sample_st pixel;
chunk_st beat;
status_st status;
always_comb begin
    pixel='0;
    pixel.sample=16'(sample);
end
dsce_frame_synth_top u(.clk,.rst_n,.pixel_in_vld(pixel_vld),.pixel_in_data(pixel),.pixel_in_rdy(pixel_rdy),
    .config_write_vld(1'b0),.config_write_data('0),.config_write_rdy(),
    .dsc_out_vld(valid),.dsc_out_rdy(ready),.dsc_out_data(beat),
    .frame_status_vld(done),.frame_status_data(status),.frame_status_rdy(1'b1),
    .slice_status_c0_vld(),.slice_status_c0_data(),.slice_status_c0_rdy(1'b1),
    .slice_status_c1_vld(),.slice_status_c1_data(),.slice_status_c1_rdy(1'b1));
// Tap reuse assumes row-major samples and three ordered components.
// Check the accepted transactions, including the two-pixel final group.
int accepted, tap_reads;
always_ff @(posedge clk) begin
    if (!rst_n) begin
        accepted <= 0;
        tap_reads <= 0;
    end else begin
        if (u.dut.pqr_request_0__channel.vld && u.dut.pqr_request_0__channel.rdy) begin
`ifdef DSCE_VECTOR_PQR
            assert (u.dut.pqr_request_0__channel.data.unit == 0);
            assert (u.dut.pqr_request_0__channel.data.sample == 0);
            assert (int'(u.dut.pqr_request_0__channel.data.hpos) == (accepted % 107)*3);
            assert (int'(u.dut.pqr_request_0__channel.data.vpos) == accepted / 107);
`else
            assert (int'(u.dut.pqr_request_0__channel.data.unit) == accepted % 3);
            assert (int'(u.dut.pqr_request_0__channel.data.hpos) == accepted / 3 % 320);
            assert (int'(u.dut.pqr_request_0__channel.data.vpos) == accepted / 960);
            assert (int'(u.dut.pqr_request_0__channel.data.sample) == accepted / 3 % 320 % 3);
`endif
            accepted <= accepted + 1;
        end
        if (u.dut.line_req_0.vld && u.dut.line_req_0.rdy && u.dut.line_req_0.data.tag == 1)
            tap_reads <= tap_reads + 1;
        if (done) begin
`ifdef DSCE_VECTOR_PQR
            assert (accepted == 107*8);
            assert (tap_reads == 8*(6+106*3));
`else
            assert (accepted == 320*8*3);
`ifdef DSCE_PQR_TAPS
            assert (tap_reads == 8*3*(6+106*3));
`else
            assert (tap_reads == 320*8*3*6);
`endif
`endif
        end
    end
end
assign stage=u.dut.slice_ctrl_c0_i0.stage;
assign waiting=u.dut.slice_ctrl_c0_i0.waiting;
assign data=beat.data;
assign keep=beat.byte_enable;
assign last=beat.last;
assign failed=status.error!=0 || status.done==0;
always_ff @(posedge clk)
    if(!rst_n) begin
        prev_reads<=0; flat_reads<=0; ich_busy<=0; flat_busy<=0;
    end else begin
        if(u.dut.line_req_1.vld && u.dut.line_req_1.rdy &&
           u.dut.line_req_1.data.tag==1) prev_reads<=prev_reads+1;
        if(u.dut.orig_req_2.vld && u.dut.orig_req_2.rdy)
            flat_reads<=flat_reads+1;
        if(!u.dut.cmd_ich_0__channel.rdy) ich_busy<=ich_busy+1;
        if(u.dut.flatness_c0_i0.flat_active) flat_busy<=flat_busy+1;
    end

// Compare streams independently since their relative timing changes.
integer ich_fd, bp_fd, bp_reads, orig_reads;
`ifdef DSCE_OVERLAP_PQR
integer join_fd, pqr_tail, flat_wait, flat_issue;
`endif
string trace_prefix;
initial if ($value$plusargs("trace=%s", trace_prefix)) begin
    ich_fd = $fopen({trace_prefix,".ich"}, "w");
    bp_fd = $fopen({trace_prefix,".bp"}, "w");
`ifdef DSCE_OVERLAP_PQR
    join_fd = $fopen({trace_prefix,".join"}, "w");
    assert (join_fd != 0);
`endif
    assert (ich_fd != 0 && bp_fd != 0);
end
`ifdef DSCE_OVERLAP_PQR
// Count exposed PQR stalls at the selected barrier.
always @(posedge clk) begin
    if (!rst_n) begin
        pqr_tail <= 0;
        flat_wait <= 0;
        flat_issue <= 0;
    end else if (done && join_fd != 0) begin
        $fdisplay(join_fd,"%0d,%0d,%0d",pqr_tail,flat_issue,flat_wait);
`ifdef DSCE_EARLY_FLAT
    end else if (stage == 11 && u.dut.slice_ctrl_c0_i0.pqr_active) begin
        assert (!waiting && !u.dut.slice_ctrl_c0_i0.command_pending);
        pqr_tail <= pqr_tail + 1;
    end else if (stage == 10) begin
        if (waiting) flat_wait <= flat_wait + 1;
        else flat_issue <= flat_issue + 1;
`else
    end else if (stage == 10) begin
        if (waiting) flat_wait <= flat_wait + 1;
        else if (!u.dut.slice_ctrl_c0_i0.command_pending && u.dut.slice_ctrl_c0_i0.pqr_active)
            pqr_tail <= pqr_tail + 1;
        else flat_issue <= flat_issue + 1;
`endif
    end
end
`endif
final begin
`ifdef DSCE_OVERLAP_PQR
    if (join_fd != 0) $fclose(join_fd);
`endif
    if (ich_fd != 0) $fclose(ich_fd);
    if (bp_fd != 0) $fclose(bp_fd);
end
always @(posedge clk) begin
    if (!rst_n) begin
        bp_reads <= 0;
        orig_reads <= 0;
    end else begin
        if (ich_fd != 0 && u.dut.resp_4__channel.vld && u.dut.resp_4__channel.rdy)
            $fdisplay(ich_fd,"%h",u.dut.resp_4__channel.data);
        if (bp_fd != 0 && u.dut.pred_map_0.vld && u.dut.pred_map_0.rdy &&
            u.dut.slice_ctrl_c0_i0.vpos < 7)
            $fdisplay(bp_fd,"%h",u.dut.pred_map_0.data);
        if (u.dut.orig_req_1.vld && u.dut.orig_req_1.rdy)
            orig_reads <= orig_reads + 1;
        if (u.dut.line_req_2.vld && u.dut.line_req_2.rdy) begin
`ifdef DSCE_BP_PIPE
`ifdef DSCE_BP_TUPLE
            assert (u.dut.line_req_2.data.component == 0);
            assert (int'(u.dut.line_req_2.data.address) == 5 + bp_reads % 320);
`else
            assert (int'(u.dut.line_req_2.data.component) == bp_reads % 3);
            assert (int'(u.dut.line_req_2.data.address) == 5 + bp_reads / 3 % 320);
`endif
`endif
            bp_reads <= bp_reads + 1;
        end
        if (done) begin
`ifdef DSCE_BP_PIPE
`ifdef DSCE_BP_TUPLE
            assert (bp_reads == 7*320);
`else
            assert (bp_reads == 7*320*3);
`endif
`endif
`ifdef DSCE_ICH_PIPE
            assert (orig_reads == 8*320);
`endif
        end
    end
end

// Compare successful decisions separately from transient "not ready" replies.
integer mode_fd, poll_fd, retries, held, decisions;
initial if ($value$plusargs("trace=%s", trace_prefix)) begin
    mode_fd = $fopen({trace_prefix,".mode"}, "w");
    poll_fd = $fopen({trace_prefix,".poll"}, "w");
    assert (mode_fd != 0 && poll_fd != 0);
end
final begin
    if (mode_fd != 0) $fclose(mode_fd);
    if (poll_fd != 0) $fclose(poll_fd);
end
always @(posedge clk) begin
    if (!rst_n) begin
        retries <= 0;
        held <= 0;
        decisions <= 0;
    end else begin
        if (u.dut.cmd_mode_commit_0__channel.vld && !u.dut.cmd_mode_commit_0__channel.rdy &&
            u.dut.cmd_mode_commit_0__channel.data.opcode == 2)
            held <= held + 1;
        if (u.dut.resp_5__channel.vld && u.dut.resp_5__channel.rdy &&
            u.dut.resp_5__channel.data.opcode == 2) begin
            if (u.dut.resp_5__channel.data.status == 1)
                retries <= retries + 1;
            else begin
                decisions <= decisions + 1;
                if (mode_fd != 0) $fdisplay(mode_fd,"%h",u.dut.resp_5__channel.data);
            end
        end
        if (done) begin
            assert (decisions == 107*8);
`ifdef DSCE_MODE_WAIT
            assert (retries == 0);
`endif
            if (poll_fd != 0) $fdisplay(poll_fd,"%0d,%0d,%0d",decisions,retries,held);
        end
    end
end

// Measure accepted results within groups separately from inter-group gaps.
integer pqr_fd, ii_fd, stamp, first_req, first_result, last_result, produced;
integer gaps, gap_cycles, result_stalls, orig_count, source_wait;
initial if ($value$plusargs("trace=%s", trace_prefix)) begin
    pqr_fd = $fopen({trace_prefix,".pqr"}, "w");
    ii_fd = $fopen({trace_prefix,".ii"}, "w");
    assert (pqr_fd != 0 && ii_fd != 0);
end
final begin
    if (pqr_fd != 0) $fclose(pqr_fd);
    if (ii_fd != 0) $fclose(ii_fd);
end
always @(posedge clk) begin
    if (!rst_n) begin
        stamp <= 0;
        first_req <= -1;
        first_result <= 0;
        last_result <= 0;
        produced <= 0;
        gap_cycles <= 0;
        gaps <= 0;
        result_stalls <= 0;
        orig_count <= 0;
        source_wait <= 0;
    end else begin
        stamp <= stamp + 1;
        if (u.dut.orig_req_0.vld && u.dut.orig_req_0.rdy) orig_count <= orig_count+1;
        if (u.dut.pqr_request_0__channel.rdy && !u.dut.pqr_request_0__channel.vld)
            source_wait <= source_wait+1;
        if (u.dut.pqr_request_0__channel.vld && u.dut.pqr_request_0__channel.rdy && first_req < 0)
            first_req <= stamp;
        if (u.dut.result_0.vld && !u.dut.result_0.rdy) result_stalls <= result_stalls+1;
        if (u.dut.result_0.vld && u.dut.result_0.rdy) begin
            if (pqr_fd != 0) $fdisplay(pqr_fd,"%h",u.dut.result_0.data);
            if (produced == 0) first_result <= stamp;
            if (produced % 960 % 9 != 0) begin
                gaps <= gaps+1;
                gap_cycles <= gap_cycles + stamp - last_result;
            end
            last_result <= stamp;
            produced <= produced+1;
        end
        if (done) begin
`ifdef DSCE_VECTOR_PQR
            assert (produced == 7680 && orig_count == 2560 && gaps == 6824);
`else
            assert (produced == 7680 && orig_count == produced && gaps == 6824);
`endif
            if (ii_fd != 0) $fdisplay(ii_fd,"%0d,%0d,%0d,%0d,%0d,%0d,%0d",
                produced,first_result-first_req,last_result-first_result,gaps,gap_cycles,result_stalls,source_wait);
        end
    end
end
`include "tests/window/group_trace.svh"
endmodule
