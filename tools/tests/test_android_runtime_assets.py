"""Checks Android release signing and APK validation without building an application."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile


sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "build_scripts"))
import build_flutter_android as android_build
import release_artifacts


class AndroidSigningPreflightTests(unittest.TestCase):
    def test_bad_private_key_password_stops_before_compilation(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            signing = root / "secrets/android-signing.properties"
            keystore = signing.with_name("test.keystore")
            signing.parent.mkdir()
            keystore.touch()
            android_build.write_properties(signing, {
                "RELEASE_STORE_FILE": keystore.name,
                "RELEASE_STORE_PASSWORD": "test-store-password",
                "RELEASE_KEY_ALIAS": "test-key",
                "RELEASE_KEY_PASSWORD": "test-key-password",
            })
            local = root / "local.properties"
            with (
                patch.object(sys, "argv", ["build_flutter_android.py"]),
                patch.object(android_build, "RELEASE_DIR", root),
                patch.object(android_build, "ANDROID_LOCAL_PROPERTIES", local),
                patch.object(android_build, "require_command", side_effect=lambda name: name),
                patch.object(android_build, "prepare_plugin_assets") as prepare,
                patch.object(android_build.subprocess, "run", side_effect=[
                    subprocess.CompletedProcess([], 0, stdout=b"certificate"),
                    subprocess.CompletedProcess([], 1),
                ]) as run,
            ):
                with self.assertRaisesRegex(RuntimeError, "Check ANDROID_RELEASE_KEY_PASSWORD"):
                    android_build.main()
            prepare.assert_not_called()
            self.assertFalse(local.exists())
            signer = run.call_args
            self.assertEqual(signer.args[0][0], "jarsigner")
            self.assertNotIn("test-key-password", signer.args[0])
            self.assertEqual(signer.kwargs["env"]["ANIMABOT_JARSIGNER_KEY_PASSWORD"], "test-key-password")


class AndroidReleaseSignatureTests(unittest.TestCase):
    expected_signer = "a" * 64
    other_signer = "b" * 64

    def setUp(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.apk = root / "app-arm64-v8a-release.apk"
        with zipfile.ZipFile(self.apk, "w") as archive:
            archive.writestr("assets/companions/animabot-accessibility.apk", b"companion")
        tool = "apksigner.bat" if os.name == "nt" else "apksigner"
        self.apksigner = root / "build-tools" / "37.0.0" / tool
        self.apksigner.parent.mkdir(parents=True)
        self.apksigner.touch()
        local = root / "local.properties"
        android_build.write_properties(local, {"sdk.dir": str(root)})
        self.enterContext(patch.object(android_build, "ANDROID_LOCAL_PROPERTIES", local))
        self.run = self.enterContext(patch.object(android_build.subprocess, "run"))

    def test_accepts_release_signer_in_old_and_new_reports(self):
        for label, stamp in (
            ("Signer #1", "Source Stamp Signer"),
            ("V1 Signer:", "Source Stamp Signer:"),
            ("V2 Signer:", "Source Stamp Signer:"),
            ("V3.0 Signer:", "Source Stamp Signer:"),
            ("V3.0 Signer: (minSdkVersion=24, maxSdkVersion=2147483647)", "Source Stamp Signer:"),
        ):
            with self.subTest(label=label):
                self.run.reset_mock()
                self.run.return_value = subprocess.CompletedProcess([], 0, stdout=(
                    f"{label} certificate SHA-256 digest: {self.expected_signer}\n"
                    f"{stamp} certificate SHA-256 digest: {self.other_signer}\n"
                ))
                android_build.verify_android_release_signatures(self.apk, self.expected_signer)
                commands = [call.args[0] for call in self.run.call_args_list]
                self.assertEqual([Path(command[-1]).name for command in commands], [
                    self.apk.name, "animabot-accessibility.apk",
                ])
                self.assertTrue(all(
                    command[:3] == [str(self.apksigner), "verify", "--print-certs"] for command in commands
                ))

    def test_rejects_reports_without_exactly_one_apk_signer(self):
        for output, count in (
            ("", 0),
            (f"Source Stamp Signer: certificate SHA-256 digest: {self.expected_signer}\n", 0),
            (
                f"V2 Signer #1: certificate SHA-256 digest: {self.expected_signer}\n"
                f"V2 Signer #2: certificate SHA-256 digest: {self.other_signer}\n",
                2,
            ),
            (
                f"V3.1 Signer: (minSdkVersion=33, maxSdkVersion=2147483647)"
                f" certificate SHA-256 digest: {self.other_signer}\n"
                f"V3.0 Signer: (minSdkVersion=24, maxSdkVersion=32)"
                f" certificate SHA-256 digest: {self.expected_signer}\n",
                2,
            ),
        ):
            with self.subTest(output=output):
                self.run.return_value = subprocess.CompletedProcess([], 0, stdout=output)
                with self.assertRaisesRegex(RuntimeError, f"found {count}"):
                    android_build.verify_android_release_signatures(self.apk, self.expected_signer)

    def test_rejects_unknown_signer_label_with_matching_digest(self):
        self.run.return_value = subprocess.CompletedProcess(
            [], 0, stdout=f"Unknown Signer: certificate SHA-256 digest: {self.expected_signer}\n",
        )
        with self.assertRaisesRegex(RuntimeError, "Unsupported Android APK signer report"):
            android_build.verify_android_release_signatures(self.apk, self.expected_signer)

    def test_rejects_companion_with_a_different_signing_certificate(self):
        self.run.side_effect = [
            subprocess.CompletedProcess([], 0, stdout=f"V3.0 Signer: certificate SHA-256 digest: {digest}\n")
            for digest in (self.expected_signer, self.other_signer)
        ]
        with self.assertRaisesRegex(RuntimeError, r"does not match.*animabot-accessibility\.apk"):
            android_build.verify_android_release_signatures(self.apk, self.expected_signer)

    def test_rejects_invalid_signature_even_with_matching_reported_certificate(self):
        self.run.return_value = subprocess.CompletedProcess(
            [], 1, stdout=f"V2 Signer: certificate SHA-256 digest: {self.expected_signer}\n",
            stderr="DOES NOT VERIFY",
        )
        with self.assertRaisesRegex(RuntimeError, "Invalid Android APK signature"):
            android_build.verify_android_release_signatures(self.apk, self.expected_signer)


class AndroidRuntimeAssetsTests(unittest.TestCase):
    """Exercises the actual release APK guard with small archive fixtures."""

    # Creates an APK fixture containing exactly the requested asset entries.
    def make_apk(self, directory, names):
        apk = Path(directory) / "app-arm64-v8a-release.apk"
        with zipfile.ZipFile(apk, "w") as archive:
            for name in names:
                archive.writestr(name, b"fixture")
        return apk

    # Returns the two mandatory rootfs artifacts for one ABI.
    def runtime_assets(self, abi="arm64-v8a"):
        return [
            f"assets/android-runtime/{abi}/rootfs.tar.gz.bin",
            f"assets/android-runtime/{abi}/rootfs.tar.gz.bin.sha256",
        ]

    # Accepts one matching rootfs while preserving unrelated Flutter assets.
    def test_accepts_selected_abi_with_flutter_assets(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = self.make_apk(directory, self.runtime_assets() + [
                "assets/flutter_assets/AssetManifest.bin",
                "assets/android-runtime/",
                "assets/android-runtime/arm64-v8a/",
            ])
            android_build.verify_android_runtime_assets(apk, "arm64-v8a")

    def test_rejects_module_apk_as_ordinary_app(self):
        """Prevent the module build from replacing a normal App artifact in the shared build directory."""
        with tempfile.TemporaryDirectory() as directory:
            apk = self.make_apk(directory, self.runtime_assets() + ["assets/animabot-android-module.json"])
            with self.assertRaisesRegex(RuntimeError, "must not contain the module runtime"):
                android_build.verify_android_runtime_assets(apk, "arm64-v8a")

    # Rejects the three-architecture packaging error reported in production.
    def test_rejects_three_packaged_abis(self):
        with tempfile.TemporaryDirectory() as directory:
            names = sum((self.runtime_assets(abi) for abi in (
                "arm64-v8a", "armeabi-v7a", "x86_64",
            )), [])
            apk = self.make_apk(directory, names)
            with self.assertRaisesRegex(RuntimeError, "ABIs must be exactly arm64-v8a"):
                android_build.verify_android_runtime_assets(apk, "arm64-v8a")

    # Rejects even one stray artifact from an unselected architecture.
    def test_rejects_stray_foreign_asset(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = self.make_apk(directory, self.runtime_assets() + [
                "assets/android-runtime/x86_64/rootfs.tar.gz.bin.sha256",
            ])
            with self.assertRaisesRegex(RuntimeError, "ABIs must be exactly arm64-v8a"):
                android_build.verify_android_runtime_assets(apk, "arm64-v8a")

    # Rejects an APK containing only a different architecture.
    def test_rejects_wrong_abi(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = self.make_apk(directory, self.runtime_assets("x86_64"))
            with self.assertRaisesRegex(RuntimeError, "ABIs must be exactly arm64-v8a"):
                android_build.verify_android_runtime_assets(apk, "arm64-v8a")

    # Requires actual rootfs files rather than empty ABI directory entries.
    def test_rejects_missing_runtime(self):
        with tempfile.TemporaryDirectory() as directory:
            apk = self.make_apk(directory, ["assets/android-runtime/arm64-v8a/"])
            with self.assertRaisesRegex(RuntimeError, "ABIs must be exactly arm64-v8a"):
                android_build.verify_android_runtime_assets(apk, "arm64-v8a")

    # Requires both the compressed rootfs and its checksum sidecar.
    def test_rejects_missing_required_artifact(self):
        with tempfile.TemporaryDirectory() as directory:
            for missing_index in range(2):
                with self.subTest(missing_index=missing_index):
                    names = self.runtime_assets()
                    del names[missing_index]
                    apk = self.make_apk(directory, names)
                    with self.assertRaisesRegex(RuntimeError, "missing required runtime assets"):
                        android_build.verify_android_runtime_assets(apk, "arm64-v8a")

    # Verifies the real release entry point rejects mixed assets before publication.
    def test_release_does_not_publish_mixed_assets(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory)
            output = app / "build/app/outputs/flutter-apk"
            output.mkdir(parents=True)
            self.make_apk(output, self.runtime_assets() + self.runtime_assets("x86_64"))
            with (
                patch.object(sys, "argv", ["build_flutter_android.py", "--skip-signing"]),
                patch.object(android_build, "FLUTTER_APP_DIR", app),
                patch.object(android_build, "prepare_plugin_assets"),
                patch.object(android_build, "flutter_command", return_value="flutter-test"),
                patch.object(android_build, "configure_android_flutter_sdk"),
                patch.object(android_build, "flutter_pub_get"),
                patch.object(android_build, "generate_dart_proxy_artifacts"),
                patch.object(android_build, "require_command"),
                patch.object(android_build, "run") as run,
                patch.object(android_build, "publish_android_apk") as publish,
            ):
                with self.assertRaisesRegex(RuntimeError, "ABIs must be exactly arm64-v8a"):
                    android_build.main()
                publish.assert_not_called()
                command = run.call_args.args[0]
                self.assertEqual(command[command.index("--target-platform") + 1], "android-arm64")

    # Allows the release entry point to publish a validated ABI-specific APK.
    def test_release_publishes_matching_assets(self):
        with tempfile.TemporaryDirectory() as directory:
            app = Path(directory)
            output = app / "build/app/outputs/flutter-apk"
            output.mkdir(parents=True)
            apk = self.make_apk(output, self.runtime_assets())
            with (
                patch.object(sys, "argv", ["build_flutter_android.py", "--skip-signing"]),
                patch.object(android_build, "FLUTTER_APP_DIR", app),
                patch.object(android_build, "prepare_plugin_assets"),
                patch.object(android_build, "flutter_command", return_value="flutter-test"),
                patch.object(android_build, "configure_android_flutter_sdk"),
                patch.object(android_build, "flutter_pub_get"),
                patch.object(android_build, "generate_dart_proxy_artifacts"),
                patch.object(android_build, "require_command"),
                patch.object(android_build, "run") as run,
                patch.object(android_build, "publish_android_apk") as publish,
            ):
                self.assertEqual(android_build.main(), 0)
                self.assertEqual(publish.call_args.args[0], apk)
                self.assertIn("--android-project-arg=animabotRuntime=app", run.call_args.args[0])

    # Publishes only the versioned APK and never creates a checksum sidecar.
    def test_publishes_full_release_version_without_checksum(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            apk = self.make_apk(root, self.runtime_assets())
            for version in ("2.0.0-preview.16", "2.0.0"):
                with self.subTest(version=version):
                    for relative_path in release_artifacts.RELEASE_MANIFESTS:
                        manifest = root / relative_path
                        manifest.parent.mkdir(parents=True, exist_ok=True)
                        manifest.write_text(
                            f'[package]\nversion = "{version}"\n', encoding="utf-8"
                        )
                    with patch.object(release_artifacts, "REPO_ROOT", root):
                        target = android_build.publish_android_apk(apk, root / "dist")
                    self.assertEqual(
                        target.name, f"animabot-app-android-arm64-v8a-{version}.apk"
                    )
                    self.assertEqual(target.read_bytes(), apk.read_bytes())
                    self.assertFalse(list(target.parent.glob("*.sha256")))

    # Rejects a missing version source before copying or publishing any package.
    def test_rejects_missing_release_version(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            apk = self.make_apk(root, self.runtime_assets())
            with patch.object(release_artifacts, "REPO_ROOT", root):
                with self.assertRaises(FileNotFoundError):
                    android_build.publish_android_apk(apk, root / "dist")
            self.assertFalse((root / "dist").exists())


if __name__ == "__main__":
    unittest.main()
