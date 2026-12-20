# Builds and copies the Rust artifacts required by the selected Windows runner configuration.
file(MAKE_DIRECTORY "${ANIMABOT_OUTPUT_DIRECTORY}")

if(NOT ANIMABOT_RUSTUP_TOOLCHAIN)
  if(DEFINED ENV{RUSTUP_TOOLCHAIN} AND NOT "$ENV{RUSTUP_TOOLCHAIN}" STREQUAL "")
    set(ANIMABOT_RUSTUP_TOOLCHAIN "$ENV{RUSTUP_TOOLCHAIN}")
  else()
    set(ANIMABOT_RUSTUP_TOOLCHAIN "stable-x86_64-pc-windows-msvc")
  endif()
endif()

set(ANIMABOT_CARGO_ENV
  "RUSTFLAGS=-Awarnings"
  "CARGO_TERM_COLOR=never"
)
if(ANIMABOT_CARGO_HOME)
  list(APPEND ANIMABOT_CARGO_ENV "CARGO_HOME=${ANIMABOT_CARGO_HOME}")
endif()
if(ANIMABOT_RUSTUP_HOME)
  list(APPEND ANIMABOT_CARGO_ENV "RUSTUP_HOME=${ANIMABOT_RUSTUP_HOME}")
endif()
if(ANIMABOT_RUSTUP_TOOLCHAIN)
  list(APPEND ANIMABOT_CARGO_ENV "RUSTUP_TOOLCHAIN=${ANIMABOT_RUSTUP_TOOLCHAIN}")
endif()
if(DEFINED ENV{JAVA_HOME} AND NOT "$ENV{JAVA_HOME}" STREQUAL "")
  list(APPEND ANIMABOT_CARGO_ENV "JAVA_HOME=$ENV{JAVA_HOME}")
endif()

if(ANIMABOT_BUILD_CONFIG STREQUAL "Debug")
  set(ANIMABOT_CARGO_ARGS build --locked --manifest-path "${ANIMABOT_FLUTTER_BRIDGE_CRATE}/Cargo.toml")
  set(ANIMABOT_CARGO_DLL "${ANIMABOT_FLUTTER_BRIDGE_CRATE}/target/debug/animabot_flutter_bridge.dll")
  set(ANIMABOT_CARGO_LABEL Debug)
else()
  set(ANIMABOT_CARGO_ARGS build --locked --manifest-path "${ANIMABOT_FLUTTER_BRIDGE_CRATE}/Cargo.toml" --release)
  set(ANIMABOT_CARGO_DLL "${ANIMABOT_FLUTTER_BRIDGE_CRATE}/target/release/animabot_flutter_bridge.dll")
  set(ANIMABOT_CARGO_LABEL release)
endif()

# Deploy the matching debug symbols beside the loaded DLL for Rust stack resolution.
list(APPEND ANIMABOT_CARGO_ARGS --features desktop-cli)
if(ANIMABOT_BUILD_CONFIG STREQUAL "Debug")
  set(ANIMABOT_CARGO_PDB "${ANIMABOT_FLUTTER_BRIDGE_CRATE}/target/debug/animabot_flutter_bridge.pdb")
endif()

execute_process(
  COMMAND "${CMAKE_COMMAND}" -E env ${ANIMABOT_CARGO_ENV}
    "${ANIMABOT_PLUGIN_SYNC_PYTHON}" "${ANIMABOT_REPO_ROOT}/tools/build_scripts/cargo_build.py"
    "${ANIMABOT_CARGO_EXECUTABLE}" ${ANIMABOT_CARGO_ARGS}
  WORKING_DIRECTORY "${ANIMABOT_FLUTTER_BRIDGE_CRATE}"
  RESULT_VARIABLE ANIMABOT_CARGO_RESULT
)
if(NOT ANIMABOT_CARGO_RESULT EQUAL 0)
  message(FATAL_ERROR "animabot flutter bridge ${ANIMABOT_CARGO_LABEL} build failed: ${ANIMABOT_CARGO_RESULT}")
endif()
get_filename_component(ANIMABOT_CARGO_OUTPUT_DIRECTORY "${ANIMABOT_CARGO_DLL}" DIRECTORY)
foreach(ANIMABOT_RUNTIME_DLL IN ITEMS
    "${ANIMABOT_CARGO_DLL}"
    "${ANIMABOT_CARGO_OUTPUT_DIRECTORY}/animabot_local_llm.dll")
  execute_process(
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different
      "${ANIMABOT_RUNTIME_DLL}" "${ANIMABOT_OUTPUT_DIRECTORY}/"
    RESULT_VARIABLE ANIMABOT_COPY_RESULT
  )
  if(NOT ANIMABOT_COPY_RESULT EQUAL 0)
    message(FATAL_ERROR
      "Failed to deploy ${ANIMABOT_RUNTIME_DLL} into ${ANIMABOT_OUTPUT_DIRECTORY}: ${ANIMABOT_COPY_RESULT}")
  endif()
endforeach()
if(ANIMABOT_BUILD_CONFIG STREQUAL "Debug")
  execute_process(
    COMMAND "${CMAKE_COMMAND}" -E copy_if_different
      "${ANIMABOT_CARGO_PDB}"
      "${ANIMABOT_OUTPUT_DIRECTORY}/animabot_flutter_bridge.pdb"
    RESULT_VARIABLE ANIMABOT_SYMBOL_COPY_RESULT
  )
  if(NOT ANIMABOT_SYMBOL_COPY_RESULT EQUAL 0)
    message(FATAL_ERROR "Failed to deploy Rust debug symbols: ${ANIMABOT_CARGO_PDB}")
  endif()
endif()
