//! Checks the actual Android and Windows terminal adapters without linking application engines.
#![cfg(any(unix, windows))]
#![allow(dead_code, non_snake_case, unused_imports)]

#[path = "../../../common/terminal_command.rs"]
mod terminal_command;
#[path = "../../../android/src/terminal.rs"]
mod android_terminal;
use android_terminal as terminal;
#[path = "../../../android/src/terminal_storage.rs"]
mod terminal_storage;
#[path = "../../../android/src/terminal_chroot.rs"]
mod terminal_chroot;
#[path = "../../../android/src/runtime_common.rs"]
mod runtime_common;
#[path = "../../../android/src/terminal_termux.rs"]
mod terminal_termux;
#[path = "../../../android/src/terminal_privilege.rs"]
mod terminal_privilege;
#[path = "../../../android/src/document_filesystem.rs"]
mod document_filesystem;

#[cfg(target_os = "android")]
#[path = "../../../android/src/secret_store.rs"]
mod secret_store;
#[cfg(target_os = "android")]
#[path = "../../../android/src/jni_thread.rs"]
mod jni_thread;
#[cfg(target_os = "android")]
#[path = "../../../android/src/runtime_event_scheduler.rs"]
mod runtime_event_scheduler;
#[cfg(target_os = "android")]
pub use jni_thread::attachCurrentThread;

#[cfg(windows)]
pub use animabot_host_native_common::NativeHttpHost as WindowsHttpHost;
#[cfg(windows)]
#[path = "../../../windows/src/tools/terminal/mod.rs"]
mod windows_terminal;
#[cfg(windows)]
#[path = "../../../windows/src/process.rs"]
mod process;
#[cfg(all(test, windows))]
mod process_sessions;
