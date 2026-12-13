/* Generated from functional-C/contract schema. */
#pragma once
#include <stdbool.h>
#include <stdint.h>

typedef struct {
    uint8_t config_id;
    uint8_t field_index;
    uint32_t data;
} ConfigWord;

typedef struct {
    uint16_t slice_id;
    uint16_t x;
    uint16_t y;
    uint8_t component;
    uint16_t sample;
} PixelSample;

typedef struct {
    uint16_t slice_id;
    uint16_t band;
    uint16_t x;
    uint16_t y;
    uint64_t data;
    uint8_t byte_enable;
    uint8_t last;
} Chunk;

typedef struct {
    uint16_t slice_id;
    uint16_t size;
    uint32_t post_mux_bits;
    uint8_t last;
} ChunkMetadata;

typedef struct {
    uint16_t slice_id;
    uint8_t done;
    uint8_t error;
    uint32_t post_mux_bits;
} Status;

typedef struct {
    uint16_t slice_id;
    uint8_t component;
    uint16_t address;
    uint32_t sample;
    uint8_t last;
} LineWrite;

typedef struct {
    uint16_t slice_id;
    uint8_t component;
    uint16_t address;
    uint8_t tag;
} LineReadReq;

typedef struct {
    uint16_t slice_id;
    uint32_t sample;
    uint8_t tag;
} LineReadResp;

typedef struct {
    uint16_t slice;
    uint16_t hpos;
    uint16_t vpos;
    uint8_t sample;
    uint8_t unit;
    uint8_t qp;
    uint8_t qlevel;
    uint8_t component_depth;
    uint32_t original;
    int32_t predicted;
    int32_t midpoint;
} PqrRequest;

typedef struct {
    uint16_t slice;
    uint16_t hpos;
    uint16_t vpos;
    uint8_t sample;
    uint8_t unit;
    uint8_t qp;
    int32_t normal_residual;
    int32_t midpoint_residual;
    uint32_t normal_recon;
    uint32_t midpoint_recon;
    uint32_t original;
} PqrResult;

typedef struct {
    uint16_t slice_id;
    uint16_t x;
    uint16_t y;
    uint8_t component;
    uint32_t sample;
} ReconSample;

typedef struct {
    uint16_t slice_id;
    uint16_t group_id;
    uint8_t sample;
    uint8_t component;
    uint8_t mode;
    uint32_t recon;
    uint8_t last;
} ModeCommit;

typedef struct {
    uint16_t slice_id;
    uint16_t group_id;
    uint8_t qp;
    uint8_t prev_qp;
} QpBroadcast;

typedef struct {
    uint16_t slice_id;
    uint16_t group_id;
    uint8_t ssp;
    uint32_t data;
    uint8_t nbits;
} SyntaxElement;

typedef struct {
    uint16_t slice_id;
    uint16_t group_id;
    uint8_t opcode;
    uint32_t arg0;
    uint32_t arg1;
    uint32_t arg2;
    uint32_t arg3;
    uint8_t last;
} ModuleCommand;

typedef struct {
    uint16_t slice_id;
    uint16_t group_id;
    uint8_t opcode;
    uint8_t status;
    uint32_t value0;
    uint32_t value1;
    uint32_t value2;
} ModuleResponse;

typedef struct {
    uint16_t slice_id;
    uint16_t group_id;
    uint8_t component;
    uint32_t sample;
} LeftRecon;

typedef struct {
    uint16_t slice_id;
    uint16_t block_index;
    uint8_t pred_type;
} PredMap;
