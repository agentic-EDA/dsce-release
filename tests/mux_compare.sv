// Differential stress for same-tick syntax intake, error priority and partial
// refills. Mix legal groups and directed overlong elements with backpressure.
module mux_compare;
  import dsce_dsce_frame_package::*;
  import dsce_case_config_pkg::*;
  bit clk, rst_n;
  rdy_vld_if #(module_command_st) cmd(), old_cmd();
  rdy_vld_if #(module_response_st) resp(), old_resp();
  rdy_vld_if #(syntax_element_st) syn[4](), old_syn[4]();
  rdy_vld_if #(chunk_st) chunk(), old_chunk();
  rdy_vld_if #(chunk_metadata_st) meta(), old_meta();
  dsce_substream_mux dut(syn[0],syn[1],syn[2],syn[3],chunk,meta,cmd,resp,clk,rst_n);
  dsce_substream_mux_old ref0(old_syn[0],old_syn[1],old_syn[2],old_syn[3],
                              old_chunk,old_meta,old_cmd,old_resp,clk,rst_n);
  assign old_cmd.data=cmd.data;
  assign old_cmd.vld=cmd.vld;
  assign old_resp.rdy=resp.rdy;
  assign old_chunk.rdy=chunk.rdy;
  assign old_meta.rdy=meta.rdy;
  syntax_element_st stimulus[4];
  bit send;
  int cycles, overflow, underflow, passed, beats, retries;
  for (genvar i=0; i<4; ++i) begin : lane
    assign syn[i].vld=send && i<MUX_NUM_SSPS;
    assign syn[i].data=stimulus[i];
    assign old_syn[i].vld=syn[i].vld;
    assign old_syn[i].data=syn[i].data;
    always @(posedge clk)
      if (rst_n && (syn[i].rdy!==old_syn[i].rdy ||
          dut.mux_shifter_fullness[i]!==ref0.mux_shifter_fullness[i] ||
          dut.mux_balance_fullness[i]!==ref0.mux_balance_fullness[i] ||
          dut.mux_se_size_fullness[i]!==ref0.mux_se_size_fullness[i]))
        $fatal(1,"lane %0d cycle %0d",i,cycles);
  end

  task automatic tick(input int op, group_id, count);
    bit accepted;
    cmd.data='0;
    cmd.data.opcode=8'(op);
    cmd.data.group_id=16'(group_id);
    cmd.data.arg0=group_id;
    cmd.data.arg1=SLICE_IO_CHUNK_SIZE;
    cmd.vld=op!=0;
    send=count>=0;
    for(int i=0; i<4; ++i) begin
      stimulus[i]='0;
      stimulus[i].ssp=8'(i);
      stimulus[i].nbits=count==0 ? 8'($urandom_range(32)) : 8'hff;
      stimulus[i].data=count==0 ? $urandom : count;
    end
    do begin
      resp.rdy=$urandom_range(4)!=0;
      chunk.rdy=$urandom_range(4)!=0;
      meta.rdy=$urandom_range(4)!=0;
      #1;
      if (rst_n && (cmd.rdy!==old_cmd.rdy || resp.vld!==old_resp.vld ||
          (resp.vld && resp.data!==old_resp.data) || chunk.vld!==old_chunk.vld ||
          (chunk.vld && chunk.data!==old_chunk.data) || meta.vld!==old_meta.vld ||
          (meta.vld && meta.data!==old_meta.data) ||
          dut.mux_postmux_numbits!==ref0.mux_postmux_numbits ||
          int'(dut.mux_error)!==ref0.mux_error))
        $fatal(1,"cycle %0d op %0d",cycles,op);
      if (resp.vld && resp.rdy) case(resp.data.status)
        8'hfd: ++overflow;
        8'hfc: ++underflow;
        8'h01: ++retries;
        0: if (resp.data.opcode==3) ++passed;
        default: ;
      endcase
      if (chunk.vld && chunk.rdy) ++beats;
      accepted=!cmd.vld || cmd.rdy;
      if (++cycles>200000) $fatal(1,"timeout");
      clk=1; #1; clk=0;
      send=0;
    end while (!accepted);
  endtask

  initial begin
    for (int batch=0;batch<20;batch++) begin
      rst_n=0; tick(0,0,-1); rst_n=1;
      for(int g=0;g<410;g++) begin
        int count;
        count=batch%2==0 ? 1 : $urandom_range(5,1);
        tick(2,g,-1);
        repeat(count) tick(0,g,0);
        if(g%31==0) tick(3,g,count+1);
        tick(3,g,count);
        if(batch%3==0) tick(4,g,-1);
      end
      repeat(100) tick(4,0,-1);
      for(int y=0;y<SLICE_IO_SLICE_HEIGHT;y++) tick(5,y,-1);
      tick(6,0,-1);
      tick(2,0,-1);
    end
    if (!(overflow>0 && underflow>0 && passed>0 && beats>0 && retries>0))
      $fatal(1,"missing coverage");
    $display("PASS cycles=%0d groups=%0d overflow=%0d underflow=%0d retries=%0d beats=%0d",
             cycles,passed,overflow,underflow,retries,beats);
    $finish;
  end
endmodule
