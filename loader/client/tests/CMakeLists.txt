add_executable(nl_client_catalog_tests ../../tests/test_main.cpp test_catalog.cpp test_module.cpp test_former_rtx.cpp test_leftovers.cpp test_addon_list.cpp test_steam_switch.cpp test_prelude.cpp test_owned_paths.cpp test_stock_lua.cpp test_server_keys.cpp
               test_disk_space.cpp test_system_facts.cpp)
target_include_directories(nl_client_catalog_tests PRIVATE ../../tests)
target_include_directories(nl_client_catalog_tests SYSTEM PRIVATE "${PROJECT_SOURCE_DIR}/third_party/gmod/include")
target_link_libraries(nl_client_catalog_tests PRIVATE nl_client_catalog nl_client_update nl_build_options)
target_sources(nl_client_catalog_tests PRIVATE test_update_request.cpp test_update_consent.cpp)
target_compile_definitions(nl_client_catalog_tests PRIVATE NL_UPDATE_MENU_FIXTURE="$<TARGET_FILE:nl_winmm_signed_test>")
add_dependencies(nl_client_catalog_tests nl_winmm_signed_test)
target_compile_definitions(nl_client_catalog_tests PRIVATE NL_CLIENT_MODULE_SOURCE="${CMAKE_CURRENT_SOURCE_DIR}/../module.cpp")
add_executable(nl_client_process_host running_game_host.cpp)
target_link_libraries(nl_client_process_host PRIVATE nl_client_catalog nl_build_options)
target_compile_definitions(nl_client_catalog_tests PRIVATE NL_CLIENT_PROCESS_HOST="$<TARGET_FILE:nl_client_process_host>")
add_dependencies(nl_client_catalog_tests nl_client_process_host)
add_test(NAME nl_client_catalog_tests COMMAND nl_client_catalog_tests "--skip=client running games:")
add_test(NAME nl_client_running_game COMMAND nl_client_catalog_tests "client running games:")
# The two checks take a process-wide snapshot and conservatively count a game whose image cannot be read.
# Other CTests deliberately kill short-lived gmod.exe fixtures; keep them out of these snapshots.
set_tests_properties(nl_client_running_game PROPERTIES RUN_SERIAL TRUE TIMEOUT 40)
set_tests_properties(nl_client_catalog_tests PROPERTIES TIMEOUT 120)
