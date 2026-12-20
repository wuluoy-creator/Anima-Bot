//! Generated external Plugin SDK client wrappers.

pub use animabot_plugin_sdk_ipc::PluginSdkClient;
pub use animabot_plugin_sdk_host::registerAndroidClient as register_android_client;

mod generated;

pub use generated::*;

/// Activates the installed Anima-Bot application and connects through its platform IPC carrier.
pub fn connect() -> Result<PluginSdkClient, animabot_link::CoreLinkError> {
    PluginSdkClient::connect(animabot_plugin_sdk_host::createPluginSdkHost(), animabot_host_api::PluginSdkIpcEndpoint::standard())
}

/// Decodes one Core MessagePack value into a Rust SDK model.
pub fn decode_messagepack_value<T: serde::de::DeserializeOwned>(value: &animabot_link::CoreValue) -> Result<T, animabot_link::CoreLinkError> {
    let bytes = rmp_serde::to_vec(value).map_err(|error| animabot_link::CoreLinkError::internal(error.to_string()))?;
    rmp_serde::from_slice(&bytes).map_err(|error| animabot_link::CoreLinkError::internal(error.to_string()))
}

/// Typed wrapper over the Core watch event stream.
pub struct AnimaBotPluginSdkTypedEventStream<T> {
    stream: animabot_link::CoreEventStream,
    marker: std::marker::PhantomData<T>,
}

impl<T> AnimaBotPluginSdkTypedEventStream<T> {
    /// Creates a typed stream over one Core event stream.
    pub fn new(stream: animabot_link::CoreEventStream) -> Self { Self { stream, marker: std::marker::PhantomData } }
}

impl<T: serde::de::DeserializeOwned> AnimaBotPluginSdkTypedEventStream<T> {
    /// Receives and decodes the next MessagePack event value.
    pub async fn recv(&mut self) -> Option<Result<T, animabot_link::CoreLinkError>> {
        self.stream.recv().await.map(|event| decode_messagepack_value(&event.value))
    }
}
