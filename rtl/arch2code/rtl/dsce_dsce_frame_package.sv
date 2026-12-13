
// DSCE v2 contributors
// GENERATED_CODE_PARAM --project=dsce_frame --context=dsce_frame.yaml
// GENERATED_CODE_BEGIN --template=package --fileMapKey=package_sv
package dsce_dsce_frame_package;

// types
typedef logic[1-1:0] bool; //ABI bool packed word
typedef logic[32-1:0] int32_t; //ABI int32_t packed word
typedef logic[16-1:0] uint16_t; //ABI uint16_t packed word
typedef logic[32-1:0] uint32_t; //ABI uint32_t packed word
typedef logic[64-1:0] uint64_t; //ABI uint64_t packed word
typedef logic[8-1:0] uint8_t; //ABI uint8_t packed word

// enums

// structures
typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint16_t band; //ABI field band
    uint16_t x; //ABI field x
    uint16_t y; //ABI field y
    uint64_t data; //ABI field data
    uint8_t byte_enable; //ABI field byte_enable
    uint8_t last; //ABI field last
} chunk_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint16_t size; //ABI field size
    uint32_t post_mux_bits; //ABI field post_mux_bits
    uint8_t last; //ABI field last
} chunk_metadata_st;

typedef struct packed {
    uint8_t config_id; //ABI field config_id
    uint8_t field_index; //ABI field field_index
    uint32_t data; //ABI field data
} config_word_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint16_t group_id; //ABI field group_id
    uint8_t component; //ABI field component
    uint32_t sample; //ABI field sample
} left_recon_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint8_t component; //ABI field component
    uint16_t address; //ABI field address
    uint8_t tag; //ABI field tag
} line_read_req_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint32_t sample; //ABI field sample
    uint8_t tag; //ABI field tag
} line_read_resp_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint8_t component; //ABI field component
    uint16_t address; //ABI field address
    uint32_t sample; //ABI field sample
    uint8_t last; //ABI field last
} line_write_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint16_t group_id; //ABI field group_id
    uint8_t sample; //ABI field sample
    uint8_t component; //ABI field component
    uint8_t mode; //ABI field mode
    uint32_t recon; //ABI field recon
    uint8_t last; //ABI field last
} mode_commit_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint16_t group_id; //ABI field group_id
    uint8_t opcode; //ABI field opcode
    uint32_t arg0; //ABI field arg0
    uint32_t arg1; //ABI field arg1
    uint32_t arg2; //ABI field arg2
    uint32_t arg3; //ABI field arg3
    uint8_t last; //ABI field last
} module_command_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint16_t group_id; //ABI field group_id
    uint8_t opcode; //ABI field opcode
    uint8_t status; //ABI field status
    uint32_t value0; //ABI field value0
    uint32_t value1; //ABI field value1
    uint32_t value2; //ABI field value2
} module_response_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint16_t x; //ABI field x
    uint16_t y; //ABI field y
    uint8_t component; //ABI field component
    uint16_t sample; //ABI field sample
} pixel_sample_st;

typedef struct packed {
    uint16_t slice; //ABI field slice
    uint16_t hpos; //ABI field hpos
    uint16_t vpos; //ABI field vpos
    uint8_t sample; //ABI field sample
    uint8_t unit; //ABI field unit
    uint8_t qp; //ABI field qp
    uint8_t qlevel; //ABI field qlevel
    uint8_t component_depth; //ABI field component_depth
    uint32_t original; //ABI field original
    int32_t predicted; //ABI field predicted
    int32_t midpoint; //ABI field midpoint
} pqr_request_st;

typedef struct packed {
    uint16_t slice; //ABI field slice
    uint16_t hpos; //ABI field hpos
    uint16_t vpos; //ABI field vpos
    uint8_t sample; //ABI field sample
    uint8_t unit; //ABI field unit
    uint8_t qp; //ABI field qp
    int32_t normal_residual; //ABI field normal_residual
    int32_t midpoint_residual; //ABI field midpoint_residual
    uint32_t normal_recon; //ABI field normal_recon
    uint32_t midpoint_recon; //ABI field midpoint_recon
    uint32_t original; //ABI field original
} pqr_result_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint16_t block_index; //ABI field block_index
    uint8_t pred_type; //ABI field pred_type
} pred_map_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint16_t group_id; //ABI field group_id
    uint8_t qp; //ABI field qp
    uint8_t prev_qp; //ABI field prev_qp
} qp_broadcast_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint16_t x; //ABI field x
    uint16_t y; //ABI field y
    uint8_t component; //ABI field component
    uint32_t sample; //ABI field sample
} recon_sample_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint8_t done; //ABI field done
    uint8_t error; //ABI field error
    uint32_t post_mux_bits; //ABI field post_mux_bits
} status_st;

typedef struct packed {
    uint16_t slice_id; //ABI field slice_id
    uint16_t group_id; //ABI field group_id
    uint8_t ssp; //ABI field ssp
    uint32_t data; //ABI field data
    uint8_t nbits; //ABI field nbits
} syntax_element_st;

endpackage : dsce_dsce_frame_package
// GENERATED_CODE_END
