# Building Anima-Bot

Anima-Bot ships an Android app and module, a Windows desktop app, and a Windows CLI. The Android terminal includes a separate Alpine environment. Linux may be used as an Android build host; it does not have its own application or installer.

## GitHub Actions

Run [Android and Windows Release Build](.github/workflows/native-release-build.yml) on the branch or tag you want to build. `platform=all` builds both platforms at the same commit. Select `android` or `windows` to build just one. The same jobs are also available separately as [Android Flutter Build](.github/workflows/android-flutter-build.yml) and [Windows Release Build](.github/workflows/windows-release-build.yml).

Use `android_products` in the joint workflow or `products` in Android Flutter Build to choose `app` (ordinary APK), `module` (module ZIP), or `all` (both, the default).

```sh
gh workflow run native-release-build.yml --ref main -f platform=all
gh workflow run native-release-build.yml --ref main -f platform=android -f android_products=app
gh workflow run android-flutter-build.yml --ref main -f products=module
gh workflow run native-release-build.yml --ref main -f platform=windows -f windows_products=cli -f windows_cli_arches=aarch64
```

| Build | Full package in `tools/release/dist/` |
| --- | --- |
| Android application | `operit2-app-android-arm64-v8a-<version>.apk` |
| Android module (KernelSU / compatible mount provider) | `operit2-module-android-arm64-v8a-<version>.zip` |
| Windows App x64 | `operit2-app-windows-x86_64-<version>.msi` |
| Windows CLI x64 / ARM64 | `operit2-cli-windows-<x86_64 or aarch64>-<version>.zip` |

The Windows inputs select `app`, `cli` or `all`; `host` means x64 on the hosted runner. MSI and selected CLI architectures have independent jobs. CLI builds do not install the Flutter SDK or .NET. Windows sets up the pinned Rust toolchain and plugin build tools before compiling, and uses lockfile-keyed dependency caches. Android builds the terminal runtime on Ubuntu, verifies the native libraries and the root filesystem, transfers them as an intermediate artifact, and rechecks their hashes before packaging on Windows. When building both Android products, the ordinary APK is verified and uploaded before the module variant overwrites the shared APK output directory. The runtime artifact is not an installer; final build artifacts are kept for 14 days.

### Android signing secrets

Set these as GitHub Actions repository secrets for signed builds:

- `ANDROID_RELEASE_KEYSTORE_BASE64`
- `ANDROID_RELEASE_STORE_PASSWORD`
- `ANDROID_RELEASE_KEY_ALIAS`
- `ANDROID_RELEASE_KEY_PASSWORD`

Missing or malformed settings stop the runtime job before it compiles. The Windows job verifies the keystore and signing key with Java before installing the larger toolchains. The ordinary and module APKs are signed and checked against the same release key, as is each bundled accessibility companion. Signing files are not in the cache or artifact paths.

### Release and source revision

Builds do not publish a Release. Check successful builds and their assets, then run [Publish Anima-Bot Release](.github/workflows/publish-release.yml) with the full source SHA as `source_revision` and the build run ID as `run_ids`. An aggregate run uses one ID; separate runs use comma-separated IDs and must all have the same SHA. The publish workflow defaults to a draft and full packages. Enable `with_incremental` only to add verified patches built against previously published Anima-Bot installers. Incremental preparation uses a Windows runner for its native MSI cabinet tools. See the [release specification](tools/release/RELEASE_SPEC.md) for tags, versions, and corresponding source requirements.

To collect final Actions packages for local testing, check out the exact source commit and use:

```sh
python tools/release/download_action_artifacts.py --run-id <build-run-id>
```

The collector checks the repository, source SHA, successful status, and allowed package names. It does not download the intermediate Android runtime. Use an empty staging directory for each collected release.

## Local build tools

- Python 3.12 and Git; run Python commands from the repository root unless noted otherwise.
- Rust 1.95.0 with rustup. Use MSVC on Windows and add `aarch64-linux-android` for the Android bridge. Windows ARM64 CLI cross-builds also use the `aarch64-pc-windows-msvc` target, the Visual Studio ARM64 tools, and LLVM at `C:/Program Files/LLVM/bin/clang.exe`.
- Node.js 24, TypeScript 5.9.3, and Emscripten 4.0.10. Native builds still compile plugin resources, including the USearch Wasm module. The plugin sync script installs Corepack from `plugins/tools/package-lock.json` and uses the workflow package's pinned `pnpm@12.23.0` with its lockfile.
- FVM 4.3.0, bootstrapped with Dart 3.11.5 for the app builds. The Flutter/Dart SDK is pinned to `3.41.10-ohos-0.0.2-beta.operit.24` in [`.fvmrc`](apps/flutter/app/.fvmrc). Android's [Gradle configuration](apps/flutter/app/android/app/build.gradle.kts) pins the matching Maven embedding and engine, `1.0.0-42d3d75a-operit.24-34d229f11`. Do not substitute a different SDK without validating both native builds. On Windows enable Developer Mode or allow symbolic-link creation for `.fvm/flutter_sdk`.
- Windows App: Visual Studio 2022 C++ build tools, MSVC x64, CMake, Ninja, Perl, and .NET SDK 8 for WiX. Use NASM for x64 native dependencies and libclang for bindgen; `python tools/build_scripts/prepare_tls_toolchain.py` prepares managed copies. The pinned GitHub Actions libclang is 21.1.8.
- Android App/module: Java 21, Android SDK build tools, SDK CMake 3.22.1 with Ninja, and the Gradle-selected NDK. Set `ANDROID_HOME` to the Android SDK. See [Building Android Runtime](tools/runtime/android/BUILDING.md) for preparing Bash, BusyBox, PRoot, loader and the root filesystem before building an APK. On Windows the runtime scripts can run inside WSL; on a compatible Linux build host they can run directly.

Install TypeScript locally from the repository root and make Emscripten available on `PATH` (or prepare it at `.ci-tools/emsdk`):

```sh
npm install --prefix .ci-tools/typescript --no-audit --no-fund typescript@5.9.3
```

Flutter uses `apps/flutter/app/pubspec.lock`; Cargo uses the corresponding workspace lockfile. Setup for the first Flutter build:

```sh
dart pub global activate fvm 4.3.0
cd apps/flutter/app
fvm install --skip-pub-get
fvm flutter pub get --enforce-lockfile
```

Put the Dart Pub cache's `bin` directory on `PATH` if the `fvm` command is not found. The App build scripts synchronize plugins, and the native Gradle/CMake or pre-build Cargo steps generate Dart proxies before compiling Flutter. Generated files and downloaded runtime sources are not new product source directories.

## Local Android APK and module

On a supported build host, install the `aarch64-linux-android` Rust target. Use `sdkmanager` to install `cmake;3.22.1`. Gradle uses that package's CMake and Ninja and provisions the NDK required by the pinned SDK. On Linux, set `OPERIT_LIBCLANG_DIR` if `libclang.so` is not under `/usr/lib`; on Windows the same variable can point to the folder containing `libclang.dll`. The Android V8 helper downloads and verifies the pinned library and bindings for the selected NDK; do not use a mismatched archive.

Place your release keystore and `android-signing.properties` under `tools/release/secrets/`. The file must set `RELEASE_STORE_FILE`, `RELEASE_STORE_PASSWORD`, `RELEASE_KEY_ALIAS`, and `RELEASE_KEY_PASSWORD`. Use a relative `RELEASE_STORE_FILE` for a keystore next to that file and keep both out of version control. To check the key before building:

```sh
python tools/build_scripts/build_flutter_android.py --check-signing
python tools/build_scripts/build_flutter_android.py --enforce-lockfile
python tools/build_scripts/build_android_module_release.py --enforce-lockfile
```

Build the ordinary application and module in sequence in one checkout; their Gradle variants share a compiler output path. The module ZIP installs a distinct APK (`com.animabot.module`), not the ordinary APK (`com.animabot`). See [Android module](apps/android-module/README.md). Verify Android release artifacts with `apksigner` or the project packaging scripts and test installation on an ARM64 device. Install the module only on a compatible rooted test device.

## Local Windows MSI and CLI

```powershell
python tools/build_scripts/build_local.py --check --products all --cli-arches all
python tools/build_scripts/build_flutter_windows.py --enforce-lockfile
python tools/build_scripts/build_cli_windows.py --arches all
```

`build_local.py --products app|cli|all` combines the Windows entry points. CLI ZIPs include the native runtime and Windows Bash and PowerShell distributions for their architecture. The MSI includes the Flutter app, Core and CLI launchers, and the offline Bash runtime. Windows WSL is an optional terminal backend, not a build target. A standalone Windows relay can be packaged with `python tools/build_scripts/build_relay.py`.

On a Windows host with both build toolchains, `python tools/release/build_release.py --scope full --cli-arches all` builds the Android APK/module and Windows MSI/CLI. `--scope none` checks version metadata without building or modifying it. Local App builds in this aggregate script advance the Flutter build number only after the selected packages succeed; Actions never modifies the source version. Preserve the exact commit and the build metadata used for each release.

## Verification

```sh
python -m unittest tools.tests.test_release_artifacts tools.tests.test_incremental_publish tools.tests.test_incremental_updates
python -m unittest tools.tests.test_android_native_pages tools.tests.test_android_runtime_assets tools.tests.test_windows_runtime_packaging tools.tests.test_windows_msi
```

[Incremental Update Merge](.github/workflows/incremental-updates.yml) tests the shared update package code and the Flutter update UI; it does not produce installers. Before publication, test fresh installation and an upgrade on Android and Windows, check the runtime and device connection functions, and verify the Windows CLI runs on each published architecture. Preserve the [upstream and AGPL notices](LICENSE) and the source links attached to the Release.
