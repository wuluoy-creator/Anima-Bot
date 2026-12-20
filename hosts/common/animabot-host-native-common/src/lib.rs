#![allow(non_snake_case)]

#[cfg(all(windows, feature = "app-install"))]
pub mod AppInstaller;

#[cfg(feature = "terminal-rootfs")]
pub mod TerminalRootfs;

#[cfg(feature = "terminal-rootfs")]
pub mod RootfsSymlink;

pub mod DartPort;
pub mod SharedBuffer;

pub mod TerminalDirectory;

#[cfg(feature = "daemon")]
pub mod DaemonHost;
#[cfg(feature = "gateway-client")]
pub mod GatewayControlClient;
#[cfg(feature = "gateway-client")]
pub mod GatewayLinkTransport;
#[cfg(feature = "gateway-client")]
pub mod GatewayLinkClient;
#[cfg(feature = "gateway-client")]
mod SharedMemoryHost;

#[cfg(feature = "serial")]
mod SerialPort;
#[cfg(feature = "serial")]
pub use SerialPort::NativeSerialPortHost;

#[cfg(feature = "fs")]
pub use animabot_host_native_filesystem::{grepCode, FileCopyPermissions, NativeFileAppendHandle, PosixFileSystemHost};
#[cfg(feature = "http")]
pub use animabot_host_native_http::{NativeHttpHost, NativeHttpServerHost};
#[cfg(feature = "web-visit")]
pub use animabot_host_native_http::NativeHttpWebVisitHost;
#[cfg(feature = "scheduler")]
pub use animabot_host_native_scheduler::NativeHostJavaScriptRuntimeHost;
#[cfg(feature = "scheduler")]
pub use animabot_host_native_scheduler::NativeHostRuntimeEventSchedulerHost;
#[cfg(feature = "storage")]
pub use animabot_host_native_storage::NativeArchiveStagingHost;
#[cfg(feature = "storage")]
pub use animabot_host_native_storage::{NativeFileSecretStore, NativeRuntimeStorageHost};
#[cfg(feature = "terminal")]
pub use animabot_host_native_terminal::{NativePtyShellCommand, NativePtyTerminalHost};
#[cfg(feature = "terminal")]
mod ManagedRuntimePty;
#[cfg(feature = "terminal")]
pub use ManagedRuntimePty::{TerminalManagedRuntimeLaunch, TerminalManagedRuntimeProcess};

pub mod ServiceDiscovery;

#[cfg(feature = "tcp")]
pub mod Tcp;
#[cfg(feature = "tcp")]
pub use Tcp::NativeTcpHost;
#[cfg(feature = "tcp")]
pub use animabot_host_native_ice::NativeIceHost;

pub use animabot_host_native_scheduler::{
    runNativeBlockingOperation, scheduleNativeBlockingTask, scheduleNativeServiceTask, scheduleNativeServiceTasks,
    runTerminalCommandSynchronously, waitForTerminalPrompt,
    NativeHostRuntimeTaskSchedulerHost, NativeTaskHandle,
};
#[cfg(unix)]
pub use animabot_host_native_scheduler::{scheduleNativeFdReader, NativeFdReader, NativeFdWriter};
