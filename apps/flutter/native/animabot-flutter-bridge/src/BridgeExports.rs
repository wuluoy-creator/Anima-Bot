//! Runtime lifecycle and host exports. Native Core calls and streams use FfiTransport ABI v6.

use crate::AnimaBotFlutterBridge;
use std::any::Any;
use std::ffi::{c_char, CStr, CString};
use std::path::PathBuf;
use std::sync::{Arc, Mutex, OnceLock};

use crate::PlatformRuntimeAbi::RuntimeBootstrapStore::{
    readNativeRuntimeBootstrapConfig, writeNativeRuntimeBootstrapConfig,
};

/// Creates a reference-counted runtime using the platform storage roots.
#[no_mangle]
#[cfg(windows)]
pub extern "C" fn animabot_flutter_bridge_create() -> *mut AnimaBotFlutterBridge {
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(AnimaBotFlutterBridge::new)) {
        Ok(Ok(bridge)) => Arc::into_raw(Arc::new(bridge)) as *mut AnimaBotFlutterBridge,
        Ok(Err(error)) => {
            set_last_create_error(error);
            std::ptr::null_mut()
        }
        Err(payload) => {
            set_last_create_error(format!(
                "FATAL_CORE_PANIC: {}",
                panic_payload_message(payload.as_ref())
            ));
            std::ptr::null_mut()
        }
    }
}

/// Creates a C-hosted runtime; Android creation is owned by its JNI host entry point.
#[no_mangle]
#[cfg(windows)]
pub unsafe extern "C" fn animabot_flutter_bridge_create_with_storage_roots(
    runtime_root: *const c_char,
    workspace_root: *const c_char,
) -> *mut AnimaBotFlutterBridge {
    if runtime_root.is_null() {
        set_last_create_error("runtime storage root pointer is null".to_string());
        return std::ptr::null_mut();
    }
    if workspace_root.is_null() {
        set_last_create_error("workspace storage root pointer is null".to_string());
        return std::ptr::null_mut();
    }
    let runtime_root = match CStr::from_ptr(runtime_root).to_str() {
        Ok(value) => PathBuf::from(value),
        Err(error) => {
            set_last_create_error(format!("runtime storage root is not valid UTF-8: {error}"));
            return std::ptr::null_mut();
        }
    };
    let workspace_root = match CStr::from_ptr(workspace_root).to_str() {
        Ok(value) => PathBuf::from(value),
        Err(error) => {
            set_last_create_error(format!(
                "workspace storage root is not valid UTF-8: {error}"
            ));
            return std::ptr::null_mut();
        }
    };
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        AnimaBotFlutterBridge::new_with_storage_roots(runtime_root, workspace_root)
    })) {
        Ok(Ok(bridge)) => Arc::into_raw(Arc::new(bridge)) as *mut AnimaBotFlutterBridge,
        Ok(Err(error)) => {
            set_last_create_error(error);
            std::ptr::null_mut()
        }
        Err(payload) => {
            set_last_create_error(format!(
                "FATAL_CORE_PANIC: {}",
                panic_payload_message(payload.as_ref())
            ));
            std::ptr::null_mut()
        }
    }
}

#[no_mangle]
pub extern "C" fn animabot_flutter_bridge_create_error() -> *mut c_char {
    string_to_ptr(
        last_create_error()
            .lock()
            .expect("create error lock must not be poisoned")
            .clone(),
    )
}

/// Reads the client bootstrap record before a native Runtime is created.
#[no_mangle]
pub unsafe extern "C" fn animabot_flutter_bridge_runtime_bootstrap_read(
    default_runtime_root: *const c_char,
) -> *mut c_char {
    if default_runtime_root.is_null() {
        return string_to_ptr(
            serde_json::json!({
                "ok": false,
                "value": null,
                "error": "default Runtime root pointer is null",
            })
            .to_string(),
        );
    }
    let default_runtime_root = match CStr::from_ptr(default_runtime_root).to_str() {
        Ok(value) => PathBuf::from(value),
        Err(error) => {
            return string_to_ptr(
                serde_json::json!({
                    "ok": false,
                    "value": null,
                    "error": format!("default Runtime root is not valid UTF-8: {error}"),
                })
                .to_string(),
            );
        }
    };
    string_to_ptr(readNativeRuntimeBootstrapConfig(default_runtime_root))
}

/// Writes the client bootstrap record before a native Runtime is created.
#[no_mangle]
pub unsafe extern "C" fn animabot_flutter_bridge_runtime_bootstrap_write(
    default_runtime_root: *const c_char,
    content: *const c_char,
) -> *mut c_char {
    if default_runtime_root.is_null() || content.is_null() {
        return string_to_ptr(
            serde_json::json!({
                "ok": false,
                "error": "runtime bootstrap write pointers must not be null",
            })
            .to_string(),
        );
    }
    let default_runtime_root = match CStr::from_ptr(default_runtime_root).to_str() {
        Ok(value) => PathBuf::from(value),
        Err(error) => {
            return string_to_ptr(
                serde_json::json!({
                    "ok": false,
                    "error": format!("default Runtime root is not valid UTF-8: {error}"),
                })
                .to_string(),
            );
        }
    };
    let content = match CStr::from_ptr(content).to_str() {
        Ok(value) => value,
        Err(error) => {
            return string_to_ptr(
                serde_json::json!({
                    "ok": false,
                    "error": format!("runtime bootstrap config is not valid UTF-8: {error}"),
                })
                .to_string(),
            );
        }
    };
    string_to_ptr(writeNativeRuntimeBootstrapConfig(
        default_runtime_root,
        content,
    ))
}

/// Releases one host reference without invalidating retained FFI connections.
#[no_mangle]
pub unsafe extern "C" fn animabot_flutter_bridge_destroy(handle: *mut AnimaBotFlutterBridge) {
    if !handle.is_null() {
        drop(Arc::from_raw(handle));
    }
}

/// Converts a Rust panic payload into the stable text carried by crash reports.
pub(crate) fn panic_payload_message(payload: &(dyn Any + Send)) -> String {
    if let Some(message) = payload.downcast_ref::<&str>() {
        return (*message).to_string();
    }
    if let Some(message) = payload.downcast_ref::<String>() {
        return message.clone();
    }
    "non-string panic payload".to_string()
}

#[no_mangle]
pub unsafe extern "C" fn animabot_flutter_bridge_emit_runtime_event(
    handle: *mut AnimaBotFlutterBridge,
    event_json: *const c_char,
) -> *mut c_char {
    if handle.is_null() {
        return string_to_ptr(
            serde_json::json!({
                "ok": false,
                "error": "runtime bridge is not initialized",
            })
            .to_string(),
        );
    }
    if event_json.is_null() {
        return string_to_ptr(
            serde_json::json!({
                "ok": false,
                "error": "runtime event pointer is null",
            })
            .to_string(),
        );
    }
    let eventJson = match CStr::from_ptr(event_json).to_str() {
        Ok(value) => value,
        Err(error) => {
            return string_to_ptr(
                serde_json::json!({
                    "ok": false,
                    "error": format!("runtime event is not valid UTF-8: {error}"),
                })
                .to_string(),
            );
        }
    };
    string_to_ptr((*handle).emitRuntimeEvent(eventJson))
}

/// Re-points the Windows gateway client at the identity named by the runtime
/// root without restarting the frontend process.
#[no_mangle]
#[cfg(windows)]
pub unsafe extern "C" fn animabot_flutter_bridge_switch_identity(
    handle: *mut AnimaBotFlutterBridge,
    runtime_root: *const c_char,
    workspace_root: *const c_char,
) -> *mut c_char {
    if handle.is_null() {
        return string_to_ptr(
            serde_json::json!({
                "ok": false,
                "error": "runtime bridge is not initialized",
            })
            .to_string(),
        );
    }
    let runtime_root = if runtime_root.is_null() {
        return string_to_ptr(
            serde_json::json!({
                "ok": false,
                "error": "runtime storage root pointer is null",
            })
            .to_string(),
        );
    } else {
        match CStr::from_ptr(runtime_root).to_str() {
            Ok(value) => std::path::PathBuf::from(value),
            Err(error) => {
                return string_to_ptr(
                    serde_json::json!({
                        "ok": false,
                        "error": format!("runtime storage root is not valid UTF-8: {error}"),
                    })
                    .to_string(),
                );
            }
        }
    };
    if workspace_root.is_null() {
        return string_to_ptr(
            serde_json::json!({
                "ok": false,
                "error": "workspace storage root pointer is null",
            })
            .to_string(),
        );
    }
    let result = match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let workspace = CStr::from_ptr(workspace_root).to_str().map_err(|error| error.to_string())?;
        crate::PlatformRuntimeFactory::switch_gateway_identity(&*handle, &runtime_root, std::path::Path::new(workspace))
    })) {
        Ok(Ok(identity_id)) => serde_json::json!({
            "ok": true,
            "identityId": identity_id,
        }),
        Ok(Err(error)) => serde_json::json!({
            "ok": false,
            "error": error,
        }),
        Err(payload) => serde_json::json!({
            "ok": false,
            "error": format!("FATAL_CORE_PANIC: {}", panic_payload_message(payload.as_ref())),
        }),
    };
    string_to_ptr(result.to_string())
}

/// Asks the attached desktop identity gateway to shut down. Plain frontend
/// exits never stop the gateway; this export backs the explicit full-stop
/// exit (the app tray's stop-core action).
#[no_mangle]
#[cfg(windows)]
pub unsafe extern "C" fn animabot_flutter_bridge_gateway_stop(
    handle: *mut AnimaBotFlutterBridge,
) -> *mut c_char {
    if handle.is_null() {
        return string_to_ptr(
            serde_json::json!({
                "ok": false,
                "error": "runtime bridge is not initialized",
            })
            .to_string(),
        );
    }
    let result = match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        crate::PlatformRuntimeFactory::stop_gateway(&*handle)
    })) {
        Ok(Ok(())) => serde_json::json!({ "ok": true }),
        Ok(Err(error)) => serde_json::json!({
            "ok": false,
            "error": error,
        }),
        Err(payload) => serde_json::json!({
            "ok": false,
            "error": format!("FATAL_CORE_PANIC: {}", panic_payload_message(payload.as_ref())),
        }),
    };
    string_to_ptr(result.to_string())
}

#[no_mangle]
pub unsafe extern "C" fn animabot_flutter_bridge_free_string(value: *mut c_char) {
    if !value.is_null() {
        drop(CString::from_raw(value));
    }
}

fn string_to_ptr(value: impl Into<String>) -> *mut c_char {
    let sanitized = value.into().replace('\0', "");
    CString::new(sanitized)
        .expect("sanitized bridge string must not contain nul")
        .into_raw()
}

/// Returns the most recent explicit creation failure reported by the ABI boundary.
pub(crate) fn last_create_error() -> &'static Mutex<String> {
    static LAST_CREATE_ERROR: OnceLock<Mutex<String>> = OnceLock::new();
    LAST_CREATE_ERROR.get_or_init(|| Mutex::new(String::new()))
}

/// Records a creation failure without attempting another startup configuration.
pub(crate) fn set_last_create_error(value: String) {
    *last_create_error()
        .lock()
        .expect("Create error lock must not be poisoned") = value;
}

/// Runs offline data rescue without allocating or starting an AnimaBotFlutterBridge.
#[no_mangle]
pub unsafe extern "C" fn animabot_flutter_bridge_data_rescue(
    default_runtime_root: *const c_char,
    request: *const c_char,
) -> *mut c_char {
    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if default_runtime_root.is_null() || request.is_null() {
            return serde_json::json!({"ok": false, "error": "Data rescue arguments must not be null"}).to_string();
        }
        let root = match CStr::from_ptr(default_runtime_root).to_str() {
            Ok(value) => PathBuf::from(value),
            Err(error) => return serde_json::json!({"ok": false, "error": error.to_string()}).to_string(),
        };
        let request = match CStr::from_ptr(request).to_str() {
            Ok(value) => value,
            Err(error) => return serde_json::json!({"ok": false, "error": error.to_string()}).to_string(),
        };
        crate::PlatformRuntimeAbi::NativeDataRescue::execute(root, request)
    }));
    let encoded = match result {
        Ok(value) => value,
        Err(payload) => serde_json::json!({"ok": false, "error": format!("Data rescue panic: {}", panic_payload_message(payload.as_ref()))}).to_string(),
    };
    CString::new(encoded).expect("JSON must not contain raw NUL").into_raw()
}
