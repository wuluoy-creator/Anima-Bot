use std::env;
use std::path::PathBuf;

pub(crate) fn client_root_dir() -> PathBuf {
    platform_files_root_dir().join("client")
}

pub(crate) fn link_dir() -> PathBuf {
    crate::bootstrap::active_cli_runtime_root()
        .join("client")
        .join("link")
}

pub(crate) fn link_host_config_path() -> PathBuf {
    link_dir().join("host_config.json")
}

pub(crate) fn link_host_state_path() -> PathBuf {
    link_dir().join("host_state.json")
}

fn platform_files_root_dir() -> PathBuf {
    let appdata =
        env::var_os("APPDATA").expect("APPDATA is required for Anima-Bot CLI client storage");
    PathBuf::from(appdata).join("com.animabot").join("Anima-Bot")
}
