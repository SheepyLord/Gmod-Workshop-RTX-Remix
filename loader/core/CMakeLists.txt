option(NL_RELEASE_BUILD "Trust only release project signing keys in the shipped loader" OFF)

configure_file(include/nl/version.h.in
  "${CMAKE_CURRENT_BINARY_DIR}/generated/include/nl/version.h" @ONLY)

add_library(nl_core STATIC
  src/account_subscriptions.cpp
  src/activate.cpp
  src/capabilities.cpp
  src/cmdline.cpp
  src/config.cpp
  src/content.cpp
  src/crc32.cpp
  src/deploy.cpp
  src/enhancements.cpp
  src/discovery.cpp
  src/evidence.cpp
  src/fs.cpp
  src/game.cpp
  src/game_claim.cpp
  src/gma.cpp
  src/gpu_diagnostics.cpp
  src/journal.cpp
  src/json.cpp
  src/legacy_detect.cpp
  src/legacy_migrate.cpp
  src/lzma.cpp
  src/loader_update.cpp
  src/update_journal.cpp
  src/update_files.cpp
  src/update_disk.cpp
  src/update_http.cpp
  src/manifest.cpp
  src/memory.cpp
  src/package.cpp
  src/patch.cpp
  src/paths.cpp
  src/performance.cpp
  src/processor_set.cpp
  src/memory_profile.cpp
  src/pinned_file.cpp
  src/planner.cpp
  src/render_recipes.cpp
  src/reshade.cpp
  src/session.cpp
  src/sha256.cpp
  src/signatures.cpp
  src/signing.cpp
  src/trusted_keys.cpp
  src/startup.cpp
  src/status.cpp
  src/utf8.cpp
  src/vdf.cpp
  src/version.cpp
  src/wine.cpp)
if(NL_RELEASE_BUILD)
  target_compile_definitions(nl_core PRIVATE NL_RELEASE_BUILD)
endif()
target_include_directories(nl_core PUBLIC
  include
  "${CMAKE_CURRENT_BINARY_DIR}/generated/include")
target_link_libraries(nl_core PRIVATE nl_lzma nl_build_options)
# Packaged consumers of the core carry their PDB basename, never the builder's local folder.
target_link_options(nl_core INTERFACE /PDBALTPATH:%_PDB%)

# The fixture reader replaces the core archive member only in the unbundled hosts.
add_library(nl_test_account OBJECT src/account_subscriptions.cpp)
target_compile_definitions(nl_test_account PRIVATE NL_TEST_HOOKS)
target_link_libraries(nl_test_account PRIVATE nl_core nl_build_options)

# Direct object inclusion lets test executables resolve trusted_keys() without linking the shipped table.
add_library(nl_test_keys OBJECT src/trusted_keys.cpp)
target_compile_definitions(nl_test_keys PRIVATE NL_TEST_HOOKS)
target_link_libraries(nl_test_keys PRIVATE nl_core nl_build_options)

add_library(nl_release_test_keys OBJECT src/trusted_keys.cpp)
target_compile_definitions(nl_release_test_keys PRIVATE NL_TEST_HOOKS NL_RELEASE_BUILD)
target_link_libraries(nl_release_test_keys PRIVATE nl_core nl_build_options)
