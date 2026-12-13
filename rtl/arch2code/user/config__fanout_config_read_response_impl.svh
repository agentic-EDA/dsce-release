// Atomic broadcast: every destination accepts the same transaction once.
always_comb begin
    in.rdy = out_0_config_word_if.rdy && out_1_config_word_if.rdy && out_2_config_word_if.rdy && out_3_config_word_if.rdy;
    out_0_config_word_if.vld = in.vld && in.rdy;
    out_0_config_word_if.data = in.data;
    out_1_config_word_if.vld = in.vld && in.rdy;
    out_1_config_word_if.data = in.data;
    out_2_config_word_if.vld = in.vld && in.rdy;
    out_2_config_word_if.data = in.data;
    out_3_config_word_if.vld = in.vld && in.rdy;
    out_3_config_word_if.data = in.data;
end
