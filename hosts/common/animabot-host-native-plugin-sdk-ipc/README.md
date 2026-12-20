# Plugin SDK platform IPC

The common crate provides Link framing, pipe-session ownership and the in-process
test carrier. Activation and transport registration belong to platform hosts.

| Host | Activation | Session transport |
| --- | --- | --- |
| Android | `PluginSdkActivationActivity`, then a bound `PluginSdkService` | IBinder transfers two anonymous pipe descriptors |
| Windows | registered `animabot://plugin-sdk` protocol | Windows named pipe |

The app must be installed and its local storage and identity configured. Windows
registers activation for the current executable when the app starts. Moving an
installed bundle requires launching it once at the new location.
The SDK never asks callers to start a socket listener. Pipes carry the existing
four-byte big-endian length followed by the Link frame (maximum 32 MiB).

The public clients in `plugins/sdk` own platform selection and activation.
Kotlin Android uses `AnimaBotPluginSdkClient.connect(context)`; the Flutter SDK
registers its Android context through its Android plugin. Android activation
requires a visible integrating app. Activation reports unconfigured storage and
Core startup errors to the caller. See `plugins/sdk/README.md` for native SDK
packaging and the Rust, Kotlin, Dart and TypeScript entry points.
