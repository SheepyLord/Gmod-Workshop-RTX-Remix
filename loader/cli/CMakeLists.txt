find_package(Python3 REQUIRED COMPONENTS Interpreter)

add_executable(nlctl nlctl.cpp key_io.cpp journal_scope.cpp)
target_link_libraries(nlctl PRIVATE advapi32 nl_core nl_client_catalog nl_build_options)

add_test(NAME nl_enrolled_project_keys COMMAND nlctl check-keys)

# Never distributed. Only this CLI verifies the unprotected fixture key used by synthetic starts.
add_executable(nlctl_test nlctl.cpp key_io.cpp journal_scope.cpp $<TARGET_OBJECTS:nl_test_keys>)
target_compile_definitions(nlctl_test PRIVATE NL_TEST_HOOKS)
target_sources(nlctl_test PRIVATE $<TARGET_OBJECTS:nl_test_account>)
target_link_libraries(nlctl_test PRIVATE advapi32 nl_core nl_client_catalog nl_build_options)
add_test(NAME nlctl_signatures
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/tests/signatures.py"
          "$<TARGET_FILE:nlctl>" "$<TARGET_FILE:nlctl_test>"
          "${PROJECT_SOURCE_DIR}/loader/tests/keys/test-only.json" "${CMAKE_CURRENT_BINARY_DIR}/scratch/signatures")

add_test(NAME nlctl_key_lifecycle
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/tests/key_lifecycle.py"
          "$<TARGET_FILE:nlctl>" "$<TARGET_FILE:nlctl_test>"
          "${PROJECT_SOURCE_DIR}/loader/tests/keys/test-only.json" "${CMAKE_CURRENT_BINARY_DIR}/scratch/key-lifecycle")

# The Python reference reader (tools/gmapack) and nlctl must agree on every archive it writes.
add_test(NAME nlctl_crosscheck_gmapack
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/tests/crosscheck_gmapack.py"
          --nlctl "$<TARGET_FILE:nlctl>"
          --gmapack "${PROJECT_SOURCE_DIR}/tools/gmapack/gmapack.py"
          --scratch "${CMAKE_CURRENT_BINARY_DIR}/scratch/crosscheck")

# The whole M2 chain on gmapack-built packages: config, discovery, package loading, plan.
add_test(NAME nlctl_e2e_plan
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e_plan.py"
          --nlctl "$<TARGET_FILE:nlctl>"
          --gmapack "${PROJECT_SOURCE_DIR}/tools/gmapack/gmapack.py"
          --scratch "${CMAKE_CURRENT_BINARY_DIR}/scratch/e2e_plan")

add_test(NAME nlctl_relocated_packages
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/tests/relocated_packages.py"
          --nlctl "$<TARGET_FILE:nlctl>" --gmapack "${PROJECT_SOURCE_DIR}/tools/gmapack/gmapack.py"
          --scratch "${PROJECT_SOURCE_DIR}/out/tmp/package-relocation")

# M3: apply, status, rollback and uninstall end to end, including the refusals.
add_test(NAME nlctl_e2e_deploy
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/tests/e2e_deploy.py"
          --nlctl "$<TARGET_FILE:nlctl>"
          --gmapack "${PROJECT_SOURCE_DIR}/tools/gmapack/gmapack.py"
          --scratch "${CMAKE_CURRENT_BINARY_DIR}/scratch/e2e_deploy")

add_test(NAME nlctl_shared_payload
  COMMAND "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/tests/shared_payload.py"
          --nlctl "$<TARGET_FILE:nlctl>"
          --gmapack "${PROJECT_SOURCE_DIR}/tools/gmapack/gmapack.py"
          --scratch "${CMAKE_CURRENT_BINARY_DIR}/scratch/shared_payload")

# tools\uninstall-loader.ps1 with the bootstrap and nlctl of this build, in synthetic game folders.
find_program(NL_POWERSHELL NAMES pwsh powershell REQUIRED)
add_test(NAME nlctl_uninstall_loader
  COMMAND "${NL_POWERSHELL}" -NoProfile -File "${CMAKE_CURRENT_SOURCE_DIR}/tests/uninstall_tests.ps1"
          -Repo "${PROJECT_SOURCE_DIR}" -Config "$<CONFIG>" -Python "${Python3_EXECUTABLE}"
          -Scratch "${CMAKE_CURRENT_BINARY_DIR}/scratch/uninstall_loader")
set_tests_properties(nlctl_uninstall_loader PROPERTIES TIMEOUT 120)
