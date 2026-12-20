//! The TUI network surface: every call forwards to the identity's gateway
//! through the typed generated accessor over the control channel.

use crate::core_proxy::GatewayCoreLinkClient;
use animabot_proxy_local::GeneratedCoreProxy;

/// Forwards the TUI network surface to the running gateway. The client is
/// cloned per call, so `&self` works from any terminal-loop context.
#[derive(Clone)]
pub(super) struct TuiNetworkControl {
    backend: GatewayCoreLinkClient,
}

impl TuiNetworkControl {
    /// Retains the generated client transport for the identity gateway.
    pub(super) fn new(backend: GatewayCoreLinkClient) -> Self {
        Self { backend }
    }

    /// Observes gateway-owned network flows and fetches snapshots off the terminal loop.
    pub(super) fn spawn_changes(
        &self,
        events: std::sync::mpsc::Sender<crate::tui::NetworkUiEvent>,
    ) -> tokio::task::JoinHandle<()> {
        let network = self.clone();
        tokio::task::spawn_local(async move {
            let result: Result<(), String> = async {
                let (sender, mut changes) = tokio::sync::mpsc::unbounded_channel();
                GeneratedCoreProxy::new(network.backend.clone())
                    .server_runtime_remote_link_service()
                    .watchAllGeneratedStateFlows(sender).await
                    .map_err(|error| error.to_string())?;
                while changes.recv().await.is_some() {
                    while changes.try_recv().is_ok() {}
                    let (prompts, requests) = super::outgoing_joins::network_snapshot(&network).await?;
                    if events.send(crate::tui::NetworkUiEvent::Snapshot { prompts, requests }).is_err() {
                        break;
                    }
                }
                Ok(())
            }.await;
            if let Err(error) = result {
                animabot_util::AppLogger::AppLogger::w("TuiNetwork", &error);
            }
        })
    }
}

macro_rules! tui_network_methods {
    ($( $name:ident ( $( $pname:ident : $pty:ty ),* $(,)? ) -> $ret:ty ; )*) => {
        impl TuiNetworkControl {
            $(
                /// Forwards this operation through the generated gateway proxy.
                #[allow(non_snake_case)]
                pub(super) async fn $name(&self, $($pname : $pty),*) -> Result<$ret, String> {
                    GeneratedCoreProxy::new(self.backend.clone())
                        .server_runtime_remote_link_service()
                        .$name($($pname),*)
                        .await
                        .map_err(|error| error.to_string())
                }
            )*
        }
    };
}

tui_network_methods! {
    discoverPeers(timeoutMs: u64) -> Vec<animabot_node_runtime::NodeServices::DiscoveredPeer>;
    peerConnectionCode() -> String;
    startPairingFromCode(code: String) -> animabot_node_runtime::NodeServices::PairedPeer;
    updatePairedDeviceEndpoint(deviceId: String, endpoint: String, transport: Option<animabot_node_runtime::NodeServices::PeerTransport>) -> ();
    startPairing(nodeId: String, address: String, transport: Option<animabot_node_runtime::NodeServices::PeerTransport>) -> animabot_node_runtime::NodeServices::PendingPairing;
    finishPairing(pairingId: String, confirmationCode: String) -> animabot_node_runtime::NodeServices::PairedPeer;
    cancelPairing(pairingId: String) -> ();
    startListening(transports: Vec<animabot_node_runtime::NodeServices::PeerTransport>) -> ();
    stopListening() -> ();
    removeDeviceSpaceMember(deviceId: String) -> ();
    disconnectDeviceSpaceNode(deviceId: String) -> ();
    joinPairedDeviceSpace(deviceId: String) -> animabot_store::CoreSpaceStore::CoreSpace;
    requestDeviceSpaceJoin(deviceId: String) -> animabot_node_runtime::NodeSpaceService::SpaceJoinRequest;
    incomingDeviceSpaceJoins() -> Vec<animabot_node_runtime::NodeSpaceService::SpaceJoinRequest>;
    refreshDeviceSpaceJoin(requestId: String) -> animabot_node_runtime::NodeSpaceService::SpaceJoinRequest;
    decideDeviceSpaceJoin(requestId: String, assignmentVersion: u64, approve: bool) -> animabot_node_runtime::NodeSpaceService::SpaceJoinRequest;
    cancelDeviceSpaceJoin(requestId: String) -> animabot_node_runtime::NodeSpaceService::SpaceJoinRequest;
    requestChangeRoute(chatId: String, targetNodeId: String, resumeContext: animabot_tools::runtime_support::CoreRouteResumeContext) -> ();
    changeChatExecutionDevice(chatId: String, targetNodeId: String) -> animabot_node_runtime::CoreNodeRouter::BindingRouteStatus;
    pairedDeviceStatus(deviceId: String) -> animabot_node_runtime::RuntimeRemoteLinkService::RuntimePairedDeviceStatus;
    disconnectDeviceSpaceConnection(deviceId: String) -> ();
    removePairedDevice(deviceId: String) -> ();
}

tui_network_methods! {
    inspectPeerConnectionCode(code: String) -> animabot_node_runtime::NodeServices::PeerConnectionInfo;
    pairingPrompts() -> Vec<animabot_node_runtime::NodeServices::PairingPrompt>;
    listenerCapabilities() -> animabot_node_runtime::NodeServices::PeerListenerCapabilities;
    localHostConfig() -> Option<animabot_node_runtime::PeerStateStore::PeerHostConfig>;
    saveLocalHostConfig(config: animabot_node_runtime::PeerStateStore::PeerHostConfig) -> ();
    initializeDeviceInfo(supplied: animabot_link::protocol::LinkDeviceInfo) -> animabot_link::protocol::LinkDeviceInfo;
    updateDeviceInfo(supplied: animabot_link::protocol::LinkDeviceInfo) -> animabot_link::protocol::LinkDeviceInfo;
    deviceSpace() -> animabot_store::CoreSpaceStore::CoreSpace;
    deviceSpaceSnapshot() -> animabot_node_runtime::RuntimeRemoteLinkService::RuntimeDeviceSpaceSnapshot;
    devicePreferences(nodeId: String) -> std::collections::BTreeMap<String, serde_json::Value>;
    setDevicePreference(nodeId: String, key: String, value: Option<serde_json::Value>) -> ();
    bootstrapDeviceSpaceControl() -> animabot_store::NetworkControlStore::NetworkControlState;
    deviceSpaceControl() -> animabot_store::NetworkControlStore::NetworkControlState;
    deviceSpaceControlAudit() -> Vec<animabot_store::NetworkControlStore::NetworkControlAuditRecord>;
    defineDeviceSpaceRole(role: animabot_store::NetworkControlStore::NetworkControlRole) -> ();
    updateDeviceSpaceRole(role: animabot_store::NetworkControlStore::NetworkControlRole) -> ();
    removeDeviceSpaceRole(roleId: String) -> ();
    setDeviceSpaceIdentity(assignment: animabot_store::NetworkControlStore::NetworkControlIdentityAssignment) -> ();
    clearDeviceSpaceIdentity(nodeId: String) -> ();
    updateDeviceSpacePolicy(policyId: String, value: String) -> ();
    admitDeviceSpaceMember(deviceId: String) -> ();
    deviceSpaceTopology() -> animabot_node_runtime::RuntimeRemoteLinkService::RuntimeDeviceSpaceTopology;
    updateCurrentDeviceUserName(userName: String) -> animabot_node_runtime::RuntimeRemoteLinkService::RuntimeDeviceSpaceDevice;
    adoptDeviceSpace(space: animabot_store::CoreSpaceStore::CoreSpace) -> animabot_store::CoreSpaceStore::CoreSpace;
    observePairedDeviceSpace(deviceId: String, space: animabot_store::CoreSpaceStore::CoreSpace) -> animabot_store::CoreSpaceStore::CoreSpace;
    renameDeviceSpace(spaceName: String) -> animabot_store::CoreSpaceStore::CoreSpace;
    leaveDeviceSpace() -> animabot_store::CoreSpaceStore::CoreSpace;
    outgoingDeviceSpaceJoins() -> Vec<animabot_node_runtime::NodeSpaceService::SpaceJoinRequest>;
    pairedDevicesSnapshot() -> std::collections::BTreeMap<String, animabot_node_runtime::RuntimeRemoteLinkService::RuntimePairedDevice>;
    pairedDeviceOnline(deviceId: String) -> bool;
    claimMissingBindingLocal(chatId: String) -> ();
    startSpaceSync() -> ();
    stopSpaceSync() -> ();
}
