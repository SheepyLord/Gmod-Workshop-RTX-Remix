# MASM emits register-preserving leaf jumps; RC supplies the install identity.
enable_language(ASM_MASM)
enable_language(RC)
find_package(Python3 REQUIRED COMPONENTS Interpreter)

add_library(nl_proxy_logic STATIC activation.cpp backend.cpp wer_snapshots.cpp)
target_include_directories(nl_proxy_logic PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}")
target_link_libraries(nl_proxy_logic PUBLIC nl_core PRIVATE nl_build_options)
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/ui/mainmenu.js" NL_DIAGNOSTICS_SCRIPT)
string(REPLACE "\n" "\n)NLUI\"\nR\"NLUI(" NL_DIAGNOSTICS_SCRIPT "${NL_DIAGNOSTICS_SCRIPT}")
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/ui/labels.json" NL_DIAGNOSTICS_LABELS)
# MSVC limits a single literal to 16 KiB. Keep the seven UTF-8 catalogs byte-identical by
# concatenating raw literals at existing line boundaries (the combined data remains small).
string(REPLACE "\n" "\n)NLUI\"\nR\"NLUI(" NL_DIAGNOSTICS_LABELS "${NL_DIAGNOSTICS_LABELS}")
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/ui/read_notices.lua" NL_DIAGNOSTICS_NOTICES)
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/ui/menu_choices.lua" NL_MENU_CHOICES)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ui/mainmenu.js ui/labels.json)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ui/read_notices.lua)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ui/menu_choices.lua)
configure_file(ui/presentation_data.h.in "${CMAKE_CURRENT_BINARY_DIR}/generated/presentation_data.h" @ONLY)
add_library(nl_proxy_presentation STATIC presentation.cpp diagnostics.cpp loader_release.cpp exit_report.cpp fault_location.cpp loading_text.cpp)
target_include_directories(nl_proxy_presentation PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}")
target_include_directories(nl_proxy_presentation PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/generated")
target_link_libraries(nl_proxy_presentation PUBLIC nl_core nl_client_catalog PRIVATE nl_build_options)
# The loading window (ADR 0128): its own library so the tests can run it; user32/gdi32 bound at run time.
add_library(nl_proxy_window STATIC loading_window.cpp)
target_link_libraries(nl_proxy_window PUBLIC nl_proxy_presentation PRIVATE nl_build_options)

# Everything the bootstrap does once its hook runs, the same for every proxy and compiled once: what a proxy
# adds is its own export table and the hook that fits its game layout (bootstrap.cpp, ADR 0308).
add_library(nl_proxy_common STATIC startup.cpp runtime.cpp modules.cpp telemetry.cpp observer.cpp)
target_sources(nl_proxy_common PRIVATE accelerator_grant.cpp)
file(READ "${CMAKE_CURRENT_SOURCE_DIR}/ui/update-labels.json" NL_UPDATE_LABELS)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ui/update-labels.json)
configure_file(ui/update_labels.h.in "${CMAKE_CURRENT_BINARY_DIR}/generated/update_labels.h" @ONLY)
target_sources(nl_proxy_common PRIVATE update.cpp update_image.cpp update_window.cpp update_source.cpp update_package.cpp)
target_include_directories(nl_proxy_common PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/generated")
target_link_libraries(nl_proxy_common PUBLIC nl_proxy_logic nl_proxy_presentation nl_proxy_window nl_core PRIVATE nl_build_options)

add_custom_target(nl_check_proxy_exports
  COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/generate_exports.py" --name all --check
  VERBATIM)

# One bootstrap DLL: a proxy of System32's <name>.dll, built from the generated files in `generated_dir`, with the
# whole loader. Since loader 1.0.5 that is winmm.dll alone (ADR 0324):
#   nl_winmm    bin\win64\winmm.dll    the loader: starts it in <root>\bin\win64\gmod.exe (the x86-64 branch) at the
#                                      executable's entry point, and takes the launcher route when wsock32.dll asks
#   nl_wsock32  bin\win64\wsock32.dll  nl_add_forwarder below: forwards System32's wsock32.dll and hands the start in
#                                      <root>\gmod_win64.exe (the main, prerelease and dev branches) to winmm.dll
function(nl_add_proxy target name generated_dir)
  # The installer knows the loader's files by this name in their version resource (nl_winmm.dll, nl_wsock32.dll).
  set(NL_PROXY_TARGET "nl_${name}")
  set(NL_FILE_DESCRIPTION "GMod native loader bootstrap")
  # A bootstrap that marks the process it starts (bootstrap.cpp, "One start for each process") says so in its
  # version resource: the other file reads that from the mapped image to tell it from a loader up to 0.16.0.
  # ARGV3 "before-claim" leaves it out, for the tests' stand-in of such a loader.
  if(ARGC GREATER 3 AND "${ARGV3}" STREQUAL "before-claim")
    set(NL_PROXY_CLAIM_VALUE "")
  else()
    set(NL_PROXY_CLAIM_VALUE "\n      VALUE \"Comments\", \"One start per process: NATIVE_LOADER_CLAIM\\0\"")
  endif()
  configure_file(version.rc.in "${CMAKE_CURRENT_BINARY_DIR}/${target}/version.rc" @ONLY)
  add_library(${target} SHARED bootstrap.cpp "${generated_dir}/thunks.asm" "${generated_dir}/${name}.def"
    "${CMAKE_CURRENT_BINARY_DIR}/${target}/version.rc")
  if(ARGV3 STREQUAL "test-hooks")
    target_sources(${target} PRIVATE $<TARGET_OBJECTS:nl_test_account>)
    target_sources(${target} PRIVATE update_source.cpp)
    target_compile_definitions(${target} PRIVATE NL_TEST_HOOKS)
    target_sources(${target} PRIVATE $<TARGET_OBJECTS:nl_test_keys>)
  elseif(NL_RELEASE_BUILD)
    target_compile_definitions(${target} PRIVATE NL_RELEASE_BUILD)
  endif()
  set_target_properties(${target} PROPERTIES OUTPUT_NAME ${name})
  # bootstrap.cpp includes "exports.h": this proxy's.
  target_include_directories(${target} PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/${generated_dir}")
  target_link_libraries(${target} PRIVATE nl_proxy_common nl_build_options)
  # Without the linker's own manifest, which asks for nothing here: Windows adds nine characters to the path to look for
  # it, and then refuses to load the updater's saved copy of this DLL from a path of 251 characters or more.
  target_link_options(${target} PRIVATE /MANIFEST:NO)
  # C++ switches from nl_build_options do not apply to ml64.exe or rc.exe.
  set_source_files_properties("${generated_dir}/thunks.asm" PROPERTIES COMPILE_OPTIONS "/nologo")
  add_dependencies(${target} nl_check_proxy_exports)
endfunction()

# bin\win64\wsock32.dll from loader 1.0.5 on (ADR 0324): System32's wsock32.dll forwarded, and the launcher route
# handed to the loader's winmm.dll beside it. None of the loader is linked into it (forwarder.cpp alone, with the
# generated export table). Its version resource is the loader's second file's, nl_wsock32.dll, as the installer, the
# updater and the package know it. ARGV1 "test-hooks" marks a test build in that resource, as nl_add_proxy does.
function(nl_add_forwarder target)
  set(NL_PROXY_TARGET "nl_wsock32")
  set(NL_FILE_DESCRIPTION "GMod native loader: wsock32.dll forwarder")
  set(NL_PROXY_CLAIM_VALUE "\n      VALUE \"Comments\", \"Forwards to System32's wsock32.dll; the loader is winmm.dll\\0\"")
  configure_file(version.rc.in "${CMAKE_CURRENT_BINARY_DIR}/${target}/version.rc" @ONLY)
  add_library(${target} SHARED forwarder.cpp generated/wsock32/thunks.asm generated/wsock32/wsock32.def
    "${CMAKE_CURRENT_BINARY_DIR}/${target}/version.rc")
  if(ARGC GREATER 1 AND "${ARGV1}" STREQUAL "test-hooks")
    target_compile_definitions(${target} PRIVATE NL_TEST_HOOKS)
  elseif(NL_RELEASE_BUILD)
    target_compile_definitions(${target} PRIVATE NL_RELEASE_BUILD)
  endif()
  set_target_properties(${target} PROPERTIES OUTPUT_NAME wsock32)
  target_include_directories(${target} PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}" "${CMAKE_CURRENT_SOURCE_DIR}/generated/wsock32")
  target_link_libraries(${target} PRIVATE nl_build_options)
  target_link_options(${target} PRIVATE /MANIFEST:NO)  # as nl_add_proxy
  set_source_files_properties(generated/wsock32/thunks.asm PROPERTIES COMPILE_OPTIONS "/nologo")
  add_dependencies(${target} nl_check_proxy_exports)
endfunction()

nl_add_proxy(nl_winmm winmm generated)
nl_add_forwarder(nl_wsock32)
# For the tests only, never shipped: a winmm.dll that takes the start without saying so, as every loader up
# to 0.16.0 does. wsock32.dll must still leave such a process alone (bootstrap.cpp, "One start for each process").
nl_add_proxy(nl_winmm_before_claim winmm generated before-claim)
set_target_properties(nl_winmm_before_claim PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/before-claim"
  ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/before-claim"
  PDB_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/before-claim")
target_compile_definitions(nl_winmm_before_claim PRIVATE NL_TEST_NO_CLAIM)

# The test pair with test hooks: the loader's winmm.dll and the forwarder beside it, in one folder as the bundle has them.
foreach(name IN ITEMS winmm wsock32)
  if(name STREQUAL "winmm")
    nl_add_proxy(nl_winmm_signed_test winmm generated test-hooks)
  else()
    nl_add_forwarder(nl_wsock32_signed_test test-hooks)
  endif()
  set_target_properties(nl_${name}_signed_test PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/test-hooks"
    ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/test-hooks"
    PDB_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/test-hooks")
endforeach()
# Test-only second pair with distinct version resources, for an actual cross-version startup trial.
# Its version is the project's one minor version up, every field written consistently (the version resource's fixed
# and displayed versions must agree), so a version bump of the project never breaks the update fixtures.
function(nl_update_fixture name generated_dir)
  math(EXPR PROJECT_VERSION_MINOR "${PROJECT_VERSION_MINOR} + 1")
  set(PROJECT_VERSION_PATCH 0)
  set(PROJECT_VERSION "${PROJECT_VERSION_MAJOR}.${PROJECT_VERSION_MINOR}.0")
  set(target nl_${name}_update_fixture)
  if(name STREQUAL "wsock32")
    nl_add_forwarder(${target} test-hooks)
  else()
    nl_add_proxy(${target} ${name} ${generated_dir} test-hooks)
  endif()
  set_target_properties(${target} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/update-fixture"
    ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/update-fixture" PDB_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/update-fixture")
endfunction()
nl_update_fixture(winmm generated)
nl_update_fixture(wsock32 generated/wsock32)
add_subdirectory(tests)
