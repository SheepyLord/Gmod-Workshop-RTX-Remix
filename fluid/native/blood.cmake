# Liquid blood (BLOOD.md): the simulation, its surface, the hand-over to the renderer and the Lua functions. The client's module links nl_fluid_blood.
add_library(nl_fluid_blood STATIC blood.cpp blood_mesh.cpp blood_view.cpp blood_flow.cpp blood_lua.cpp)
target_include_directories(nl_fluid_blood PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}")
# The path tracer's own interface is resolved at run time: a header only.
target_include_directories(nl_fluid_blood SYSTEM PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../../third_party/remix/include" "${CMAKE_CURRENT_SOURCE_DIR}/../../third_party/gmod/include")
target_link_libraries(nl_fluid_blood PRIVATE nl_build_options)

add_executable(nl_fluid_blood_tests ../../loader/tests/test_main.cpp tests/test_blood.cpp)
target_include_directories(nl_fluid_blood_tests PRIVATE ../../loader/tests)
target_include_directories(nl_fluid_blood_tests SYSTEM PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/../../third_party/gmod/include")
target_link_libraries(nl_fluid_blood_tests PRIVATE nl_fluid_blood nl_build_options)
add_test(NAME nl_fluid_blood_tests COMMAND nl_fluid_blood_tests)
set_tests_properties(nl_fluid_blood_tests PROPERTIES TIMEOUT 120)
