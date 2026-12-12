add_executable(nl_tests
  ../core/src/package.cpp
  test_account_subscriptions.cpp
  test_main.cpp
  test_activate.cpp
  test_cmdline.cpp
  test_config.cpp
  test_content.cpp
  test_crc32.cpp
  test_dependencies.cpp
  test_deploy.cpp
  test_discovery.cpp
  test_evidence.cpp
  test_fs.cpp
  test_game.cpp
  test_game_claim.cpp
  test_gma.cpp
  test_gpu_diagnostics.cpp
  test_journal.cpp
  test_json.cpp
  test_layouts.cpp
  test_legacy_detect.cpp
  test_legacy_migrate.cpp
  test_lzma.cpp
  test_loader_update.cpp
  test_update_files.cpp
  test_m5.cpp
  test_manifest.cpp
  test_memory.cpp
  test_package.cpp
  test_paths.cpp
  test_performance.cpp
  test_processor_set.cpp
  test_memory_profile.cpp
  test_planner.cpp
  test_reshade.cpp
  test_sha256.cpp
  test_startup.cpp
  test_signatures.cpp
  test_render_recipes.cpp
  test_patch_pages.cpp
  test_status.cpp
  test_vdf.cpp
  test_wine.cpp
  test_version.cpp)
target_link_libraries(nl_tests PRIVATE nl_core nl_build_options)
target_sources(nl_tests PRIVATE ../core/src/pinned_file.cpp ../core/src/patch.cpp $<TARGET_OBJECTS:nl_test_keys>)
target_sources(nl_tests PRIVATE $<TARGET_OBJECTS:nl_test_account>)
# Only this copy of the package reader accepts small traversal limits for the directory fixtures.
target_compile_definitions(nl_tests PRIVATE NL_TEST_HOOKS NL_TEST_KEY_FILE="${CMAKE_CURRENT_SOURCE_DIR}/keys/test-only.json"
  NL_PACKAGE_RECIPES="${PROJECT_SOURCE_DIR}/packages/fixes/recipes/render-recipes.json")

add_executable(nl_release_policy_tests test_main.cpp test_signatures.cpp $<TARGET_OBJECTS:nl_release_test_keys>)
target_link_libraries(nl_release_policy_tests PRIVATE nl_core nl_build_options)
target_compile_definitions(nl_release_policy_tests PRIVATE NL_TEST_HOOKS NL_RELEASE_BUILD NL_TEST_KEY_FILE="${CMAKE_CURRENT_SOURCE_DIR}/keys/test-only.json")
# Independently import the whole project table, including development rows during a release CI run.
add_executable(nl_all_enrolled_keys check_enrollment.cpp ../core/src/trusted_keys.cpp)
target_link_libraries(nl_all_enrolled_keys PRIVATE nl_core nl_build_options)
add_test(NAME nl_all_enrolled_keys COMMAND nl_all_enrolled_keys)
# Compiled here with the test hook that makes Windows refuse a candidate with other statuses.
add_executable(nl_unusable_key_tests test_main.cpp test_unusable_keys.cpp ../core/src/signatures.cpp)
target_compile_definitions(nl_unusable_key_tests PRIVATE NL_TEST_HOOKS NL_TEST_KEY_FILE="${CMAKE_CURRENT_SOURCE_DIR}/keys/test-only.json")
target_link_libraries(nl_unusable_key_tests PRIVATE nl_core nl_build_options)
add_test(NAME nl_unusable_keys COMMAND nl_unusable_key_tests)
add_test(NAME nl_release_key_policy COMMAND nl_release_policy_tests)

add_executable(nl_cmdline_host cmdline_host.cpp)
target_link_libraries(nl_cmdline_host PRIVATE nl_core nl_build_options)
add_test(NAME nl_cmdline_roundtrip COMMAND nl_cmdline_host "original argument with spaces" "用户")

# Tests write scratch files below their working directory, which stays in the build tree. The
# exhaustive fault-injection cases take most of the time, so each is its own CTest and they run in
# parallel with the rest (the test presets set the job count).
add_test(NAME nl_tests COMMAND nl_tests "--skip=deploy faults:" WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
add_test(NAME nl_tests_faults_upgrade COMMAND nl_tests "deploy faults: an upgrade" WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
add_test(NAME nl_tests_faults_other COMMAND nl_tests "deploy faults: first deployments" WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
add_test(NAME nl_tests_faults_errors COMMAND nl_tests "deploy faults: a failure" WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
add_test(NAME nl_tests_faults_unsubscribe COMMAND nl_tests "deploy faults: an unsubscribe" WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
add_test(NAME nl_tests_faults_legacy COMMAND nl_tests "deploy faults: legacy migration" WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
add_test(NAME nl_tests_faults_legacy_stock COMMAND nl_tests "deploy faults: legacy stock" WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
add_test(NAME nl_tests_faults_reuse COMMAND nl_tests "deploy faults: updates that keep or link" WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
add_test(NAME nl_tests_faults_power_cut COMMAND nl_tests "deploy faults: a power cut" WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")
add_test(NAME nl_tests_faults_withdrawals COMMAND nl_tests "deploy faults: user withdrawals" WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}")

# Test-only host for the kill tests: one deployer command that can end itself before any change.
add_executable(nl_fault_host fault_host.cpp)
target_link_libraries(nl_fault_host PRIVATE nl_core nl_build_options)
target_compile_definitions(nl_fault_host PRIVATE NL_TEST_HOOKS)

find_package(Python3 REQUIRED COMPONENTS Interpreter)
add_test(NAME nl_deploy_faults
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/deploy_faults.py"
          --host "$<TARGET_FILE:nl_fault_host>"
          --gmapack "${PROJECT_SOURCE_DIR}/tools/gmapack/gmapack.py"
          --scratch "${CMAKE_CURRENT_BINARY_DIR}/scratch/deploy_faults")
