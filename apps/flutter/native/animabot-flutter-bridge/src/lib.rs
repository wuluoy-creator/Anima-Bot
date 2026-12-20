#![cfg(any(windows, target_os = "android"))]
#![allow(non_snake_case)]
//! Flutter's transport boundary around the platform-independent Core runtime.
//! PlatformRuntimeFactory selects host construction; PlatformRuntimeAbi selects ABI modules.

mod BridgeCodec;
mod BridgeExports;
mod BridgeRuntime;
mod BridgeTransport;
#[cfg(target_os = "android")]
mod FlutterOwnerCapabilities;
#[cfg(target_os = "android")]
mod FlutterSystemOperationBridge;
mod LocalRuntimeTransport;
mod PlatformRuntimeAbi;
mod PlatformRuntimeFactory;

pub use BridgeExports::*;
pub use BridgeRuntime::AnimaBotFlutterBridge;

pub(crate) use BridgeRuntime::current_time_millis_u64;

/// Runs the desktop CLI in this library's Core without creating a Flutter engine.
///
/// # Safety
/// `app_root` must point to a readable, NUL-terminated UTF-8 App directory for this call.
#[cfg(all(windows, feature = "desktop-cli"))]
#[no_mangle]
pub unsafe extern "C" fn animabot_desktop_cli_main(app_root: *const std::ffi::c_char) -> i32 {
    // Contain runtime creation and teardown panics as well as command panics at the ABI.
    std::panic::catch_unwind(|| {
        if app_root.is_null() {
            return 1;
        }
        let Ok(root) = std::ffi::CStr::from_ptr(app_root).to_str() else {
            return 1;
        };
        let root = std::path::PathBuf::from(root);
        animabot_host_api::HostManager::setDefaultBundledResourceHost(std::sync::Arc::new(
            animabot_host_native_filesystem::DirectoryBundledResourceHost::new(
                root.join("data/flutter_assets"),
            ),
        ));
        animabot_cli::run_desktop_process(root)
    })
    .unwrap_or(1)
}
