add_library(rtx_surface_gpu SHARED
  rtx_surface_gpu.cpp
  rtx_surface_gpu.h
)

target_include_directories(rtx_surface_gpu
  PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}
  PRIVATE ${CMAKE_SOURCE_DIR}/third_party/onnxruntime/include
)

target_link_libraries(rtx_surface_gpu PRIVATE nl_build_options)

add_executable(gpu_pbr_test
  gpu_pbr_test.cpp
)
target_link_libraries(gpu_pbr_test PRIVATE rtx_surface_gpu nl_build_options)
add_test(NAME gpu_pbr_test COMMAND gpu_pbr_test)
