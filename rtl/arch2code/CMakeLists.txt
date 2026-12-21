cmake_minimum_required(VERSION 3.20)
project(dsce_frame_rtl LANGUAGES CXX)

set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(CASE_PACKAGE "" CACHE FILEPATH "Generated dsce_case_config_pkg.sv for the active case")
set(STALL_MODULUS "0" CACHE STRING "Frame-output backpressure modulus")
set(STALL_SEED "0" CACHE STRING "Nonzero 16-bit LFSR backpressure seed")
set(VERILATOR_BIN "verilator" CACHE FILEPATH "Verilator executable")
if(NOT CASE_PACKAGE OR NOT EXISTS "${CASE_PACKAGE}")
  message(FATAL_ERROR "CASE_PACKAGE must name a generated dsce_case_config_pkg.sv")
endif()
if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/user/dsce_frame_tb.cpp")
  message(FATAL_ERROR "The G5 Verilator driver is missing")
endif()

find_program(VERILATOR_EXECUTABLE NAMES verilator HINTS "${VERILATOR_BIN}" REQUIRED)
execute_process(
  COMMAND "${VERILATOR_EXECUTABLE}" --getenv VERILATOR_ROOT
  OUTPUT_VARIABLE VERILATOR_ROOT
  OUTPUT_STRIP_TRAILING_WHITESPACE
  COMMAND_ERROR_IS_FATAL ANY)
find_package(Threads REQUIRED)

set(LOCAL_INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/interfaces/rdy_vld/rdy_vld_if.sv")
set(A2C_ROOT "$ENV{A2C_DIR}" CACHE PATH "arch2code installation root")
if(NOT A2C_ROOT)
  set(A2C_ROOT "$ENV{HOME}/devdisk/arch2code")
endif()
if(EXISTS "${LOCAL_INTERFACE}")
  set(RTL_INTERFACE "${LOCAL_INTERFACE}")
else()
  set(RTL_INTERFACE "${A2C_ROOT}/interfaces/rdy_vld/rdy_vld_if.sv")
endif()
set(DESIGN_PACKAGE "${CMAKE_CURRENT_SOURCE_DIR}/rtl/dsce_dsce_frame_package.sv")
set(DIRECT_LEAVES "${CMAKE_CURRENT_SOURCE_DIR}/../direct_leaves.sv")
set(WRAPPER "${CMAKE_CURRENT_SOURCE_DIR}/user/dsce_frame_tb_wrapper.sv")
file(GLOB RTL_MODULES CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/rtl/dsce_*.sv")
list(REMOVE_ITEM RTL_MODULES "${DESIGN_PACKAGE}")
set(RTL_SOURCES
  "${RTL_INTERFACE}"
  "${CASE_PACKAGE}"
  "${DESIGN_PACKAGE}"
  ${RTL_MODULES}
  "${DIRECT_LEAVES}"
  "${WRAPPER}")
file(GLOB USER_INCLUDES CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/user/*.svh" "${CMAKE_CURRENT_SOURCE_DIR}/user/*.hpp")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${RTL_SOURCES} ${USER_INCLUDES})

option(DSCE_BAND_STREAM "Two-column RGB CBR line input and band output" OFF)
option(DSCE_COMPACT "Enable compact PQR and line storage for the example case" OFF)
if(DSCE_BAND_STREAM)
  if(NOT DSCE_COMPACT)
    message(FATAL_ERROR "DSCE_BAND_STREAM requires DSCE_COMPACT=ON")
  endif()
  list(PREPEND RTL_SOURCES -DDSCE_BAND_STREAM)
endif()
if(DSCE_COMPACT)
  list(PREPEND RTL_SOURCES -DDSCE_COMPACT_PQR -DDSCE_COMPACT_LINE_STORE -DDSCE_FIXED_SSP)
endif()

set(OBJ_DIR "${CMAKE_BINARY_DIR}/obj_dir")
set(VERILATE_LOG "${CMAKE_BINARY_DIR}/verilate.log")
# Verilator reuses an existing Mdir; remove it so split translation units from
# an older elaboration cannot reference signals the new model no longer has.
file(REMOVE_RECURSE "${OBJ_DIR}")
execute_process(
  COMMAND "${VERILATOR_EXECUTABLE}"
    --cc --top-module dsce_frame_tb_wrapper
    -GSTALL_MODULUS=${STALL_MODULUS}
    -GSTALL_SEED=${STALL_SEED}
    --output-split 2000 --output-split-cfuncs 200
    --Mdir "${OBJ_DIR}"
    "-I${CMAKE_CURRENT_SOURCE_DIR}/rtl"
    -Wall --Wno-fatal --Wno-UNUSEDPARAM --Wno-DECLFILENAME
    ${RTL_SOURCES}
  WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
  OUTPUT_FILE "${VERILATE_LOG}"
  ERROR_FILE "${VERILATE_LOG}"
  COMMAND_ERROR_IS_FATAL ANY)

file(GLOB VERILATED_SOURCES CONFIGURE_DEPENDS "${OBJ_DIR}/*.cpp")
list(APPEND VERILATED_SOURCES
  "${VERILATOR_ROOT}/include/verilated.cpp"
  "${VERILATOR_ROOT}/include/verilated_threads.cpp")
if(NOT VERILATED_SOURCES)
  message(FATAL_ERROR "Verilator generated no C++ translation units")
endif()
add_executable(dsce_frame_rtl user/dsce_frame_tb.cpp ${VERILATED_SOURCES})
target_compile_features(dsce_frame_rtl PRIVATE cxx_std_20)
# The Verilated model is very large; -O1 keeps build memory bounded while the
# simulation remains cycle-equivalent.
target_compile_options(dsce_frame_rtl PRIVATE -O1)
target_include_directories(dsce_frame_rtl PRIVATE
  "${OBJ_DIR}"
  "${VERILATOR_ROOT}/include"
  "${VERILATOR_ROOT}/include/vltstd")
target_link_libraries(dsce_frame_rtl PRIVATE Threads::Threads)

add_custom_target(rtl-lint
  COMMAND "${VERILATOR_EXECUTABLE}" --lint-only "${CMAKE_CURRENT_SOURCE_DIR}/lint_waivers.vlt"
    --top-module dsce_frame_tb_wrapper -GSTALL_MODULUS=${STALL_MODULUS}
    "-I${CMAKE_CURRENT_SOURCE_DIR}/rtl"
    -Wall --Wno-UNUSEDPARAM --Wno-DECLFILENAME ${RTL_SOURCES}
  WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
  COMMENT "Lint the complete case-specific DSCE RTL")
