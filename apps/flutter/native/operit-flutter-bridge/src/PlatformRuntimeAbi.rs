//! ABI module selection is kept outside the platform construction pipeline.
//! Native Core transport uses ABI v6.

#[path = "NativeDataRescue.rs"]
pub(crate) mod NativeDataRescue;

#[cfg(target_os = "android")]
#[path = "AndroidJni.rs"]
pub(crate) mod AndroidJni;
#[cfg(all(target_os = "android", feature = "android-module-app"))]
#[path = "../../../../android-module/src/Runtime.rs"]
pub(crate) mod AndroidModuleRuntime;
#[path = "FfiTransport.rs"]
pub(crate) mod FfiTransport;
#[path = "RuntimeBootstrapStore.rs"]
pub(crate) mod RuntimeBootstrapStore;
