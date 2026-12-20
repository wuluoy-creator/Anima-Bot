cmake_minimum_required(VERSION 3.14)
project(animabot_desktop_cli LANGUAGES CXX)

if(NOT WIN32)
  message(FATAL_ERROR "The desktop CLI launcher targets Windows")
endif()

# Both process roles load the same App library without linking another Core.
foreach(launcher IN ITEMS animabot-cli animabot-core)
  add_executable(${launcher} main.cpp)
  target_compile_features(${launcher} PRIVATE cxx_std_17)
  target_compile_definitions(${launcher} PRIVATE
    ANIMABOT_DESKTOP_LAUNCHER="${launcher}${CMAKE_EXECUTABLE_SUFFIX}")
  target_compile_definitions(${launcher} PRIVATE NOMINMAX UNICODE _UNICODE)
  target_link_libraries(${launcher} PRIVATE shell32)

  # Every launcher has an explicit App binding, including bundled launchers.
  file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/${launcher}.runtime" ".\n")
  add_custom_command(TARGET ${launcher} POST_BUILD
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different
      "${CMAKE_CURRENT_BINARY_DIR}/${launcher}.runtime"
      "$<TARGET_FILE_DIR:${launcher}>/${launcher}.runtime")
endforeach()
