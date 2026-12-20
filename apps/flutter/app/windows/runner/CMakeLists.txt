cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "administrator_restart.cpp"
  "crash_channel.cpp"
  "engine_channel_lifetime.cpp"
  "flutter_window.cpp"
  "main.cpp"
  "native_crash_report.cpp"
  "animabot_runtime_channel.cpp"
  "system_audio_input_channel.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "window_chrome.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})
target_compile_definitions(${BINARY_NAME} PRIVATE "$<$<CONFIG:Debug>:ANIMABOT_DEBUG_VARIANT>")

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "ole32.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "propsys.lib" "shell32.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "advapi32.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "wtsapi32.lib" "iphlpapi.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "gdiplus.lib" "dbghelp.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

set(ANIMABOT_REPO_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../")
add_subdirectory("${ANIMABOT_REPO_ROOT}/hosts/desktop-cli-launcher"
  "${CMAKE_CURRENT_BINARY_DIR}/desktop-cli-launcher")
set_target_properties(animabot-cli animabot-core PROPERTIES
  RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/$<CONFIG>")
set(ANIMABOT_PLUGIN_SYNC_PYTHON "${ANIMABOT_REPO_ROOT}/.venv/Scripts/python.exe")
set(ANIMABOT_PLUGIN_SYNC_SCRIPT "${ANIMABOT_REPO_ROOT}/plugins/tools/sync_plugin_packages.py")
set(ANIMABOT_FLUTTER_BRIDGE_CRATE "${CMAKE_CURRENT_SOURCE_DIR}/../../../native/animabot-flutter-bridge")
include("${CMAKE_CURRENT_SOURCE_DIR}/animabot_windows_bash.cmake")
add_dependencies(${BINARY_NAME} animabot_windows_bash)
find_program(ANIMABOT_CARGO_EXECUTABLE
  NAMES cargo cargo.exe
  HINTS "$ENV{USERPROFILE}/.cargo/bin" "$ENV{CARGO_HOME}/bin"
  REQUIRED
)
get_filename_component(ANIMABOT_CARGO_BIN_DIR "${ANIMABOT_CARGO_EXECUTABLE}" DIRECTORY)
get_filename_component(ANIMABOT_DERIVED_CARGO_HOME "${ANIMABOT_CARGO_BIN_DIR}" DIRECTORY)
get_filename_component(ANIMABOT_TOOLCHAIN_ROOT "${ANIMABOT_DERIVED_CARGO_HOME}" DIRECTORY)
if(DEFINED ENV{CARGO_HOME} AND NOT "$ENV{CARGO_HOME}" STREQUAL "")
  set(ANIMABOT_CARGO_HOME "$ENV{CARGO_HOME}")
else()
  set(ANIMABOT_CARGO_HOME "${ANIMABOT_DERIVED_CARGO_HOME}")
endif()
if(DEFINED ENV{RUSTUP_HOME} AND NOT "$ENV{RUSTUP_HOME}" STREQUAL "")
  set(ANIMABOT_RUSTUP_HOME "$ENV{RUSTUP_HOME}")
elseif(EXISTS "${ANIMABOT_TOOLCHAIN_ROOT}/rustup")
  set(ANIMABOT_RUSTUP_HOME "${ANIMABOT_TOOLCHAIN_ROOT}/rustup")
elseif(EXISTS "${ANIMABOT_TOOLCHAIN_ROOT}/.rustup")
  set(ANIMABOT_RUSTUP_HOME "${ANIMABOT_TOOLCHAIN_ROOT}/.rustup")
else()
  set(ANIMABOT_RUSTUP_HOME "")
endif()
set(ANIMABOT_RUSTUP_ENV)
if(ANIMABOT_CARGO_HOME)
  list(APPEND ANIMABOT_RUSTUP_ENV "CARGO_HOME=${ANIMABOT_CARGO_HOME}")
endif()
if(ANIMABOT_RUSTUP_HOME)
  list(APPEND ANIMABOT_RUSTUP_ENV "RUSTUP_HOME=${ANIMABOT_RUSTUP_HOME}")
endif()
if(DEFINED ENV{RUSTUP_TOOLCHAIN} AND NOT "$ENV{RUSTUP_TOOLCHAIN}" STREQUAL "")
  set(ANIMABOT_RUSTUP_TOOLCHAIN "$ENV{RUSTUP_TOOLCHAIN}")
else()
  set(ANIMABOT_RUSTUP_TOOLCHAIN "stable-${ANIMABOT_WINDOWS_RUST_ARCH}-pc-windows-msvc")
endif()
list(APPEND ANIMABOT_RUSTUP_ENV "RUSTUP_TOOLCHAIN=${ANIMABOT_RUSTUP_TOOLCHAIN}")

# Keep the plugin sync step incremental.  A custom target without an output is
# always considered out of date by MSBuild, which otherwise runs the plugin
# SDK code generator on every Flutter build.
file(GLOB_RECURSE ANIMABOT_PLUGIN_SYNC_INPUTS CONFIGURE_DEPENDS
  "${ANIMABOT_REPO_ROOT}/plugins/packages/buildin/*"
  "${ANIMABOT_REPO_ROOT}/plugins/packages/external/*"
  "${ANIMABOT_REPO_ROOT}/plugins/types/*"
  "${ANIMABOT_REPO_ROOT}/core/crates/plugin/codegen/*"
  "${ANIMABOT_REPO_ROOT}/core/crates/plugin/sdk/*"
)
# Node package contents are not inputs to the Python plugin synchronizer.
# Keeping pnpm's package links out of DEPENDS avoids stale/missing node_modules paths in MSBuild.
list(FILTER ANIMABOT_PLUGIN_SYNC_INPUTS EXCLUDE REGEX "(^|[/\\\\])node_modules([/\\\\]|$)")
list(FILTER ANIMABOT_PLUGIN_SYNC_INPUTS EXCLUDE REGEX "(^|[/\\\\])(dist|\\.out)([/\\\\]|$)")
list(FILTER ANIMABOT_PLUGIN_SYNC_INPUTS EXCLUDE REGEX "[/\\\\]\\.sync_[^/\\\\]*\\.json$")
list(APPEND ANIMABOT_PLUGIN_SYNC_INPUTS
  "${ANIMABOT_PLUGIN_SYNC_SCRIPT}"
  "${ANIMABOT_REPO_ROOT}/tools/build_scripts/build_cache.py"
  "${ANIMABOT_REPO_ROOT}/tools/build_scripts/cargo_build.py"
  "${ANIMABOT_REPO_ROOT}/plugins/tools/package.json"
  "${ANIMABOT_REPO_ROOT}/plugins/tools/package-lock.json"
  "${ANIMABOT_REPO_ROOT}/core/Cargo.toml"
  "${ANIMABOT_REPO_ROOT}/core/Cargo.lock"
)
set(ANIMABOT_PLUGIN_SYNC_STAMP
  "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles/sync_animabot_plugins-$<CONFIG>.stamp")
add_custom_command(OUTPUT "${ANIMABOT_PLUGIN_SYNC_STAMP}"
  COMMAND ${CMAKE_COMMAND} -E env ${ANIMABOT_RUSTUP_ENV}
    "${ANIMABOT_PLUGIN_SYNC_PYTHON}" "${ANIMABOT_PLUGIN_SYNC_SCRIPT}" --source runtime --no-hot-reload --flutter-assets
  WORKING_DIRECTORY "${ANIMABOT_REPO_ROOT}"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles"
  COMMAND "${CMAKE_COMMAND}" -E touch "${ANIMABOT_PLUGIN_SYNC_STAMP}"
  DEPENDS ${ANIMABOT_PLUGIN_SYNC_INPUTS}
  COMMENT "Synchronizing Anima-Bot plugin packages"
  VERBATIM
)
add_custom_target(sync_animabot_plugins DEPENDS "${ANIMABOT_PLUGIN_SYNC_STAMP}")

# Cargo already performs incremental compilation, but the previous custom
# target forced Cargo to start on every Flutter build.  Track the Rust/native
# inputs and the copied DLL instead, so Dart-only edits skip this whole step.
set(ANIMABOT_NATIVE_SOURCE_ROOTS
  "${ANIMABOT_FLUTTER_BRIDGE_CRATE}/src"
  "${ANIMABOT_REPO_ROOT}/apps/cli/src"
  "${ANIMABOT_REPO_ROOT}/core/crates"
  "${ANIMABOT_REPO_ROOT}/core/vendor"
  "${ANIMABOT_REPO_ROOT}/hosts"
)
set(ANIMABOT_NATIVE_INPUTS)
list(APPEND ANIMABOT_NATIVE_INPUTS
  "${ANIMABOT_REPO_ROOT}/apps/cli/Cargo.toml"
  "${ANIMABOT_REPO_ROOT}/apps/cli/build.rs")
foreach(ANIMABOT_NATIVE_SOURCE_ROOT IN LISTS ANIMABOT_NATIVE_SOURCE_ROOTS)
  file(GLOB_RECURSE ANIMABOT_NATIVE_SOURCE_FILES CONFIGURE_DEPENDS
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.rs"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.kv"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.toml"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.lock"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.c"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.cc"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.cpp"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.cmake"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/CMakeLists.txt"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.h"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.hh"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.hpp"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.inc"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.json"
    "${ANIMABOT_NATIVE_SOURCE_ROOT}/*.hjson"
  )
  list(APPEND ANIMABOT_NATIVE_INPUTS ${ANIMABOT_NATIVE_SOURCE_FILES})
endforeach()
list(APPEND ANIMABOT_NATIVE_INPUTS
  "${ANIMABOT_REPO_ROOT}/hosts/windows/src/ui_automation.cs"
  "${ANIMABOT_REPO_ROOT}/hosts/windows/src/ui_provider.cs"
  "${ANIMABOT_REPO_ROOT}/hosts/windows/build_automation.ps1"
  "${ANIMABOT_REPO_ROOT}/hosts/windows/ui_automation.rsp"
  "${ANIMABOT_FLUTTER_BRIDGE_CRATE}/Cargo.toml"
  "${ANIMABOT_FLUTTER_BRIDGE_CRATE}/Cargo.lock"
)
# Embedded plugin bytes must invalidate the copied bridge DLL when repackaged.
file(GLOB_RECURSE ANIMABOT_PLUGIN_ASSET_INPUTS CONFIGURE_DEPENDS
  "${ANIMABOT_REPO_ROOT}/core/crates/runtime/application/assets/plugins/*"
)
list(APPEND ANIMABOT_NATIVE_INPUTS ${ANIMABOT_PLUGIN_ASSET_INPUTS})
set(ANIMABOT_INFERENCE_OPTIONS "${ANIMABOT_REPO_ROOT}/apps/flutter/app/build/native-inference-options.txt")
if(EXISTS "${ANIMABOT_INFERENCE_OPTIONS}")
  list(APPEND ANIMABOT_NATIVE_INPUTS "${ANIMABOT_INFERENCE_OPTIONS}")
endif()
set(ANIMABOT_FLUTTER_BRIDGE_OUTPUT_DLL
  "${CMAKE_CURRENT_BINARY_DIR}/$<CONFIG>/animabot_flutter_bridge.dll")
set(ANIMABOT_LOCAL_LLM_OUTPUT_DLL
  "${CMAKE_CURRENT_BINARY_DIR}/$<CONFIG>/animabot_local_llm.dll")
set(ANIMABOT_FLUTTER_BRIDGE_STAMP
  "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles/animabot_flutter_bridge-$<CONFIG>.stamp")
add_custom_command(
  OUTPUT
    "${ANIMABOT_FLUTTER_BRIDGE_OUTPUT_DLL}"
    "${ANIMABOT_LOCAL_LLM_OUTPUT_DLL}"
    "${ANIMABOT_FLUTTER_BRIDGE_STAMP}"
  COMMAND "${CMAKE_COMMAND}" -E make_directory "${CMAKE_CURRENT_BINARY_DIR}/CMakeFiles"
  COMMAND ${CMAKE_COMMAND}
    "-DANIMABOT_BUILD_CONFIG=$<CONFIG>"
    "-DANIMABOT_REPO_ROOT=${ANIMABOT_REPO_ROOT}"
    "-DANIMABOT_PLUGIN_SYNC_PYTHON=${ANIMABOT_PLUGIN_SYNC_PYTHON}"
    "-DANIMABOT_CARGO_EXECUTABLE=${ANIMABOT_CARGO_EXECUTABLE}"
    "-DANIMABOT_CARGO_HOME=${ANIMABOT_CARGO_HOME}"
    "-DANIMABOT_RUSTUP_HOME=${ANIMABOT_RUSTUP_HOME}"
    "-DANIMABOT_RUSTUP_TOOLCHAIN=${ANIMABOT_RUSTUP_TOOLCHAIN}"
    "-DANIMABOT_FLUTTER_BRIDGE_CRATE=${ANIMABOT_FLUTTER_BRIDGE_CRATE}"
    "-DANIMABOT_OUTPUT_DIRECTORY=${CMAKE_CURRENT_BINARY_DIR}/$<CONFIG>"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/animabot_flutter_bridge_build.cmake"
  # Only mark the custom command complete after Cargo and the DLL copy both
  # succeed.  This allows a later build to retry if the running app locked the
  # previous DLL during the copy step.
  COMMAND "${CMAKE_COMMAND}" -E touch "${ANIMABOT_FLUTTER_BRIDGE_STAMP}"
  DEPENDS
    "${ANIMABOT_PLUGIN_SYNC_STAMP}"
    "${CMAKE_CURRENT_SOURCE_DIR}/animabot_flutter_bridge_build.cmake"
    "${ANIMABOT_REPO_ROOT}/tools/build_scripts/cargo_build.py"
    ${ANIMABOT_NATIVE_INPUTS}
  COMMENT "Building the Anima-Bot Flutter Rust bridge"
  VERBATIM
)
add_custom_target(animabot_flutter_bridge
  DEPENDS
    "${ANIMABOT_FLUTTER_BRIDGE_OUTPUT_DLL}"
    "${ANIMABOT_LOCAL_LLM_OUTPUT_DLL}"
    "${ANIMABOT_FLUTTER_BRIDGE_STAMP}"
)
add_dependencies(animabot_flutter_bridge sync_animabot_plugins)
add_dependencies(${BINARY_NAME} animabot_flutter_bridge)
add_dependencies(animabot-cli animabot_flutter_bridge)
add_dependencies(animabot-core animabot_flutter_bridge)

# Run the Flutter tool portions of the build. This must not be removed.
# Rust's build script generates the Dart proxy contract consumed by assembly.
add_dependencies(flutter_assemble animabot_flutter_bridge)
add_dependencies(${BINARY_NAME} flutter_assemble)
