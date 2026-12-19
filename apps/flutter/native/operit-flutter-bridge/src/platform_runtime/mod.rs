//! Platform selection lives here so the factory file reads as one common pipeline.

use std::sync::Arc;

use super::{BridgeStartup, StartupMetadata};

#[cfg(target_os = "android")]
mod android;
#[cfg(windows)]
mod windows;

#[cfg(target_os = "android")]
use android as selected;
#[cfg(windows)]
use windows as selected;

/// Releases registrations that belong to the selected host boundary.
pub(crate) fn release_host() {
    selected::release_host();
}

/// Creates a minimal secret-store adapter through the selected Host distribution.
pub(crate) fn rescue_secret_store(
    root: &std::path::Path,
) -> Result<Option<std::sync::Arc<dyn operit_host_api::HostSecretStore>>, String> {
    selected::rescue_secret_store(root)
}

#[cfg(windows)]
mod desktop_gateway;

/// Admits and switches a desktop identity while preserving the bridge transport.
#[cfg(windows)]
pub(crate) fn switch_gateway_identity(
    bridge: &crate::OperitFlutterBridge,
    runtime: &std::path::Path,
    workspace: &std::path::Path,
) -> Result<String, String> {
    desktop_gateway::switch_identity(bridge, runtime, workspace)
}

/// Asks the attached desktop identity gateway to shut down (explicit full stop).
#[cfg(windows)]
pub(crate) fn stop_gateway(bridge: &crate::OperitFlutterBridge) -> Result<(), String> {
    desktop_gateway::stop_gateway(bridge)
}

/// Attaches desktop frontends to the App-owned identity gateway.
#[cfg(windows)]
pub(crate) fn start_core(
    startup: &BridgeStartup,
) -> Result<crate::OperitFlutterBridge, String> {
    let client = desktop_gateway::connect(startup, selected::gateway_executable()?)?;
    crate::OperitFlutterBridge::start_gateway_client(
        client,
        (startup.runtimeRoot.clone(), startup.workspaceRoot.clone()),
    )
}

/// Constructs the embedded Core on platforms without desktop gateway attachment.
#[cfg(target_os = "android")]
pub(crate) fn start_core(
    startup: &BridgeStartup,
) -> Result<crate::OperitFlutterBridge, String> {
    let context = operit_runtime::services::OwnerViewHosts::installOwnerViewHosts(
        selected::create_host_context(startup)?,
    ).map_err(|error| error.to_string())?;
    let device = selected::startup_device_info(&context, &startup.metadata)?;
    crate::OperitFlutterBridge::start(
        operit_proxy_local::LocalCoreProxy::new(
            operit_runtime::core::application::OperitApplication::OperitApplication::newWithContext(
                context,
            ),
        ),
        device,
    )
}

/// Captures the current client before queueing work on a native bridge.
pub(crate) fn dispatch_client(
    bridge: &crate::OperitFlutterBridge,
) -> Arc<dyn operit_link::CoreLinkSharedClient + Send + Sync> {
    match &bridge.gatewayClient {
        Some(client) => client.currentClient(),
        None => bridge.localCore.clone(),
    }
}
