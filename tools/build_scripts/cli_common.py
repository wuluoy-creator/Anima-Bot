from __future__ import annotations

import os
import subprocess
import tempfile
from dataclasses import dataclass
from pathlib import Path

from windows_bash import prepare_windows_bash
from windows_powershell import prepare_windows_powershell

from common import (
    DIST_DIR,
    release_asset_name,
    REPO_ROOT,
    copy_required_file,
    compress_zip,
    host_arch,
    host_platform,
    prepare_plugin_assets,
    require_command,
    reset_dir,
    run,
    verify_cli_plugin_assets,
)


CLI_MANIFEST = REPO_ROOT / "apps" / "cli" / "Cargo.toml"
CLI_WORK_DIR = REPO_ROOT / "tools" / "release" / "work"
CLI_RELEASE_ARCHES = ("x86_64", "aarch64")
CLI_ARCH_CHOICES = ("host", "all", *CLI_RELEASE_ARCHES)
CLI_BINARY_NAME = "animabot.exe"
CLI_RUST_TARGETS = {
    ("windows", "x86_64"): "x86_64-pc-windows-msvc",
    ("windows", "aarch64"): "aarch64-pc-windows-msvc",
}


@dataclass(frozen=True)
class CliBuildTarget:
    platform: str
    arch: str
    rust_target: str


def cli_target(target_platform: str, arch: str) -> CliBuildTarget:
    return CliBuildTarget(
        platform=target_platform,
        arch=arch,
        rust_target=CLI_RUST_TARGETS[(target_platform, arch)],
    )


def cli_targets_for_platform(target_platform: str) -> tuple[CliBuildTarget, ...]:
    return tuple(cli_target(target_platform, arch) for arch in CLI_RELEASE_ARCHES)


# Returns the working directory for one packaged CLI target.
def cli_package_dir(target: CliBuildTarget) -> Path:
    return CLI_WORK_DIR / f"cli-{target.platform}-{target.arch}"


# Returns the release archive path for one packaged CLI target.
def cli_package_path(target: CliBuildTarget) -> Path:
    return DIST_DIR / release_asset_name("cli", target.platform, target.arch, "zip")


def cli_target_binary_path(target: CliBuildTarget) -> Path:
    return (
        REPO_ROOT
        / "apps"
        / "cli"
        / "target"
        / target.rust_target
        / "release"
        / CLI_BINARY_NAME
    )


def write_text_file(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as output:
        output.write(content)


def write_windows_cli_installer_files(package_dir: Path) -> None:
    write_text_file(
        package_dir / "install.bat",
        r'''@echo off
setlocal

set "SOURCE=%~dp0animabot.exe"

if not exist "%SOURCE%" (
  echo animabot.exe not found next to install.bat 1>&2
  exit /b 1
)

"%SOURCE%" cli install --source "%SOURCE%"
exit /b %ERRORLEVEL%
''',
    )
    write_text_file(
        package_dir / "uninstall.bat",
        r'''@echo off
setlocal

set "SOURCE=%~dp0animabot.exe"

if not exist "%SOURCE%" (
  echo animabot.exe not found next to uninstall.bat 1>&2
  exit /b 1
)

"%SOURCE%" cli uninstall
exit /b %ERRORLEVEL%
''',
    )
    write_text_file(
        package_dir / "README.txt",
        """Anima-Bot CLI for Windows

Install:
  install.bat

Uninstall:
  uninstall.bat

Command after install:
  animabot
  animabot
""",
    )


def vs_installation_path() -> Path | None:
    vswhere = (
        Path(os.environ.get("ProgramFiles(x86)", "C:\\Program Files (x86)"))
        / "Microsoft Visual Studio"
        / "Installer"
        / "vswhere.exe"
    )
    if not vswhere.exists():
        return None
    try:
        path = run_capture([str(vswhere), "-latest", "-property", "installationPath"])
        return Path(path) if path else None
    except (subprocess.CalledProcessError, OSError):
        return None


def run_capture(command: list[str]) -> str:
    return subprocess.run(
        command,
        cwd=REPO_ROOT,
        check=True,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    ).stdout.strip()


def vs_dev_env(vcvars_path: Path, arch: str) -> dict[str, str]:
    tmp = tempfile.NamedTemporaryFile(mode="w", suffix=".bat", delete=False, dir=Path(__file__).resolve().parent)
    try:
        tmp.write(f'@call "{vcvars_path}" {arch}\n')
        tmp.write("@set\n")
        tmp.close()
        result = subprocess.run(["cmd.exe", "/c", tmp.name], capture_output=True, text=True)
    finally:
        os.unlink(tmp.name)

    if result.returncode != 0:
        raise RuntimeError(f"vcvarsall.bat failed for {arch}: {result.stderr.strip()}")

    env = {}
    for line in result.stdout.splitlines():
        if "=" in line:
            key, _, value = line.partition("=")
            env[key] = value
    canonical_env = {}
    for key in ("INCLUDE", "LIB", "PATH"):
        actual_key = next((name for name in env.keys() if name.upper() == key), None)
        if actual_key is None:
            raise RuntimeError(f"vcvarsall.bat did not produce {key} for {arch}")
        canonical_env[key] = env[actual_key]
    return canonical_env


def windows_aarch64_env() -> dict[str, str]:
    build_env = {**os.environ}
    vs_path = vs_installation_path()
    if not vs_path:
        raise RuntimeError("Visual Studio installation not found for Windows aarch64 CLI build")
    vcvars = vs_path / "VC" / "Auxiliary" / "Build" / "vcvarsall.bat"
    if not vcvars.exists():
        raise RuntimeError(f"vcvarsall.bat not found: {vcvars}")
    build_env.update(vs_dev_env(vcvars, "x64_arm64"))
    llvm_bin = Path("C:/Program Files/LLVM/bin")
    clang = llvm_bin / "clang.exe"
    if not clang.exists():
        raise RuntimeError(f"LLVM clang not found for Windows aarch64 CLI build: {clang}")
    build_env["PATH"] = f"{llvm_bin};{build_env.get('PATH', '')}"
    return build_env


# Builds and packages the CLI together with its required native runtime assets.
def build_cli_target(
    target: CliBuildTarget,
    use_default_target: bool = False,
) -> Path:
    require_command("cargo")
    prepare_plugin_assets()
    command = ["cargo", "build", "--locked", "--release", "--manifest-path", CLI_MANIFEST]
    if use_default_target:
        run(command)
        binary_source = CLI_MANIFEST.parent / "target" / "release" / CLI_BINARY_NAME
    else:
        env = windows_aarch64_env() if target.arch == "aarch64" else None
        run([*command, "--target", target.rust_target], env=env)
        binary_source = cli_target_binary_path(target)

    return package_cli_binary(target, binary_source)


def package_cli_binary(target: CliBuildTarget, binary_source: Path) -> Path:
    package_dir = cli_package_dir(target)
    package_path = cli_package_path(target)
    verify_cli_plugin_assets(binary_source)
    reset_dir(package_dir)
    copy_required_file(binary_source, package_dir / CLI_BINARY_NAME)
    write_windows_cli_installer_files(package_dir)
    prepare_windows_bash(package_dir, target.arch)
    prepare_windows_powershell(package_dir, target.arch)
    copy_required_file(binary_source.with_name("animabot_local_llm.dll"), package_dir / "animabot_local_llm.dll")
    compress_zip(package_dir, package_path)

    print(f"CLI archive: {package_path}", flush=True)
    return package_path


def build_cli_platform(
    target_platform: str,
    arch_mode: str = "host",
) -> None:
    if target_platform != "windows" or host_platform() != "windows":
        raise RuntimeError("Windows CLI builds require a Windows build host")
    if arch_mode == "host":
        build_cli_target(
            cli_target(target_platform, host_arch()),
            use_default_target=True,
        )
        return

    if arch_mode == "all":
        for target in cli_targets_for_platform(target_platform):
            build_cli_target(target, use_default_target=False)
        return

    build_cli_target(
        cli_target(target_platform, arch_mode),
        use_default_target=False,
    )
