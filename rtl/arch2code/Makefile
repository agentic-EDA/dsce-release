REPO_ROOT := $(CURDIR)
A2C_DIR ?= $(HOME)/devdisk/arch2code
A2C_ROOT := $(A2C_DIR)
PROJECTNAME := dsce_frame
TB_TOP_MODULE := dsce_verif
HDL_TOP_MODULE := dsce_verif
include $(A2C_DIR)/include/make/a2c-common.mk

.PHONY: gen-rtl
gen-rtl:
	$(MAKE) gen A2C_SC_GEN_FILES=
