// Compare each ordered stream independently. Group issue changes their
// interleaving, but must not alter the transactions within any stream.
`define TRACE_GROUP(port, name) \
    integer name; \
    initial if ($value$plusargs("trace=%s", trace_prefix)) begin \
        name = $fopen({trace_prefix,".",`"name`"}, "w"); \
        assert (name != 0); \
    end \
    always @(posedge clk) if (rst_n && name != 0 && u.dut.port.vld && u.dut.port.rdy) \
        $fdisplay(name,"%h",u.dut.port.data); \
    final if (name != 0) $fclose(name);
`TRACE_GROUP(resp_3,flat_rsp)
`TRACE_GROUP(line_write_0,writes)
`TRACE_GROUP(left_recon_0,left)
`TRACE_GROUP(cmd_rate_control_0__channel,rate)
`TRACE_GROUP(syntax_0__channel,stream0)
`TRACE_GROUP(syntax_1__channel,stream1)
`TRACE_GROUP(syntax_2__channel,stream2)
`undef TRACE_GROUP

// Measure first accepted PQR request to the next group's first request.
// Separate cadence within each row from row transitions and tail groups.
integer cadence_fd, group_start;
initial if ($value$plusargs("trace=%s", trace_prefix)) begin
    cadence_fd = $fopen({trace_prefix,".groups"}, "w");
    assert (cadence_fd != 0);
end
final if (cadence_fd != 0) $fclose(cadence_fd);
always @(posedge clk) begin
    if (!rst_n) group_start <= 0;
    else if (u.dut.pqr_request_0__channel.vld && u.dut.pqr_request_0__channel.rdy &&
             u.dut.pqr_request_0__channel.data.unit == 0 &&
             u.dut.pqr_request_0__channel.data.sample == 0) begin
        if (cadence_fd != 0 && u.dut.pqr_request_0__channel.data.hpos != 0)
            $fdisplay(cadence_fd,"%0d",stamp-group_start);
        group_start <= stamp;
    end
end
