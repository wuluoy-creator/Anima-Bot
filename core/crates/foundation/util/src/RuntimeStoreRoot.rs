use std::path::PathBuf;

/// Returns the canonical VFS namespace for runtime files.
pub fn default_runtime_dir() -> PathBuf { PathBuf::from("/animabot/data") }

/// Returns the canonical VFS namespace for workspace collections.
pub fn default_workspace_dir() -> PathBuf { PathBuf::from("/animabot/workspaces") }
