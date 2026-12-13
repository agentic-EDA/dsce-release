REPO_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../..)
A2C_DIR ?= $(HOME)/devdisk/arch2code
A2C_ROOT := $(A2C_DIR)
PROJECTNAME := dsce_frame
TB_TOP_MODULE := dsce_verif
HDL_TOP_MODULE := dsce_verif
include $(A2C_ROOT)/include/make/a2c-common.mk
