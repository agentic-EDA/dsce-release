"""Exercise the staged ICH minimum and RC event logic with independent oracles."""
from pathlib import Path
import subprocess
import tempfile
import unittest

RTL = Path(__file__).resolve().parents[1] / "rtl/arch2code/user"


def fragment(source, first, stop):
    start = source.index(first)
    return source[start:source.index(stop, start)]


def simulate(source):
    with tempfile.TemporaryDirectory() as tmp:
        Path(tmp, "tb.sv").write_text(source)
        subprocess.run(["iverilog", "-g2012", "-s", "tb", "-o", "sim", "tb.sv"],
                       cwd=tmp, check=True)
        subprocess.run(["vvp", "sim"], cwd=tmp, check=True, timeout=30)


class LookupRate(unittest.TestCase):
    def test_ich(self):
        rtl = (RTL / "ich_impl.svh").read_text()
        # Drive the actual candidate and register logic with history entries
        # on the first line. Exercise ties on both sides of every tree split.
        source = ("""
module tb;
    localparam int ICH_NATIVE_420=0, ICH_NATIVE_422=0, ICH_SLICE_WIDTH=32,
                   ICH_DSC_VERSION_MINOR=2, ICH_NUM_COMPONENTS=3;
    bit clk, ich_is_first=1;
    integer ich_component;
    struct packed {integer arg0, arg1;} ich_request;
""" + fragment(rtl, "localparam int ICH_SIZE", "// Preserve the complete") + """
    logic [31:0] ich_prev [0:3][0:6], ich_orig [0:3];
""" + fragment(rtl, "function automatic integer ich_abs", "function automatic integer ich_map_qp")
    + fragment(rtl, "function automatic integer ich_center", "// Read just")
    + fragment(rtl, "function automatic [127:0] ich_lookup_pixels", "function automatic logic ich_scan_hit")
    + fragment(rtl, "typedef struct packed {", "// Working copies")
    + fragment(rtl, "wire ich_winner_t ich_round2", "task automatic ich_finish_lookup")
    + fragment(rtl, "always_comb begin\n    ich_left", "always_comb begin\n    commit") + """
    integer h, center, best, score, minimum;
    initial begin
        for (int n=-40; n<=80; n++) begin
            h = n == -40 ? 32'sh80000000 : n == 80 ? 32'sh7fffffff : n;
            center = h / 3 * 3 + 1;
            if (center < 3) center = 3;
            if (center > 28) center = 28;
            if (ich_center(h) !== center) $fatal(1, "center %d", h);
        end
        ich_request.arg0=3;
        ich_request.arg1=0;
        ich_state=ICH_ADVANCE;
        ich_phase_saved=ICH_ORIG;
        for (int c=0; c<4; c++) ich_orig[c]=0;
        for (int n=0; n<1200; n++) begin
            ich_valid = n==0 ? 0 : n<=1024 ? (1<<((n-1)%32)) | (1<<((n-1)/32)) : $urandom;
            best=99;
            minimum=1<<30;
            for (int e=0; e<32; e++) begin
                for (int c=0; c<4; c++)
                    ich_history[c][e] = n<=1024 ? 65535 : $urandom_range(65535);
                score=2*ich_history[0][e]+ich_history[1][e]+ich_history[2][e];
                if (ich_valid[e] && score<minimum) begin
                    best=e;
                    minimum=score;
                end
            end
            ich_component=2;
            #1; clk=1; #1; clk=0;
            if (ich_pick_best_c !== best) $fatal(1, "trial %d index %d != %d",n,ich_pick_best_c,best);
            ich_component=1;
            ich_valid=0;
            #1; clk=1; #1; clk=0;
            if (ich_pick_best_c !== best) $fatal(1, "winner changed on partial input");
        end
        $finish;
    end
endmodule
""")

        simulate(source)
        simulate("`define DSCE_COMPACT_LINE_STORE\n" + source)

    def test_rate_control(self):
        rtl = (RTL / "rate_control_impl.svh").read_text()
        # Compare all group positions around the delay and every chunk phase
        # with a serial drain. Include a non-power-of-two, byte-aligned chunk.
        simulate("""
module tb;
    localparam int RC_BITS_PER_PIXEL=160, RC_SLICE_WIDTH=12, RC_CHUNK_SIZE=15,
                   RC_INITIAL_XMIT_DELAY=17, RC_VBR_ENABLE=0, RC_RCB_BITS=100;
    struct packed {struct packed {logic [31:0] arg1;} data;} cmd;
    struct packed {integer value2;} rc_response_next;
""" + fragment(rtl, "localparam int RC_SCALE_BINARY_POINT", "// subc_rc_state_t")
    + fragment(rtl, "localparam int RC_PTR_BITS", "// Blocking next-state")
    + fragment(rtl, "task automatic rc_emit", "function automatic int signed rc_force_mpp")
    + fragment(rtl, "function automatic int signed rc_delay_term", "// CalcFullnessOffset has")
    + fragment(rtl, "int signed rc_current_bpg_target", "int signed rc_calc_scale") + """
    int rc_pixel_count, rc_chunk_pixel_times, rc_buffer_fullness, rc_chunk_count;
    int rc_n_pixel_count, rc_n_chunk_pixel_times, rc_n_buffer_fullness;
    int rc_n_chunk_count, rc_n_num_bits_chunk, rc_n_error_occurred, rc_n_bits_clamped;
    int rc_model_buffer_fullness, rc_update_event_start;
    int fill, phase, idx, n;
    initial begin
        if (!RC_ALIGNED_CBR) $fatal(1, "expected integral CBR");
        for (int p=0; p<=RC_INITIAL_XMIT_DELAY; p++)
            for (int g=0; g<=3; g++) begin
                n=p==0 ? 3 : g;
                if (p+n>RC_INITIAL_XMIT_DELAY) n=RC_INITIAL_XMIT_DELAY-p;
                if (rc_delay_term(p,g) !== n * 10 * 2048) $fatal(1, "delay debit");
            end
        for (int p=13; p<=18; p++)
        for (int phase0=0; phase0<12; phase0++)
        for (int g=1; g<=3; g++)
        for (int prefix=0; prefix<=3; prefix++)
        for (int model=0; model<=1; model++)
        for (int start=-1; start<=149; start+=50) begin
            cmd.data.arg1=g;
            rc_pixel_count=p;
            rc_chunk_pixel_times=phase0;
            rc_buffer_fullness=start;
            rc_chunk_count=8;
            rc_n_chunk_count=rc_chunk_count;
            rc_new_event_count=0;
            for (int e=0; e<prefix; e++) rc_emit(6, e);
            rc_update_event_start=prefix;
            rc_final_event=0;
            rc_final_value=0;
            rc_model_overflow=model;
            rc_model_buffer_fullness=model ? 23 : 0;
""" + fragment(rtl, "if (RC_ALIGNED_CBR) begin", "                end else begin") + """
            end
""" + fragment(rtl[rtl.index("rc_n_size_group = rc_size_sum;"):],
               "if (rc_n_buffer_fullness > RC_RCB_BITS)", "            end\n            // An invalid group") + """
            fill=start;
            phase=phase0;
            idx=prefix;
            for (int e=0; e<prefix; e++)
                if (rc_new_event_type[e]!==6 || rc_new_event_value[e]!==e)
                    $fatal(1, "prefix overwritten");
            for (int i=1; i<=g; i++)
                if (p+i>=RC_INITIAL_XMIT_DELAY) begin
                    fill-=10;
                    phase++;
                    if (phase==12) begin
                        phase=0;
                        if (rc_new_event_type[idx]!==1 || rc_new_event_value[idx]!==15)
                            $fatal(1, "chunk");
                        idx++;
                    end
                end
            if (rc_n_chunk_count!==8+idx-prefix || rc_n_chunk_pixel_times!==phase ||
                rc_n_pixel_count!==p+g || rc_n_buffer_fullness!==fill || rc_n_num_bits_chunk!==phase*10)
                $fatal(1, "serial drain mismatch");
            if (model) begin
                if (rc_new_event_type[idx]!==4 || rc_new_event_value[idx]!==23)
                    $fatal(1, "model overflow");
                idx++;
            end
            if (fill>100 || fill<0) begin
                if (rc_new_event_type[idx] !== (fill<0 ? 5 : 3) || rc_new_event_value[idx]!==fill)
                    $fatal(1, "buffer exception");
                idx++;
            end
            if (rc_new_event_count!==idx || rc_response_next.value2!==idx-prefix)
                $fatal(1, "event counts");
        end
        $finish;
    end
endmodule
""")


if __name__ == "__main__":
    unittest.main()
