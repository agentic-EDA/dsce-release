"""Exercise the event banks from rate_control_impl.svh against a flat FIFO."""
from pathlib import Path
import subprocess
import tempfile
import unittest


class EventBanks(unittest.TestCase):
    def test_all_burst_offsets_and_lengths(self):
        rtl = (Path(__file__).resolve().parents[1] /
               "rtl/arch2code/user/rate_control_impl.svh").read_text()
        start = rtl.index("localparam int RC_PTR_BITS")
        declarations = rtl[start:rtl.index(";", rtl.index(" rc_new_event_count;", start)) + 1]
        start = rtl.index("localparam int RC_ROWS")
        banks = rtl[start:rtl.index("task automatic rc_emit", start)]
        test = """
module event_test;
    localparam int RC_EVENT_DEPTH = 64, RC_MAX_NEW_EVENTS = 16;
    bit clk, rst_n, rc_command_accept;
""" + declarations + """
    logic [39:0] expected [0:63];
""" + banks + """
    initial begin
        rst_n = 1;
        rc_command_accept = 1;
        // Initialize every slot before comparing untouched entries.
        for (int t = -4; t < 64; t++) begin
            rc_event_tail = 6'(t < 0 ? (t+4)*16 : t);
            for (int n = t < 0 ? 16 : 0; n <= 16; n++) begin
                rc_new_event_count = 5'(n);
                for (int i = 0; i < 16; ++i) begin
                    rc_new_event_type[i] = 8'(i + n);
                    rc_new_event_value[i] = -(t*1024 + n*16 + i);
                    if (i < n)
                        expected[(int'(rc_event_tail)+i)%64] =
                            {rc_new_event_type[i],rc_new_event_value[i]};
                end
                #1; clk = 1; #1; clk = 0;
                if (t >= 0)
                    for (int h = 0; h < 64; h++) begin
                        rc_event_head = 6'(h);
                        #1;
                        if (rc_heads[h%16] !== expected[h])
                            $fatal(1, "tail=%d length=%d head=%d", t,n,h);
                    end
            end
        end
        $finish;
    end
endmodule
"""
        with tempfile.TemporaryDirectory() as tmp:
            Path(tmp, "test.sv").write_text(test)
            subprocess.run(["verilator", "--binary", "--timing", "-j", "4", "--top",
                            "event_test", "test.sv"], cwd=tmp, check=True)
            subprocess.run(["obj_dir/Vevent_test"], cwd=tmp, check=True)


if __name__ == "__main__":
    unittest.main()
