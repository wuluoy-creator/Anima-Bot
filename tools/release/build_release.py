#!/usr/bin/env python3
import argparse
import os
import re
import sys
from dataclasses import dataclass
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
BUILD_SCRIPTS_DIR = SCRIPT_DIR.parent / "build_scripts"
sys.path.insert(0, str(BUILD_SCRIPTS_DIR))
from cli_common import CLI_ARCH_CHOICES
from common import DIST_DIR, FLUTTER_APP_DIR, host_arch, host_platform, reset_dir, run
from release_artifacts import release_asset_name, release_version as product_release_version

PUBSPEC_PATH = FLUTTER_APP_DIR / "pubspec.yaml"
SEMVER_RE = re.compile(
    r"(0|[1-9][0-9]*)\."
    r"(0|[1-9][0-9]*)\."
    r"(0|[1-9][0-9]*)"
    r"(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?"
    r"(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?"
)
FLUTTER_PLATFORM_VERSION_RE = re.compile(r"^version:[ \t]*((?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*))\+([1-9][0-9]*)[ \t]*$", re.MULTILINE)
PRODUCTS_BY_SCOPE = {"full": {"app", "cli"}, "app": {"app"}, "cli": {"cli"}, "none": set()}


@dataclass(frozen=True)
class SemanticVersion:
    text: str
    major: int
    minor: int
    patch: int
    prerelease: tuple[str, ...]
    build: tuple[str, ...]

    @property
    def core_text(self):
        return f"{self.major}.{self.minor}.{self.patch}"

    @property
    def is_prerelease(self):
        return bool(self.prerelease)


@dataclass(frozen=True)
class FlutterPlatformVersion:
    build_name: str
    build_number: str


def parse_semver(value, name, allow_tag=False):
    text = value.strip()
    if allow_tag:
        text = text.removeprefix("v")
    elif text.startswith("v"):
        raise RuntimeError(f"{name} must not start with v: {value}")
    match = SEMVER_RE.fullmatch(text)
    if match is None:
        raise RuntimeError(f"{name} must use major.minor.patch[-prerelease][+build]: {value}")
    prerelease = tuple(match[4].split(".")) if match[4] else ()
    if any(part.isdecimal() and len(part) > 1 and part.startswith("0") for part in prerelease):
        raise RuntimeError(f"{name} prerelease numeric identifier has a leading zero: {value}")
    return SemanticVersion(text, int(match[1]), int(match[2]), int(match[3]), prerelease,
                           tuple(match[5].split(".")) if match[5] else ())


def release_version():
    return parse_semver(product_release_version(), "release version")


def flutter_platform_version():
    matches = FLUTTER_PLATFORM_VERSION_RE.findall(PUBSPEC_PATH.read_text(encoding="utf-8"))
    if len(matches) != 1:
        raise RuntimeError("apps/flutter/app/pubspec.yaml must define exactly one major.minor.patch+buildNumber release version")
    return FlutterPlatformVersion(*matches[0])


def validate_flutter_platform_version(platform_version, version):
    if platform_version.build_name != version.core_text:
        raise RuntimeError(f"Flutter build name {platform_version.build_name} does not match {version.core_text}")
    if int(platform_version.build_number) > 2100000000:
        raise RuntimeError("Flutter build number exceeds the Android versionCode limit")


def increment_flutter_platform_build_number(platform_version):
    build_number = str(int(platform_version.build_number) + 1)
    if int(build_number) > 2100000000:
        raise RuntimeError("Next Flutter build number exceeds the Android versionCode limit")
    source = PUBSPEC_PATH.read_bytes()
    previous = f"{platform_version.build_name}+{platform_version.build_number}".encode()
    version_line = rb"(?m)^(version:[ \t]*)" + re.escape(previous) + rb"(?=[ \t]*\r?$)"
    updated, count = re.subn(version_line, rb"\g<1>" + f"{platform_version.build_name}+{build_number}".encode(), source)
    if count != 1:
        raise RuntimeError("The Flutter version changed during the local release build")
    PUBSPEC_PATH.write_bytes(updated)
    return FlutterPlatformVersion(platform_version.build_name, build_number)


def load_env_file(path):
    for line_number, raw_line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        key, separator, value = line.partition("=")
        if not separator or not key.strip():
            raise RuntimeError(f"Invalid env line {line_number} in {path}")
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
            value = value[1:-1]
        os.environ[key.strip()] = value


def build_android_app(build_name, build_number):
    run([sys.executable, BUILD_SCRIPTS_DIR / "build_flutter_android.py", "--build-name", build_name,
         "--build-number", build_number, "--enforce-lockfile", "--dist-dir", DIST_DIR])


def build_android_module(build_name, build_number):
    run([sys.executable, BUILD_SCRIPTS_DIR / "build_android_module_release.py", "--build-name", build_name,
         "--build-number", build_number, "--enforce-lockfile", "--dist-dir", DIST_DIR])


def build_host_app(build_name, build_number):
    run([sys.executable, BUILD_SCRIPTS_DIR / "build_flutter_windows.py", "--build-name", build_name,
         "--build-number", build_number, "--enforce-lockfile", "--installer-path",
         DIST_DIR / release_asset_name("app", "windows", host_arch(), "msi")])


def build_host_cli(cli_arches):
    run([sys.executable, BUILD_SCRIPTS_DIR / "build_cli_windows.py", "--arches", cli_arches])


def products_for_scope(scope, explicit_products):
    if explicit_products is None:
        return PRODUCTS_BY_SCOPE[scope]
    if scope != "full":
        raise RuntimeError("--products cannot be combined with --scope app, cli or none")
    products = set(explicit_products)
    if "none" in products:
        if len(products) != 1:
            raise RuntimeError("--products none cannot be combined with app or cli")
        return set()
    return products


def main():
    parser = argparse.ArgumentParser(description="Build Android and Windows release assets from a Windows host.")
    parser.add_argument("--scope", default="full", choices=PRODUCTS_BY_SCOPE)
    parser.add_argument("--products", nargs="+", choices=("app", "cli", "none"))
    parser.add_argument("--clean-dist", action="store_true", help="Remove staged release assets before building.")
    parser.add_argument("--check-environment", action="store_true", help="Check requirements without building.")
    parser.add_argument("--cli-arches", default="host", choices=CLI_ARCH_CHOICES)
    args = parser.parse_args()

    version = release_version()
    platform_version = flutter_platform_version()
    validate_flutter_platform_version(platform_version, version)
    print(f"Release version: {version.text}", flush=True)
    print(f"Flutter platform version: {platform_version.build_name}+{platform_version.build_number}", flush=True)
    products = products_for_scope(args.scope, args.products)
    if not products:
        return
    if host_platform() != "windows":
        raise RuntimeError("Combined Android and Windows release builds require a Windows host")
    if args.check_environment:
        selection = "all" if len(products) == 2 else next(iter(products))
        run([sys.executable, BUILD_SCRIPTS_DIR / "check_build_environment.py", "--products", selection,
             "--cli-arches", args.cli_arches, "--release-script"])
        return

    os.environ.setdefault("RUSTFLAGS", "-Awarnings")
    if args.clean_dist:
        reset_dir(DIST_DIR)
    else:
        DIST_DIR.mkdir(parents=True, exist_ok=True)
    if "app" in products:
        build_android_app(platform_version.build_name, platform_version.build_number)
        build_android_module(platform_version.build_name, platform_version.build_number)
        build_host_app(platform_version.build_name, platform_version.build_number)
    if "cli" in products:
        build_host_cli(args.cli_arches)
    if "app" in products:
        next_version = increment_flutter_platform_build_number(platform_version)
        print(f"Next Flutter platform version: {next_version.build_name}+{next_version.build_number}")
    print("\nRelease assets:")
    for asset in sorted(path for path in DIST_DIR.iterdir() if path.is_file()):
        print(f" - {asset.name}")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"release failed: {error}", file=sys.stderr)
        sys.exit(1)
