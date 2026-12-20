//! Uses the Windows daemon host for the CLI gateway.

/// Resolves the App's dedicated Core launcher or the standalone distribution's executable.
pub(crate) fn gateway_executable() -> Result<std::path::PathBuf, String> {
    match crate::desktop_app_root() {
        Some(root) => Ok(root.join("animabot-core.exe")),
        None => std::env::current_exe().map_err(|error| error.to_string()),
    }
}

pub(crate) use animabot_host_windows_native::daemon;
