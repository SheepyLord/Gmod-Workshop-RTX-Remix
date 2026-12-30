# Sound with a place: the game's mixer handed to head filters and rays (ADR 0690). MIT, no library but the C++ runtime and LZMA for packed maps.
add_library(nl_audio STATIC kernels.cpp kernels_avx2.cpp loudness.cpp materials.cpp scene.cpp mapfile.cpp hulls.cpp mapjob.cpp heads.cpp sides.cpp
  resampler.cpp tail.cpp render.cpp acoustics.cpp device.cpp tap.cpp)
# (this one file only: see the note at its top)
set_source_files_properties(kernels_avx2.cpp PROPERTIES COMPILE_OPTIONS "/arch:AVX2")
target_include_directories(nl_audio PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}")
# (records with signals in them are padded for the wide registers, on purpose)
target_compile_options(nl_audio PUBLIC /wd4324)
target_link_libraries(nl_audio PRIVATE nl_lzma nl_build_options ole32)

add_library(nl_audio_client SHARED module.cpp)
target_include_directories(nl_audio_client SYSTEM PRIVATE "${CMAKE_SOURCE_DIR}/third_party/gmod/include")
target_link_libraries(nl_audio_client PRIVATE nl_audio nl_build_options)
set_target_properties(nl_audio_client PROPERTIES OUTPUT_NAME gmcl_nlaudio_win64 PREFIX "")
target_link_options(nl_audio_client PRIVATE "/PDBALTPATH:gmcl_nlaudio_win64.pdb")

add_executable(nl_audio_tests ../../loader/tests/test_main.cpp tests/test_sound.cpp tests/test_rays.cpp tests/test_tap.cpp)
target_include_directories(nl_audio_tests PRIVATE ../../loader/tests)
target_link_libraries(nl_audio_tests PRIVATE nl_audio nl_build_options)
add_test(NAME nl_audio_tests COMMAND nl_audio_tests)
set_tests_properties(nl_audio_tests PROPERTIES TIMEOUT 120)

# Plays sounds through real maps into WAV files (tools/audio); run by hand, never by CTest.
add_executable(nl_audio_render tests/render_tool.cpp)
target_link_libraries(nl_audio_render PRIVATE nl_audio nl_build_options)
