use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use zip::ZipArchive;
use animabot_host_api::FileSource;
use animabot_util::GithubReleaseUtil::FullUpdateTarget;

use super::{
    current_cli_install_state, install_cli_from_source, CliInstallState,
    DownloadedUpdateInstallStatus, InstallMode, InstallOutput,
};

/// Resolves a storage-management selection only at the CLI platform configuration boundary.
pub(crate) fn storage_target_native_path(path: &str) -> Result<PathBuf, String> {
    let context = crate::bootstrap::create_cli_host_manager();
    let filesystem = context.vfs()?;
    let file = filesystem.file(path)?;
    file.nativePath().map(PathBuf::from).map_err(|error| error.to_string())
}

/// Resolves the CLI release target at the existing native Host dispatch boundary.
pub(crate) fn cli_update_target() -> Result<FullUpdateTarget, String> {
    if crate::desktop_app_root().is_some() {
        return Err("This CLI uses the desktop App runtime. Update Anima-Bot from the desktop App settings.".to_string());
    }
    FullUpdateTarget::new("cli", "windows", std::env::consts::ARCH)
}

pub(super) const WINDOWS_CLI_RUNTIME_LIBRARIES: &[&str] = &["animabot_local_llm.dll"];
pub(super) const WINDOWS_CLI_RUNTIME_DIRECTORIES: &[&str] = &["bash"];

/// Returns the runtime libraries installed beside this host's CLI executable.
pub(super) fn cli_runtime_libraries() -> &'static [&'static str] {
    WINDOWS_CLI_RUNTIME_LIBRARIES
}

/// Returns complete runtime trees installed beside this host's executable.
pub(super) fn cli_runtime_directories() -> &'static [&'static str] {
    WINDOWS_CLI_RUNTIME_DIRECTORIES
}

/// Schedules replacement of the Windows commands and their native runtime.
pub(super) fn schedule_cli_update(
    source: &Path,
    targets: &[PathBuf],
    install_dir: &Path,
) -> Result<(), String> {
    let command_copies = targets
        .iter()
        .map(|target| {
            format!(
                "Copy-AnimaBotFile '{}' '{}'\nRemove-AnimaBotFile '{}'\n",
                ps_single_quote(source),
                ps_single_quote(target),
                ps_single_quote(&target.with_extension("runtime"))
            )
        })
        .collect::<String>();
    let runtime_copies = WINDOWS_CLI_RUNTIME_LIBRARIES
        .iter()
        .map(|name| {
            format!(
                "Copy-AnimaBotFile '{}' '{}'\n",
                ps_single_quote(&source.with_file_name(name)),
                ps_single_quote(&install_dir.join(name))
            )
        })
        .collect::<String>();
    let runtime_directories = WINDOWS_CLI_RUNTIME_DIRECTORIES
        .iter()
        .map(|name| {
            format!(
                "Copy-AnimaBotDirectory '{}' '{}' '{}'\n",
                ps_single_quote(&source.with_file_name(name)),
                ps_single_quote(&install_dir.join(name)),
                ps_single_quote(install_dir),
            )
        })
        .collect::<String>();
    let script = format!(
        r#"$ErrorActionPreference = "Stop"
Start-Sleep -Milliseconds 800
Stop-AnimaBotProcesses
{command_copies}{runtime_copies}{runtime_directories}[Environment]::SetEnvironmentVariable('Path', (Update-AnimaBotPath [Environment]::GetEnvironmentVariable('Path', 'User') '{}'), 'User')
"#,
        ps_single_quote(install_dir),
    );
    let helper = windows_path_update_function() + &script;
    spawn_detached_powershell_script(&helper)
}

/// Schedules removal of Windows commands and their native runtime after exit.
pub(super) fn schedule_cli_uninstall(
    targets: &[PathBuf],
    install_dir: &Path,
) -> Result<(), String> {
    let command_removals = targets
        .iter()
        .map(|target| format!("Remove-AnimaBotFile '{}'\nRemove-AnimaBotFile '{}'\n",
            ps_single_quote(target), ps_single_quote(&target.with_extension("runtime"))))
        .collect::<String>();
    let runtime_removals = cli_runtime_libraries()
        .iter()
        .map(|name| {
            format!(
                "Remove-AnimaBotFile '{}'\n",
                ps_single_quote(&install_dir.join(name))
            )
        })
        .collect::<String>();
    let runtime_directories = WINDOWS_CLI_RUNTIME_DIRECTORIES
        .iter()
        .map(|name| {
            format!(
                "Remove-AnimaBotDirectory '{}' '{}'\n",
                ps_single_quote(&install_dir.join(name)),
                ps_single_quote(install_dir),
            )
        })
        .collect::<String>();
    let script = format!(
        r#"$ErrorActionPreference = "Stop"
Start-Sleep -Milliseconds 800
Stop-AnimaBotProcesses
{command_removals}{runtime_removals}{runtime_directories}[Environment]::SetEnvironmentVariable('Path', (Remove-AnimaBotPath [Environment]::GetEnvironmentVariable('Path', 'User') '{}'), 'User')
"#,
        ps_single_quote(install_dir),
    );
    let helper = windows_path_update_function() + &script;
    spawn_detached_powershell_script(&helper)
}

fn windows_path_update_function() -> String {
    r#"
function Split-AnimaBotPath([string]$Value) {
    if ([string]::IsNullOrWhiteSpace($Value)) { return @() }
    return $Value -split ';' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
}
function Test-AnimaBotPathEqual([string]$Left, [string]$Right) {
    return [string]::Equals($Left.TrimEnd('\', '/'), $Right.TrimEnd('\', '/'), [System.StringComparison]::OrdinalIgnoreCase)
}
function Update-AnimaBotPath([string]$Value, [string]$InstallDir) {
    $Parts = @(Split-AnimaBotPath $Value)
    foreach ($Part in $Parts) {
        if (Test-AnimaBotPathEqual $Part $InstallDir) { return ($Parts -join ';') }
    }
    return (($Parts + $InstallDir) -join ';')
}
function Remove-AnimaBotPath([string]$Value, [string]$InstallDir) {
    $Parts = @(Split-AnimaBotPath $Value | Where-Object { -not (Test-AnimaBotPathEqual $_ $InstallDir) })
    return ($Parts -join ';')
}
function Stop-AnimaBotProcesses {
    $CurrentPid = $PID
    $Processes = Get-CimInstance Win32_Process | Where-Object {
        $_.ProcessId -ne $CurrentPid -and
        ($_.Name -ieq 'animabot.exe' -or $_.Name -ieq 'animabot-cli.exe' -or $_.Name -ieq 'animabot-core.exe')
    }
    foreach ($Process in $Processes) {
        try {
            Stop-Process -Id $Process.ProcessId -Force -ErrorAction Stop
        } catch {}
    }
}
function Copy-AnimaBotFile([string]$Source, [string]$Destination) {
    for ($Index = 0; $Index -lt 80; $Index++) {
        try {
            Copy-Item -LiteralPath $Source -Destination $Destination -Force
            return
        } catch {
            Start-Sleep -Milliseconds 250
        }
    }
    Copy-Item -LiteralPath $Source -Destination $Destination -Force
}
function Remove-AnimaBotFile([string]$Path) {
    for ($Index = 0; $Index -lt 80; $Index++) {
        try {
            if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
            return
        } catch {
            Start-Sleep -Milliseconds 250
        }
    }
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
}
# Removes only a concrete runtime child inside the selected installation.
function Remove-AnimaBotDirectory([string]$Path, [string]$InstallDir) {
    $Target = [IO.Path]::GetFullPath($Path)
    $Root = [IO.Path]::GetFullPath($InstallDir)
    if (-not (Test-AnimaBotPathEqual ([IO.Path]::GetDirectoryName($Target)) $Root)) {
        throw "Runtime directory escapes CLI installation: $Target"
    }
    if (Test-Path -LiteralPath $Target) {
        $Item = Get-Item -LiteralPath $Target -Force
        if ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Runtime directory is a link: $Target" }
        Remove-Item -LiteralPath $Target -Recurse -Force
    }
}
# Replaces the complete bundled tree after the running CLI processes have stopped.
function Copy-AnimaBotDirectory([string]$Source, [string]$Destination, [string]$InstallDir) {
    if (-not (Test-Path -LiteralPath $Source -PathType Container)) { throw "Missing runtime directory: $Source" }
    Remove-AnimaBotDirectory $Destination $InstallDir
    Copy-Item -LiteralPath $Source -Destination $Destination -Recurse -Force
}
"#
    .to_string()
}

fn ps_single_quote(path: &Path) -> String {
    path.display().to_string().replace('\'', "''")
}

fn spawn_detached_powershell_script(script: &str) -> Result<(), String> {
    let encoded = encode_powershell_command(script);
    Command::new("powershell.exe")
        .args([
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-EncodedCommand",
            &encoded,
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .map_err(|error| error.to_string())?;
    Ok(())
}

fn encode_powershell_command(script: &str) -> String {
    use base64::engine::general_purpose::STANDARD as BASE64;
    use base64::Engine;

    let bytes = script
        .encode_utf16()
        .flat_map(u16::to_le_bytes)
        .collect::<Vec<_>>();
    BASE64.encode(bytes)
}

/// Consumes a VFS file reference and installs the CLI package inside the native host boundary.
pub(crate) fn install_downloaded_cli_update(
    target: &FullUpdateTarget,
    source: &dyn FileSource,
    output: InstallOutput,
) -> Result<DownloadedUpdateInstallStatus, String> {
    if target.product != "cli" {
        return Ok(DownloadedUpdateInstallStatus::TargetMismatch);
    }
    let current_target = crate::cli::host_ops::cli_update_target()?;
    if target != &current_target {
        return Ok(DownloadedUpdateInstallStatus::TargetMismatch);
    }
    let native_path = source.nativePath().map_err(|error| error.to_string())?;
    let source = extract_cli_binary_from_package(Path::new(&native_path))?;
    let install_state = current_cli_install_state()?;
    match install_state {
        CliInstallState::Installed => {
            install_cli_from_source(&source, InstallMode::Update, output, |_| {})?;
            Ok(DownloadedUpdateInstallStatus::Scheduled)
        }
        CliInstallState::NotInstalled => Ok(DownloadedUpdateInstallStatus::NotInstalled),
    }
}

/// Extracts a validated native CLI package beside its VFS download task.
fn extract_cli_binary_from_package(package_path: &Path) -> Result<PathBuf, String> {
    let extract_dir = package_path.parent().ok_or("CLI package has no parent directory")?
        .join(format!("cli-{}", super::unique_suffix()));
    fs::create_dir_all(&extract_dir).map_err(|error| error.to_string())?;
    extract_cli_binary_from_zip(package_path, &extract_dir)
}

/// The Windows executable name shipped in current CLI release packages.
const CLI_PACKAGE_EXECUTABLE_WINDOWS: &str = "animabot.exe";

/// Extracts the Windows executable together with its required runtime libraries.
pub(super) fn extract_cli_binary_from_zip(package_path: &Path, extract_dir: &Path) -> Result<PathBuf, String> {
    let file = fs::File::open(package_path).map_err(|error| error.to_string())?;
    let mut archive = ZipArchive::new(file).map_err(|error| error.to_string())?;
    for name in std::iter::once(CLI_PACKAGE_EXECUTABLE_WINDOWS)
        .chain(WINDOWS_CLI_RUNTIME_LIBRARIES.iter().copied())
    {
        let mut entry = archive
            .by_name(name)
            .map_err(|error| format!("{name} not found in {}: {error}", package_path.display()))?;
        let destination = extract_dir.join(name);
        let mut output = fs::File::create(&destination).map_err(|error| error.to_string())?;
        io::copy(&mut entry, &mut output).map_err(|error| error.to_string())?;
    }
    for index in 0..archive.len() {
        let mut entry = archive.by_index(index).map_err(|error| error.to_string())?;
        let relative = entry
            .enclosed_name()
            .ok_or_else(|| format!("Invalid CLI package path: {}", entry.name()))?;
        if relative
            .components()
            .any(|part| !matches!(part, std::path::Component::Normal(_)))
        {
            return Err(format!("Invalid CLI package path: {}", entry.name()));
        }
        if !WINDOWS_CLI_RUNTIME_DIRECTORIES
            .iter()
            .any(|name| relative.starts_with(name))
        {
            continue;
        }
        if entry
            .unix_mode()
            .is_some_and(|mode| mode & 0o170000 == 0o120000)
        {
            return Err(format!("Runtime package entry is a link: {}", entry.name()));
        }
        let destination = extract_dir.join(relative);
        if entry.is_dir() {
            fs::create_dir_all(&destination).map_err(|error| error.to_string())?;
        } else {
            fs::create_dir_all(destination.parent().ok_or("Runtime file has no parent")?)
                .map_err(|error| error.to_string())?;
            let mut output = fs::File::create(&destination).map_err(|error| error.to_string())?;
            io::copy(&mut entry, &mut output).map_err(|error| error.to_string())?;
        }
    }
    for name in [
        "bash/bin/bash.exe",
        "bash/usr/bin/msys-2.0.dll",
        "bash/LICENSE.txt",
    ] {
        if !extract_dir.join(name).is_file() {
            return Err(format!("{name} not found in {}", package_path.display()));
        }
    }
    Ok(extract_dir.join(CLI_PACKAGE_EXECUTABLE_WINDOWS))
}
