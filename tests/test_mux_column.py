"""Exhaust the 16-bit slice ID for representative column counts."""
from pathlib import Path
import subprocess
import tempfile
import unittest


class ColumnTest(unittest.TestCase):
    def test_reciprocal_modulo(self):
        rtl = (Path(__file__).resolve().parents[1] /
               "rtl/arch2code/user/substream_mux_impl.svh").read_text()
        start = rtl.index("function automatic logic [15:0] mux_column")
        column = rtl[start:rtl.index("endfunction", start) + len("endfunction")]
        test = """
module column_test #(parameter int MUX_COLUMNS = 3);
""" + column + """
    initial begin
        for (int i = 0; i < 65536; i++)
            if (mux_column(16'(i)) !== 16'(i % MUX_COLUMNS))
                $fatal(1, "columns=%0d id=%0d", MUX_COLUMNS, i);
    end
endmodule
module test;
"""
        for n in (1, 2, 3, 4, 5, 7, 11, 16, 31, 255, 256, 257, 32769, 65535, 65536):
            test += f"    column_test #({n}) t{n}();\n"
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / "test.sv").write_text(test + "endmodule\n")
            subprocess.run(["iverilog", "-g2012", "-s", "test", "-o", "sim", "test.sv"],
                           cwd=tmp, check=True)
            subprocess.run(["vvp", "sim"], cwd=tmp, check=True)


if __name__ == "__main__":
    unittest.main()
