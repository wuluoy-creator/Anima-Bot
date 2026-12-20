# Anima-Bot self-hosted relay for Windows

This is an independent rendezvous, STUN and WebSocket byte relay. It has no CoreNode identity, Space
membership, business dispatcher, or device pairing credentials. Both devices make
outbound connections; the receiving device needs no public listening port.

## Windows deployment

The relay runs as a standalone Windows executable and does not require the Anima-Bot application.
Run it on a Windows machine both devices can reach. A machine behind NAT needs reachable
mappings for TCP and UDP port 37197. TCP provides rendezvous and relay data; UDP provides STUN
address discovery.

Build the native executable from the repository root on Windows:

```text
cargo build --release --locked --manifest-path tools/apps/external/relay/Cargo.toml
```

The output is `tools/apps/external/relay/target/release/animabot-relay.exe`. Copy it and `start.ps1`
to the deployment machine. Rust and the repository sources are needed for building, not for
running an already built executable.

To create the versioned Windows x86_64 archive, run this on Windows with the project Python environment:

```text
python tools/build_scripts/build_relay.py
```

The archive is staged at `tools/release/dist/animabot-relay-windows-x86_64-<release-version>.zip`
using the shared App/CLI release version. It contains the executable, launcher, documentation,
and build manifest. Private server credentials are generated on first launch and are not packaged.

### Launch from PowerShell

```powershell
.\start.ps1 -Binary .\animabot-relay.exe
```

Run this from the extracted archive or the directory containing both files. The launcher creates
`relay.env` next to `start.ps1` with a private random server access token on the first run and
reuses it on later starts. Read `ANIMABOT_RELAY_TOKEN`
from that file when configuring each device. Keep the launcher window
open; Ctrl+C stops it. Allow the chosen inbound TCP and UDP ports in Windows Firewall.
Edit `relay.env` to change its binding, or pass `-BindAddress '127.0.0.1:37197'`
when first creating it. `-Config` accepts another configuration file location.
This launcher is a foreground process, not a Windows Service.

The launcher loads `ANIMABOT_RELAY_BIND` (default `0.0.0.0:37197`) and `ANIMABOT_RELAY_TOKEN`
(server access, 24–256 bytes) from `relay.env`. It also reads `ANIMABOT_RELAY_STUN_BIND`
(UDP binding, defaults to the TCP binding) and `ANIMABOT_RELAY_STUN_URLS` (up to four comma-separated
`stun:`/`stuns:` URLs). With no URL override, devices use the rendezvous hostname and port for UDP STUN.
The executable also accepts these settings directly via its process environment.

`GET /healthz` returns `ok`. The versioned WebSocket endpoint is `/animabot/relay/v3`.

### Management API

Setting `ANIMABOT_RELAY_ADMIN_TOKEN` in `relay.env` enables the authenticated HTTP API for
standalone relay mode. Use an independent random token of 64 lowercase hex digits. Keep it
separate from the server access token and do not distribute it to devices. Requests require
`Authorization: Bearer <operator-token>`. This API cannot be combined with `ANIMABOT_RELAY_GRANTS`.

To keep management on a private listener, set `$env:ANIMABOT_RELAY_ADMIN_BIND = '127.0.0.1:37199'`
in PowerShell before launching or restarting the relay. The address must be loopback. If unset,
management shares the relay listener; restrict `/admin/*` to operators and keep it off public ingress.

- `GET /admin/status`: aggregate counts and admission state.
- `GET /admin/details`: counts, discovery hashes, advertised device names and node IDs, TCP peers,
  session timestamps, modes, errors, and traffic. Behind a proxy the address is the immediate peer.
- `PUT /admin/paused/true` and `PUT /admin/paused/false`: pause and resume admission. Pausing rejects
  new registrations and dials; discovery, outstanding tickets, and existing connections continue.
  Restarting reopens admission.

ICE indicates negotiation, not a confirmed direct connection.

Only successfully forwarded WebSocket binary payloads count, once per delivery, including
negotiation bytes. Counters exclude transport overhead, heartbeat, STUN and direct traffic.
History is process-local: ten minutes of samples, 500 events and completed totals for
the 256 most recently closed groups. Global totals survive group eviction. Restart clears all history.
Events exclude access keys, receiver secrets, tickets and message bodies. When embedding
the router, serve with `into_make_service_with_connect_info::<std::net::SocketAddr>()`
for peer addresses and run `sample_traffic()` once for traffic samples.

### Server access and user-selected discovery groups

Give authorized users **one server access token**, `ANIMABOT_RELAY_TOKEN`, for registration, discovery, dialing and accepting tickets. It does not grant administration. Remove the retired `ANIMABOT_RELAY_TOKENS` setting when upgrading.

Each device has three fields in **Connection settings → Relay**:

- Relay address: the deployment's reachable WS(S) origin.
- Server access token: provided by the deployment operator; saved privately.
- Discovery group token: any user-chosen nonempty value, up to 256 UTF-8 bytes.
  Enter exactly the same value on devices that should discover each other.

Anyone with server access who chooses the same discovery value (even `home` or `家里`) joins that group without operator configuration or a restart. This grants neither device pairing nor Space permissions.

Clients send a domain-separated SHA-256 group ID. Addresses and QRs contain neither token. The settings API restores the editable group value but never returns the server credential; a blank access field preserves it for the same server.

Registration creates a group until its last receiver leaves; queries allocate none. Up to 256 live groups share process socket and bandwidth budgets. Device IDs, receiver ownership, addresses and one-use tickets are isolated per group.

### WSS with a domain

For an Internet deployment, put the relay behind a TLS reverse proxy and use
`wss://relay.example.com`. For example, a Caddy virtual host can contain:

```caddyfile
relay.example.com {
    reverse_proxy 127.0.0.1:37197
}
```

Bind the native service to `127.0.0.1:37197` in that setup. Caddy must run on the same host for that upstream. The
proxy must preserve the WebSocket path and upgrades and permit long connections.
Use WSS outside trusted networks. A bare `IP:port` selects WS, which does not provide TLS
protection for registration credentials.

For the proxy example, add these settings to `relay.env` and
open/forward UDP 37197 directly to the service:

```text
ANIMABOT_RELAY_STUN_BIND=0.0.0.0:37197
ANIMABOT_RELAY_STUN_URLS=stun:relay.example.com:37197
```

The TLS reverse proxy forwards WebSockets; it does not forward STUN UDP packets.
The built-in responder speaks plain STUN over UDP. A `stuns:` URL requires a
separate deployment-owned TLS STUN service. No public third-party STUN service
is contacted by default. IPv6 deployments can bind `[::]:37197` and publish an
IPv6-capable hostname; firewall and operating-system dual-stack rules still apply.

## Pair devices

Save the same three settings on both devices, then choose either method:

- **Add device** lists online group members alongside LAN devices. Select the target, enter its displayed code and request Space approval.
- **Show connection QR** on the receiver, scan on the other device and confirm the target Space without a code. Administrator permissions determine automatic approval. Invitations expire in five minutes, are consumed on success and are replaced on refresh.

Clearing the saved relay address disables discovery and reception. Switching both devices to the same new relay and group does not require pairing again: discovery can repair the route after verifying saved credentials.

## Automatic connection selection

Upgrade service and clients together to v3 and configure a discovery group. Every control request requires both server authorization and an explicit group. Direct v2 QR behavior is unchanged.

Both pairing methods negotiate the same paths on Android and Windows:

- With ICE on both ends, the service forwards bounded offers and answers. Devices test local IPv4/IPv6 and STUN candidates concurrently. A reliable ordered SCTP/DTLS DataChannel carries the encrypted Link directly; the relay only handles rendezvous.
- Without ICE or when direct setup fails (including blocked UDP or restrictive NAT), v3 peers use the WebSocket relay without extra pairing steps. Keep TCP reachable. The service does not install router mappings or predict symmetric NAT ports. Actual direct connection rates depend on the network.

`PeerConnection::usesRelay()` and `PeerPath` logs identify the active carrier; the saved rendezvous transport stays `relay`. Healthy connections keep their path. After a failure, LAN and relay discovery match the paired node ID and Core renegotiates the connection, saving new coordinates only after authentication. Space membership stays unchanged. Remote discovery runs every 15 seconds and disconnected peers are checked every 3 seconds. Detection and setup take time; active streams are not migrated or calls replayed.

## Operational boundaries

- The service forwards opaque binary messages. SPAKE2 pairing and authenticated
  encryption remain end to end between devices.
- The server sees registered device IDs, display names and public relay handles.
  Only clients with valid server access and the same discovery group can enumerate that directory. It receives
  neither the displayed pairing code nor the QR PAKE secret. QR invitations contain
  private pairing material and should only be shared with the intended person.
- The server access token authorizes receiver registration, discovery, dialing and ticket acceptance; the user group selects their namespace. A private
  receiver key is generated and stored on each receiving device. It is separate
  from device pairing credentials and never included in a QR.
- Each connection uses a separate outbound data socket on each side. One failed
  connection does not terminate another. The receiver renews its control lease
  on the same configured service after connection loss.
- ICE negotiation exchanges network candidates and DTLS fingerprints through the
  service. Those addresses are metadata, not pairing credentials. Direct DTLS
  transport still runs the existing device authentication and encryption.
- Limits: 1,024 sockets per process, 256 receivers and 256 pending connections per group;
  8 KiB control messages and approximately 4 MiB data messages.
  Reads/writes during setup are bounded; control and data sockets have heartbeat
  deadlines. Apply deployment-level connection/rate limits for a shared public
  service. This version has no multi-instance registry or per-user traffic quota.
- Restarting the service removes online registrations and the live directory. Devices
  reconnect and register automatically. QR invitation state remains on the receiving
  device, including its expiry and single-use rules. Existing
  saved device credentials stay on devices.
- SDP is bounded to 64 KiB per signal, candidate gathering has a 1.5 second Host
  window, and direct connectivity has a 4 second Core deadline after answer
  exchange. Data channels use reliable ordered 16 KiB chunks with bounded queues
  and output backpressure. The STUN responder retains no client state and caps
  valid responses at 1,000 per second for the process.
- Closing a one-shot direct pairing channel waits up to two seconds for queued
  SCTP output to drain before releasing DTLS/ICE sockets, so the final reply is
  not lost by an immediate close.

## Windows verification

From the repository root, run `cargo test --locked --manifest-path tools/apps/external/relay/Cargo.toml`.
The tests use local sockets to cover relay forwarding, discovery, admission control, telemetry,
and STUN. Internet connectivity and direct connection rates require testing in the deployment network.
