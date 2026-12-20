# Stage the same bundled interpreter for normal Flutter builds and release packaging.
if(FLUTTER_TARGET_PLATFORM STREQUAL "windows-x64")
  set(ANIMABOT_BASH_ARCH "x86_64")
elseif(FLUTTER_TARGET_PLATFORM STREQUAL "windows-arm64")
  set(ANIMABOT_BASH_ARCH "aarch64")
else()
  message(FATAL_ERROR "Unsupported Windows Bash target: ${FLUTTER_TARGET_PLATFORM}")
endif()

set(ANIMABOT_BASH_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/$<CONFIG>/bash")
set(ANIMABOT_BASH_OUTPUTS)
foreach(ANIMABOT_BASH_FILE IN ITEMS
    bin/bash.exe usr/bin/bash.exe usr/bin/msys-2.0.dll
    usr/bin/base64.exe usr/bin/tr.exe usr/bin/uname.exe LICENSE.txt animabot-bundle.json)
  list(APPEND ANIMABOT_BASH_OUTPUTS "${ANIMABOT_BASH_DIRECTORY}/${ANIMABOT_BASH_FILE}")
endforeach()
add_custom_command(
  OUTPUT ${ANIMABOT_BASH_OUTPUTS}
  COMMAND "${ANIMABOT_PLUGIN_SYNC_PYTHON}"
    "${ANIMABOT_REPO_ROOT}/tools/build_scripts/windows_bash.py"
    --destination "${CMAKE_CURRENT_BINARY_DIR}/$<CONFIG>"
    --arch "${ANIMABOT_BASH_ARCH}"
  # Upstream archive timestamps predate our build inputs. Mark the verified
  # outputs current so MSBuild does not repeat preparation on every Dart edit.
  COMMAND "${CMAKE_COMMAND}" -E touch_nocreate ${ANIMABOT_BASH_OUTPUTS}
  DEPENDS
    "${ANIMABOT_REPO_ROOT}/tools/build_scripts/windows_bash.py"
    "${ANIMABOT_REPO_ROOT}/tools/build_scripts/common.py"
  COMMENT "Preparing the bundled Windows Bash runtime"
  VERBATIM
)
add_custom_target(animabot_windows_bash DEPENDS ${ANIMABOT_BASH_OUTPUTS})
