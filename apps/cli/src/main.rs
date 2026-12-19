#[cfg(windows)]
fn main() -> std::process::ExitCode {
    std::process::ExitCode::from(operit_cli::run_process())
}

#[cfg(not(windows))]
fn main() {
    compile_error!("The operit2 CLI is supported on Windows.");
}
