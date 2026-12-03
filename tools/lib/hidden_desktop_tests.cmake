# Every registered test runs on a desktop that is never shown (tools/lib/hidden_desktop.py), so no window or
# console a test opens reaches the screen or takes the keyboard focus, also for `ctest` started by hand
# (docs/TESTING.md, "Tests on a hidden desktop"). NL_TESTS_VISIBLE_DESKTOP=1 at run time shows them again.
#
# tools/build.ps1 configures with -DCMAKE_PROJECT_native_loader_INCLUDE=<this file>, so CMake reads it at the end
# of the root CMakeLists.txt's project() call; the root CMakeLists.txt and CMakePresets.json stay as they are (both
# are sources of the packaged modules' build records, tools/ci/pins.json, ADR 0126).
#
# A test whose command is a target gets the launcher from CMake's TEST_LAUNCHER (3.29+), which CMAKE_TEST_LAUNCHER
# sets on every target made after this; the add_test wrapper below puts it before a command given as an absolute
# path or a generator expression (the Python, PowerShell and LuaJIT drivers). Names, properties,
# WORKING_DIRECTORY and CONFIGURATIONS are unchanged. -DNL_TESTS_HIDDEN_DESKTOP=OFF leaves every test as written.
option(NL_TESTS_HIDDEN_DESKTOP "Run every registered test through tools/lib/hidden_desktop.py" ON)
get_property(nl_add_test_wrapped GLOBAL PROPERTY NL_ADD_TEST_WRAPPED)
if(NL_TESTS_HIDDEN_DESKTOP AND NOT nl_add_test_wrapped)
  set_property(GLOBAL PROPERTY NL_ADD_TEST_WRAPPED TRUE)  # the wrapper is made once: _add_test stays the built-in
  find_package(Python3 REQUIRED COMPONENTS Interpreter)
  set(NL_TEST_LAUNCHER "${Python3_EXECUTABLE}" -I -B "${CMAKE_CURRENT_LIST_DIR}/hidden_desktop.py" --)
  set(CMAKE_TEST_LAUNCHER ${NL_TEST_LAUNCHER})
  function(add_test)
    # Each argument is passed on exactly (bracket arguments keep spaces, semicolons and empty values).
    set(code "_add_test(")
    set(program_next FALSE)
    set(seen_command FALSE)
    math(EXPR last "${ARGC} - 1")
    foreach(i RANGE 0 ${last})
      set(arg "${ARGV${i}}")
      if(program_next)
        set(program_next FALSE)
        set(wrap FALSE)
        if(arg MATCHES "\\$<" OR IS_ABSOLUTE "${arg}")
          set(wrap TRUE)
        elseif(CMAKE_VERSION VERSION_LESS 3.29 AND TARGET "${arg}")
          set(arg "$<TARGET_FILE:${arg}>")  # no TEST_LAUNCHER before CMake 3.29
          set(wrap TRUE)
        endif()
        if(wrap)
          foreach(word IN LISTS NL_TEST_LAUNCHER)
            string(APPEND code " [==[${word}]==]")
          endforeach()
        endif()
      endif()
      string(APPEND code " [==[${arg}]==]")
      if(ARGV0 STREQUAL "NAME" AND NOT seen_command AND arg STREQUAL "COMMAND")
        set(seen_command TRUE)
        set(program_next TRUE)
      endif()
    endforeach()
    string(APPEND code ")")
    cmake_language(EVAL CODE "${code}")
  endfunction()
endif()
