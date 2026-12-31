# Zstandard (BSD, see README.md), compiled as C. Third-party code keeps its own warning level and is not built with /WX, so a
# newer compiler warning cannot break the build.
file(GLOB nl_zstd_sources CONFIGURE_DEPENDS lib/common/*.c lib/compress/*.c lib/decompress/*.c)
add_library(nl_zstd STATIC EXCLUDE_FROM_ALL ${nl_zstd_sources})
target_include_directories(nl_zstd PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}/lib")
target_compile_definitions(nl_zstd PRIVATE ZSTD_LEGACY_SUPPORT=0)
target_compile_options(nl_zstd PRIVATE /W3)
