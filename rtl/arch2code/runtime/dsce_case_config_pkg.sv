// Fixed RGB888 8-bpp CBR slice-pair datapath constants. Frame geometry is owned by dsce_runtime.
/* verilator lint_off UNUSEDPARAM */
package dsce_case_config_pkg;

  localparam int signed INPUT_RC_MODEL_SIZE = 8192;
  localparam int signed INPUT_BITS_PER_PIXEL_X16 = 128;
  localparam logic [31:0] INPUT_BITS_PER_PIXEL_IEEE754 = 32'h41000000;
  localparam int signed INPUT_BITS_PER_COMPONENT = 8;
  localparam int signed INPUT_ENABLE_422 = 0;
  localparam int signed INPUT_SIMPLE_422 = 0;
  localparam int signed INPUT_NATIVE_422 = 0;
  localparam int signed INPUT_NATIVE_420 = 0;
  localparam int signed INPUT_BP_ENABLE = 1;
  localparam int signed INPUT_LINE_BUFFER_BPC = 9;
  localparam int signed INPUT_INITIAL_DELAY = 512;
  localparam int signed INPUT_SLICE_WIDTH = 320;
  localparam int signed INPUT_SLICE_HEIGHT = 8;
  localparam int signed INPUT_FIRST_LINE_BPG_OFS = 4;
  localparam int signed INPUT_SECOND_LINE_BPG_OFS = -1;
  localparam int signed INPUT_SECOND_LINE_OFS_ADJ = 0;
  localparam int signed INPUT_INITIAL_FULLNESS_OFS = 6144;
  localparam int signed INPUT_USE_YUV_INPUT = 0;
  localparam int signed INPUT_BIT_DEPTH_CONV_ROUNDING = 0;
  localparam int signed INPUT_RC_OFFSET [0:14] = '{
    2, 0, 0, -2, -4, -6, -8, -8,
    -8, -10, -10, -12, -12, -12, -12
  };
  localparam int signed INPUT_RC_MIN_QP [0:14] = '{
    0, 0, 1, 1, 3, 3, 3, 3,
    3, 3, 5, 5, 5, 9, 12
  };
  localparam int signed INPUT_RC_MAX_QP [0:14] = '{
    4, 4, 5, 6, 7, 7, 7, 8,
    9, 10, 10, 11, 11, 12, 13
  };
  localparam int signed INPUT_RC_BUF_THRESH [0:13] = '{
    896, 1792, 2688, 3584, 4480, 5376, 6272, 6720,
    7168, 7616, 7744, 7872, 8000, 8064
  };
  localparam int signed INPUT_TGT_OFFSET_HI = 3;
  localparam int signed INPUT_TGT_OFFSET_LO = 3;
  localparam int signed INPUT_RC_EDGE_FACTOR = 6;
  localparam int signed INPUT_QUANT_INCR_LIMIT0 = 11;
  localparam int signed INPUT_QUANT_INCR_LIMIT1 = 11;
  localparam int signed INPUT_FLATNESS_MIN_QP = 3;
  localparam int signed INPUT_FLATNESS_MAX_QP = 12;
  localparam int signed INPUT_FLATNESS_DET_THRESH = 2;
  localparam int signed INPUT_ENABLE_VBR = 0;
  localparam int signed INPUT_FULL_ICH_ERR_PRECISION = 0;
  localparam int signed INPUT_PIC_WIDTH = 640;
  localparam int signed INPUT_PIC_HEIGHT = 8;
  localparam int signed INPUT_DSC_VERSION_MINOR = 2;
  localparam int signed INPUT_AUTO_SLICE_HEIGHT_ALGORITHM = 0;
  localparam int signed INPUT_GENERATE_RC_PARAMETERS = 0;
  localparam int signed DSC_LINEBUF_DEPTH = 9;
  localparam int signed DSC_RCB_BITS = 6576;
  localparam int signed DSC_BITS_PER_COMPONENT = 8;
  localparam int signed DSC_CONVERT_RGB = 1;
  localparam int signed DSC_SLICE_WIDTH = 320;
  localparam int signed DSC_SLICE_HEIGHT = 8;
  localparam int signed DSC_SIMPLE_422 = 0;
  localparam int signed DSC_NATIVE_422 = 0;
  localparam int signed DSC_NATIVE_420 = 0;
  localparam int signed DSC_PIC_WIDTH = 640;
  localparam int signed DSC_PIC_HEIGHT = 8;
  localparam int signed DSC_RC_TGT_OFFSET_HI = 3;
  localparam int signed DSC_RC_TGT_OFFSET_LO = 3;
  localparam int signed DSC_BITS_PER_PIXEL = 128;
  localparam int signed DSC_RC_EDGE_FACTOR = 6;
  localparam int signed DSC_RC_QUANT_INCR_LIMIT1 = 11;
  localparam int signed DSC_RC_QUANT_INCR_LIMIT0 = 11;
  localparam int signed DSC_INITIAL_XMIT_DELAY = 512;
  localparam int signed DSC_INITIAL_DEC_DELAY = 310;
  localparam int signed DSC_BLOCK_PRED_ENABLE = 1;
  localparam int signed DSC_FIRST_LINE_BPG_OFS = 4;
  localparam int signed DSC_SECOND_LINE_BPG_OFS = 0;
  localparam int signed DSC_INITIAL_OFFSET = 6144;
  localparam int signed DSC_XSTART = 0;
  localparam int signed DSC_YSTART = 0;
  localparam int signed DSC_RC_BUF_THRESH [0:13] = '{
    896, 1792, 2688, 3584, 4480, 5376, 6272, 6720,
    7168, 7616, 7744, 7872, 8000, 8064
  };
  localparam int signed DSC_RANGE_MIN_QP [0:14] = '{
    0, 0, 1, 1, 3, 3, 3, 3,
    3, 3, 5, 5, 5, 9, 12
  };
  localparam int signed DSC_RANGE_MAX_QP [0:14] = '{
    4, 4, 5, 6, 7, 7, 7, 8,
    9, 10, 10, 11, 11, 12, 13
  };
  localparam int signed DSC_RANGE_BPG_OFFSET [0:14] = '{
    2, 0, 0, -2, -4, -6, -8, -8,
    -8, -10, -10, -12, -12, -12, -12
  };
  localparam int signed DSC_RC_MODEL_SIZE = 8192;
  localparam int signed DSC_FLATNESS_MIN_QP = 3;
  localparam int signed DSC_FLATNESS_MAX_QP = 12;
  localparam int signed DSC_FLATNESS_DET_THRESH = 2;
  localparam int signed DSC_FLATNESS_MOD = 0;
  localparam int signed DSC_INITIAL_SCALE_VALUE = 32;
  localparam int signed DSC_SCALE_DECREMENT_INTERVAL = 4;
  localparam int signed DSC_SCALE_INCREMENT_INTERVAL = 191;
  localparam int signed DSC_NFL_BPG_OFFSET = 1171;
  localparam int signed DSC_NSL_BPG_OFFSET = 0;
  localparam int signed DSC_SLICE_BPG_OFFSET = 5436;
  localparam int signed DSC_FINAL_OFFSET = 4320;
  localparam int signed DSC_VBR_ENABLE = 0;
  localparam int signed DSC_MUX_WORD_SIZE = 48;
  localparam int signed DSC_CHUNK_SIZE = 320;
  localparam int signed DSC_PPS_IDENTIFIER = 0;
  localparam int signed DSC_VERY_FLAT_QP = 1;
  localparam int signed DSC_SOMEWHAT_FLAT_QP_DELTA = 4;
  localparam int signed DSC_SOMEWHAT_FLAT_QP_THRESH = 7;
  localparam int signed DSC_SECOND_LINE_OFS_ADJ = 0;
  localparam int signed DSC_VERSION_MINOR = 2;
  localparam int signed DSC_FULL_ICH_ERR_PRECISION = 0;
  localparam int signed MODEL_SLICE_WIDTH = 320;
  localparam int signed MODEL_SLICE_HEIGHT = 8;
  localparam int signed MODEL_INTERNAL_WIDTH = 320;
  localparam int signed MODEL_NUM_COMPONENTS = 3;
  localparam int signed MODEL_UNITS_PER_GROUP = 3;
  localparam int signed MODEL_NUM_SSPS = 3;
  localparam int signed MODEL_CPNT_DEPTH [0:3] = '{
    8, 9, 9, 8
  };
  localparam int signed MODEL_UNIT_CTYPE [0:3] = '{
    0, 1, 2, 3
  };
  localparam int signed MODEL_UNIT_SSP [0:3] = '{
    0, 1, 2, 3
  };
  localparam int signed MODEL_ICH_INDEX_MAP [0:5] = '{
    0, 1, 2, 0, 1, 2
  };
  localparam int signed MODEL_MAX_SE_SIZE [0:3] = '{
    36, 36, 36, 36
  };
  localparam int signed MODEL_QUANT_LUMA [0:15] = '{
    0, 0, 0, 1, 1, 2, 2, 3,
    3, 4, 4, 5, 5, 5, 6, 7
  };
  localparam int signed MODEL_QUANT_CHROMA [0:15] = '{
    0, 1, 2, 2, 3, 3, 4, 4,
    5, 5, 6, 6, 7, 8, 8, 8
  };
  localparam int signed MODEL_USE_YUV_INPUT = 0;
  localparam int signed PPS_SLICE_WIDTH = 320;
  localparam int signed PPS_SLICE_HEIGHT = 8;
  localparam int signed PPS_WARNING_COUNT = 0;
  localparam logic [7:0] PPS_BYTES [0:127] = '{
    8'h12, 8'h00, 8'h00, 8'h89, 8'h30, 8'h80, 8'h00, 8'h08, 8'h02, 8'h80, 8'h00, 8'h08, 8'h01, 8'h40, 8'h01, 8'h40,
    8'h02, 8'h00, 8'h01, 8'h36, 8'h00, 8'h20, 8'h00, 8'hbf, 8'h00, 8'h04, 8'h00, 8'h04, 8'h04, 8'h93, 8'h15, 8'h3c,
    8'h18, 8'h00, 8'h10, 8'he0, 8'h03, 8'h0c, 8'h20, 8'h00, 8'h06, 8'h0b, 8'h0b, 8'h33, 8'h0e, 8'h1c, 8'h2a, 8'h38,
    8'h46, 8'h54, 8'h62, 8'h69, 8'h70, 8'h77, 8'h79, 8'h7b, 8'h7d, 8'h7e, 8'h01, 8'h02, 8'h01, 8'h00, 8'h09, 8'h40,
    8'h09, 8'hbe, 8'h19, 8'hfc, 8'h19, 8'hfa, 8'h19, 8'hf8, 8'h1a, 8'h38, 8'h1a, 8'h78, 8'h1a, 8'hb6, 8'h2a, 8'hb6,
    8'h2a, 8'hf4, 8'h2a, 8'hf4, 8'h4b, 8'h34, 8'h63, 8'h74, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00,
    8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00,
    8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00, 8'h00
  };
  localparam int signed DERIVED_QUANT_TABLE_ENTRIES = 16;
  localparam int signed DERIVED_PIXELS_IN_GROUP = 3;
  localparam int signed DERIVED_ICH_INDICES_IN_GROUP = 3;
  localparam int signed DERIVED_MULTI_SLICE_PER_LINE = 1;
  localparam int signed DERIVED_MAX_SE_SIZE_MACRO = 36;
  localparam int signed DERIVED_COMPONENT_INIT_VALUE [0:3] = '{
    128, 256, 256, 128
  };
  localparam int signed DERIVED_PADDING_LEFT = 5;
  localparam int signed DERIVED_PADDING_RIGHT = 10;
  localparam int signed DERIVED_LINE_READ_SAMPLES = 335;
  localparam int signed RC_SLICE_WIDTH = 320;
  localparam int signed RC_DSC_VERSION_MINOR = 2;
  localparam int signed RC_NATIVE_420 = 0;
  localparam int signed RC_NATIVE_422 = 0;
  localparam int signed RC_BITS_PER_COMPONENT = 8;
  localparam int signed RC_CONVERT_RGB = 1;
  localparam int signed RC_VBR_ENABLE = 0;
  localparam int signed RC_BITS_PER_PIXEL = 128;
  localparam int signed RC_CHUNK_SIZE = 320;
  localparam int signed RC_RCB_BITS = 6576;
  localparam int signed RC_INITIAL_XMIT_DELAY = 512;
  localparam int signed RC_MODEL_SIZE = 8192;
  localparam int signed RC_TGT_OFFSET_HI = 3;
  localparam int signed RC_TGT_OFFSET_LO = 3;
  localparam int signed RC_EDGE_FACTOR = 6;
  localparam int signed RC_QUANT_INCR_LIMIT0 = 11;
  localparam int signed RC_QUANT_INCR_LIMIT1 = 11;
  localparam int signed RC_INITIAL_SCALE_VALUE = 32;
  localparam int signed RC_SCALE_DECREMENT_INTERVAL = 4;
  localparam int signed RC_SCALE_INCREMENT_INTERVAL = 191;
  localparam int signed RC_FIRST_LINE_BPG_OFS = 4;
  localparam int signed RC_SECOND_LINE_BPG_OFS = 0;
  localparam int signed RC_NFL_BPG_OFFSET = 1171;
  localparam int signed RC_NSL_BPG_OFFSET = 0;
  localparam int signed RC_SLICE_BPG_OFFSET = 5436;
  localparam int signed RC_INITIAL_OFFSET = 6144;
  localparam int signed RC_FINAL_OFFSET = 4320;
  localparam int signed RC_SECOND_LINE_OFS_ADJ = 0;
  localparam int signed RC_UNITS_PER_GROUP = 3;
  localparam int signed RC_BUF_THRESH [0:13] = '{
    896, 1792, 2688, 3584, 4480, 5376, 6272, 6720,
    7168, 7616, 7744, 7872, 8000, 8064
  };
  localparam int signed RC_RANGE_MIN_QP [0:14] = '{
    0, 0, 1, 1, 3, 3, 3, 3,
    3, 3, 5, 5, 5, 9, 12
  };
  localparam int signed RC_RANGE_MAX_QP [0:14] = '{
    4, 4, 5, 6, 7, 7, 7, 8,
    9, 10, 10, 11, 11, 12, 13
  };
  localparam int signed RC_RANGE_BPG_OFFSET [0:14] = '{
    2, 0, 0, -2, -4, -6, -8, -8,
    -8, -10, -10, -12, -12, -12, -12
  };
  localparam int signed ENTROPY_BITS_PER_COMPONENT = 8;
  localparam int signed ENTROPY_DSC_VERSION_MINOR = 2;
  localparam int signed ENTROPY_CONVERT_RGB = 1;
  localparam int signed ENTROPY_NATIVE_420 = 0;
  localparam int signed ENTROPY_NATIVE_422 = 0;
  localparam int signed ENTROPY_FLATNESS_MIN_QP = 3;
  localparam int signed ENTROPY_FLATNESS_MAX_QP = 12;
  localparam int signed ENTROPY_SOMEWHAT_FLAT_QP_THRESH = 7;
  localparam int signed ENTROPY_UNITS_PER_GROUP = 3;
  localparam int signed ENTROPY_UNIT_CPNT [0:3] = '{
    0, 1, 2, 3
  };
  localparam int signed ENTROPY_UNIT_SSP [0:3] = '{
    0, 1, 2, 3
  };
  localparam int signed ENTROPY_CPNT_BIT_DEPTH [0:3] = '{
    8, 9, 9, 8
  };
  localparam int signed ENTROPY_ICH_INDEX_UNIT_MAP [0:5] = '{
    0, 1, 2, 0, 1, 2
  };
  localparam int signed ENTROPY_QUANT_TABLE_LUMA [0:15] = '{
    0, 0, 0, 1, 1, 2, 2, 3,
    3, 4, 4, 5, 5, 5, 6, 7
  };
  localparam int signed ENTROPY_QUANT_TABLE_CHROMA [0:15] = '{
    0, 1, 2, 2, 3, 3, 4, 4,
    5, 5, 6, 6, 7, 8, 8, 8
  };
  localparam int signed FLATNESS_DSC_VERSION_MINOR = 2;
  localparam int signed FLATNESS_NATIVE_420 = 0;
  localparam int signed FLATNESS_NUM_COMPONENTS = 3;
  localparam int signed FLATNESS_SLICE_WIDTH = 320;
  localparam int signed FLATNESS_BITS_PER_COMPONENT = 8;
  localparam int signed FLATNESS_CPNT_BIT_DEPTH [0:3] = '{
    8, 9, 9, 8
  };
  localparam int signed FLATNESS_QUANT_TABLE_LUMA [0:15] = '{
    0, 0, 0, 1, 1, 2, 2, 3,
    3, 4, 4, 5, 5, 5, 6, 7
  };
  localparam int signed FLATNESS_QUANT_TABLE_CHROMA [0:15] = '{
    0, 1, 2, 2, 3, 3, 4, 4,
    5, 5, 6, 6, 7, 8, 8, 8
  };
  localparam int signed FLATNESS_MIN_QP = 3;
  localparam int signed FLATNESS_MAX_QP = 12;
  localparam int signed FLATNESS_DET_THRESH = 2;
  localparam int signed FLATNESS_VERY_FLAT_QP = 1;
  localparam int signed FLATNESS_SOMEWHAT_FLAT_QP_DELTA = 4;
  localparam int signed FLATNESS_SOMEWHAT_FLAT_QP_THRESH = 7;
  localparam int signed FLATNESS_RC_LAST_RANGE_MAX_QP = 13;
  localparam int signed ICH_NATIVE_420 = 0;
  localparam int signed ICH_NATIVE_422 = 0;
  localparam int signed ICH_DSC_VERSION_MINOR = 2;
  localparam int signed ICH_NUM_COMPONENTS = 3;
  localparam int signed ICH_SLICE_WIDTH = 320;
  localparam int signed ICH_MULTI_SLICE_PER_LINE = 1;
  localparam int signed ICH_BITS_PER_COMPONENT = 8;
  localparam int signed ICH_CPNT_BIT_DEPTH [0:3] = '{
    8, 9, 9, 8
  };
  localparam int signed ICH_QUANT_TABLE_LUMA [0:15] = '{
    0, 0, 0, 1, 1, 2, 2, 3,
    3, 4, 4, 5, 5, 5, 6, 7
  };
  localparam int signed ICH_QUANT_TABLE_CHROMA [0:15] = '{
    0, 1, 2, 2, 3, 3, 4, 4,
    5, 5, 6, 6, 7, 8, 8, 8
  };
  localparam int signed ICH_PIXELS_IN_GROUP = 3;
  localparam int signed MODE_COMMIT_DSC_VERSION_MINOR = 2;
  localparam int signed MODE_COMMIT_NATIVE_420 = 0;
  localparam int signed MODE_COMMIT_NATIVE_422 = 0;
  localparam int signed MODE_COMMIT_BITS_PER_COMPONENT = 8;
  localparam int signed MODE_COMMIT_BITS_PER_PIXEL = 128;
  localparam int signed MODE_COMMIT_CHUNK_SIZE = 320;
  localparam int signed MODE_COMMIT_VBR_ENABLE = 0;
  localparam int signed MODE_COMMIT_INITIAL_XMIT_DELAY = 512;
  localparam int signed MODE_COMMIT_SLICE_WIDTH = 320;
  localparam int signed MODE_COMMIT_NUM_COMPONENTS = 3;
  localparam int signed MODE_COMMIT_UNITS_PER_GROUP = 3;
  localparam int signed MODE_COMMIT_UNIT_CTYPE [0:3] = '{
    0, 1, 2, 3
  };
  localparam int signed MODE_COMMIT_UNIT_START_HPOS [0:3] = '{
    0, 0, 0, 0
  };
  localparam int signed MODE_COMMIT_PIXELS_IN_GROUP = 3;
  localparam int signed MODE_COMMIT_ICH_INDICES_IN_GROUP = 3;
  localparam int signed MODE_COMMIT_CPNT_BIT_DEPTH [0:3] = '{
    8, 9, 9, 8
  };
  localparam int signed MODE_COMMIT_QUANT_TABLE_LUMA [0:15] = '{
    0, 0, 0, 1, 1, 2, 2, 3,
    3, 4, 4, 5, 5, 5, 6, 7
  };
  localparam int signed MODE_COMMIT_QUANT_TABLE_CHROMA [0:15] = '{
    0, 1, 2, 2, 3, 3, 4, 4,
    5, 5, 6, 6, 7, 8, 8, 8
  };
  localparam int signed MUX_NUM_SSPS = 3;
  localparam int signed MUX_WORD_SIZE = 48;
  localparam int signed MUX_MAX_SE_SIZE [0:3] = '{
    36, 36, 36, 36
  };
  localparam int signed MUX_MAX_SE_SIZE_MACRO = 36;
  localparam int signed MUX_SHIFTER_BYTES = 11;
  localparam int signed MUX_BALANCE_BYTES = 374;
  localparam int signed MUX_SE_SIZE_BYTES = 83;
  localparam int signed MUX_POSTMUX_BYTES = 2624;
  localparam int signed SLICE_IO_SLICE_WIDTH = 320;
  localparam int signed SLICE_IO_SLICE_HEIGHT = 8;
  localparam int signed SLICE_IO_FULL_SLICE_WIDTH = 320;
  localparam int signed SLICE_IO_NUM_COMPONENTS = 3;
  localparam int signed SLICE_IO_XSTART = 0;
  localparam int signed SLICE_IO_YSTART = 0;
  localparam int signed SLICE_IO_NATIVE_420 = 0;
  localparam int signed SLICE_IO_NATIVE_422 = 0;
  localparam int signed SLICE_IO_VBR_ENABLE = 0;
  localparam int signed SLICE_IO_CHUNK_SIZE = 320;
  localparam int signed SLICE_IO_RECON_PICTURE_WIDTH = 640;
  localparam int signed SLICE_IO_RECON_PICTURE_HEIGHT = 8;
  localparam int signed SLICE_IO_CPNT_BIT_DEPTH [0:3] = '{
    8, 9, 9, 8
  };
  localparam int signed SLICE_GRID_PIC_WIDTH = 640;
  localparam int signed SLICE_GRID_PIC_HEIGHT = 8;
  localparam int signed SLICE_GRID_SLICE_WIDTH = 320;
  localparam int signed SLICE_GRID_SLICE_HEIGHT = 8;
  localparam int signed SLICE_GRID_SLICES_PER_LINE = 2;
  localparam int signed SLICE_GRID_SLICE_ROWS = 1;
  localparam int signed SLICE_GRID_SLICE_COUNT = 2;

endpackage: dsce_case_config_pkg
/* verilator lint_on UNUSEDPARAM */
