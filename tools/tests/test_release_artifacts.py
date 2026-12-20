"""Exercise native versioned packaging paths without compiling platform applications."""

import fnmatch
from contextlib import ExitStack
from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile


REPO_ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(REPO_ROOT / "tools/build_scripts"), str(REPO_ROOT / "tools/release")]
import build_release
import cli_common
import common
import download_action_artifacts
import gh_publish
import publish_dist
import release_artifacts

TARGETS = (
    ("app", "android", "arm64-v8a", "apk"),
    ("app", "android", "armeabi-v7a", "apk"),
    ("app", "android", "x86_64", "apk"),
    ("module", "android", "arm64-v8a", "zip"),
    ("app", "windows", "x86_64", "msi"),
    ("cli", "windows", "x86_64", "zip"),
    ("cli", "windows", "aarch64", "zip"),
    ("relay", "windows", "x86_64", "zip"),
)
RETIRED_TARGETS = (
    ("app", "linux", "x86_64", "tar.gz"),
    ("cli", "linux", "aarch64", "tar.gz"),
    ("relay", "linux", "x86_64", "tar.gz"),
    ("app", "macos", "universal", "pkg"),
    ("app", "ios", "arm64", "zip"),
    ("app", "ohos", "arm64", "hap"),
    ("app", "web", "wasm32", "zip"),
    ("firmware", "esp32", "2432s028", "zip"),
)


class ReleaseArtifactTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.enterContext(patch.object(release_artifacts, "REPO_ROOT", self.root))
        self.write_versions("2.0.0-preview.16", "2.0.0-preview.16")

    def write_versions(self, runtime_version, cli_version):
        for relative, version in zip(release_artifacts.RELEASE_MANIFESTS, (runtime_version, cli_version)):
            path = self.root / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(f'[package]\nversion = "{version}"\n', encoding="utf-8")

    def test_names_every_packaged_target_with_full_version(self):
        for version in ("2.0.0", "2.0.0-preview.16", "2.0.0-rc.1", "2.0.0-dev.20261020"):
            self.write_versions(version, version)
            names = {f"animabot-{product}-{platform}-{arch}-{version}.{ext}" for product, platform, arch, ext in TARGETS}
            self.assertEqual(release_artifacts.release_asset_names(), names)

    def test_rejects_invalid_version_sources(self):
        self.write_versions("2.0.0-preview.16", "2.0.0")
        with self.assertRaisesRegex(ValueError, "versions differ"):
            release_artifacts.release_version()
        for version in ("2.0", "v2.0.0", "2.0.0-preview.01", "2.0.0+20", "../2.0.0"):
            self.write_versions(version, version)
            with self.subTest(version=version), self.assertRaises(ValueError):
                release_artifacts.release_version()
        (self.root / release_artifacts.RELEASE_MANIFESTS[0]).unlink()
        with self.assertRaises(FileNotFoundError):
            release_artifacts.release_version()

    def test_rejects_retired_targets_and_malformed_filenames(self):
        for target in (*RETIRED_TARGETS, ("app", "../windows", "x86_64", "msi"),
                       ("cli", "windows", "x86/64", "zip"), ("app", "windows", "x86_64", "zip")):
            with self.subTest(target=target), self.assertRaisesRegex(ValueError, "Unsupported release target"):
                release_artifacts.release_asset_name(*target)
        name = release_artifacts.release_asset_name("app", "windows", "aarch64", "msi")
        self.assertNotIn(name, release_artifacts.release_asset_names())

    def test_zip_writer_preserves_versioned_filenames(self):
        source = self.root / "bundle"
        source.mkdir()
        (source / "payload.txt").write_text("release payload", encoding="utf-8")
        for arch in cli_common.CLI_RELEASE_ARCHES:
            target = cli_common.cli_target("windows", arch)
            name = cli_common.cli_package_path(target).name
            self.assertEqual(name, f"animabot-cli-windows-{arch}-2.0.0-preview.16.zip")
            destination = self.root / name
            common.compress_zip(source, destination)
            with zipfile.ZipFile(destination) as archive:
                self.assertEqual(archive.read("payload.txt"), b"release payload")

    def test_windows_app_release_requests_msi(self):
        with patch.object(build_release, "host_arch", return_value="x86_64"), patch.object(build_release, "run") as run:
            build_release.build_host_app("2.0.0", "46")
        command = run.call_args.args[0]
        expected = self.root / release_artifacts.release_asset_name("app", "windows", "x86_64", "msi")
        self.assertEqual(command[command.index("--installer-path") + 1].name, expected.name)
        self.assertNotIn("--archive-path", command)

    def test_actions_collection_excludes_retired_and_old_packages(self):
        expected = []
        for target in TARGETS:
            path = self.root / release_artifacts.release_asset_name(*target)
            path.write_bytes(b"artifact")
            expected.append(path)
        for product, platform, arch, ext in RETIRED_TARGETS:
            path = self.root / f"animabot-{product}-{platform}-{arch}-2.0.0-preview.16.{ext}"
            path.write_bytes(b"retired")
            with self.assertRaisesRegex(RuntimeError, "naming rule"):
                release_artifacts.validate_release_assets([path])
        (self.root / "animabot-app-android-arm64-v8a-1.0.0.apk").write_bytes(b"old")
        self.assertEqual(download_action_artifacts.release_assets(self.root), sorted(expected))

    def run_local_release(self, scope, *, fail_module=False):
        with ExitStack() as stack:
            stack.enter_context(patch.object(sys, "argv", ["build_release.py", "--scope", scope]))
            stack.enter_context(patch.object(build_release, "host_platform", return_value="windows"))
            stack.enter_context(patch.object(build_release, "DIST_DIR", self.root / "dist"))
            stack.enter_context(patch.object(build_release, "flutter_platform_version", return_value=build_release.FlutterPlatformVersion("2.0.0", "2042")))
            operations = []
            def build(*args, name):
                operations.append((name, args))
                if fail_module and name == "build_android_module":
                    raise RuntimeError("module failed")
            for operation in ("build_android_app", "build_android_module", "build_host_app", "build_host_cli"):
                stack.enter_context(patch.object(build_release, operation, side_effect=lambda *args, name=operation: build(*args, name=name)))
            increment = stack.enter_context(patch.object(build_release, "increment_flutter_platform_build_number",
                                                        return_value=build_release.FlutterPlatformVersion("2.0.0", "2043")))
            if fail_module:
                with self.assertRaisesRegex(RuntimeError, "module failed"):
                    build_release.main()
            else:
                build_release.main()
            return operations, increment.call_count

    def test_local_release_scopes_build_selected_products(self):
        app = ["build_android_app", "build_android_module", "build_host_app"]
        for scope, expected in (("app", app), ("cli", ["build_host_cli"]), ("full", app + ["build_host_cli"]), ("none", [])):
            with self.subTest(scope=scope):
                operations, advances = self.run_local_release(scope)
                self.assertEqual([name for name, _ in operations], expected)
                self.assertEqual(advances, int(scope in ("app", "full")))
                if scope in ("app", "full"):
                    self.assertEqual(operations[:3], [(name, ("2.0.0", "2042")) for name in app])

    def test_failed_module_does_not_advance_release_metadata(self):
        operations, advances = self.run_local_release("full", fail_module=True)
        self.assertEqual([name for name, _ in operations], ["build_android_app", "build_android_module"])
        self.assertEqual(advances, 0)

    def test_preflight_requires_usable_flutter_version_without_modifying_it(self):
        pubspec = self.root / "pubspec.yaml"
        with patch.object(build_release, "PUBSPEC_PATH", pubspec):
            for text, message in (("version: 2.0.0+2\nversion: 2.0.0+3\n", "exactly one"),
                                  ("version: 1.9.0+2\n", "does not match"),
                                  ("version: 2.0.0+2100000001\n", "versionCode")):
                pubspec.write_text(text)
                with self.assertRaisesRegex(RuntimeError, message):
                    version = build_release.flutter_platform_version()
                    build_release.validate_flutter_platform_version(version, build_release.release_version())
                self.assertEqual(pubspec.read_text(), text)

    def test_publish_rejects_retired_files_before_upload(self):
        name = release_artifacts.release_asset_name("app", "android", "arm64-v8a", "apk")
        dist = self.root / "dist"
        dist.mkdir()
        apk = dist / name
        apk.write_bytes(b"apk")
        with patch.object(publish_dist, "DIST_DIR", dist):
            self.assertEqual(publish_dist.release_assets(), [apk])
            for rejected in ("animabot-app-android-arm64-v8a.apk", name + ".sha256"):
                invalid = dist / rejected
                invalid.write_bytes(b"invalid asset")
                with self.subTest(name=rejected), self.assertRaisesRegex(RuntimeError, "naming rule"):
                    publish_dist.release_assets()
                invalid.unlink()
        (dist / "animabot-cli-linux-x86_64-2.0.0-preview.16.tar.gz").write_bytes(b"retired")
        with patch.object(gh_publish, "gh") as request, self.assertRaisesRegex(RuntimeError, "naming rule"):
            gh_publish.publish(dist, gh_publish.SOURCE_REPO, True, source_revision="a" * 40)
        request.assert_not_called()

    def test_workflow_paths_find_packages_from_the_aggregate_workflow(self):
        workflows = REPO_ROOT / ".github/workflows"
        aggregate = (workflows / "native-release-build.yml").read_text()
        cases = (
            ("android-flutter-build.yml", ("app", "android", "arm64-v8a", "apk")),
            ("android-flutter-build.yml", ("module", "android", "arm64-v8a", "zip")),
            ("windows-release-build.yml", ("app", "windows", "x86_64", "msi")),
            ("windows-release-build.yml", ("cli", "windows", "aarch64", "zip")),
            ("windows-release-build.yml", ("cli", "windows", "x86_64", "zip")),
        )
        for workflow, target in cases:
            with self.subTest(workflow=workflow, target=target):
                text = (workflows / workflow).read_text(encoding="utf-8").replace("${{ matrix.arch }}", target[2])
                self.assertIn(f"uses: ./.github/workflows/{workflow}", aggregate)
                self.assertIn("workflow_call:", text)
                name = release_artifacts.release_asset_name(*target)
                self.assertTrue(any(fnmatch.fnmatchcase(name, pattern) for pattern in re.findall(r"path: tools/release/dist/(\S+)", text)))

    def test_android_workflows_route_selected_products(self):
        workflows = REPO_ROOT / ".github/workflows"
        android = (workflows / "android-flutter-build.yml").read_text(encoding="utf-8")
        aggregate = (workflows / "native-release-build.yml").read_text(encoding="utf-8")
        dispatch, reusable = android.split("  workflow_call:\n", 1)
        for workflow, field in ((dispatch, "products"), (aggregate, "android_products")):
            self.assertRegex(workflow, rf"(?m)^      {field}:\n        description: .+\n"
                             r"        type: choice\n        default: all\n        options: \[all, app, module\]$")
        self.assertIn("    inputs:\n      products:\n        type: string\n        default: all\n", reusable)
        self.assertIn("uses: ./.github/workflows/android-flutter-build.yml\n"
                      "    with:\n      products: ${{ inputs.android_products }}\n", aggregate)

        positions = []
        for product, steps in (
            ("app", ("Build and package Android app", "Upload Android APK")),
            ("module", ("Build and package Android module", "Upload Android module ZIP")),
        ):
            for name in steps:
                with self.subTest(step=name):
                    step = f"- name: {name}\n        if: inputs.products == 'all' || inputs.products == '{product}'\n"
                    self.assertIn(step, android)
                    positions.append(android.index(step))
        self.assertEqual(positions, sorted(positions))


if __name__ == "__main__":
    unittest.main()
