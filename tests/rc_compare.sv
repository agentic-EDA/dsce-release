// Cycle-by-cycle differential against a saved implementation. Random inputs
// include malformed commands and stalls to stress state and event packing.
// This is a differential stress test, not a source protocol compliance test.
module rc_compare;
  import dsce_dsce_frame_package::*;
  bit clk, rst_n;
  rdy_vld_if #(module_command_st) c(), d();
  rdy_vld_if #(module_response_st) r(), s();
  rdy_vld_if #(qp_broadcast_st) q(), t();
  dsce_rate_control dut(q,c,r,clk,rst_n);
  dsce_rate_control_old ref0(t,d,s,clk,rst_n);
  assign d.data=c.data;
  assign d.vld=c.vld;
  assign s.rdy=r.rdy;
  assign t.rdy=q.rdy;
  int accepted=0,events=0,multi=0,invalid=0;
`ifdef DSCE_COMPACT_LINE_STORE
  longint updates=0;
  int slices=0;
`endif
  initial begin
    c.vld=0; c.data='0; r.rdy=1; q.rdy=1;
    #1;clk=1;#1;clk=0;
    for(int i=0;i<120000;i++) begin
      rst_n=(i%19001!=0);
      c.vld=($urandom_range(9)!=0);
      r.rdy=($urandom_range(7)!=0);
      q.rdy=($urandom_range(5)!=0);
      c.data.group_id=i%1024;
      c.data.arg0=$urandom_range(3);
      c.data.arg1=$urandom_range(1,3);
      c.data.arg2=$urandom;
      c.data.arg3=$urandom;
      case ($urandom_range(19))
        0,1,2,3,4: c.data.opcode=4;
        5,6: begin c.data.opcode=2; c.data.arg0=$urandom_range(45); end
        7: begin c.data.opcode=5;c.data.arg0=$urandom;c.data.arg1=$urandom;end
        8: c.data.opcode=7;
        9: c.data.opcode=8;
        10: c.data.opcode=9;
        11: begin c.data.opcode=3;c.data.arg1=($urandom_range(1)==0)?0:32'hffffffff;end
        default:c.data.opcode=3;
      endcase
      if(dut.rc_event_count>=30)c.data.opcode=4;
`ifdef DSCE_COMPACT_LINE_STORE
      if (!rst_n) updates=dut.RC_GROUPS;
      if (updates==dut.RC_GROUPS) begin c.data.opcode=1; c.vld=1; end
`else
      if(i%4600==0)begin c.data.opcode=1; c.vld=1;end
`endif
      #1;
      if ({c.rdy,r.vld,q.vld}!=={d.rdy,s.vld,t.vld} || (r.vld && r.data!==s.data) ||
          (q.vld && q.data!==t.data)) $fatal(1,"interface %d",i);
      if (dut.rc_command_accept) begin
        accepted++;
`ifdef DSCE_COMPACT_LINE_STORE
        if (rst_n && c.data.opcode==1) updates=0;
        if (rst_n && c.data.opcode==3) begin
          updates++;
          if (updates==dut.RC_GROUPS) slices++;
        end
`endif
        if(c.data.opcode==3 && r.data.status!=0) invalid++;
        if(dut.rc_new_event_count>1)multi++;
        if(dut.rc_new_event_count!==ref0.rc_new_event_count) $fatal(1,"count %d",i);
        for(int k=0;k<dut.rc_new_event_count;k++) begin
          events++;
          if(dut.rc_new_event_value[k]!==ref0.rc_new_event_value[k] ||
             dut.rc_new_event_type[k]!==ref0.rc_new_event_type[k]) $fatal(1,"event %d",i);
        end
      end
      clk=1;#1;clk=0;
      if ({int'(dut.rc_current_scale),int'(dut.rc_scale_adjust_counter),
        dut.rc_event_count,dut.rc_buffer_fullness,dut.rc_pixel_count,dut.rc_num_bits_chunk,
        dut.rc_xform_offset,dut.rc_throttle_frac,dut.rc_chunk_count,dut.rc_chunk_pixel_times,
        dut.rc_prev_range,dut.rc_st_qp,dut.rc_prev_qp,dut.rc_bits_clamped} !==
        {int'(ref0.rc_current_scale),int'(ref0.rc_scale_adjust_counter),
        ref0.rc_event_count,ref0.rc_buffer_fullness,ref0.rc_pixel_count,ref0.rc_num_bits_chunk,
        ref0.rc_xform_offset,ref0.rc_throttle_frac,ref0.rc_chunk_count,ref0.rc_chunk_pixel_times,
        ref0.rc_prev_range,ref0.rc_st_qp,ref0.rc_prev_qp,ref0.rc_bits_clamped})
        $fatal(1,"state %d",i);
    end
`ifdef DSCE_COMPACT_LINE_STORE
    if (slices==0) $fatal(1,"slice boundary not reached");
    $display("PASS accepted=%d events=%d multi=%d invalid=%d slices=%d",accepted,events,multi,invalid,slices);
`else
    $display("PASS accepted=%d events=%d multi=%d invalid=%d",accepted,events,multi,invalid);
`endif
    $finish;
  end
endmodule
