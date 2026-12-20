#![allow(non_snake_case)]

use animabot_model::SttConfig::{SttConfig, SttRecognitionResult};

#[animabot_host_api::async_trait]
pub trait SpeechToTextService: Send + Sync {
    /// Transcribes one in-memory audio payload with the supplied provider configuration.
    async fn transcribe(
        &self,
        config: &SttConfig,
        audioBytes: &[u8],
        fileName: &str,
        contentType: &str,
        language: Option<&str>,
    ) -> Result<SttRecognitionResult, String>;
}
