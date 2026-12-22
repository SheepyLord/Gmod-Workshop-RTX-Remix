# The time limits in this file end a test that hangs, and judge nothing: beside other builds these tests took ten times their
# usual time and met the shorter limits that stood here (busy_computer.py, docs/TESTING.md).
add_executable(nl_backend_tests ../../tests/test_main.cpp test_backend.cpp)
target_include_directories(nl_backend_tests PRIVATE ../../tests)
target_link_libraries(nl_backend_tests PRIVATE nl_proxy_logic nl_core nl_build_options)
add_test(NAME nl_backend_tests COMMAND nl_backend_tests)

add_executable(nl_proxy_tests
  ../../tests/test_main.cpp test_activation.cpp test_proxy.cpp test_presentation.cpp test_presentation_hooks.cpp
  test_runtime.cpp test_exit_report.cpp test_fault_location.cpp test_loader_release.cpp test_loading.cpp ../runtime.cpp ../modules.cpp)
target_sources(nl_proxy_tests PRIVATE test_accelerator_grant.cpp ../accelerator_grant.cpp)
target_include_directories(nl_proxy_tests PRIVATE ../../tests)
target_link_libraries(nl_proxy_tests PRIVATE nl_proxy_logic nl_proxy_presentation nl_proxy_window nl_build_options)
target_compile_definitions(nl_proxy_tests PRIVATE
  NL_PROXY_DLL_PATH="$<TARGET_FILE:nl_winmm>"
  NL_PROXY_WSOCK32_PATH="$<TARGET_FILE:nl_wsock32>"
  NL_PROXY_BEFORE_CLAIM_PATH="$<TARGET_FILE:nl_winmm_before_claim>"
  NL_OTHER_WINMM_PATH="$<TARGET_FILE:nl_other_winmm>"
  NL_NO_NOTIFICATION_PATH="$<TARGET_FILE:nl_winmm_no_notification>"
  NL_PROXY_HOST_PATH="$<TARGET_FILE:nl_proxy_host>"
  NL_FALLBACK_HOST_PATH="$<TARGET_FILE:nl_fallback_host>"
  NL_MAIN_HOST_PATH="$<TARGET_FILE:nl_main_host>"
  NL_MAIN_LAUNCHER_PATH="$<TARGET_FILE:nl_main_launcher>"
  NL_MAIN_LAUNCHER_E9_PATH="$<TARGET_FILE:nl_main_launcher_e9>"
  NL_MAIN_LAUNCHER_FF25_PATH="$<TARGET_FILE:nl_main_launcher_ff25>"
  NL_MAIN_LAUNCHER_CHAIN_PATH="$<TARGET_FILE:nl_main_launcher_chain>"
  NL_MAIN_LAUNCHER_SHORT_PATH="$<TARGET_FILE:nl_main_launcher_short>"
  NL_MAIN_LAUNCHER_MISSING_PATH="$<TARGET_FILE:nl_main_launcher_missing>"
  NL_LATE_LAUNCHER_PATH="$<TARGET_FILE:nl_late_launcher>"
  NL_MAIN_LAUNCHER_EXTERNAL_PATH="$<TARGET_FILE:nl_main_launcher_external>"
  NL_PROXY_SCRATCH_ROOT="${CMAKE_CURRENT_BINARY_DIR}/scratch")

# What the synthetic game does once it runs (the probes, the marker): one copy for both stand-ins.
# The SDK import library gives whatever links it a real static WINMM.dll import.
# ADR 0394: the RTX client module's automatic consent (loader/client/update_consent.cpp, the loader's own review and
# consent code) with the test seams, for the synthetic game's --auto-update and --auto-withdraw probes. The binaries that
# run it take the test key (nl_test_keys), as the test proxies do.
add_library(nl_client_update_test STATIC ../../client/update_consent.cpp ../update_image.cpp ../update_package.cpp)
target_compile_definitions(nl_client_update_test PRIVATE NL_TEST_HOOKS)
target_include_directories(nl_client_update_test PUBLIC "${PROJECT_SOURCE_DIR}/loader/client"
  PRIVATE "${PROJECT_SOURCE_DIR}/loader/proxy")
target_link_libraries(nl_client_update_test PUBLIC nl_client_catalog nl_proxy_logic nl_core PRIVATE nl_build_options)
add_library(nl_proxy_host_logic STATIC host_logic.cpp activation_probe.cpp session_probe.cpp)
target_sources(nl_proxy_host_logic PRIVATE update_probe.cpp auto_update_probe.cpp)
target_compile_definitions(nl_proxy_host_logic PRIVATE NL_TEST_HOOKS)
target_include_directories(nl_proxy_host_logic PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}")
target_link_libraries(nl_proxy_host_logic PUBLIC nl_client_update_test nl_core winmm PRIVATE nl_build_options)
# The x86-64 branch's bin\win64\gmod.exe: the loader's winmm.dll loads with it.
add_executable(nl_proxy_host host.cpp $<TARGET_OBJECTS:nl_test_keys>)
target_link_libraries(nl_proxy_host PRIVATE nl_proxy_host_logic nl_build_options)
add_executable(nl_fallback_host fallback_host.cpp)
target_link_libraries(nl_fallback_host PRIVATE nl_proxy_host_logic nl_build_options)
# A different mod's winmm: just the forwarder the host imports, with no loader product name.
add_library(nl_other_winmm SHARED fixture_other_winmm.def)
set_target_properties(nl_other_winmm PROPERTIES LINKER_LANGUAGE CXX)
target_link_options(nl_other_winmm PRIVATE /NOENTRY)
# Exercise the missing Windows notification API without changing the system or the shipped proxy: the loader's
# winmm.dll, which takes the launcher route for the forwarding wsock32.dll beside it (ADR 0324), built with a failing
# lookup of that API.
set(winmm_exports "${CMAKE_CURRENT_SOURCE_DIR}/../generated")
add_library(nl_winmm_no_notification SHARED fixture_no_notification.cpp "${winmm_exports}/thunks.asm" "${winmm_exports}/winmm.def")
target_include_directories(nl_winmm_no_notification PRIVATE "${winmm_exports}")
target_link_libraries(nl_winmm_no_notification PRIVATE nl_proxy_common nl_build_options)
set_target_properties(nl_winmm_no_notification PROPERTIES OUTPUT_NAME winmm
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/no-notification"
  ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/no-notification")
# The main branches' pair (ADR 0308): <root>\gmod_win64.exe, which takes winmm.dll from System32, and the
# bin\win64\launcher.dll it loads, whose WSOCK32.dll import is the loader's wsock32.dll.
add_executable(nl_main_host WIN32 main_host.cpp)
target_compile_definitions(nl_main_host PRIVATE NL_TEST_HOOKS)
target_link_libraries(nl_main_host PRIVATE nl_build_options winmm)
function(nl_launcher_fixture target entry)
  add_library(${target} SHARED fixture_launcher.cpp $<TARGET_OBJECTS:nl_test_keys> ${ARGN})
  target_link_libraries(${target} PRIVATE nl_proxy_host_logic nl_build_options wsock32 shell32)
  # Each export has exactly the form its test asks for, even in a Debug build.
  target_link_options(${target} PRIVATE /INCREMENTAL:NO "/EXPORT:${entry}")
endfunction()
nl_launcher_fixture(nl_main_launcher LauncherMain=FixtureLauncherMain)
set_target_properties(nl_main_launcher PROPERTIES OUTPUT_NAME launcher
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/main")
nl_launcher_fixture(nl_main_launcher_e9 LauncherMain=FixtureDirectJump fixture_launcher_exports.asm)
nl_launcher_fixture(nl_main_launcher_ff25 LauncherMain=FixtureIndirectJump fixture_launcher_exports.asm)
nl_launcher_fixture(nl_main_launcher_chain LauncherMain=FixtureChainedJump fixture_launcher_exports.asm)
nl_launcher_fixture(nl_main_launcher_short LauncherMain=FixtureShortMain fixture_launcher_exports.asm)
nl_launcher_fixture(nl_main_launcher_missing FixtureVanillaMain=FixtureLauncherMain)
add_library(nl_late_launcher SHARED fixture_late_launcher.cpp)
target_link_libraries(nl_late_launcher PRIVATE nl_proxy_host_logic nl_build_options shell32)
target_link_options(nl_late_launcher PRIVATE /INCREMENTAL:NO)
nl_launcher_fixture(nl_main_launcher_external LauncherMain=FixtureExternalJump fixture_launcher_exports.asm)
# The missing-export fixture doubles as a callable destination outside the external-jump launcher.
target_compile_definitions(nl_main_launcher_external PRIVATE NL_TEST_EXTERNAL_JUMP)
target_link_libraries(nl_main_launcher_external PRIVATE nl_main_launcher_missing)
add_dependencies(nl_proxy_tests nl_winmm nl_wsock32 nl_winmm_before_claim nl_proxy_host nl_main_host nl_main_launcher
  nl_main_launcher_e9 nl_main_launcher_ff25 nl_main_launcher_chain nl_main_launcher_short
  nl_main_launcher_missing nl_main_launcher_external nl_late_launcher nl_other_winmm nl_fallback_host nl_winmm_no_notification)
add_test(NAME nl_proxy_tests COMMAND nl_proxy_tests "--skip=bootstrap fallback:")
add_test(NAME nl_proxy_fallbacks COMMAND nl_proxy_tests "bootstrap fallback:")
set_tests_properties(nl_proxy_tests nl_proxy_fallbacks PROPERTIES TIMEOUT 600)
add_test(NAME nl_proxy_generated_exports
  COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/../generate_exports.py" --name all --check)
find_program(NL_POWERSHELL NAMES pwsh powershell REQUIRED)
add_test(NAME nl_proxy_installer
  COMMAND "${NL_POWERSHELL}" -NoProfile -File "${CMAKE_CURRENT_SOURCE_DIR}/install_tests.ps1"
    -Repo "${PROJECT_SOURCE_DIR}" -Config "$<CONFIG>")
set_tests_properties(nl_proxy_installer PROPERTIES TIMEOUT 300)
add_test(NAME nl_proxy_kernel32_imports
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/check_imports.py" "$<TARGET_FILE:nl_winmm>"
    "$<TARGET_FILE:nl_wsock32>")
add_test(NAME nl_telemetry_integration
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/telemetry_integration.py"
    --host "$<TARGET_FILE:nl_proxy_host>" --proxy "$<TARGET_FILE:nl_winmm>" --nlctl "$<TARGET_FILE:nlctl>"
    --scratch "${PROJECT_SOURCE_DIR}/out/tmp/telemetry-$<CONFIG>")
set_tests_properties(nl_telemetry_integration PROPERTIES TIMEOUT 600)
add_test(NAME nl_exit_observer_integration
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/observer_integration.py"
    --host "$<TARGET_FILE:nl_proxy_host>" --proxy "$<TARGET_FILE:nl_winmm>"
    --scratch "${PROJECT_SOURCE_DIR}/out/tmp/observer-$<CONFIG>")
set_tests_properties(nl_exit_observer_integration PROPERTIES TIMEOUT 1200)
# The main branches' layout (ADR 0308): the observer runs from the loader's wsock32.dll and watches gmod_win64.exe.
add_test(NAME nl_exit_observer_integration_main
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/observer_integration.py"
    --host "$<TARGET_FILE:nl_main_host>" --proxy "$<TARGET_FILE:nl_wsock32>"
    --launcher "$<TARGET_FILE:nl_main_launcher>" --layout game_root --check-image-folders
    --scratch "${PROJECT_SOURCE_DIR}/out/tmp/observer-main-$<CONFIG>")
set_tests_properties(nl_exit_observer_integration_main PROPERTIES TIMEOUT 1200)

add_library(nl_m4_static SHARED fixture_static.cpp)
add_library(nl_m4_delay SHARED fixture_delay.cpp)
add_library(nl_m4_runtime SHARED fixture_runtime.cpp)
foreach(target IN ITEMS nl_m4_static nl_m4_delay nl_m4_runtime)
  target_link_libraries(${target} PRIVATE nl_build_options)
  set_target_properties(${target} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/runtime")
endforeach()
set_target_properties(nl_m4_runtime PROPERTIES OUTPUT_NAME d3d9)
target_link_libraries(nl_m4_runtime PRIVATE nl_m4_static nl_m4_delay delayimp)
target_link_options(nl_m4_runtime PRIVATE "/DELAYLOAD:nl_m4_delay.dll")
target_compile_definitions(nl_proxy_tests PRIVATE NL_RUNTIME_FIXTURE_DIR="$<TARGET_FILE_DIR:nl_m4_runtime>")
add_dependencies(nl_proxy_tests nl_m4_runtime)
add_test(NAME nl_activation_integration
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/activation_integration.py"
    --repo "${PROJECT_SOURCE_DIR}" --host "$<TARGET_FILE:nl_proxy_host>" --proxy "$<TARGET_FILE:nl_winmm>"
    --runtime "$<TARGET_FILE_DIR:nl_m4_runtime>" --nlctl "$<TARGET_FILE:nlctl>"
    --scratch "${PROJECT_SOURCE_DIR}/out/tmp/m4-activation-$<CONFIG>" --config "$<CONFIG>")
set_tests_properties(nl_activation_integration PROPERTIES TIMEOUT 1200)
# The same runs in the main branches' layout (ADR 0308): gmod_win64.exe in the game folder, launcher.dll and
# the loader's wsock32.dll in bin\win64, start-up at LauncherMain.
add_test(NAME nl_activation_integration_main
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/activation_integration.py"
    --repo "${PROJECT_SOURCE_DIR}" --host "$<TARGET_FILE:nl_main_host>" --proxy "$<TARGET_FILE:nl_wsock32>"
    --launcher "$<TARGET_FILE:nl_main_launcher>" --layout game_root
    --runtime "$<TARGET_FILE_DIR:nl_m4_runtime>" --nlctl "$<TARGET_FILE:nlctl>"
    --scratch "${PROJECT_SOURCE_DIR}/out/tmp/m4-activation-main-$<CONFIG>" --config "$<CONFIG>")
set_tests_properties(nl_activation_integration_main PROPERTIES TIMEOUT 1200)

# M5: a fake engine.dll whose marker a patch set rewrites, a stdshader_dx6.dll to override, and a
# filesystem_stdio.dll that lists folders the way GMod mounts add-ons (ADR 0013).
add_library(nl_m5_engine SHARED fixture_engine.cpp)
add_library(nl_m5_shader SHARED fixture_shader.cpp)
add_library(nl_m5_filesystem SHARED fixture_filesystem.cpp)
foreach(target IN ITEMS nl_m5_engine nl_m5_shader nl_m5_filesystem)
  target_link_libraries(${target} PRIVATE nl_build_options)
  set_target_properties(${target} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/m5")
endforeach()
set_target_properties(nl_m5_engine PROPERTIES OUTPUT_NAME engine)
add_library(nl_m4_early_runtime SHARED fixture_runtime.cpp)
target_link_libraries(nl_m4_early_runtime PRIVATE nl_build_options nl_m4_static nl_m4_delay nl_m5_engine delayimp)
target_link_options(nl_m4_early_runtime PRIVATE "/DELAYLOAD:nl_m4_delay.dll")
target_compile_definitions(nl_m4_early_runtime PRIVATE NL_FIXTURE_IMPORT_ENGINE)
set_target_properties(nl_m4_early_runtime PROPERTIES OUTPUT_NAME d3d9
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/early-runtime"
  ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/early-runtime" PDB_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/early-runtime")
set_target_properties(nl_m5_shader PROPERTIES OUTPUT_NAME stdshader_dx6)
set_target_properties(nl_m5_filesystem PROPERTIES OUTPUT_NAME filesystem_stdio)
target_compile_definitions(nl_proxy_tests PRIVATE NL_PRESENTATION_FIXTURE_PATH="$<TARGET_FILE:nl_m5_filesystem>")
target_compile_definitions(nl_proxy_tests PRIVATE NL_ENGINE_FIXTURE_PATH="$<TARGET_FILE:nl_m5_engine>")
add_dependencies(nl_proxy_tests nl_m5_filesystem nl_m5_engine)
add_executable(nl_recipe_watcher_tests ../../tests/test_main.cpp test_recipe_watcher.cpp ../modules.cpp)
target_include_directories(nl_recipe_watcher_tests PRIVATE .. ../../tests)
target_link_libraries(nl_recipe_watcher_tests PRIVATE nl_core nl_build_options)
target_compile_definitions(nl_recipe_watcher_tests PRIVATE NL_TEST_HOOKS NL_ENGINE_FIXTURE_PATH="$<TARGET_FILE:nl_m5_engine>")
add_dependencies(nl_recipe_watcher_tests nl_m5_engine)
add_test(NAME nl_recipe_watcher COMMAND nl_recipe_watcher_tests)
set_tests_properties(nl_recipe_watcher PROPERTIES TIMEOUT 120)
# ADR 0024: a lua_shared.dll that loads binary modules as GMod's does, and a module whose static import
# (its runtime) lives only in garrysmod\lua\bin.
add_library(nl_dep_runtime SHARED fixture_dep_runtime.cpp)
add_library(nl_dep_module SHARED fixture_dep_module.cpp)
add_library(nl_dep_luashared SHARED fixture_luashared.cpp)
foreach(target IN ITEMS nl_dep_runtime nl_dep_module nl_dep_luashared)
  target_link_libraries(${target} PRIVATE nl_build_options)
  set_target_properties(${target} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/m5")
endforeach()
set_target_properties(nl_dep_runtime PROPERTIES OUTPUT_NAME nl_dep_runtime_win64)
set_target_properties(nl_dep_module PROPERTIES OUTPUT_NAME gmcl_nl_dep_win64)
set_target_properties(nl_dep_luashared PROPERTIES OUTPUT_NAME lua_shared)
target_link_libraries(nl_dep_module PRIVATE nl_dep_runtime)
add_test(NAME nl_session_integration
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/session_integration.py"
    --repo "${PROJECT_SOURCE_DIR}" --host "$<TARGET_FILE:nl_proxy_host>" --proxy "$<TARGET_FILE:nl_winmm>"
    --runtime "$<TARGET_FILE_DIR:nl_m4_runtime>" --fixtures "$<TARGET_FILE_DIR:nl_m5_engine>"
    --scratch "${PROJECT_SOURCE_DIR}/out/tmp/m5-session-$<CONFIG>" --config "$<CONFIG>")
set_tests_properties(nl_session_integration PROPERTIES TIMEOUT 600)
# The main branches' layout (ADR 0308): the same session work started from LauncherMain.
add_test(NAME nl_session_integration_main
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/session_integration.py"
    --repo "${PROJECT_SOURCE_DIR}" --host "$<TARGET_FILE:nl_main_host>" --proxy "$<TARGET_FILE:nl_wsock32>"
    --launcher "$<TARGET_FILE:nl_main_launcher>" --layout game_root
    --runtime "$<TARGET_FILE_DIR:nl_m4_runtime>" --fixtures "$<TARGET_FILE_DIR:nl_m5_engine>"
    --scratch "${PROJECT_SOURCE_DIR}/out/tmp/m5-session-main-$<CONFIG>" --config "$<CONFIG>")
set_tests_properties(nl_session_integration_main PROPERTIES TIMEOUT 600)

foreach(layout IN ITEMS bin main)
  if(layout STREQUAL "main")
    set(route --host "$<TARGET_FILE:nl_main_host>" --proxy "$<TARGET_FILE:nl_wsock32_signed_test>" --launcher "$<TARGET_FILE:nl_main_launcher>")
  else()
    set(route --host "$<TARGET_FILE:nl_proxy_host>" --proxy "$<TARGET_FILE:nl_winmm_signed_test>")
  endif()
  add_test(NAME nl_signed_recipes_${layout}
    COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/signed_recipes.py" ${route}
      --repo "${PROJECT_SOURCE_DIR}" --runtime "$<TARGET_FILE_DIR:nl_m4_runtime>" --fixtures "$<TARGET_FILE_DIR:nl_m5_engine>"
      --nlctl "$<TARGET_FILE:nlctl>" --early-runtime "$<TARGET_FILE:nl_m4_early_runtime>" --scratch "${PROJECT_SOURCE_DIR}/out/tmp/signed-${layout}")
  set_tests_properties(nl_signed_recipes_${layout} PROPERTIES TIMEOUT 1200)
  add_test(NAME nl_account_subscriptions_${layout}
    COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/account_subscriptions.py" ${route}
      --repo "${PROJECT_SOURCE_DIR}" --runtime "$<TARGET_FILE_DIR:nl_m4_runtime>" --nlctl "$<TARGET_FILE:nlctl_test>"
      --shipped-cli "$<TARGET_FILE:nlctl>" --shipped-winmm "$<TARGET_FILE:nl_winmm>" --shipped-wsock32 "$<TARGET_FILE:nl_wsock32>"
      --scratch "${PROJECT_SOURCE_DIR}/out/tmp/account-${layout}")
  # Each test deliberately holds a game open while the second host inspects running processes.
  set_tests_properties(nl_account_subscriptions_${layout} PROPERTIES TIMEOUT 1200 RUN_SERIAL TRUE)
  if(layout STREQUAL "main")
    set(update_route --host "$<TARGET_FILE:nl_main_host>" --launcher "$<TARGET_FILE:nl_main_launcher>")
  else()
    set(update_route --host "$<TARGET_FILE:nl_proxy_host>")
  endif()
  add_test(NAME nl_loader_update_${layout} COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/loader_update.py"
    ${update_route} --repo "${PROJECT_SOURCE_DIR}" --runtime "$<TARGET_FILE_DIR:nl_m4_runtime>" --old "$<TARGET_FILE_DIR:nl_winmm_signed_test>"
    --new "$<TARGET_FILE_DIR:nl_winmm_update_fixture>" --nlctl "$<TARGET_FILE:nlctl_test>"
    --scratch "${PROJECT_SOURCE_DIR}/out/tmp/update-${layout}")
  set_tests_properties(nl_loader_update_${layout} PROPERTIES TIMEOUT 1200)
endforeach()

add_test(NAME nl_running_game_claims
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/running_game_claims.py"
    --host "$<TARGET_FILE:nl_main_host>" --proxy "$<TARGET_FILE:nl_wsock32>" --launcher "$<TARGET_FILE:nl_main_launcher>"
    --scratch "${PROJECT_SOURCE_DIR}/out/tmp/claims")
set_tests_properties(nl_running_game_claims PROPERTIES TIMEOUT 600)
foreach(layout IN ITEMS bin main)
  if(layout STREQUAL "bin")
    set(route --host "$<TARGET_FILE:nl_proxy_host>" --proxy "$<TARGET_FILE:nl_winmm>")
  else()
    set(route --host "$<TARGET_FILE:nl_main_host>" --proxy "$<TARGET_FILE:nl_wsock32>" --launcher "$<TARGET_FILE:nl_main_launcher>")
  endif()
  add_test(NAME nl_accelerator_grant_${layout}
    COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/accelerator_grant.py" ${route}
      --runtime "$<TARGET_FILE_DIR:nl_m4_runtime>" --fixtures "$<TARGET_FILE_DIR:nl_m5_engine>"
      --scratch "${PROJECT_SOURCE_DIR}/out/tmp/accelerator-${layout}")
  set_tests_properties(nl_accelerator_grant_${layout} PROPERTIES TIMEOUT 600)
  # The same start through the shipping proxy, its status.json (with the registered capabilities) run through the
  # add-on's real autorun under LuaJIT (review finding I-2). Skipped (77) where LuaJIT is not installed.
  add_test(NAME nl_accelerator_grant_lua_${layout}
    COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/accelerator_grant.py" ${route} --integrated
      --runtime "$<TARGET_FILE_DIR:nl_m4_runtime>" --fixtures "$<TARGET_FILE_DIR:nl_m5_engine>"
      --scratch "${PROJECT_SOURCE_DIR}/out/tmp/accelerator-lua-${layout}")
  set_tests_properties(nl_accelerator_grant_lua_${layout} PROPERTIES TIMEOUT 600 SKIP_RETURN_CODE 77)
endforeach()

# Legacy synthetic hosts test unrelated startup/deployment behavior and deliberately terminate.
# The dedicated observer integration opts into quiet JSON reporting instead.
set_tests_properties(nl_proxy_tests nl_proxy_fallbacks nl_telemetry_integration nl_activation_integration nl_activation_integration_main
  nl_session_integration nl_session_integration_main
  PROPERTIES ENVIRONMENT "NATIVE_LOADER_EXIT_REPORT=off")
