# podman build --layers -t dsce:release .
# podman run --rm dsce:release
# For a proxy on localhost, add --network=host to podman build.
FROM docker.io/arch2code/a2c-dev:2.0
WORKDIR /dsce
COPY rtl/ rtl/
# https://github.com/arch2code/arch2code
# Verilator 5.038 accepts a single hierarchy level in defparam.
RUN sed -i "/defparam dut.pqr_/d" rtl/arch2code/user/dsce_frame_tb_wrapper.sv \
 && sed -i "s/dsce_pqr pqr_c/dsce_pqr #(.PQR_NATIVE_420(dsce_case_config_pkg::DSC_NATIVE_420 != 0)) pqr_c/" rtl/arch2code/rtl/dsce_dsce_frame.sv
RUN cmake -S rtl/arch2code -B /build/rtl -DCASE_PACKAGE=/dsce/rtl/arch2code/example-config/dsce_case_config_pkg.sv || (tail -60 /build/rtl/verilate.log && exit 1)
RUN cmake --build /build/rtl --parallel 8

# https://github.com/chronon-sim/chronon
WORKDIR /src
RUN set -eu; fetch() { mkdir "$1"; curl -fsSL --retry 3 "https://codeload.github.com/$2/tar.gz/$3" -o source.tar.gz; tar xzf source.tar.gz -C "$1" --strip-components=1; }; \
    fetch runtime chronon-sim/chronon 772c2996de96b776cd181fdb590624223f8766c5; \
    fetch stdexec NVIDIA/stdexec nvhpc-25.09; \
    fetch fmt fmtlib/fmt 10.1.1; \
    curl -fsSL --retry 3 https://github.com/google/perfetto/releases/download/v56.1/perfetto-cpp-sdk-src.zip -o sdk.zip; \
    python3 -m zipfile -e sdk.zip perfetto
# Use Chronon's runtime target directly with the headers from stdexec.
RUN printf '%s\n' \
    'cmake_minimum_required(VERSION 3.20)' \
    'project(dsce LANGUAGES C CXX)' \
    'find_package(Threads REQUIRED)' \
    'find_package(ZLIB REQUIRED)' \
    'find_package(yaml-cpp REQUIRED)' \
    'add_library(yaml-cpp::yaml-cpp ALIAS yaml-cpp)' \
    'add_subdirectory(fmt)' \
    'add_library(STDEXEC::stdexec INTERFACE IMPORTED)' \
    'target_include_directories(STDEXEC::stdexec INTERFACE /src/stdexec/include)' \
    'add_library(perfetto_sdk STATIC perfetto/perfetto.cc)' \
    'target_include_directories(perfetto_sdk SYSTEM PUBLIC /src/perfetto)' \
    'add_library(chronon_compile_options INTERFACE)' \
    'set(CHRONON_ENABLE_OUTPORT_CANCELLATION ON)' \
    'add_subdirectory(runtime/src)' > CMakeLists.txt \
 && cmake -S . -B /build/model -DCMAKE_CXX_FLAGS=-O1 \
 && cmake --build /build/model --target chronon --parallel 4
COPY chronon/ model/
RUN printf '%s\n' \
    'file(READ model/generation-manifest.json manifest)' \
    'string(JSON sources GET "${manifest}" subc_enabled_sources)' \
    'string(JSON count LENGTH "${sources}")' \
    'math(EXPR last "${count}-1")' \
    'add_executable(dsce_v2_full model/chronon/src/full_main.cpp)' \
    'foreach(i RANGE ${last})' \
    '  string(JSON src GET "${sources}" ${i})' \
    '  target_sources(dsce_v2_full PRIVATE model/${src})' \
    'endforeach()' \
    'target_include_directories(dsce_v2_full PRIVATE model/chronon/include model/subc/include model/subc)' \
    'target_link_libraries(dsce_v2_full PRIVATE chronon)' >> CMakeLists.txt \
 && cmake -S . -B /build/model \
 && cmake --build /build/model --target dsce_v2_full --parallel 4

# Run both encoders on the same RGB frame and compare the complete DSCF files.
WORKDIR /src/model
ENTRYPOINT []
CMD set -eu; \
    /build/model/dsce_v2_full chronon/yaml/baseline.yaml; \
    dd if=out.dsc of=/tmp/pps.bin bs=1 skip=4 count=128 status=none; \
    /build/rtl/dsce_frame_rtl --case example-case/case.cfg --ppm example-case/input.ppm \
        --pps /tmp/pps.bin --config-id 0 --max-cycles 20000000 --output /tmp/rtl; \
    cmp out.dsc /tmp/rtl/pass-c0-t00/attempt-0/out.dsc; \
    echo 'PASS: Chronon and RTL produced identical DSCF files (96x64)'; \
    sha256sum out.dsc
