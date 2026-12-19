"""Check the predictor split, signed midpoint remainder and parallel priorities."""
from pathlib import Path
import unittest

if __package__:
    from .test_lookup_rate import RTL, fragment, simulate
else:
    from test_lookup_rate import RTL, fragment, simulate


class Datapath(unittest.TestCase):
    def test_predictor_and_midpoint(self):
        leaves = (RTL.parents[1] / "direct_leaves.sv").read_text()
        pqr = (RTL / "pqr_impl.svh").read_text()
        simulate(fragment(leaves, "module dsce_find_midpoint_direct", "module dsce_pqr_reconstruct_direct")
                 + "\nmodule tb;\n" + fragment(pqr, "function automatic int signed pqr_filter", "endfunction")
                 + """endfunction
    logic [31:0] taps [0:5];
    logic [31:0] a, block_sample, pos, pred, q, depth, r0, r1;
    wire [31:0] p, staged, mid;
    wire [31:0] f [1:4];
    for (genvar i=1; i<=4; i++)
        assign f[i] = pqr_filter(taps[i-1],taps[i],taps[i+1],q[7:0]);
    dsce_sample_predict_direct raw(taps[0],taps[1],taps[2],taps[3],taps[4],taps[5],
        a,block_sample,pos,pred,q,depth,r0,r1,p);
    dsce_sample_predict_direct #(.FILTERED(1)) split(taps[0],f[1],f[2],f[3],f[4],taps[5],
        a,block_sample,pos,pred,q,depth,r0,r1,staged);
    dsce_find_midpoint_direct midpoint(depth,a,q,mid);
    int signed expected;
    initial begin
        for (int n=0; n<10000; ++n) begin
            q=n%17; depth=8+n%9;
            for (int i=0; i<6; ++i) taps[i]=$urandom;
            a=n%13 ? $urandom : 32'h80000000;
            pos=(n/17)%48; pred=(n/7)%4;
            r0=$urandom; r1=$urandom; block_sample=$urandom;
            #1;
            expected=(1 <<< depth)/2 + ($signed(a) % (32'sd1 <<< q));
            if (mid !== expected) $fatal(1, "midpoint q=%0d x=%0d",q,$signed(a));
            if (p !== staged) $fatal(1, "filter n=%0d",n);
        end
        $finish;
    end
endmodule
""")

    def test_parallel_selection(self):
        bp = (RTL / "block_prediction_impl.svh").read_text()
        mc = (RTL / "mode_commit_impl.svh").read_text()
        ich = (RTL / "ich_impl.svh").read_text()
        simulate("""
module tb;
    localparam int ICH_SIZE=32, ICH_RESERVED=25, ICH_NUM_COMPONENTS=3;
    logic ich_is_first;
    logic [31:0] ich_w_valid, mask;
    logic [31:0] ich_w_hist [0:3][0:31], ich_curr [0:3][0:2];
    struct packed {integer arg3;} ich_request;
    integer bp_sads [0:12], min_pred, cv, best, winner, found, limit, value;
""" + fragment(mc, "function automatic integer mc_ceil_log2", "function automatic integer mc_residual_size")
    + fragment(ich, "function automatic logic [ICH_SIZE-1:0] ich_shift_mask", "// Single-tick") + """
    initial begin
        for (int n=0; n<2048; n++) begin
            value=n<33 ? (32'h1<<n) : $urandom;
            best=0;
            for (int i=0; i<32; i++) if (value[i]) best=i+1;
            if (mc_ceil_log2(value)!==best) $fatal(1, "bit length");
            for (int i=0; i<10; i++) bp_sads[i]=$urandom_range(7);
            winner=0;
            for (int i=2; i<=9; i++) if (bp_sads[i]<bp_sads[winner]) winner=i;
""" + fragment(bp, "    min_pred = 0;", "    bp_count_next = bp_count;").replace("automatic logic wins;", "logic wins;") + """
            if (min_pred!==(winner==0 ? 0 : winner+2)) $fatal(1, "prediction tie");
            ich_is_first=n[0];
            limit=ich_is_first ? 32 : 25;
            ich_request.arg3=n[1];
            ich_w_valid=n[2] ? $urandom : '1;
            found=limit;
            for (int c=0; c<3; c++) ich_curr[c][0]=0;
            for (int e=0; e<32; e++) begin
                for (int c=0; c<3; c++) ich_w_hist[c][e]=(e==((n>>3)%33)) ? 0 : 1;
                if (found==limit && e<limit && (!ich_w_valid[e] ||
                    (ich_request.arg3 && ich_w_hist[0][e]==0))) found=e;
            end
            if (found==limit) found=limit-1;
            mask=ich_shift_mask(0);
            if (mask!==(32'hffffffff>>(31-found))) $fatal(1, "ICH prefix");
        end
        $finish;
    end
endmodule
""")


if __name__ == "__main__":
    unittest.main()
