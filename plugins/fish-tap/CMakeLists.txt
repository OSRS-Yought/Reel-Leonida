cmake_minimum_required(VERSION 3.20)
project(fish_tap VERSION 0.1.0 LANGUAGES CXX)

# Path to a VISE source checkout at the revision in VISE_PIN. Only its headers are used:
# sdk/include (plugin ABI) and core/include (native tracer API). Nothing is linked from it.
set(VISE_ROOT "" CACHE PATH "VISE source checkout (see VISE_PIN)")
if(NOT EXISTS "${VISE_ROOT}/sdk/include/vise.h" OR
   NOT EXISTS "${VISE_ROOT}/core/include/vise/native_tracer.hpp")
    message(FATAL_ERROR "Set -DVISE_ROOT=<path to a VISE checkout>. See plugins/fish-tap/README.md.")
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()

set(VISE_INCLUDES "${VISE_ROOT}/sdk/include" "${VISE_ROOT}/core/include")

if(WIN32)
    add_library(fish_tap SHARED src/main.cpp src/tap.hpp)
    target_include_directories(fish_tap SYSTEM PRIVATE ${VISE_INCLUDES})
    set_target_properties(fish_tap PROPERTIES PREFIX "" OUTPUT_NAME "fish-tap" SUFFIX ".asi")
    if(MSVC)
        target_compile_options(fish_tap PRIVATE /W4 /permissive- /utf-8)
        set_property(TARGET fish_tap PROPERTY MSVC_RUNTIME_LIBRARY "MultiThreaded")
    else()
        target_compile_options(fish_tap PRIVATE -Wall -Wextra -Wpedantic
            "-ffile-prefix-map=${CMAKE_SOURCE_DIR}=." "-ffile-prefix-map=${VISE_ROOT}=vise")
        # One self-contained file: no libstdc++, libgcc or libwinpthread DLLs beside it.
        # No timestamp in the file header, so the same source gives the same SHA-256.
        target_link_options(fish_tap PRIVATE -static -static-libgcc -static-libstdc++ -s
            -Wl,--no-insert-timestamp)
    endif()
else()
    # Not Windows: build and run the logic test only.
    enable_testing()
    add_executable(tap_test tests/tap_test.cpp src/tap.hpp)
    target_include_directories(tap_test SYSTEM PRIVATE ${VISE_INCLUDES})
    target_compile_options(tap_test PRIVATE -Wall -Wextra)
    add_test(NAME tap_test COMMAND tap_test)
endif()
