// Atomic broadcast: every destination accepts the same transaction once.
always_comb begin
    in.rdy = out_0_pqr_result_if.rdy && out_1_pqr_result_if.rdy && out_2_pqr_result_if.rdy && out_3_pqr_result_if.rdy && out_4_pqr_result_if.rdy;
    out_0_pqr_result_if.vld = in.vld && in.rdy;
    out_0_pqr_result_if.data = in.data;
    out_1_pqr_result_if.vld = in.vld && in.rdy;
    out_1_pqr_result_if.data = in.data;
    out_2_pqr_result_if.vld = in.vld && in.rdy;
    out_2_pqr_result_if.data = in.data;
    out_3_pqr_result_if.vld = in.vld && in.rdy;
    out_3_pqr_result_if.data = in.data;
    out_4_pqr_result_if.vld = in.vld && in.rdy;
    out_4_pqr_result_if.data = in.data;
end
