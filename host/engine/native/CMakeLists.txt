cmake_minimum_required(VERSION 3.24)
project(EchostreamHostEngine VERSION 0.1.0 LANGUAGES C CXX)

if(NOT WIN32 OR NOT MINGW OR NOT CMAKE_SIZEOF_VOID_P EQUAL 8)
    message(FATAL_ERROR "Build the host engine with the Windows x64 UCRT64 toolchain.")
endif()

set(CMAKE_MODULE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/cmake")
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
set(BOOST_USE_STATIC ON)
set(ECHOSTREAM_CATALOG_BUILD ON)
set(SUNSHINE_TRAY 0)
set(SUNSHINE_PUBLISHER_NAME "EchoStream")
set(SUNSHINE_PUBLISHER_WEBSITE "https://github.com/rahulreddipalli/echostream")
set(SUNSHINE_PUBLISHER_ISSUE_URL "${SUNSHINE_PUBLISHER_WEBSITE}/issues")
list(APPEND SUNSHINE_DEFINITIONS
    PROJECT_NAME="EchoStream Host Engine"
    PROJECT_VERSION="${PROJECT_VERSION}"
    PROJECT_VERSION_MAJOR=${PROJECT_VERSION_MAJOR}
    PROJECT_VERSION_MINOR=${PROJECT_VERSION_MINOR}
    PROJECT_VERSION_PATCH=${PROJECT_VERSION_PATCH}
    PROJECT_VERSION_COMMIT="in-tree")

if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND CMAKE_CXX_COMPILER_VERSION VERSION_GREATER_EQUAL 15)
    add_compile_options($<$<COMPILE_LANGUAGE:CXX>:-Wno-template-body>)
endif()

include(dependencies/common)
include(compile_definitions/common)
include(targets/common)

add_executable(echostream_benchmark WIN32 src/platform/windows/benchmark_scene.cpp)
target_compile_features(echostream_benchmark PRIVATE cxx_std_17)
target_link_libraries(echostream_benchmark PRIVATE d3d11 d3dcompiler)
target_link_options(echostream_benchmark PRIVATE -static-libgcc -static-libstdc++)

install(TARGETS sunshine echostream_benchmark RUNTIME DESTINATION "." COMPONENT application)
install(FILES "${ZLIB}" DESTINATION "." COMPONENT application)
install(DIRECTORY src_assets/windows/assets/shaders DESTINATION assets COMPONENT assets)
