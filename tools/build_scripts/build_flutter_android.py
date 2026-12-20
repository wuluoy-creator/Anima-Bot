#!/usr/bin/env python3
from app_build_options import add_app_build_options, apply_app_build_options, flutter_build_options

import argparse
import hashlib
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path
from tempfile import TemporaryDirectory

from android_native_pages import verify_apk
from common import (
    ANDROID_LOCAL_PROPERTIES,
    DIST_DIR,
    FLUTTER_APP_DIR,
    RELEASE_DIR,
    release_asset_name,
    copy_required_file,
    flutter_command,
    flutter_pub_get,
    generate_dart_proxy_artifacts,
    prepare_plugin_assets,
    read_properties,
    require_command,
    run,
    write_properties,
)


# Checks credentials before staging them for Gradle and returns the signing certificate digest.
def ensure_android_signing() -> str:
    signing_properties = RELEASE_DIR / "secrets" / "android-signing.properties"
    if not signing_properties.exists():
        raise RuntimeError(f"Android signing properties not found: {signing_properties}")

    signing = read_properties(signing_properties)
    local = read_properties(ANDROID_LOCAL_PROPERTIES)
    local["RELEASE_STORE_FILE"] = str(android_release_store_file(signing, signing_properties))
    for key in (
        "RELEASE_STORE_PASSWORD",
        "RELEASE_KEY_ALIAS",
        "RELEASE_KEY_PASSWORD",
    ):
        if key not in signing:
            raise RuntimeError(f"Android signing property missing from {signing_properties}: {key}")
        local[key] = signing[key]
    keystore = local["RELEASE_STORE_FILE"]
    alias = signing["RELEASE_KEY_ALIAS"]
    credentials = {**os.environ, "ANIMABOT_KEYTOOL_STORE_PASSWORD": signing["RELEASE_STORE_PASSWORD"]}
    certificate = subprocess.run(
        [
            require_command("keytool"), "-exportcert", "-keystore", keystore,
            "-alias", alias, "-storepass:env", "ANIMABOT_KEYTOOL_STORE_PASSWORD",
        ],
        env=credentials,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    if certificate.returncode or not certificate.stdout:
        raise RuntimeError(
            "Cannot read the Android release certificate. Check the keystore, "
            "ANDROID_RELEASE_STORE_PASSWORD and ANDROID_RELEASE_KEY_ALIAS."
        )
    # Exporting a certificate does not unlock the private key; jarsigner tests both passwords.
    with TemporaryDirectory(prefix="animabot-android-signing-") as directory:
        probe = Path(directory) / "signing-check.jar"
        with zipfile.ZipFile(probe, "w") as archive:
            archive.writestr("signing-check.txt", "Android release signing check\n")
        result = subprocess.run(
            [
                require_command("jarsigner"), "-keystore", keystore,
                "-storepass:env", "ANIMABOT_KEYTOOL_STORE_PASSWORD",
                "-keypass:env", "ANIMABOT_JARSIGNER_KEY_PASSWORD", str(probe), alias,
            ],
            env={**credentials, "ANIMABOT_JARSIGNER_KEY_PASSWORD": signing["RELEASE_KEY_PASSWORD"]},
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if result.returncode:
            raise RuntimeError(
                "Cannot use the Android release private key. Check ANDROID_RELEASE_KEY_PASSWORD "
                "for the configured key alias."
            )
    write_properties(ANDROID_LOCAL_PROPERTIES, local)
    print("Android release signing preflight passed.", flush=True)
    return hashlib.sha256(certificate.stdout).hexdigest()


# Configures Android Gradle to use the project Flutter SDK selected by FVM.
def configure_android_flutter_sdk(flutter: str) -> None:
    flutter_sdk = Path(flutter).parent.parent
    local = read_properties(ANDROID_LOCAL_PROPERTIES)
    local["flutter.sdk"] = str(flutter_sdk)
    write_properties(ANDROID_LOCAL_PROPERTIES, local)


# Reads the Android release keystore path from signing properties.
def android_release_store_file(signing: dict[str, str], signing_properties: Path) -> Path:
    key = "RELEASE_STORE_FILE"
    value = signing.get(key)
    if not value:
        raise RuntimeError(f"Android signing property missing from {signing_properties}: {key}")
    store_file = Path(value)
    if not store_file.is_absolute():
        store_file = signing_properties.parent / store_file
    if not store_file.is_file():
        raise RuntimeError(f"Android release keystore not found: {store_file}")
    return store_file


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Build the Anima-Bot Android Flutter app.")
    parser.add_argument("--build-name")
    parser.add_argument("--build-number")
    parser.add_argument("--enforce-lockfile", action="store_true")
    parser.add_argument("--skip-proxy-generation", action="store_true")
    signing = parser.add_mutually_exclusive_group()
    signing.add_argument("--skip-signing", action="store_true")
    signing.add_argument("--check-signing", action="store_true", help="Validate release credentials and exit")
    parser.add_argument(
        "--impeller-backend",
        choices=["vulkan", "opengles"],
        help="Force an Impeller rendering backend in the packaged APK; default keeps engine autoselection",
    )
    parser.add_argument("--dist-dir", type=Path, default=DIST_DIR)
    add_app_build_options(parser)
    return parser.parse_args()


# Rejects release APKs whose terminal assets do not match the requested ABI.
def verify_android_runtime_assets(apk_path: Path, abi: str) -> None:
    prefix = "assets/android-runtime/"
    with zipfile.ZipFile(apk_path) as archive:
        if "assets/animabot-android-module.json" in archive.namelist():
            raise RuntimeError("Ordinary Android App release must not contain the module runtime")
        asset_names = {
            entry.filename for entry in archive.infolist()
            if not entry.is_dir() and entry.filename.startswith(prefix)
        }
    packaged_abis = {name[len(prefix):].split("/", 1)[0] for name in asset_names}
    if packaged_abis != {abi}:
        raise RuntimeError(
            f"Android APK runtime asset ABIs must be exactly {abi}: "
            f"{sorted(packaged_abis)} ({apk_path})"
        )
    required_assets = {
        f"{prefix}{abi}/rootfs.tar.gz.bin",
        f"{prefix}{abi}/rootfs.tar.gz.bin.sha256",
    }
    missing_assets = required_assets - asset_names
    if missing_assets:
        raise RuntimeError(
            f"Android APK is missing required runtime assets: {sorted(missing_assets)} ({apk_path})"
        )


# Verifies the sole signing certificate of the final APK and its embedded companion.
def verify_android_release_signatures(apk_path: Path, expected_signer: str) -> None:
    sdk = read_properties(ANDROID_LOCAL_PROPERTIES).get("sdk.dir")
    if not sdk:
        raise RuntimeError("Android SDK path is required to verify release APK signatures")
    tool = "apksigner.bat" if os.name == "nt" else "apksigner"
    apksigners = sorted(
        Path(sdk).glob(f"build-tools/*/{tool}"),
        key=lambda path: tuple(map(int, re.findall(r"\d+", path.parent.name))),
    )
    if not apksigners:
        raise RuntimeError(f"Android SDK Build Tools with {tool} not found in {sdk}")
    apksigner = apksigners[-1]
    with TemporaryDirectory(prefix="animabot-apk-signatures-") as directory:
        companion = Path(directory) / "animabot-accessibility.apk"
        with zipfile.ZipFile(apk_path) as archive:
            companion.write_bytes(archive.read("assets/companions/animabot-accessibility.apk"))
        for apk in (apk_path, companion):
            result = subprocess.run(
                [str(apksigner), "verify", "--print-certs", str(apk)],
                capture_output=True,
                text=True,
            )
            if result.returncode:
                raise RuntimeError(f"Invalid Android APK signature in {apk.name}: {result.stderr.strip()}")
            # Count all certificate records before validating the label so extra signers cannot be ignored.
            certificates = [
                (label, digest)
                for label, digest in re.findall(
                    r"^(.+) certificate SHA-256 digest:[ \t]*(.*)$", result.stdout, re.M,
                )
                if label not in ("Source Stamp Signer", "Source Stamp Signer:")
            ]
            if len(certificates) != 1:
                raise RuntimeError(
                    f"Expected exactly one Android APK signing certificate in {apk.name}, "
                    f"found {len(certificates)} (Build Tools {apksigner.parent.name})"
                )
            label, digest = certificates[0]
            if not re.fullmatch(
                r"Signer #1|V[12] Signer:|V3\.0 Signer:"
                r"(?: \(minSdkVersion=\d+(?: \(dev release=true\))?, maxSdkVersion=\d+\))?",
                label,
            ):
                raise RuntimeError(
                    f"Unsupported Android APK signer report for {apk.name} (Build Tools {apksigner.parent.name})"
                )
            if digest != expected_signer:
                raise RuntimeError(f"Android APK signing certificate does not match the configured release key: {apk.name}")


# Publishes the APK with the shared full release version in its filename.
def publish_android_apk(apk_path: Path, dist_dir: Path) -> Path:
    destination = dist_dir / release_asset_name("app", "android", "arm64-v8a", "apk")
    copy_required_file(apk_path, destination)
    print(f"Android APK: {destination}", flush=True)
    return destination


# Builds and verifies the ABI-specific Android release before publishing it.
def main() -> int:
    args = parse_args()
    if args.check_signing:
        ensure_android_signing()
        return 0
    apply_app_build_options(args)
    expected_signer = None if args.skip_signing else ensure_android_signing()
    prepare_plugin_assets(flutter_assets=True)
    flutter = flutter_command()
    configure_android_flutter_sdk(flutter)
    require_command("cargo")
    if not args.skip_proxy_generation:
        generate_dart_proxy_artifacts()
    flutter_pub_get(enforce_lockfile=args.enforce_lockfile)
    # Omit `--no-pub` on purpose: this build rewrites GeneratedPluginRegistrant.java
    # for release mode, dropping dev-only plugins (integration_test) that
    # `flutter pub get` leaves in. Gradle excludes dev-dependency modules from release
    # builds, so a registrant written by pub get alone cannot resolve those classes.
    command = [
        flutter,
        "build",
        "apk",
        "--release",
        "--split-per-abi",
        "--target-platform",
        "android-arm64",
        "--android-project-arg=animabotRuntime=app",
    ]
    command.extend(flutter_build_options(args))
    if args.build_name:
        command.extend(["--build-name", args.build_name])
    if args.build_number:
        command.extend(["--build-number", args.build_number])
    build_env = None
    if args.impeller_backend:
        # Gradle project properties also arrive through ORG_GRADLE_PROJECT_*
        # environment variables, so the flutter CLI needs no extra flag.
        build_env = {"ORG_GRADLE_PROJECT_animabotImpellerBackend": args.impeller_backend}
    run(command, cwd=FLUTTER_APP_DIR, env=build_env)

    apk_dir = FLUTTER_APP_DIR / "build" / "app" / "outputs" / "flutter-apk"
    apk_path = apk_dir / "app-arm64-v8a-release.apk"
    verify_android_runtime_assets(apk_path, "arm64-v8a")
    verify_apk(apk_path)
    if expected_signer is not None:
        verify_android_release_signatures(apk_path, expected_signer)
    publish_android_apk(apk_path, args.dist_dir)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"error: {error}", file=sys.stderr)
        raise SystemExit(1)
