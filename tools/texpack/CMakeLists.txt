# Packs the textures of the RTX package's Remix mods (ADR 0750). build.ps1 builds it, tools/pack_textures.py runs it.
#
# A project of its own: the root CMakeLists.txt is a source of every packaged module's record (tools/ci/pins.json), so a line
# there would make all of them stale.
cmake_minimum_required(VERSION 3.25)
project(texpack DESCRIPTION "Texture packer of the RTX package" LANGUAGES C CXX)

if(NOT MSVC OR NOT CMAKE_SIZEOF_VOID_P EQUAL 8)
  message(FATAL_ERROR "texpack is built with MSVC x64 (tools/texpack/build.ps1).")
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

add_subdirectory(../../third_party/zstd zstd)
add_executable(texpack texpack.cpp)
target_link_libraries(texpack PRIVATE nl_zstd)
target_compile_options(texpack PRIVATE /W4 /WX /permissive- /utf-8 /Zc:__cplusplus /Zc:preprocessor)
target_compile_definitions(texpack PRIVATE WIN32_LEAN_AND_MEAN NOMINMAX UNICODE _UNICODE _WIN32_WINNT=0x0A00)
