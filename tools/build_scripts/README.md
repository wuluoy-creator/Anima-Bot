# Native build scripts

Run these Python 3.12 entry points from the repository root. See [BUILDING.md](../../BUILDING.md) for the pinned toolchain, Actions inputs, and release workflow.

| Entry point | Output |
| --- | --- |
| `build_flutter_android.py --enforce-lockfile` | Android ARM64 APK |
| `build_android_module_release.py --enforce-lockfile` | Android ARM64 module ZIP, built from the module APK variant |
| `build_flutter_windows.py --enforce-lockfile` | Windows MSI from a freshly staged CMake install tree |
| `build_cli_windows.py --arches host|all|x86_64|aarch64` | Windows CLI ZIP per selected architecture |
| `build_local.py --products app|cli|all` | Windows App, CLI or both |
| `build_relay.py` | Standalone Windows x64 relay ZIP |
| `check_build_environment.py` | Windows toolchain preflight; `--release-script` also checks Android dependencies |
| `run_cli.py --release -- <arguments>` | Builds and runs a local Windows CLI |

Release outputs go to `tools/release/dist/`. Names use the shared version from the CLI and runtime Cargo manifests; Android's `versionName` and `versionCode` also follow Flutter's `pubspec.yaml`. Use `tools/release/build_release.py --scope none` to verify version metadata without building.

## Build inputs

`common.prepare_plugin_assets()` uses `plugins/tools/sync_plugin_packages.py --source runtime --no-hot-reload` to build local ToolPkg packages. The CLI embeds these resources; Flutter stages them under `apps/flutter/app/assets/animabot/plugins/`. The Rust proxy code generator supplies the matching Dart API. Build steps use the locked project dependencies; do not ship stale generated files. Emscripten builds USearch for the native plugin runtime.

Android Gradle runs `prepare_android_v8.py` before compiling the bridge. The tool uses a checksum-verified bundle pinned in `v8_prebuilts.json`; the selected V8 crate, Android NDK and GN settings must match. The bundle includes the library and matching bindings. Maintainers regenerating the bundle from source can use `--from-source`:

```sh
python tools/build_scripts/prepare_android_v8.py --target aarch64-linux-android --env-file target/android-v8.env --from-source
```

Android may build with SDK tools on Windows or Linux. The Bash, BusyBox, loader, PRoot and Alpine rootfs are prepared separately; see [Android Runtime](../runtime/android/BUILDING.md). GitHub Actions uses `android_native_pages.py --record-runtime <android-app-src-main>` before uploading the runtime, and `--verify-runtime` after downloading it. For APK or merged JNI checks:

```sh
python tools/build_scripts/android_native_pages.py <app.apk-or-merged-jni-directory>
```

Both Android release variants use the same signing material and verify the packaged APK and its accessibility companion. They share the APK build directory, so stage each immediately after it is built.

## Windows runtimes

Windows App MSI and CLI ZIP packages include Bash and the required Windows runtime libraries. The prebuilt Bash files are staged by `windows_bash.py`. Windows CLI ZIP packages also include the pinned PowerShell 7 distribution prepared by `windows_powershell.py`. The Windows App can prepare PowerShell 7 on first use of that terminal. For development, each runtime script accepts `--destination` to stage files beside an existing Windows executable.

The Windows MSI packager validates the application architecture, release-only Flutter files and required DLLs before WiX runs. Use the MSI to install the desktop App and the CLI ZIP to install the standalone CLI; they are different products and use different update targets.
