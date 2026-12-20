use animabot_host_api::HostResult;
use std::path::Path;

#[cfg(unix)]
pub fn create(target: &Path, path: &Path) -> HostResult<()> {
    std::os::unix::fs::symlink(target, path).map_err(Into::into)
}

#[cfg(not(unix))]
pub fn create(_target: &Path, _path: &Path) -> HostResult<()> {
    Err(animabot_host_api::HostError::new(
        "Rootfs symlinks require a Unix host",
    ))
}

/// Resolves native links and checks confinement before opening a guest executable.
pub fn resolve(root: &Path, relative: &Path) -> HostResult<std::path::PathBuf> {
    let path = root.join(relative).canonicalize()?;
    if !path.starts_with(root.canonicalize()?) {
        return Err(animabot_host_api::HostError::new(
            "Rootfs executable escapes its instance",
        ));
    }
    Ok(path)
}
