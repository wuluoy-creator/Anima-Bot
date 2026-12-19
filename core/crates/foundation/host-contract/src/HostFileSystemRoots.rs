//! Platform-owned native filesystem namespaces shared by path ingress and mount resolution.

use crate::HostPlatform;

/// Declares the native path models supported by the product hosts.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum HostFileSystemRoots {
    Windows,
    Android,
    Unsupported,
}

impl HostFileSystemRoots {
    /// Selects the filesystem layout at the host platform dispatch boundary.
    pub fn current() -> Self {
        Self::forPlatform(&platform::CURRENT)
    }

    /// Maps only supported product platforms to native filesystem layouts.
    pub fn forPlatform(platform: &HostPlatform) -> Self {
        match platform {
            HostPlatform::Windows => Self::Windows,
            HostPlatform::Android => Self::Android,
            _ => Self::Unsupported,
        }
    }

    /// Returns the Android root used for explicit native POSIX ingress.
    pub fn posixVfsRoot(self) -> Result<&'static str, String> {
        match self {
            Self::Android => Ok("/virtual/android/root"),
            Self::Windows => Err("Native Windows paths must include an absolute drive".into()),
            Self::Unsupported => Err("This host does not declare a native filesystem root".into()),
        }
    }

    /// Preserves Android shared-storage aliases only when selecting an Android native directory.
    pub fn nativePosixMount(self, segments: &[&str]) -> Result<(&'static str, usize), String> {
        match (self, segments) {
            (Self::Android, ["sdcard", ..]) => Ok(("/virtual/android/sdcard", 1)),
            (Self::Android, ["storage", "emulated", "0", ..]) => {
                Ok(("/virtual/android/sdcard", 3))
            }
            (Self::Android, _) => Ok(("/virtual/android/root", 0)),
            (Self::Windows, _) => {
                Err("Native Windows paths must include an absolute drive".into())
            }
            (Self::Unsupported, _) => {
                Err("This host does not declare a native filesystem root".into())
            }
        }
    }

    /// Discovers drive roots only for the declared Windows filesystem.
    pub fn windowsDriveExists(self, drive: &str) -> bool {
        self == Self::Windows && std::path::Path::new(&format!("{drive}:/")).exists()
    }

    /// Discovers Android-specific roots only for the declared Android filesystem.
    pub fn androidPathExists(self, path: &str) -> bool {
        self == Self::Android && std::path::Path::new(path).exists()
    }
}

/// Contains build-target dispatch; VFS consumers use the declared layout above.
mod platform {
    use crate::HostPlatform;

    #[cfg(windows)]
    pub(super) const CURRENT: HostPlatform = HostPlatform::Windows;
    #[cfg(target_os = "android")]
    pub(super) const CURRENT: HostPlatform = HostPlatform::Android;
    #[cfg(not(any(windows, target_os = "android")))]
    pub(super) const CURRENT: HostPlatform = HostPlatform::Other;
}
