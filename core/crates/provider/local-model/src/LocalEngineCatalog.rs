use crate::LocalEngineManifest::{
    LocalArchitecture, LocalEngineArchiveFormat, LocalEngineArtifact, LocalEngineDelivery,
    LocalEngineManifest, LocalPlatform, LocalPlatformTarget,
};
use crate::LocalModelManifest::LocalEngineRequirement;

const LLAMA_CPP_ENGINE_ID: &str = "llama-cpp";
const LLAMA_CPP_ENGINE_VERSION: &str = "v1.0.0";
const SHERPA_ONNX_ENGINE_ID: &str = "sherpa-onnx";
const SHERPA_ONNX_ENGINE_VERSION: &str = "1.13.2";

pub struct LocalEngineCatalog;

impl LocalEngineCatalog {
    /// Returns the llama.cpp engine bundled with this application build.
    pub fn llamaCpp() -> LocalEngineManifest {
        embeddedLlmEngine(LLAMA_CPP_ENGINE_ID, LLAMA_CPP_ENGINE_VERSION, "llama.cpp", "MIT")
    }

    /// Returns the engine requirement for GGUF models using the bundled runtime.
    pub(crate) fn llamaCppRequirement() -> LocalEngineRequirement {
        LocalEngineRequirement {
            engineId: LLAMA_CPP_ENGINE_ID.to_string(),
            version: LLAMA_CPP_ENGINE_VERSION.to_string(),
        }
    }

    pub fn mnn() -> LocalEngineManifest {
        embeddedLlmEngine("mnn", "3.6.1", "MNN", "Apache-2.0")
    }

    /// Returns every built-in local inference engine package.
    pub fn manifests() -> Vec<LocalEngineManifest> {
        vec![Self::sherpaOnnx(), Self::llamaCpp(), Self::mnn()]
    }

    /// Returns the Sherpa ONNX engine package for Windows and Android targets.
    pub fn sherpaOnnx() -> LocalEngineManifest {
        LocalEngineManifest {
            id: SHERPA_ONNX_ENGINE_ID.to_string(),
            version: SHERPA_ONNX_ENGINE_VERSION.to_string(),
            displayName: "Sherpa ONNX".to_string(),
            description: "Local STT and TTS inference engine distributed by k2-fsa.".to_string(),
            license: "apache-2.0".to_string(),
            homepage: "https://github.com/k2-fsa/sherpa-onnx".to_string(),
            artifacts: vec![
                desktopArtifact(
                    LocalPlatform::Windows,
                    LocalArchitecture::X86_64,
                    "sherpa-onnx-v1.13.2-win-x64-shared-MD-Release.tar.bz2",
                    "f91f488186e797dd9e9bc2a3dcbe18ddd244627af5d9fa3707f7a2f3bc4032ce",
                    19_164_500,
                    "sherpa-onnx-v1.13.2-win-x64-shared-MD-Release",
                    "bin/sherpa-onnx.exe",
                    "bin/sherpa-onnx-offline-tts.exe",
                ),
                androidArtifact(LocalArchitecture::Aarch64, "arm64-v8a"),
                androidArtifact(LocalArchitecture::X86_64, "x86_64"),
                androidArtifact(LocalArchitecture::Armv7, "armeabi-v7a"),
                androidArtifact(LocalArchitecture::X86, "x86"),
            ],
        }
    }
}

/// Builds one Windows Sherpa ONNX archive artifact.
fn desktopArtifact(
    platform: LocalPlatform,
    architecture: LocalArchitecture,
    archiveName: &str,
    sha256: &str,
    byteSize: u64,
    archiveRoot: &str,
    sttExecutable: &str,
    ttsExecutable: &str,
) -> LocalEngineArtifact {
    LocalEngineArtifact {
        target: LocalPlatformTarget { platform, architecture },
        delivery: LocalEngineDelivery::DownloadArchive,
        url: format!(
            "https://github.com/k2-fsa/sherpa-onnx/releases/download/v{SHERPA_ONNX_ENGINE_VERSION}/{archiveName}"
        ),
        sha256: sha256.to_string(),
        byteSize,
        archiveFormat: LocalEngineArchiveFormat::TarBz2,
        archiveRoot: archiveRoot.to_string(),
        sttExecutable: Some(sttExecutable.to_string()),
        ttsExecutable: Some(ttsExecutable.to_string()),
        androidLibraryDir: None,
        ohosLibraryDir: None,
        iosFrameworkDir: None,
        webRuntimeDir: None,
    }
}

/// Builds one Android Sherpa ONNX JNI archive artifact.
fn androidArtifact(architecture: LocalArchitecture, androidAbi: &str) -> LocalEngineArtifact {
    LocalEngineArtifact {
        target: LocalPlatformTarget {
            platform: LocalPlatform::Android,
            architecture,
        },
        delivery: LocalEngineDelivery::DownloadArchive,
        url: format!(
            "https://github.com/k2-fsa/sherpa-onnx/releases/download/v{SHERPA_ONNX_ENGINE_VERSION}/sherpa-onnx-v{SHERPA_ONNX_ENGINE_VERSION}-android.tar.bz2"
        ),
        sha256: "fc4d17941152941a883b0cfabfc9acac118682324e9f97df6c1ae1360bc7bc8e"
            .to_string(),
        byteSize: 52_236_308,
        archiveFormat: LocalEngineArchiveFormat::TarBz2,
        archiveRoot: ".".to_string(),
        sttExecutable: None,
        ttsExecutable: None,
        androidLibraryDir: Some(format!("jniLibs/{androidAbi}")),
        ohosLibraryDir: None,
        iosFrameworkDir: None,
        webRuntimeDir: None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Verifies every engine artifact has one exact target and checksum.
    #[test]
    fn sherpaOnnxArtifactsAreTargetedAndVerified() {
        let manifest = LocalEngineCatalog::sherpaOnnx();
        assert_eq!(manifest.artifacts.len(), 5);
        for artifact in manifest.artifacts {
            assert!(matches!(
                artifact.target.platform,
                LocalPlatform::Windows | LocalPlatform::Android
            ));
            assert_eq!(artifact.sha256.len(), 64);
            assert!(artifact.byteSize > 0);
        }
    }

    /// Keeps engine metadata available when native compilation is owned by the Host crate.
    #[test]
    fn embedded_chat_engines_are_declared_without_core_build_features() {
        for engine in [LocalEngineCatalog::llamaCpp(), LocalEngineCatalog::mnn()] {
            for platform in [LocalPlatform::Windows, LocalPlatform::Android] {
                assert!(engine.artifacts.iter().any(|artifact|
                    artifact.target.platform == platform
                        && artifact.delivery == LocalEngineDelivery::Embedded));
            }
        }
    }
}

/// Native LLM engines are linked into the application; only weights are downloaded.
fn embeddedLlmEngine(id: &str, version: &str, name: &str, license: &str) -> LocalEngineManifest {
    let artifacts = [LocalPlatform::Windows, LocalPlatform::Android]
        .into_iter()
        .flat_map(|platform| {
            [
                LocalArchitecture::X86_64,
                LocalArchitecture::Aarch64,
                LocalArchitecture::Armv7,
                LocalArchitecture::X86,
            ]
            .into_iter()
            .map(move |architecture| LocalEngineArtifact {
                target: LocalPlatformTarget { platform: platform.clone(), architecture },
                delivery: LocalEngineDelivery::Embedded,
                url: String::new(),
                sha256: String::new(),
                byteSize: 0,
                archiveFormat: LocalEngineArchiveFormat::TarBz2,
                archiveRoot: ".".to_string(),
                sttExecutable: None,
                ttsExecutable: None,
                androidLibraryDir: None,
                ohosLibraryDir: None,
                iosFrameworkDir: None,
                webRuntimeDir: None,
            })
        })
        .collect();
    LocalEngineManifest {
        id: id.to_string(),
        version: version.to_string(),
        displayName: name.to_string(),
        description: format!("Embedded {name} local chat inference"),
        license: license.to_string(),
        homepage: if id == "mnn" {
            "https://github.com/alibaba/MNN"
        } else {
            "https://github.com/ggml-org/llama.cpp"
        }
        .to_string(),
        artifacts,
    }
}
