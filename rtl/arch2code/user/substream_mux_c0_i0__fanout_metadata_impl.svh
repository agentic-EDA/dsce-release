// Atomic broadcast: every destination accepts the same transaction once.
always_comb begin
    in.rdy = out_0_chunk_metadata_if.rdy && out_1_chunk_metadata_if.rdy;
    out_0_chunk_metadata_if.vld = in.vld && in.rdy;
    out_0_chunk_metadata_if.data = in.data;
    out_1_chunk_metadata_if.vld = in.vld && in.rdy;
    out_1_chunk_metadata_if.data = in.data;
end
