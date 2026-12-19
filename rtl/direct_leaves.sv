// Leaf library: several independently verified direct-RTL modules share
// this file, so the filename intentionally differs from each module name.
/* verilator lint_off DECLFILENAME */


module dsce_quantize_residual_direct(input logic [31:0] e, input logic [31:0] qlevel,
                                      output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb begin
    if (s32(qlevel) < 0 || s32(qlevel) > 16) out = 0;
    else if (s32(e) > 0) out = (s32(e) + quant_offset(s32(qlevel))) >>> s32(qlevel);
    else out = -((quant_offset(s32(qlevel)) - s32(e)) >>> s32(qlevel));
  end
endmodule

module dsce_find_residual_size_direct(input logic [31:0] eq, output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb begin
    int v;
    v = s32(eq);
    if (v == 0) out = 0;
    else if (v >= -1 && v <= 0) out = 1;
    else if (v >= -2 && v <= 1) out = 2;
    else if (v >= -4 && v <= 3) out = 3;
    else if (v >= -8 && v <= 7) out = 4;
    else if (v >= -16 && v <= 15) out = 5;
    else if (v >= -32 && v <= 31) out = 6;
    else if (v >= -64 && v <= 63) out = 7;
    else if (v >= -128 && v <= 127) out = 8;
    else if (v >= -256 && v <= 255) out = 9;
    else if (v >= -512 && v <= 511) out = 10;
    else if (v >= -1024 && v <= 1023) out = 11;
    else if (v >= -2048 && v <= 2047) out = 12;
    else if (v >= -4096 && v <= 4095) out = 13;
    else if (v >= -8192 && v <= 8191) out = 14;
    else if (v >= -16384 && v <= 16383) out = 15;
    else if (v >= -32768 && v <= 32767) out = 16;
    else if (v >= -65536 && v <= 65535) out = 17;
    else if (v >= -131702 && v <= 131701) out = 18;
    else out = 0;
  end
endmodule

module dsce_map_qp_to_qlevel_direct(input logic [31:0] bpc, input logic [31:0] qp,
  input logic [31:0] cpnt, input logic [31:0] native_420,
  input logic [31:0] dsc_version_minor, input logic [31:0] luma_depth,
  input logic [31:0] chroma_depth, output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb begin
    int q;
    if (s32(cpnt) % 3 == 0 || (native_420 && s32(cpnt) == 1))
      q = table_value(s32(bpc), s32(qp), 0);
    else begin
      q = table_value(s32(bpc), s32(qp), 1);
      if (dsc_version_minor == 2 && luma_depth == chroma_depth) q = max_i(0, q - 1);
    end
    out = q;
  end
endmodule

module dsce_max_residual_size_direct(input logic [31:0] cpnt_depth,
  input logic [31:0] qlevel, output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb out = s32(cpnt_depth) - s32(qlevel);
endmodule

module dsce_find_midpoint_direct(input logic [31:0] cpnt_depth,
  input logic [31:0] left_recon, input logic [31:0] qlevel, output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb out = (1 <<< s32(cpnt_depth)) / 2 + s32(left_recon) % (1 <<< s32(qlevel));
endmodule

// PQR can overlap filtering with its current-line transaction. Keep the
// original unfiltered interface as the standalone default.
module dsce_sample_predict_direct #(parameter bit FILTERED = 0) (
  input logic [31:0] prev_m2, prev_m1, prev_0, prev_p1, prev_p2, prev_p3,
  input logic [31:0] curr_m1, curr_block, hpos, pred_type, qlevel, cpnt_depth,
  input logic [31:0] residual0, residual1, output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb begin
    int a, c, b, d, e;
    int fc, fb;
    int fd, fe;
    int bc, bb, bd, be;
    int div;
    int hpos_mod3;
    int p;
    a = s32(curr_m1);
    c = s32(prev_m1);
    b = s32(prev_0);
    d = s32(prev_p1);
    e = s32(prev_p2);
    bc = c; bb = b; bd = d; be = e;
    fc = filt3(s32(prev_m2), c, b);
    fb = filt3(c, b, d);
    fd = filt3(b, d, e);
    fe = filt3(d, e, s32(prev_p3));
    div = quant_divisor(s32(qlevel));
    hpos_mod3 = s32(hpos) % 3;
    p = 0;
    if (pred_type == 0) begin
      if (!FILTERED) begin
        bc = c + clamp_i(fc-c, -(div/2), div/2);
        bb = b + clamp_i(fb-b, -(div/2), div/2);
        bd = d + clamp_i(fd-d, -(div/2), div/2);
        be = e + clamp_i(fe-e, -(div/2), div/2);
        // Signed division truncates toward zero, so hpos / 3 == 0 iff -2 <= hpos <= 2.
      end
      if (s32(hpos) >= -2 && s32(hpos) <= 2) bc = a;
      if (hpos_mod3 == 0) p = clamp_i(a+bb-bc, min_i(a,bb), max_i(a,bb));
      else if (hpos_mod3 == 1)
        p = clamp_i(a+bd-bc+s32(residual0)*div, min_i(min_i(a,bb),bd), max_i(max_i(a,bb),bd));
      else
        p = clamp_i(a+be-bc+(s32(residual0)+s32(residual1))*div,
                    min_i(min_i(a,bb),min_i(bd,be)), max_i(max_i(a,bb),max_i(bd,be)));
    end else if (pred_type == 1) begin
      p = a;
      if (hpos_mod3 == 1) p = clamp_i(a+s32(residual0)*div, 0, (1<<<s32(cpnt_depth))-1);
      else if (hpos_mod3 == 2)
        p = clamp_i(a+(s32(residual0)+s32(residual1))*div, 0, (1<<<s32(cpnt_depth))-1);
    end else p = s32(curr_block);
    out = p;
  end
endmodule

module dsce_pqr_reconstruct_direct(input logic [31:0] predicted, residual, qlevel, cpnt_depth,
                                    output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb begin
    longint signed value;
    longint signed maximum;
    value = 64'($signed(predicted)) + 64'(($signed(residual) <<< s32(qlevel)));
    maximum = (64'sd1 <<< s32(cpnt_depth)) - 1;
    if (value < 0) out = 0;
    else if (value > maximum) out = maximum[31:0];
    else out = value[31:0];
  end
endmodule

module dsce_ent_predict_size_direct(input logic [31:0] required0, required1, required2,
                                     output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb out = (2+s32(required0)+s32(required1)+2*s32(required2)) >>> 2;
endmodule

module dsce_rc_force_mpp_direct(input logic [31:0] bits_per_pixel, slice_width, chunk_size,
  input logic [31:0] units_per_group, vbr_enable, initial_xmit_delay,
  input logic [31:0] buffer_fullness, num_bits_chunk, pixel_count, output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb begin
    int max_bits;
    int adj;
    int bug;
    max_bits = (3*s32(bits_per_pixel)+15) >>> 4;
    adj = s32(buffer_fullness);
    bug = (s32(bits_per_pixel)*s32(slice_width)) & 15;
    out = 0;
    if ((bug && s32(num_bits_chunk)+max_bits+8 == s32(chunk_size)*8) ||
        s32(num_bits_chunk)+max_bits+8 > s32(chunk_size)*8) begin
      adj -= 8;
      if (adj < max_bits-s32(units_per_group)) out = 1;
    end else if (!vbr_enable && s32(pixel_count) >= s32(initial_xmit_delay)) begin
      if (adj < max_bits-s32(units_per_group)) out = 1;
    end
  end
endmodule

module dsce_samp_to_linebuf_direct(input logic [31:0] x, cpnt_depth, linebuf_depth,
                                    output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb begin
    int shift;
    int round;
    int stored;
    shift = max_i(s32(cpnt_depth)-s32(linebuf_depth), 0);
    round = shift > 0 ? 1 << (shift-1) : 0;
    stored = min_i((s32(x)+round) >>> shift, (1<<<s32(linebuf_depth))-1);
    out = stored <<< shift;
  end
endmodule

module dsce_ich_lookup_direct(input logic [2047:0] state, input logic [31:0] entry, hpos, vpos,
  input logic [31:0] native_420, native_422, slice_width, cpnt, output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb begin
    int history[0:31];
    int prev[0:3][0:7];
    int h;
    int component, position, offset, index;
    position = 0; offset = 0; index = 0;
    h = (s32(hpos)/3)*3+1;
    component = s32(cpnt);
    for (int i=0;i<32;i++) history[i] = s32(state[i*32 +: 32]);
    for (int c=0;c<4;c++) for (int j=0;j<8;j++) prev[c][j] = s32(state[(32+c*8+j)*32 +: 32]);
    if (native_420 || native_422) h = clamp_i(h,2,s32(slice_width)-3);
    else h = clamp_i(h,3,s32(slice_width)-4);
    if (vpos == 0 || (native_420 && vpos == 1) || s32(entry) < 25) out = history[s32(entry)];
    else begin
      offset = (s32(entry)-25+1) >>> 1;
      if (native_420) begin
        position = h+offset-2;
        if (!((s32(entry)-25)&1)) begin
          if (cpnt == 0) component = 1;
          else if (cpnt == 1) component = 0;
          if (cpnt != 0) position = h+offset-1;
        end
        if (cpnt >= 2) component = cpnt + (vpos&1);
      end else if (native_422) begin
        position = h+offset-2;
        if (!((s32(entry)-25)&1)) begin
          if (cpnt == 0) component = 3;
          else if (cpnt == 3) component = 0;
          if (cpnt != 0) position = h+offset-1;
        end
      end else position = h+(s32(entry)-25)-3;
      index = position-(h-3);
      out = (index >= 0 && index < 8 && component >= 0 && component < 4) ? prev[component][index] : 0;
    end
  end
endmodule

module dsce_flatness_check_orig_direct(input logic [1151:0] samples,
  input logic [31:0] primary_qp, hpos, slice_width, num_components, flat_thresh,
  input logic [31:0] somewhat_delta, bpc, native_420, dsc_minor, luma_depth, chroma_depth,
  output logic [31:0] out);
  function automatic int s32(input logic [31:0] value);
    s32 = $signed(value);
  endfunction
  function automatic int clamp_i(int value, int low, int high);
    clamp_i = value < low ? low : value > high ? high : value;
  endfunction
  function automatic int min_i(int a, int b); min_i = a < b ? a : b; endfunction
  function automatic int max_i(int a, int b); max_i = a > b ? a : b; endfunction
  function automatic int filt3(int a, int b, int c); filt3 = (a + 2*b + c + 2) >>> 2; endfunction
  function automatic int quant_offset(int q);
    case (q)
      0,1: quant_offset = 0; 2: quant_offset = 1; 3: quant_offset = 3; 4: quant_offset = 7; 5: quant_offset = 15;
      6: quant_offset = 31; 7: quant_offset = 63; 8: quant_offset = 127; 9: quant_offset = 255; 10: quant_offset = 511;
      11: quant_offset = 1023; 12: quant_offset = 2047; 13: quant_offset = 4095; 14: quant_offset = 8191;
      15: quant_offset = 16383; 16: quant_offset = 32767; default: quant_offset = 0;
    endcase
  endfunction
  function automatic int quant_divisor(int q);
    quant_divisor = q >= 0 && q <= 16 ? 1 <<< q : 1;
  endfunction
  function automatic int table_value(int bpc, int qp, int chroma);
    case (bpc)
      8: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 8;
          14: table_value = 8;
          15: table_value = 8;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 5;
          14: table_value = 6;
          15: table_value = 7;
          default: table_value = 0;
        endcase
      end
      10: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 10;
          18: table_value = 10;
          19: table_value = 10;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 7;
          18: table_value = 8;
          19: table_value = 9;
          default: table_value = 0;
        endcase
      end
      12: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 12;
          22: table_value = 12;
          23: table_value = 12;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 9;
          22: table_value = 10;
          23: table_value = 11;
          default: table_value = 0;
        endcase
      end
      14: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 14;
          26: table_value = 14;
          27: table_value = 14;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 11;
          26: table_value = 12;
          27: table_value = 13;
          default: table_value = 0;
        endcase
      end
      16: if (chroma != 0) begin
        case (qp)
          0: table_value = 0;
          1: table_value = 1;
          2: table_value = 2;
          3: table_value = 2;
          4: table_value = 3;
          5: table_value = 3;
          6: table_value = 4;
          7: table_value = 4;
          8: table_value = 5;
          9: table_value = 5;
          10: table_value = 6;
          11: table_value = 6;
          12: table_value = 7;
          13: table_value = 7;
          14: table_value = 8;
          15: table_value = 8;
          16: table_value = 9;
          17: table_value = 9;
          18: table_value = 10;
          19: table_value = 10;
          20: table_value = 11;
          21: table_value = 11;
          22: table_value = 12;
          23: table_value = 12;
          24: table_value = 13;
          25: table_value = 13;
          26: table_value = 14;
          27: table_value = 14;
          28: table_value = 15;
          29: table_value = 16;
          30: table_value = 16;
          31: table_value = 16;
          default: table_value = 0;
        endcase
      end else begin
        case (qp)
          0: table_value = 0;
          1: table_value = 0;
          2: table_value = 0;
          3: table_value = 1;
          4: table_value = 1;
          5: table_value = 2;
          6: table_value = 2;
          7: table_value = 3;
          8: table_value = 3;
          9: table_value = 4;
          10: table_value = 4;
          11: table_value = 5;
          12: table_value = 5;
          13: table_value = 6;
          14: table_value = 6;
          15: table_value = 7;
          16: table_value = 7;
          17: table_value = 8;
          18: table_value = 8;
          19: table_value = 9;
          20: table_value = 9;
          21: table_value = 10;
          22: table_value = 10;
          23: table_value = 11;
          24: table_value = 11;
          25: table_value = 12;
          26: table_value = 12;
          27: table_value = 13;
          28: table_value = 13;
          29: table_value = 13;
          30: table_value = 14;
          31: table_value = 15;
          default: table_value = 0;
        endcase
      end
      default: table_value = 0;
    endcase
  endfunction

  always_comb begin
    int values[0:3][0:7];
    int qp;
    int somewhat, very;
    qp = s32(primary_qp)-s32(somewhat_delta);
    somewhat = 1;
    very = 1;
    for (int c=0;c<4;c++) begin
      for (int i=0;i<8;i++) values[c][i] = s32(samples[(c*8+i)*32 +: 32]);
    end
    if (qp < 0) qp = 0;
    if (s32(hpos)+1 >= s32(slice_width)) out = 0;
    else begin
      for (int c=0;c<4;c++) begin
        int maxv, minv;
        maxv = -1; minv = 99999;
        if (c < s32(num_components)) begin
          for (int i=0;i<4;i++) begin
            if (values[c][i] > maxv) maxv = values[c][i];
            if (values[c][i] < minv) minv = values[c][i];
          end
          if (maxv-minv > max_i(s32(flat_thresh),1 <<< table_value(s32(bpc),qp,c%3!=0))) somewhat = 0;
          if (maxv-minv > s32(flat_thresh)) very = 0;
        end
      end
      if (very) out = 2;
      else if (somewhat) out = 1;
      else if (s32(hpos)+2 >= s32(slice_width)) out = 0;
      else begin
        somewhat = 1; very = 1;
        for (int c=0;c<4;c++) begin
          int maxv, minv;
        maxv = -1; minv = 99999;
          if (c < s32(num_components)) begin
            for (int i=1;i<7;i++) begin
              if (values[c][i] > maxv) maxv = values[c][i];
              if (values[c][i] < minv) minv = values[c][i];
            end
            if (maxv-minv > max_i(s32(flat_thresh),1 <<< table_value(s32(bpc),qp,c%3!=0))) somewhat = 0;
            if (maxv-minv > s32(flat_thresh)) very = 0;
          end
        end
        out = very ? 2 : somewhat ? 1 : 0;
      end
    end
  end
endmodule

/* verilator lint_on DECLFILENAME */
