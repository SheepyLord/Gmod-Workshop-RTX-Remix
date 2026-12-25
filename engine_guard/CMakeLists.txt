# The engine guard (R23, ADR 0130): a client and a server binary module from one source.
add_library(nl_engine_guard STATIC guard.cpp watchdog.cpp load_overlay.cpp load_activity.cpp load_eta.cpp crash_report.cpp
  colour_cap.cpp poster.cpp queue_check.cpp run_check.cpp target_check.cpp matrix_guard.cpp
  game_root.cpp packed_reader.cpp render_recipes.cpp render_recipe_write.cpp eye_alias.cpp threaded_cancel.cpp reshade_settings.cpp)
target_include_directories(nl_engine_guard PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}")
target_link_libraries(nl_engine_guard PRIVATE nl_core nl_build_options user32 gdi32)

foreach(realm IN ITEMS client server)
  if(realm STREQUAL "client")
    set(prefix gmcl)
  else()
    set(prefix gmsv)
  endif()
  add_library(nl_engine_guard_${realm} SHARED module.cpp)
  target_include_directories(nl_engine_guard_${realm} SYSTEM PRIVATE "${CMAKE_SOURCE_DIR}/third_party/gmod/include")
  target_link_libraries(nl_engine_guard_${realm} PRIVATE nl_engine_guard nl_build_options)
  target_compile_definitions(nl_engine_guard_${realm} PRIVATE NL_ENGINE_GUARD_REALM="${realm}")
  if(realm STREQUAL "server")
    # The menu loads the gmsv_ copy: only it has the load overlay's functions (R24, ADR 0134).
    target_compile_definitions(nl_engine_guard_${realm} PRIVATE NL_ENGINE_GUARD_MENU=1)
  endif()
  set_target_properties(nl_engine_guard_${realm} PROPERTIES OUTPUT_NAME ${prefix}_nlengineguard_win64 PREFIX "")
endforeach()

add_executable(nl_engine_guard_tests ../loader/tests/test_main.cpp tests/test_guard.cpp tests/test_overlay.cpp
  tests/test_load_activity.cpp tests/test_load_eta.cpp tests/test_crash_report.cpp tests/test_colour_cap.cpp
  tests/test_poster.cpp tests/test_queue_check.cpp tests/test_run_check.cpp tests/test_target_check.cpp
  tests/test_matrix_guard.cpp tests/test_game_root.cpp tests/test_render_recipes.cpp tests/test_render_recipe_write.cpp
  tests/test_threaded_cancel.cpp tests/test_reshade_settings.cpp tests/test_packed_reader.cpp)
target_include_directories(nl_engine_guard_tests PRIVATE ../loader/tests)
# The recipe tests run the loader's original x86-64 patches on private copies of the engine bytes.
target_link_libraries(nl_engine_guard_tests PRIVATE nl_engine_guard nl_core nl_build_options)
# A fixture with the loader's read ABI, copied by the test into an isolated game layout.
add_library(nl_engine_guard_fake_reader SHARED tests/fake_packed_reader.cpp)
target_link_libraries(nl_engine_guard_fake_reader PRIVATE nl_build_options)
add_dependencies(nl_engine_guard_tests nl_engine_guard_fake_reader)
target_compile_definitions(nl_engine_guard_tests PRIVATE
  NL_PACKED_READER_FIXTURE=L"$<TARGET_FILE:nl_engine_guard_fake_reader>"
  NL_ENGINE_GUARD_MODULE_SOURCE="${CMAKE_CURRENT_SOURCE_DIR}/module.cpp")
add_test(NAME nl_engine_guard_tests COMMAND nl_engine_guard_tests)
set_tests_properties(nl_engine_guard_tests PROPERTIES TIMEOUT 60)

# End to end (ADR 0130): a stand-in materialsystem.dll whose code holds the call site, and a test of its own
# (a separate process: the tests above must see no materialsystem.dll).
enable_language(ASM_MASM)
add_library(nl_engine_guard_fake_materialsystem SHARED tests/fake_materialsystem.cpp tests/fake_materialsystem.asm)
target_link_libraries(nl_engine_guard_fake_materialsystem PRIVATE nl_build_options)
set_target_properties(nl_engine_guard_fake_materialsystem PROPERTIES OUTPUT_NAME materialsystem PREFIX "")
add_executable(nl_engine_guard_detour_tests ../loader/tests/test_main.cpp tests/test_detour.cpp)
target_include_directories(nl_engine_guard_detour_tests PRIVATE ../loader/tests)
target_link_libraries(nl_engine_guard_detour_tests PRIVATE nl_engine_guard nl_build_options)
add_dependencies(nl_engine_guard_detour_tests nl_engine_guard_fake_materialsystem)
add_test(NAME nl_engine_guard_detour_tests COMMAND nl_engine_guard_detour_tests)
set_tests_properties(nl_engine_guard_detour_tests PROPERTIES TIMEOUT 60)

# The colour cap end to end (ADR 0190): a stand-in shaderapidx9.dll whose four colour functions wrap above 1 as the
# game's do, and a stand-in Remix d3d9.dll, both in a folder of their own (a d3d9.dll beside other programs would be
# loaded by them), and a test process of its own that loads them by path.
set(nl_colour_fakes "${CMAKE_CURRENT_BINARY_DIR}/colour_fakes")
add_library(nl_engine_guard_fake_shaderapi SHARED tests/fake_shaderapi.cpp tests/fake_shaderapi.asm)
target_link_libraries(nl_engine_guard_fake_shaderapi PRIVATE nl_build_options)
# The vtable must hold the functions themselves, not incremental linking's jump thunks.
target_link_options(nl_engine_guard_fake_shaderapi PRIVATE /INCREMENTAL:NO)
set_target_properties(nl_engine_guard_fake_shaderapi PROPERTIES OUTPUT_NAME shaderapidx9 PREFIX ""
  RUNTIME_OUTPUT_DIRECTORY "${nl_colour_fakes}" LIBRARY_OUTPUT_DIRECTORY "${nl_colour_fakes}"
  ARCHIVE_OUTPUT_DIRECTORY "${nl_colour_fakes}")
add_library(nl_engine_guard_fake_d3d9 SHARED tests/fake_remix_d3d9.cpp)
target_link_libraries(nl_engine_guard_fake_d3d9 PRIVATE nl_build_options)
set_target_properties(nl_engine_guard_fake_d3d9 PROPERTIES OUTPUT_NAME d3d9 PREFIX ""
  RUNTIME_OUTPUT_DIRECTORY "${nl_colour_fakes}" LIBRARY_OUTPUT_DIRECTORY "${nl_colour_fakes}"
  ARCHIVE_OUTPUT_DIRECTORY "${nl_colour_fakes}")
# The render recipes ask the engine which line it is (ADR 0309): a stand-in vstdlib.dll whose factory the test sets.
add_library(nl_engine_guard_fake_vstdlib SHARED tests/fake_vstdlib.cpp)
target_link_libraries(nl_engine_guard_fake_vstdlib PRIVATE nl_build_options)
set_target_properties(nl_engine_guard_fake_vstdlib PROPERTIES OUTPUT_NAME vstdlib PREFIX ""
  RUNTIME_OUTPUT_DIRECTORY "${nl_colour_fakes}" LIBRARY_OUTPUT_DIRECTORY "${nl_colour_fakes}"
  ARCHIVE_OUTPUT_DIRECTORY "${nl_colour_fakes}")
add_executable(nl_engine_guard_colour_tests ../loader/tests/test_main.cpp tests/test_colour_cap_e2e.cpp)
target_include_directories(nl_engine_guard_colour_tests PRIVATE ../loader/tests)
target_link_libraries(nl_engine_guard_colour_tests PRIVATE nl_engine_guard nl_build_options)
target_compile_definitions(nl_engine_guard_colour_tests PRIVATE NL_COLOUR_FAKES_DIR=L"${nl_colour_fakes}")
add_dependencies(nl_engine_guard_colour_tests nl_engine_guard_fake_shaderapi nl_engine_guard_fake_d3d9
  nl_engine_guard_fake_vstdlib)
add_test(NAME nl_engine_guard_colour_tests COMMAND nl_engine_guard_colour_tests)
set_tests_properties(nl_engine_guard_colour_tests PROPERTIES TIMEOUT 60)

# The eye alias end to end (ADR 0341): a stand-in stdshader_dx6.dll that looks the fixes' client module up as the eye
# shaders do, and stand-ins of that module under both engine lines' names, in a folder of their own, and a test
# process of its own that loads them by path.
set(nl_eye_fakes "${CMAKE_CURRENT_BINARY_DIR}/eye_fakes")
add_library(nl_engine_guard_fake_eye_shader SHARED tests/fake_eye_shader.cpp)
add_library(nl_engine_guard_fake_fixes_main SHARED tests/fake_eye_fixes.cpp)
add_library(nl_engine_guard_fake_fixes_x86 SHARED tests/fake_eye_fixes.cpp)
set(nl_eye_fake_targets nl_engine_guard_fake_eye_shader nl_engine_guard_fake_fixes_main nl_engine_guard_fake_fixes_x86)
set(nl_eye_fake_names stdshader_dx6 gmcl_RTXFixesBinaryMain_win64 gmcl_RTXFixesBinary_win64)
foreach(fake_target name IN ZIP_LISTS nl_eye_fake_targets nl_eye_fake_names)
  target_link_libraries(${fake_target} PRIVATE nl_build_options)
  set_target_properties(${fake_target} PROPERTIES OUTPUT_NAME ${name} PREFIX ""
    RUNTIME_OUTPUT_DIRECTORY "${nl_eye_fakes}" LIBRARY_OUTPUT_DIRECTORY "${nl_eye_fakes}"
    ARCHIVE_OUTPUT_DIRECTORY "${nl_eye_fakes}")
endforeach()
add_executable(nl_engine_guard_eye_tests ../loader/tests/test_main.cpp tests/test_eye_alias.cpp)
target_include_directories(nl_engine_guard_eye_tests PRIVATE ../loader/tests)
target_link_libraries(nl_engine_guard_eye_tests PRIVATE nl_engine_guard nl_build_options)
target_compile_definitions(nl_engine_guard_eye_tests PRIVATE NL_EYE_FAKES_DIR=L"${nl_eye_fakes}")
add_dependencies(nl_engine_guard_eye_tests nl_engine_guard_fake_eye_shader nl_engine_guard_fake_fixes_main
  nl_engine_guard_fake_fixes_x86)
add_test(NAME nl_engine_guard_eye_tests COMMAND nl_engine_guard_eye_tests)
set_tests_properties(nl_engine_guard_eye_tests PROPERTIES TIMEOUT 60)
