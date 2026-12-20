import java.io.FileInputStream
import java.security.MessageDigest
import java.util.HexFormat
import java.util.Properties
import javax.inject.Inject
import org.gradle.api.DefaultTask
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.file.FileSystemOperations
import org.gradle.api.provider.ListProperty
import org.gradle.api.provider.Property
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.InputDirectory
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.PathSensitive
import org.gradle.api.tasks.PathSensitivity
import org.gradle.api.tasks.TaskAction

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

fun requiredBuildInput(name: String): String =
    providers.environmentVariable(name).orNull?.trim()?.takeIf { it.isNotEmpty() }
        ?: throw GradleException("Missing $name. Set the build input described in BUILDING.md.")

val patchedEngineMavenUrl = requiredBuildInput("ANIMABOT_FLUTTER_ENGINE_MAVEN_URL")
val patchedEngineMavenVersion = requiredBuildInput("ANIMABOT_FLUTTER_ENGINE_MAVEN_VERSION")
val patchedEngineInputsHash = HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(
    "$patchedEngineMavenUrl\n$patchedEngineMavenVersion".toByteArray(Charsets.UTF_8),
))
if (patchedEngineInputsHash != "6e712784c79db7e2e806ce5f4f68ddec0e6ae8b3d7b16948531a464cf885f3f5") {
    throw GradleException("ANIMABOT_FLUTTER_ENGINE_MAVEN_URL and ANIMABOT_FLUTTER_ENGINE_MAVEN_VERSION do not match the pinned Flutter engine. See BUILDING.md.")
}
val androidV8PrebuiltRepository = requiredBuildInput("ANIMABOT_ANDROID_V8_PREBUILT_REPOSITORY")

repositories {
    maven { url = uri(patchedEngineMavenUrl) }
}
configurations.configureEach {
    resolutionStrategy.eachDependency {
        if (requested.group == "io.flutter" &&
            (requested.name.startsWith("flutter_embedding_") ||
                requested.name.startsWith("arm64_v8a_"))) {
            useVersion(patchedEngineMavenVersion)
        }
    }
}

/** Stages ordinary assets and only the runtime ABIs selected for this build. */
abstract class StageAnimaBotAndroidAssets : DefaultTask() {
    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val sourceDirectory: DirectoryProperty

    @get:Input
    abstract val selectedAbis: ListProperty<String>

    @get:Input
    abstract val externalRuntime: Property<Boolean>

    @get:Input
    abstract val applicationId: Property<String>

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @get:Inject
    abstract val fileSystemOperations: FileSystemOperations

    /** Synchronizes the complete asset output so previous build ABIs cannot remain. */
    @TaskAction
    fun stageAssets() {
        fileSystemOperations.sync {
            from(sourceDirectory) {
                exclude("android-runtime/**")
            }
            selectedAbis.get().forEach { abi ->
                from(sourceDirectory.dir("android-runtime/$abi")) {
                    into("android-runtime/$abi")
                }
            }
            into(outputDirectory)
        }
        if (externalRuntime.get()) {
            outputDirectory.file("animabot-android-module.json").get().asFile
                .writeText("{\"runtime\":\"external\",\"protocol\":1,\"app\":\"android-module\",\"bootstrap\":\"app_process\",\"applicationId\":\"${applicationId.get()}\"}\n")
        }
    }
}

/** Publishes variant-isolated JNI libraries through Android's generated sources API. */
abstract class StageAnimaBotAndroidJniLibraries : Sync() {
    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty
}

/** Embeds Android APK payloads produced by the matching build variant. */
abstract class StageAnimaBotAndroidPayload : Sync() {
    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val apkDirectory: DirectoryProperty

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

}

val localProperties = Properties()
val localPropertiesFile = rootProject.file("local.properties")
localProperties.load(FileInputStream(localPropertiesFile))
val accessibilityProviderVersion = Properties().apply {
    layout.projectDirectory.file("../../../../../tools/apps/builtin/android-accessibility/version.properties")
        .asFile.inputStream().use { load(it) }
}

data class AnimaBotRustTarget(
    val flutterPlatform: String,
    val abi: String,
    val rustTarget: String,
    val envTarget: String,
    val compilerRuntimeArch: String,
)

// Reads Flutter's requested Android target platforms from Gradle properties.
fun requestedFlutterTargetPlatforms(): Set<String> {
    val raw = providers.gradleProperty("target-platform").orNull
        ?: throw GradleException("Missing Flutter target-platform Gradle property")
    return raw.split(',')
        .map { it.trim() }
        .filter { it.isNotEmpty() }
        .toSet()
}

// Selects only the Rust targets required by Flutter's Android build.
fun selectedAnimaBotRustTargets(targets: List<AnimaBotRustTarget>): List<AnimaBotRustTarget> {
    val requestedPlatforms = requestedFlutterTargetPlatforms()
    val selectedTargets = targets.filter { requestedPlatforms.contains(it.flutterPlatform) }
    val selectedPlatforms = selectedTargets.map { it.flutterPlatform }.toSet()
    val unsupportedPlatforms = requestedPlatforms.subtract(selectedPlatforms)
    if (unsupportedPlatforms.isNotEmpty()) {
        throw GradleException("Unsupported Android Rust target-platform values: $unsupportedPlatforms")
    }
    if (selectedTargets.isEmpty()) {
        throw GradleException("No supported Android Rust targets selected for target-platform=$requestedPlatforms")
    }
    return selectedTargets
}

val animabotRustTargets = listOf(
    AnimaBotRustTarget("android-arm64", "arm64-v8a", "aarch64-linux-android", "AARCH64_LINUX_ANDROID", "aarch64"),
    AnimaBotRustTarget("android-x64", "x86_64", "x86_64-linux-android", "X86_64_LINUX_ANDROID", "x86_64"),
    AnimaBotRustTarget("android-arm", "armeabi-v7a", "armv7-linux-androideabi", "ARMV7_LINUX_ANDROIDEABI", "arm"),
)
val selectedAnimaBotRustTargets = selectedAnimaBotRustTargets(animabotRustTargets)
val animabotRuntime = providers.gradleProperty("animabotRuntime").getOrElse("app")
require(animabotRuntime in setOf("app", "module")) { "Unsupported animabotRuntime=$animabotRuntime" }
val animabotExternalRuntime = animabotRuntime == "module"
val animabotModuleAndroid = layout.projectDirectory.dir("../../../../android-module/android")

android {
    namespace = "com.animabot"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    buildFeatures { buildConfig = true; aidl = true }
    sourceSets.getByName("main").aidl.srcDir("../../../../../tools/apps/builtin/android-accessibility/contract/src/main/aidl")
    sourceSets.getByName("main").aidl.srcDir("../../../../../tools/apps/builtin/android-ui-server/contract/src/main/aidl")

    signingConfigs {
        create("release") {
            // Debug builds do not require release credentials during project configuration.
            storeFile = localProperties.getProperty("RELEASE_STORE_FILE")?.let { file(it) }
            storePassword = localProperties.getProperty("RELEASE_STORE_PASSWORD")
            keyAlias = localProperties.getProperty("RELEASE_KEY_ALIAS")
            keyPassword = localProperties.getProperty("RELEASE_KEY_PASSWORD")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = if (animabotExternalRuntime) "com.animabot.module" else "com.animabot"
        manifestPlaceholders["animabotAppLabel"] = if (animabotExternalRuntime) "Anima-Bot (Module)" else "Anima-Bot"
        manifestPlaceholders["animabotShortcuts"] = if (animabotExternalRuntime) "@xml/module_shortcuts" else "@xml/shortcuts"
        manifestPlaceholders["animabotAccessibilityPackage"] = "com.animabot.accessibility"
        buildConfigField("String", "ANIMABOT_ACCESSIBILITY_PACKAGE", "\"com.animabot.accessibility\"")
        buildConfigField("boolean", "ANIMABOT_EXTERNAL_RUNTIME", animabotExternalRuntime.toString())
        buildConfigField("int", "ANIMABOT_ACCESSIBILITY_VERSION_CODE", accessibilityProviderVersion.getProperty("versionCode"))
        manifestPlaceholders["animabotAppCoreEnabled"] = (!animabotExternalRuntime).toString()
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        // Empty keeps Impeller's automatic backend selection (including its
        // driver blacklist); set the animabotImpellerBackend Gradle property to
        // "vulkan" or "opengles" to force one.
        manifestPlaceholders["animabotImpellerBackend"] =
            providers.gradleProperty("animabotImpellerBackend").orNull ?: ""
    }

    sourceSets.getByName("main").assets.setSrcDirs(emptyList<String>())
    sourceSets.getByName("main").jniLibs.setSrcDirs(emptyList<String>())
    if (animabotExternalRuntime) {
        sourceSets.getByName("main").java.srcDir(animabotModuleAndroid.dir("src/main/kotlin"))
        sourceSets.getByName("main").res.srcDir(animabotModuleAndroid.dir("src/main/res"))
    }

    buildTypes {
        configureEach {
            // Flutter owns ABI splits; filter native libraries only for non-split builds.
            if (providers.gradleProperty("split-per-abi").orNull != "true") {
                ndk.abiFilters.clear()
                ndk.abiFilters.addAll(selectedAnimaBotRustTargets.map { it.abi })
            }
            if (name in setOf("debug", "profile")) {
                manifestPlaceholders["animabotAccessibilityPackage"] = "com.animabot.accessibility.debug"
                buildConfigField("String", "ANIMABOT_ACCESSIBILITY_PACKAGE", "\"com.animabot.accessibility.debug\"")
            }
        }

        debug {
            if (!animabotExternalRuntime) {
                applicationIdSuffix = ".debug"
                manifestPlaceholders["animabotAppLabel"] = "Anima-Bot Debug"
                manifestPlaceholders["animabotShortcuts"] = "@xml/debug_shortcuts"
            }
        }

        release {
            signingConfig = signingConfigs.getByName("release")
            proguardFiles("proguard-rules.pro")
            if (animabotExternalRuntime) {
                proguardFiles(animabotModuleAndroid.file("proguard-rules.pro"))
            }
        }
    }

    packaging {
        resources.excludes += "META-INF/versions/**/OSGI-INF/MANIFEST.MF"
        jniLibs {
            // Runtime executables (BusyBox, Bash, proot, loader and Shizuku) need
            // real files in nativeLibraryDir. Compress and extract the libraries
            // during installation so those executable paths exist.
            useLegacyPackaging = true
        }
    }

}

androidComponents {
    onVariants(selector().all()) { variant ->
        val stagedAssets = tasks.register<StageAnimaBotAndroidAssets>(
            "stageAnimaBotAndroidAssets" + variant.name.replaceFirstChar { it.uppercase() },
        ) {
            sourceDirectory.set(layout.projectDirectory.dir("src/main/assets"))
            selectedAbis.set(selectedAnimaBotRustTargets.map { it.abi })
            externalRuntime.set(animabotExternalRuntime)
            applicationId.set(variant.applicationId)
        }
        val assets = variant.sources.assets
            ?: throw GradleException("Android variant ${variant.name} has no asset sources")
        assets.addGeneratedSourceDirectory(stagedAssets) { it.outputDirectory }
        val companionBuildType = mapOf<String?, String>("debug" to "debug", "profile" to "debug", "release" to "release")
            .getValue(variant.buildType)
        val companionApk = configurations.create("${variant.name}AccessibilityApk") {
            isCanBeConsumed = false
            isCanBeResolved = true
        }
        dependencies.add(companionApk.name, dependencies.project(mapOf(
            "path" to ":accessibilityCompanion",
            "configuration" to "${companionBuildType}Apk",
        )))
        val stagedCompanion = tasks.register<StageAnimaBotAndroidPayload>(
            "stageAnimaBotAccessibilityApk" + variant.name.replaceFirstChar { it.uppercase() },
        ) {
            dependsOn(companionApk)
            apkDirectory.set(layout.dir(provider { companionApk.singleFile }))
            from(apkDirectory) {
                include("*.apk")
                into("companions")
                rename { "animabot-accessibility.apk" }
            }
            into(outputDirectory)
        }
        assets.addGeneratedSourceDirectory(stagedCompanion) { it.outputDirectory }
        val uiServerApk = configurations.create("${variant.name}UiServerApk") {
            isCanBeConsumed = false
            isCanBeResolved = true
        }
        dependencies.add(uiServerApk.name, dependencies.project(mapOf(
            "path" to ":windowServer",
            "configuration" to "${companionBuildType}Apk",
        )))
        val stagedUiServer = tasks.register<StageAnimaBotAndroidPayload>(
            "stageAnimaBotUiServer" + variant.name.replaceFirstChar { it.uppercase() },
        ) {
            dependsOn(uiServerApk)
            apkDirectory.set(layout.dir(provider { uiServerApk.singleFile }))
            from(apkDirectory) {
                include("*.apk")
                into("companions")
                rename { "animabot-ui-server.jar" }
            }
            into(outputDirectory)
        }
        assets.addGeneratedSourceDirectory(stagedUiServer) { it.outputDirectory }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // 16.0.1 bundles the OCR pipeline built for Android's 16 KB pages.
    implementation("com.google.mlkit:text-recognition:16.0.1")
    implementation("com.google.mlkit:text-recognition-chinese:16.0.1")
    implementation("com.google.mlkit:text-recognition-japanese:16.0.1")
    implementation("com.google.mlkit:text-recognition-korean:16.0.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.8.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.0")
    implementation("com.github.topjohnwu.libsu:core:6.0.0")
    implementation(project(":embeddedShizuku"))
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.mockito:mockito-core:5.23.0")
    // Real org.json for JVM unit tests; shadows the "not mocked" android.jar stubs.
    testImplementation("org.json:json:20240303")
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
}

// Shizuku's AppCompat fork provides the same classes and its original theme integration.
configurations.configureEach { exclude(group = "androidx.appcompat", module = "appcompat") }

val animabotBridgeCrate = project.layout.projectDirectory
    .dir("../../../native/animabot-flutter-bridge")
    .asFile
val animabotRepoRoot = project.layout.projectDirectory
    .dir("../../../../..")
    .asFile
val animabotPluginSyncScript = animabotRepoRoot
    .resolve("plugins/tools/sync_plugin_packages.py")
val animabotPluginSyncPython = if (System.getProperty("os.name").lowercase().contains("windows")) {
    animabotRepoRoot.resolve(".venv/Scripts/python.exe")
} else {
    animabotRepoRoot.resolve(".venv/bin/python")
}
val animabotBridgeJniLibs = project.layout.projectDirectory.dir("src/main/jniLibs").asFile
val animabotIsWindows = System.getProperty("os.name").lowercase().contains("windows")

val animabotCmakeBin = android.sdkDirectory.resolve("cmake/3.22.1/bin")
val animabotLibclangDir = when {
    System.getenv("ANIMABOT_LIBCLANG_DIR") != null ->
        file(System.getenv("ANIMABOT_LIBCLANG_DIR"))
    animabotIsWindows ->
        animabotRepoRoot
            .resolve("target/animabot-build-tools/libclang.runtime.win-x64.21.1.8/runtimes/win-x64/native")
    else ->
        file("/usr/lib")
}
// Converts a file path into the clang-compatible slash format.
fun File.clangPath(): String = absolutePath.replace('\\', '/')

// Upstream has no Android rusty_v8 artifacts. Prepare the pinned library,
// snapshot and matching bindings, and feed them to Cargo via RUSTY_V8_* values.
val animabotV8PrepareScript = animabotRepoRoot
    .resolve("tools/build_scripts/prepare_android_v8.py")
val animabotV8BridgeLock = animabotBridgeCrate.resolve("Cargo.lock")

fun animabotV8EnvFile(rustTarget: String): File =
    animabotBridgeCrate.resolve("target/animabot-v8/$rustTarget.v8.env")

// Parses the shell env file written by prepare_android_v8.py.
fun parseAnimaBotV8EnvFile(file: File): Map<String, String> = file.readLines()
    .filter { it.startsWith("export ") }
    .associate { line ->
        val entry = line.removePrefix("export ")
        val separator = entry.indexOf('=')
        require(separator > 0) { "Invalid V8 environment entry in $file: $line" }
        var value = entry.substring(separator + 1)
        if (value.length >= 2 && value.first() == '\'' && value.last() == '\'') {
            value = value.substring(1, value.length - 1).replace("'\\''", "'")
        }
        entry.substring(0, separator) to value
    }

val prepareAnimaBotAndroidV8Tasks = selectedAnimaBotRustTargets.associateWith { target ->
    val abiTaskSuffix = target.abi.replace("-", "").replace("_", "")
    tasks.register<Exec>("prepareAnimaBotAndroidV8$abiTaskSuffix") {
        description = "Prepares the verified V8 prebuilt and bindings required by the Rust bridge"
        group = "animabot"
        val envFile = animabotV8EnvFile(target.rustTarget)
        inputs.files(
            animabotV8PrepareScript, animabotV8BridgeLock,
            animabotRepoRoot.resolve("tools/build_scripts/v8_prebuilt.py"),
            animabotRepoRoot.resolve("tools/build_scripts/v8_prebuilts.json"),
        )
        inputs.property("androidNdkDirectory", android.ndkDirectory.absolutePath)
        inputs.property("v8PrebuiltRepository", androidV8PrebuiltRepository)
        outputs.file(envFile)
        workingDir = animabotRepoRoot
        commandLine(
            animabotPluginSyncPython.absolutePath,
            animabotV8PrepareScript.absolutePath,
            "--target",
            target.rustTarget,
            "--env-file",
            envFile.absolutePath,
        )
        // Share Gradle's selected NDK with V8 instead of rediscovering the SDK.
        environment("ANIMABOT_ANDROID_V8_NDK", android.ndkDirectory.absolutePath)
        environment("ANIMABOT_ANDROID_V8_PREBUILT_REPOSITORY", androidV8PrebuiltRepository)
        // Windows source builds locate libclang for the bindings generation.
        environment("ANIMABOT_LIBCLANG_DIR", animabotLibclangDir.absolutePath)
    }
}

val syncAnimaBotPlugins = tasks.register<Exec>("syncAnimaBotPlugins") {
    workingDir = animabotRepoRoot
    commandLine(
        animabotPluginSyncPython.absolutePath,
        animabotPluginSyncScript.absolutePath,
        "--source",
        "runtime",
        "--no-hot-reload",
        "--flutter-assets",
    )
}

androidComponents {
    onVariants(selector().all()) { variant ->
        val variantTaskSuffix = variant.name.replaceFirstChar { it.uppercase() }
        val rustProfile = when (variant.buildType) {
            "debug" -> "debug"
            "profile", "release" -> "release"
            else -> throw GradleException("Unsupported Android Rust build type: ${variant.buildType}")
        }
        val cargoBuildAnimaBotFlutterBridgeTasks = selectedAnimaBotRustTargets.map { target ->
            val abiTaskSuffix = target.abi.replace("-", "").replace("_", "")
            val bridgeLibrary = animabotBridgeCrate.resolve(
                "target/${target.rustTarget}/$rustProfile/libanimabot_flutter_bridge.so",
            )
            tasks.register<Exec>("cargoBuildAnimaBotFlutterBridge$variantTaskSuffix$abiTaskSuffix") {
                dependsOn(syncAnimaBotPlugins)
                dependsOn(prepareAnimaBotAndroidV8Tasks.getValue(target))
                val clangPrefix = target.rustTarget
                val apiLevel = android.defaultConfig.minSdk
                    ?: throw GradleException("Android minSdk is required for the Rust toolchain")
                val ndkToolchain = android.ndkDirectory
                    .resolve("toolchains")
                    .resolve("llvm")
                    .resolve("prebuilt")
                    .resolve(if (animabotIsWindows) "windows-x86_64" else "linux-x86_64")
                    .resolve("bin")
                val linkerPrefix = if (target.rustTarget == "armv7-linux-androideabi") {
                    "armv7a-linux-androideabi"
                } else {
                    clangPrefix
                }
                val linker = ndkToolchain.resolve("${linkerPrefix}${apiLevel}-clang${if (animabotIsWindows) ".cmd" else ""}")
                val ar = ndkToolchain.resolve(if (animabotIsWindows) "llvm-ar.exe" else "llvm-ar")
                val clangResourceDir = ndkToolchain
                    .parentFile
                    .resolve("lib")
                    .resolve("clang")
                    .listFiles()
                    ?.single { it.isDirectory }
                    ?: throw GradleException("Android NDK clang resource dir not found")
                val compilerRuntime = clangResourceDir.resolve(
                    "lib/linux/libclang_rt.builtins-${target.compilerRuntimeArch}-android.a",
                )
                if (!compilerRuntime.isFile) {
                    throw GradleException("Android compiler runtime not found: $compilerRuntime")
                }
                val bindgenClangArgs =
                    "--target=${target.rustTarget} --sysroot=${ndkToolchain.parentFile.resolve("sysroot").clangPath()} -resource-dir=${clangResourceDir.clangPath()}"
                val ccEnvTarget = target.rustTarget.replace("-", "_")
                // CMake's Ninja generator needs the SDK's build tools in the Cargo process.
                environment("CMAKE", animabotCmakeBin.resolve("cmake${if (animabotIsWindows) ".exe" else ""}").absolutePath)
                environment("CMAKE_GENERATOR_$ccEnvTarget", "Ninja")
                environment("PATH", "${animabotCmakeBin.absolutePath}${File.pathSeparator}${System.getenv("PATH")}")
                environment("ANDROID_NDK_HOME", android.ndkDirectory.absolutePath)
                // The NDK's CMake toolchain rewrites the compiler it is given to its generic clang with
                // its own --target, and boring-sys (BoringSSL) configures once per library: the second
                // configure saw the API-level wrapper again, reset its cache against the rewritten one
                // and failed BoringSSL's C++ checks. So cargo gets the generic clang carrying the
                // wrapper's target flag; the linker keeps the wrapper.
                val clangSuffix = if (animabotIsWindows) ".exe" else ""
                val targetFlag = "--target=${linkerPrefix}${apiLevel}"
                environment("CC_$ccEnvTarget", ndkToolchain.resolve("clang$clangSuffix").absolutePath)
                environment("CXX_$ccEnvTarget", ndkToolchain.resolve("clang++$clangSuffix").absolutePath)
                environment("CFLAGS_$ccEnvTarget", targetFlag)
                environment("CXXFLAGS_$ccEnvTarget", targetFlag)
                environment("AR_$ccEnvTarget", ar.absolutePath)
                environment("CARGO_TARGET_${target.envTarget}_LINKER", linker.absolutePath)
                environment("CARGO_TARGET_${target.envTarget}_AR", ar.absolutePath)
                environment("LIBCLANG_PATH", animabotLibclangDir.absolutePath)
                environment("BINDGEN_EXTRA_CLANG_ARGS_$ccEnvTarget", bindgenClangArgs)
                environment("RUSTFLAGS", "-Awarnings")
                // libsqlite3-sys forces memory-only temp databases on Android. VACUUM needs
                // a file-backed copy of the live database, even when reclaiming a few pages.
                environment("LIBSQLITE3_FLAGS", "-USQLITE_TEMP_STORE -DSQLITE_TEMP_STORE=1")
                // Applies the verified V8 library and bindings prepared by
                // prepareAnimaBotAndroidV8; upstream publishes no Android artifacts.
                doFirst {
                    parseAnimaBotV8EnvFile(animabotV8EnvFile(target.rustTarget)).forEach { (name, value) ->
                        environment(name, value)
                    }
                }
                val cargoArguments = mutableListOf(
                    animabotPluginSyncPython.absolutePath,
                    animabotRepoRoot.resolve("tools/build_scripts/cargo_build.py").absolutePath,
                    "cargo",
                    "rustc",
                    "--locked",
                    "--lib",
                    "--manifest-path",
                    animabotBridgeCrate.resolve("Cargo.toml").absolutePath,
                    "--target",
                    target.rustTarget,
                )
                if (rustProfile == "release") {
                    cargoArguments.add("--release")
                    // Cargo profiles are workspace-wide; scope symbol stripping to Android tasks.
                    environment("CARGO_PROFILE_RELEASE_STRIP", "symbols")
                }
                if (animabotExternalRuntime) {
                    cargoArguments.addAll(listOf("--features", "android-module-app"))
                }
                // Rust disables default compiler libraries; V8 needs the NDK's cache flush builtin.
                cargoArguments.addAll(listOf(
                    "--",
                    "-C", "link-arg=${compilerRuntime.absolutePath}",
                    "-C", "link-arg=-Wl,--no-undefined",
                    "-C", "link-arg=-Wl,-z,max-page-size=16384",
                    "-C", "link-arg=-Wl,-z,common-page-size=16384",
                ))
                commandLine(cargoArguments)
                doLast {
                    val nativeLibraries = listOf(
                        bridgeLibrary,
                        bridgeLibrary.parentFile.resolve("libanimabot_local_llm.so"),
                    )
                    nativeLibraries.forEach { library ->
                        if (!library.isFile) {
                            throw GradleException("Missing Android Rust $rustProfile library: $library")
                        }
                    }
                }
            }
        }
        // Rust's build script generates the Dart proxy contract consumed by Flutter.
        tasks.matching { it.name == "compileFlutterBuild$variantTaskSuffix" }.configureEach {
            dependsOn(cargoBuildAnimaBotFlutterBridgeTasks)
        }
        val stagedJniLibraries = tasks.register<StageAnimaBotAndroidJniLibraries>(
            "stageAnimaBotAndroidJniLibraries$variantTaskSuffix",
        ) {
            dependsOn(cargoBuildAnimaBotFlutterBridgeTasks)
            selectedAnimaBotRustTargets.forEach { target ->
                into(target.abi) {
                    from(animabotBridgeJniLibs.resolve(target.abi)) {
                        exclude("libanimabot_flutter_bridge.so", "libanimabot_local_llm.so")
                    }
                    from(animabotBridgeCrate.resolve(
                        "target/${target.rustTarget}/$rustProfile",
                    )) {
                        include("libanimabot_flutter_bridge.so", "libanimabot_local_llm.so")
                    }
                }
            }
            into(outputDirectory)
        }
        val jniLibraries = variant.sources.jniLibs
            ?: throw GradleException("Android variant ${variant.name} has no JNI library sources")
        jniLibraries.addGeneratedSourceDirectory(stagedJniLibraries) { it.outputDirectory }

        // Inspect every merged dependency, including prebuilt SDK and engine libraries.
        val mergeTaskName = "merge${variantTaskSuffix}NativeLibs"
        val verifyNativePages = tasks.register<Exec>("verifyAnimaBot${variantTaskSuffix}NativePages") {
            dependsOn(mergeTaskName)
            val verifier = animabotRepoRoot.resolve("tools/build_scripts/android_native_pages.py")
            inputs.file(verifier)
            inputs.files(provider { tasks.named(mergeTaskName).get().outputs.files })
            doFirst {
                commandLine(listOf(animabotPluginSyncPython.absolutePath, verifier.absolutePath) +
                    tasks.named(mergeTaskName).get().outputs.files.files.map { it.absolutePath })
            }
        }
        tasks.matching { it.name == "strip${variantTaskSuffix}DebugSymbols" }.configureEach {
            dependsOn(verifyNativePages)
        }
    }
}

val requiredAnimaBotAndroidRuntimeLibraries = listOf(
    "libbash.so",
    "libanimabot_busybox.so",
    "libanimabot_loader.so",
    "libanimabot_proot.so",
)
val requiredAnimaBotAndroidRuntimeAssets = listOf(
    "rootfs.tar.gz.bin",
    "rootfs.tar.gz.bin.sha256",
)
val verifyAnimaBotAndroidRuntimeArtifacts = tasks.register("verifyAnimaBotAndroidRuntimeArtifacts") {
    doLast {
        val missingArtifacts = selectedAnimaBotRustTargets.flatMap { target ->
            val libraryDirectory = animabotBridgeJniLibs.resolve(target.abi)
            val assetDirectory = project.layout.projectDirectory
                .dir("src/main/assets/android-runtime/${target.abi}")
                .asFile
            requiredAnimaBotAndroidRuntimeLibraries
                .map { libraryName -> libraryDirectory.resolve(libraryName) }
                .plus(
                    requiredAnimaBotAndroidRuntimeAssets.map { assetName ->
                        assetDirectory.resolve(assetName)
                    },
                )
                .filterNot(File::isFile)
        }
        if (missingArtifacts.isNotEmpty()) {
            throw GradleException(
                "Missing required Anima-Bot Android runtime artifacts:\n" +
                    missingArtifacts.joinToString(separator = "\n") { it.absolutePath },
            )
        }
    }
}

tasks.named("preBuild") {
    dependsOn(syncAnimaBotPlugins)
    dependsOn(verifyAnimaBotAndroidRuntimeArtifacts)
}
