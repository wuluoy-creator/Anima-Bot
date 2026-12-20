#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from dataclasses import dataclass

from cli_common import CLI_ARCH_CHOICES, CLI_RELEASE_ARCHES, CLI_RUST_TARGETS, vs_installation_path
from common import FLUTTER_APP_DIR, RELEASE_DIR, REPO_ROOT, host_arch, host_platform


@dataclass(frozen=True)
class CheckResult:
    name: str
    ok: bool
    detail: str


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Check the Android and Windows release tools on a Windows host.")
    parser.add_argument("--products", choices=("app", "cli", "all"), default="all")
    parser.add_argument("--cli-arches", choices=CLI_ARCH_CHOICES, default="host")
    parser.add_argument("--release-script", action="store_true", help="Also check Android SDK and release signing inputs")
    parser.add_argument("--github-dispatch", action="store_true", help="Also check GitHub CLI authentication")
    return parser.parse_args()


def command_output(command, *, cwd=REPO_ROOT, env=None):
    return subprocess.run([str(part) for part in command], cwd=cwd, env=env,
                          capture_output=True, encoding="utf-8", errors="replace")


def check_command(name: str, *version_args: str) -> CheckResult:
    path = shutil.which(name)
    if path is None:
        return CheckResult(name, False, f"command not found on PATH: {name}")
    if not version_args:
        return CheckResult(name, True, path)
    result = command_output([path, *version_args])
    lines = (result.stdout or result.stderr).strip().splitlines()
    detail = lines[0] if lines else path
    return CheckResult(name, result.returncode == 0, detail)


def check_file(name: str, path: Path) -> CheckResult:
    found = path.is_file()
    return CheckResult(name, found, str(path) if found else f"required file not found: {path}")


def check_pnpm_pin() -> CheckResult:
    package_json = REPO_ROOT / "plugins/packages/buildin/workflow/package.json"
    pinned = json.loads(package_json.read_text(encoding="utf-8"))["packageManager"].removeprefix("pnpm@")
    tools_root = REPO_ROOT / "plugins/tools"
    corepack_version = json.loads((tools_root / "package.json").read_text(encoding="utf-8"))["dependencies"]["corepack"]
    corepack = tools_root / "node_modules/.bin/corepack.cmd"
    if not corepack.is_file():
        return CheckResult("pnpm via corepack", False, "install project dependencies: npm ci --prefix plugins/tools")
    environment = dict(os.environ, COREPACK_ENABLE_DOWNLOAD_PROMPT="0",
                       COREPACK_HOME=str(REPO_ROOT / ".ci-tools/corepack" / corepack_version))
    result = command_output([corepack, "pnpm", "--version"], cwd=package_json.parent, env=environment)
    if result.returncode != 0:
        return CheckResult("pnpm via corepack", False, (result.stderr or result.stdout).strip())
    version = result.stdout.strip()
    return CheckResult("pnpm via corepack", version == pinned, f"resolved {version}, project pins {pinned}")


def check_rust_targets(arches: tuple[str, ...], *, android: bool) -> list[CheckResult]:
    if not shutil.which("rustup"):
        return []
    installed = command_output(["rustup", "target", "list", "--installed"])
    targets = [CLI_RUST_TARGETS["windows", arch] for arch in arches]
    if android:
        targets.append("aarch64-linux-android")
    available = set(installed.stdout.splitlines()) if installed.returncode == 0 else set()
    return [CheckResult(f"Rust target {target}", target in available,
                        "installed" if target in available else f"run: rustup target add {target}") for target in targets]


def build_checks(args: argparse.Namespace) -> list[CheckResult]:
    app = args.products in ("app", "all")
    cli = args.products in ("cli", "all")
    android = args.release_script and app
    arches = ()
    if cli:
        arches = {"host": (host_arch(),), "all": CLI_RELEASE_ARCHES}.get(args.cli_arches, (args.cli_arches,))
    node = check_command("node", "--version")
    visual_studio = vs_installation_path()
    checks = [
        check_command("git", "--version"), check_command("cargo", "--version"), check_command("rustup", "--version"),
        CheckResult("Node.js 24", node.ok and node.detail.startswith("v24."), node.detail),
        check_command("npm", "--version"), check_pnpm_pin(),
        CheckResult("Visual Studio", visual_studio is not None, str(visual_studio or "MSVC build tools not found")),
        check_command("cmake", "--version"), check_command("perl", "--version"),
    ]
    checks.extend(check_rust_targets(arches, android=android))
    if "aarch64" in arches and args.cli_arches != "host":
        checks.append(check_file("LLVM clang", Path("C:/Program Files/LLVM/bin/clang.exe")))
    if app:
        checks.extend([check_command("fvm", "--version"), check_command("dart", "--version"),
                       check_command("dotnet", "--list-sdks"),
                       check_file("Flutter SDK input pin", FLUTTER_APP_DIR / ".fvmrc"),
                       check_file("Flutter dependencies", FLUTTER_APP_DIR / "pubspec.lock")])
    if android:
        sdk = os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")
        checks.extend([check_command("java", "-version"), check_command("keytool"), check_command("jarsigner"),
                       check_file("Android signing properties", RELEASE_DIR / "secrets/android-signing.properties"),
                       CheckResult("Android SDK", bool(sdk and Path(sdk).is_dir()), sdk or "set ANDROID_HOME")])
        if sdk:
            tools = Path(sdk) / "cmake/3.22.1/bin"
            checks.extend([check_file("Android SDK CMake", tools / "cmake.exe"),
                           check_file("Android SDK Ninja", tools / "ninja.exe")])
    if args.github_dispatch:
        gh = check_command("gh", "--version")
        checks.append(gh)
        if gh.ok:
            status = command_output(["gh", "auth", "status"])
            checks.append(CheckResult("GitHub CLI auth", status.returncode == 0,
                                      "authenticated" if status.returncode == 0 else "run gh auth login"))
    return checks


def main() -> int:
    args = parse_args()
    if host_platform() != "windows":
        print("This preflight checks a Windows build host; see BUILDING.md for building Android on Linux", file=sys.stderr)
        return 1
    checks = build_checks(args)
    for check in checks:
        prefix = "OK" if check.ok else "MISSING"
        print(f"[{prefix}] {check.name}: {check.detail}")
    return int(any(not check.ok for check in checks))


if __name__ == "__main__":
    raise SystemExit(main())
