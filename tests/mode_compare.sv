// Compare the last PQR bypass with the original per-slot selection. Include
// repeated unit/sample and pixel addresses to exercise last-writer priority.
module mode_compare;
  import dsce_dsce_frame_package::*;
  import dsce_case_config_pkg::*;
  bit clk, rst_n;
  rdy_vld_if #(module_command_st) c(), d();
  rdy_vld_if #(module_response_st) r(), s();
  rdy_vld_if #(pqr_result_st) p(), q();
  rdy_vld_if #(mode_commit_st) a(), b();
  rdy_vld_if #(recon_sample_st) v(), w();
  rdy_vld_if #(line_write_st) x(), y();
  rdy_vld_if #(left_recon_st) l(), m();
  dsce_mode_commit dut(p,a,v,x,l,c,r,clk,rst_n);
  dsce_mode_commit_old ref0(q,b,w,y,m,d,s,clk,rst_n);
  assign d.data = c.data;
  assign d.vld = c.vld;
  assign q.data = p.data;
  assign q.vld = p.vld;
  assign s.rdy = r.rdy;
  assign b.rdy = a.rdy;
  assign w.rdy = v.rdy;
  assign y.rdy = x.rdy;
  assign m.rdy = l.rdy;
  int cycles, simultaneous, commits, stalled, retries;
  task automatic tick;
    r.rdy = $urandom_range(3) != 0;
    a.rdy = $urandom_range(3) != 0;
    v.rdy = $urandom_range(3) != 0;
    x.rdy = $urandom_range(3) != 0;
    l.rdy = $urandom_range(3) != 0;
    #1;
    if (rst_n) begin
      if ({c.rdy,p.rdy,a.vld,v.vld,x.vld,l.vld,r.vld} !==
          {d.rdy,q.rdy,b.vld,w.vld,y.vld,m.vld,s.vld} ||
          (a.vld && a.data !== b.data) || (v.vld && v.data !== w.data) ||
          (x.vld && x.data !== y.data) || (l.vld && l.data !== m.data) ||
          (r.vld && r.data !== s.data)) $fatal(1,"interface at %0d",cycles);
      if (a.vld && a.rdy) commits++;
      if (r.vld && !r.rdy) stalled++;
      if (c.vld && c.rdy && c.data.opcode == 2) begin
        if (r.data.status != 0) retries++;
        else if (p.vld && p.rdy) simultaneous++;
      end
      if (p.vld && !p.rdy || c.vld && !c.rdy) $fatal(1,"unexpected stall");
    end
    clk = 1; #1; clk = 0; #1;
    if (rst_n) for (int u=0; u<4; u++)
      if ({dut.mc_group_residual[u],dut.mc_group_midpoint[u],dut.mc_group_max_error[u],
           dut.mc_group_max_mid_error[u],dut.mc_group_max_ich_error[u],dut.mc_left_values[u]} !==
          {ref0.mc_group_residual[u],ref0.mc_group_midpoint[u],ref0.mc_group_max_error[u],
           ref0.mc_group_max_mid_error[u],ref0.mc_group_max_ich_error[u],ref0.mc_left_values[u]})
        $fatal(1,"group state %0d unit %0d",cycles,u);
    if (++cycles > 300000) $fatal(1,"timeout");
  endtask

  task automatic command(input int op, count);
    while (!c.rdy) tick();
    c.vld = 1;
    c.data.opcode = 8'(op);
    c.data.arg0 = op==2 ? 2 : $urandom_range(2);
    c.data.arg1 = op==2 ? $urandom_range(14) : $urandom_range(255);
    c.data.arg2 = op==2 ? $urandom_range(14) : $urandom_range(255);
    c.data.arg3 = count;
    tick();
    c.vld = 0;
    p.vld = 0;
    while (!c.rdy) tick();
  endtask

  initial begin
    c.vld=0; p.vld=0; c.data='0; p.data='0;
    tick(); rst_n=1;
    for (int g=0; g<2400; g++) begin
      int n, samples, slot;
      samples = g%3+1;
      n = MODE_COMMIT_UNITS_PER_GROUP*samples;
      c.data.group_id=16'(g);
      command(6,0); command(7,0); command(8,0);
      for (int i=0; i<n; i++) begin
        slot = (g%5==0 && i==n-1) ? 0 : i;
        p.data.unit = 8'(slot % MODE_COMMIT_UNITS_PER_GROUP);
        p.data.sample = 8'(slot / MODE_COMMIT_UNITS_PER_GROUP);
        p.data.hpos = 16'(p.data.sample);
        p.data.normal_residual = $urandom;
        p.data.original = $urandom;
        p.data.normal_recon = $urandom;
        p.data.midpoint_recon = $urandom;
        p.vld = 1;
        if (g%7==0 && i==0) command(2,samples);
        else if (i<n-1 || g%2==0) begin tick(); p.vld=0; end
      end
      command(2,samples);
      command(3,0);
    end
    if (commits!=2400 || simultaneous==0 || stalled==0 || retries==0) $fatal(1,"coverage");
    $display("PASS cycles=%0d commits=%0d simultaneous=%0d stalled=%0d retries=%0d",
             cycles,commits,simultaneous,stalled,retries);
    $finish;
  end
endmodule
