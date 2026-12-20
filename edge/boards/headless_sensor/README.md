# Headless sensor example for Windows

This non-production example demonstrates the Edge SDK without a display,
GPIO service, scene renderer or full Core. It exposes `manufacturer.sensor/read`
and `manufacturer.agent/run` through the authenticated device service router.
The sample sensor returns a fixed reading of 23.5 °C.
The offline backend demonstrates the complete model -> tool -> observation ->
reply loop. A product can replace that backend with `http_agent::HttpBackend`
by enabling the SDK's optional `http-agent` feature.

```powershell
cargo run --locked --manifest-path edge/boards/headless_sensor/Cargo.toml -- --once
cargo run --locked --manifest-path edge/boards/headless_sensor/Cargo.toml
```

`--once` runs the local agent without creating a network listener. Normal startup
persists identity and Space state in `.sensor-state` (override with
`ANIMABOT_SENSOR_STATE`), listens on loopback and prints its assigned TCP address.
Use a Core on the same machine to check inbound pairing. Console commands:

- `agent`: read the local sensor through the agent tool loop.
- `status`: print Space ID, paired peers and locally displayed pairing codes.
- `pair <address>`: initiate the SDK pairing protocol with a Core.
- `confirm <pairing-id> <six-digit-code>`: confirm the code displayed by Core.
- `join <core-node-id>`: request admission to Core's device space.
- `refresh <request-id>`: reconcile the approval and persist admission.
- `quit`: stop the listeners and connections.

Core can also initiate pairing using the printed address; `status` displays the
local confirmation code. The sample keeps operating locally before admission
and after Core goes offline. Space membership and service authorization use the
shared runtime; SDK and agent tests are in `../../sdk/tests`.
