cmake_minimum_required(VERSION 3.20)
project(fish_carry VERSION 0.0.1 LANGUAGES CXX)

# Path to a VISE source checkout at the revision in VISE_PIN. Only its plugin ABI header
# (sdk/include/vise.h) is used. Nothing is linked from it.
set(VISE_ROOT "" CACHE PATH "VISE source checkout (see VISE_PIN)")
if(NOT EXISTS "${VISE_ROOT}/sdk/include/vise.h")
    message(FATAL_ERROR "Set -DVISE_ROOT=<path to a VISE checkout>. See plugins/fish-carry/README.md.")
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()

set(VISE_INCLUDES "${VISE_ROOT}/sdk/include")

if(WIN32)
    add_library(fish_carry SHARED src/main.cpp src/carry.hpp src/pose.hpp)
    target_include_directories(fish_carry SYSTEM PRIVATE ${VISE_INCLUDES})
    set_target_properties(fish_carry PROPERTIES PREFIX "" OUTPUT_NAME "fish-carry" SUFFIX ".asi")
    if(MSVC)
        target_compile_options(fish_carry PRIVATE /W4 /permissive- /utf-8)
        set_property(TARGET fish_carry PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded")
    else()
        target_compile_options(fish_carry PRIVATE -Wall -Wextra -Wpedantic
            "-ffile-prefix-map=${CMAKE_SOURCE_DIR}=." "-ffile-prefix-map=${VISE_ROOT}=vise")
        # One self-contained file: no libstdc++, libgcc or libwinpthread DLLs beside it.
        # No timestamp in the file header, so the same source gives the same SHA-256.
        target_link_options(fish_carry PRIVATE -static -static-libgcc -static-libstdc++ -s
            -Wl,--no-insert-timestamp)
    endif()
else()
    # Not Windows: build and run the logic test only.
    enable_testing()
    add_executable(carry_test tests/carry_test.cpp src/carry.hpp src/pose.hpp)
    target_include_directories(carry_test SYSTEM PRIVATE ${VISE_INCLUDES})
    target_compile_options(carry_test PRIVATE -Wall -Wextra)
    add_test(NAME carry_test COMMAND carry_test)
endif()
