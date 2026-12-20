"""Exercise pinned build inputs and V8 downloads without a network or compiler."""
from functools import partial
import hashlib
import io
import json
import os
from pathlib import Path
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "build_scripts"))
import common
import package_v8_prebuilt as packager
import prepare_android_v8 as android
import v8_prebuilt as prebuilt


class FvmSdkInputTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.enterContext(patch.object(common, "FLUTTER_APP_DIR", self.root))
        self.enterContext(patch.object(common, "_fvm_sdk_prepared", False))
        self.env = {"ANIMABOT_FLUTTER_SDK_URL": "https://example.test/owner/flutter.git",
                    "ANIMABOT_FLUTTER_SDK_REF": "pinned-release"}
        self.enterContext(patch.dict(os.environ, self.env))
        pin = {"sdkInputsSha256": hashlib.sha256("\n".join(self.env.values()).encode()).hexdigest(),
               "updateVscodeSettings": False}
        self.tracked_config = self.root / ".fvmrc"
        self.tracked_config.write_text(json.dumps(pin), encoding="utf-8")

    def test_missing_or_changed_coordinates_are_rejected(self):
        with patch.dict(os.environ, {"ANIMABOT_FLUTTER_SDK_URL": ""}):
            with self.assertRaisesRegex(RuntimeError, "Missing.*ANIMABOT_FLUTTER_SDK_URL"):
                common.fvm_sdk_config()
        with patch.dict(os.environ, {"ANIMABOT_FLUTTER_SDK_REF": "another-release"}):
            with self.assertRaisesRegex(RuntimeError, "do not match the pinned SDK"):
                common.fvm_sdk_config()

    def test_fvm_gets_custom_config_without_modifying_tracked_config(self):
        tracked = self.tracked_config.read_bytes()
        project = self.root / ".fvm/sdk-project"
        sdk = project / ".fvm/flutter_sdk"

        def install(command, *, cwd):
            self.assertEqual(command, ["fvm", "install", "--skip-pub-get"])
            self.assertEqual(cwd, project)
            self.assertEqual(json.loads((cwd / ".fvmrc").read_text(encoding="utf-8")), {
                "flutter": self.env["ANIMABOT_FLUTTER_SDK_REF"],
                "flutterUrl": self.env["ANIMABOT_FLUTTER_SDK_URL"],
                "updateVscodeSettings": False,
            })
            (sdk / "bin").mkdir(parents=True)
            (sdk / "bin/flutter").touch()

        with patch.object(common, "require_command", return_value="fvm"), \
             patch.object(common, "host_platform", return_value="linux"), \
             patch.object(common, "run", side_effect=install) as run, \
             patch.object(Path, "symlink_to", autospec=True) as link:
            common.prepare_fvm_flutter_sdk()
            common.prepare_fvm_flutter_sdk()
        run.assert_called_once()
        link.assert_called_once_with(self.root / ".fvm/flutter_sdk", sdk.resolve(), target_is_directory=True)
        self.assertEqual(self.tracked_config.read_bytes(), tracked)


class V8PrebuiltTests(unittest.TestCase):
    """Check successful installation and failures at each bundle trust boundary."""

    repository = "example-org/prebuilts"

    def setUp(self):
        """Create a small matching library, binding and configuration bundle."""
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.enterContext(patch.dict(os.environ, {"ANIMABOT_ANDROID_V8_API_LEVEL": "24"}))
        self.config = android.configuration("152.2.0", "aarch64-linux-android")
        self.output = self.root / "cached/v8"
        self.archive = self.root / "bundle.tar.gz"
        self.index = self.root / "index.json"
        gn = "\n".join(f"{key} = {json.dumps(value)}" for key, value in self.config["gn"].items())
        self.files = {"librusty_v8.a": b"!<arch>\nmatching library", "src_binding.rs": b"matching binding", "args.gn": gn.encode()}
        manifest = {"configuration": self.config, "sha256": {
            name: hashlib.sha256(value).hexdigest() for name, value in self.files.items()}}
        self.files["manifest.json"] = json.dumps(manifest).encode()
        self.write_bundle()

    def write_bundle(self):
        """Write and pin the current synthetic bundle."""
        with tarfile.open(self.archive, "w:gz") as bundle:
            for name, value in self.files.items():
                member = tarfile.TarInfo(name)
                member.size = len(value)
                bundle.addfile(member, io.BytesIO(value))
        entry = {"configuration": self.config,
                 "size": self.archive.stat().st_size,
                 "sha256": hashlib.sha256(self.archive.read_bytes()).hexdigest()}
        self.index.write_text(json.dumps({"schema": 1, "artifacts": {prebuilt.configuration_key(self.config): entry}}))

    def install(self):
        """Install the pinned synthetic archive through the production downloader."""
        with patch.object(prebuilt.urllib.request, "urlopen", side_effect=lambda *args, **kwargs: self.archive.open("rb")) as fetch:
            prebuilt.install_prebuilt(self.output, self.config, android.cache_valid,
                                      repository=self.repository, index_path=self.index)
        expected = (f"https://github.com/{self.repository}/releases/download/rusty-v8-152.2.0-android-r1/"
                    f"rusty-v8-152.2.0-aarch64-linux-android-{prebuilt.configuration_key(self.config)[:16]}.tar.gz")
        self.assertEqual(fetch.call_args.args[0].full_url, expected)

    def test_downloaded_bundle_is_usable_without_source_build(self):
        """Install all matching artifacts and preserve their hashes."""
        self.install()
        self.assertTrue(android.cache_valid(self.output, self.config))

    def test_corrupt_download_leaves_existing_cache_untouched(self):
        """Reject corrupt compressed bytes before installing anything."""
        self.output.mkdir(parents=True)
        (self.output / "librusty_v8.a").write_bytes(b"existing")
        original = self.archive.read_bytes()
        self.archive.write_bytes(original[:-1] + bytes([original[-1] ^ 1]))
        with self.assertRaisesRegex(RuntimeError, "SHA-256"):
            self.install()
        self.assertEqual((self.output / "librusty_v8.a").read_bytes(), b"existing")

    def test_incorrect_size_is_rejected_even_with_matching_archive_hash(self):
        index = json.loads(self.index.read_text())
        index["artifacts"][prebuilt.configuration_key(self.config)]["size"] += 1
        self.index.write_text(json.dumps(index))
        with self.assertRaisesRegex(RuntimeError, "size/SHA-256"):
            self.install()
        self.assertFalse(self.output.exists())

    def test_mixed_binding_is_rejected_even_with_matching_archive_hash(self):
        """Verify individual artifacts after authenticating the container."""
        self.files["src_binding.rs"] = b"different build"
        self.write_bundle()
        with self.assertRaisesRegex(RuntimeError, "configuration failed verification"):
            self.install()
        self.assertFalse(self.output.exists())

    def test_path_traversal_is_rejected(self):
        """Prevent an archive from writing outside its staging directory."""
        self.files["../outside"] = b"unsafe"
        self.write_bundle()
        with self.assertRaisesRegex(RuntimeError, "Unsafe"):
            self.install()
        self.assertFalse((self.root / "cached/outside").exists())

    def test_unpublished_configuration_never_compiles_implicitly(self):
        """Require a pinned prebuilt or an explicit source-build request."""
        changed = {**self.config, "recipe": 999}
        with self.assertRaisesRegex(RuntimeError, "--from-source"):
            prebuilt.install_prebuilt(self.output, changed, android.cache_valid,
                                      repository=self.repository, index_path=self.index)

    def test_android_cache_miss_downloads_instead_of_building(self):
        """Keep ordinary Android preparation on the prebuilt path."""
        with patch.dict(os.environ, {prebuilt.REPOSITORY_ENV: self.repository}), \
             patch.object(android, "version_from_lock", return_value="152.2.0"), \
             patch.object(android, "find_ndk", return_value=None), \
             patch.object(android, "build", side_effect=AssertionError("must not compile")), \
             patch.object(prebuilt.urllib.request, "urlopen", side_effect=lambda *args, **kwargs: self.archive.open("rb")), \
             patch.object(android, "install_prebuilt", wraps=partial(prebuilt.install_prebuilt, index_path=self.index)) as install:
            android.prepare(self.config["target"], self.root / "out.env", self.root / "cache")
        directory = self.root / "cache/152.2.0" / self.config["target"]
        install.assert_called_once_with(directory, self.config, android.cache_valid, repository=self.repository)
        self.assertTrue(android.cache_valid(directory, self.config))

    def test_explicit_source_build_needs_no_repository(self):
        with patch.dict(os.environ, {prebuilt.REPOSITORY_ENV: ""}), \
             patch.object(android, "version_from_lock", return_value="152.2.0"), \
             patch.object(android, "find_ndk", return_value=None), \
             patch.object(android, "install_prebuilt", side_effect=AssertionError("must not download a prebuilt")), \
             patch.object(android, "build", return_value=self.root / "gn_out") as build, \
             patch.object(android, "store_artifacts"), \
             patch.object(android, "digest", return_value="0" * 64):
            android.prepare(self.config["target"], self.root / "out.env", self.root / "cache", from_source=True)
        build.assert_called_once_with(self.root / "cache/152.2.0", self.config, None)

    def test_repository_is_required_before_preparing_v8(self):
        with patch.dict(os.environ, {prebuilt.REPOSITORY_ENV: ""}), \
             patch.object(android, "find_ndk", side_effect=AssertionError("must not look up an NDK")):
            with self.assertRaisesRegex(RuntimeError, f"Missing {prebuilt.REPOSITORY_ENV}"):
                android.prepare(self.config["target"], self.root / "out.env", self.root / "cache")
        self.assertFalse((self.root / "cache").exists())

    def test_repository_override_accepts_only_github_owner_and_repo(self):
        with patch.dict(os.environ, {prebuilt.REPOSITORY_ENV: "other-owner/other-repo"}):
            self.assertEqual(prebuilt.prebuilt_repository(self.repository), self.repository)
        for invalid in ("https://example.test/repo", "../repo", "owner/..", "owner/repo?x=1", "owner/repo\nother"):
            with self.subTest(repository=invalid):
                with self.assertRaisesRegex(RuntimeError, "owner/repository"):
                    prebuilt.prebuilt_repository(invalid)

    def test_package_metadata_round_trips_without_a_repository(self):
        self.install()
        notices = self.root / "notices"
        notices.mkdir()
        (notices / "LICENSE").write_text("Testing license notice", encoding="utf-8")
        dist = self.root / "dist"
        with patch.dict(os.environ, {prebuilt.REPOSITORY_ENV: ""}):
            packager.package(self.output, notices, dist)
        _, name = prebuilt.release_asset(self.config)
        self.archive = dist / name
        metadata = json.loads((dist / f"{name}.json").read_text(encoding="utf-8"))
        self.assertEqual(set(metadata[prebuilt.configuration_key(self.config)]), {"configuration", "size", "sha256"})
        self.index.write_text(json.dumps({"schema": 1, "artifacts": metadata}), encoding="utf-8")
        self.output = self.root / "package-installed"
        self.install()
        self.assertTrue(android.cache_valid(self.output, self.config))


if __name__ == "__main__":
    unittest.main()
