#[cfg(windows)]
fn main() -> std::process::ExitCode {
    std::process::ExitCode::from(animabot_cli::run_process())
}

#[cfg(not(windows))]
fn main() {
    compile_error!("The animabot CLI is supported on Windows.");
}
