"""Verify release and preview publication, immutable assets and retained bases without network writes."""
import hashlib
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/release"))
sys.path.insert(0, str(ROOT / "tools/release/updates"))
import gh_publish
import incremental
import prepare
import release_artifacts
from release_artifacts import file_sha256, release_version


class IncrementalPublishTests(unittest.TestCase):
    # Stages a real package and generated manifest in a private directory.
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.dist = Path(temporary.name)
        self.version = release_version()
        self.package = self.dist / f"operit2-cli-windows-x86_64-{self.version}.zip"
        self.package.write_bytes(b"PK\x03\x04" + b"signed-package" * 1000)
        prepare.prepare(self.dist, [])
        self.calls = []
        self.notes = None
        self.remote = {"assets": [{"name": self.package.name, "digest": "sha256:" + file_sha256(self.package)}]}

    # Emulates gh metadata while preserving the full command order for assertions.
    def gh(self, *args, **kwargs):
        self.calls.append(args)
        if args[:2] == ("release", "list"):
            return "[]"
        if args[:2] == ("release", "view"):
            return json.dumps(self.remote)
        if args[:2] == ("release", "create"):
            self.notes = Path(args[args.index("--notes-file") + 1]).read_text(encoding="utf-8")
        if args[0] == "api":
            self.assertTrue(args[1].startswith("repos/wuluoy-creator/Anima-Bot"))
            return "[]" if "/git/matching-refs/" in args[1] else "true"
        return ""

    # The public transition must happen only after every uploaded digest has been checked.
    def test_publishes_only_after_verified_draft_upload(self):
        with patch.object(gh_publish, "gh", side_effect=self.gh):
            gh_publish.publish(self.dist, gh_publish.SOURCE_REPO, False, source_revision="a" * 40)
        self.assertEqual(self.calls[-1], ("release", "edit", "v" + self.version, "--repo", gh_publish.SOURCE_REPO,
                                          "--draft=false", "--target", "a" * 40))
        create = next(call for call in self.calls if call[:2] == ("release", "create"))
        self.assertIn("--draft", create)
        uploads = [Path(call[3]).name for call in self.calls if call[:2] == ("release", "upload")]
        self.assertEqual(uploads, [self.package.name])
        self.assertIn("Anima-Bot " + self.version, self.notes)
        self.assertIn("https://github.com/wuluoy-creator/Anima-Bot/tree/" + "a" * 40, self.notes)
        self.assertIn("/blob/" + "a" * 40 + "/LICENSE", self.notes)
        self.assertIn("https://github.com/AAswordman/Operit2", self.notes)

    # GitHub digest disagreement leaves a hidden draft and never exposes the bad release.
    def test_digest_failure_keeps_release_hidden(self):
        self.remote["assets"][0]["digest"] = "sha256:" + "0" * 64
        with patch.object(gh_publish, "gh", side_effect=self.gh), self.assertRaisesRegex(ValueError, "digest mismatch"):
            gh_publish.publish(self.dist, gh_publish.SOURCE_REPO, False, source_revision="a" * 40)
        self.assertFalse(any("--draft=false" in call for call in self.calls))

    # A public version must never be rewritten, even when a caller requests a draft.
    def test_published_versions_are_immutable(self):
        def remote(*args, **kwargs):
            if args[:2] == ("release", "list"):
                return json.dumps([{"tagName": "v" + self.version, "isDraft": False, "isPrerelease": True}])
            return self.gh(*args, **kwargs)
        with patch.object(gh_publish, "gh", side_effect=remote), self.assertRaisesRegex(ValueError, "immutable"):
            gh_publish.publish(self.dist, gh_publish.SOURCE_REPO, True, source_revision="a" * 40)
        self.assertFalse(any(call[:2] == ("release", "upload") for call in self.calls))

    # Read-only preflight performs no remote mutation.
    def test_check_only_does_not_create_or_upload(self):
        with patch.object(gh_publish, "gh", side_effect=self.gh):
            result = gh_publish.publish(self.dist, gh_publish.SOURCE_REPO, False, source_revision="a" * 40, check_only=True)
        self.assertIn("Validated", result)
        self.assertFalse(any(call[:2] in (("release", "create"), ("release", "upload"), ("release", "edit")) for call in self.calls))

    # Discontinuing deltas must not prevent publishing ordinary full installers.
    def test_full_only_release_does_not_require_incremental_sidecars(self):
        for path in self.dist.glob("*.update.json"):
            path.unlink()
        self.remote = {"assets": [{"name": self.package.name, "digest": "sha256:" + file_sha256(self.package)}]}
        with patch.object(gh_publish, "gh", side_effect=self.gh):
            gh_publish.publish(self.dist, gh_publish.SOURCE_REPO, False, source_revision="a" * 40)
        uploads = [call for call in self.calls if call[:2] == ("release", "upload")]
        self.assertEqual(len(uploads), 1)
        self.assertIn("--draft=false", self.calls[-1])

    def stage_patch(self):
        base_hash = hashlib.sha256(b"previous installer").hexdigest()
        manifest_path = self.dist / (self.package.name + ".update.json")
        delta = self.dist / f"{self.package.name}.from-{base_hash}.patch.gz"
        delta.write_bytes(b"verified fixture delta")
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        manifest["patches"] = [{
            "baseVersion": "1.0.0", "baseSha256": base_hash, "baseSize": 18,
            "assetName": delta.name, "sha256": file_sha256(delta), "size": delta.stat().st_size,
        }]
        manifest_path.write_text(json.dumps(manifest), encoding="utf-8")
        return manifest_path, delta

    def test_incremental_uploads_one_release_containing_full_package_and_patch(self):
        manifest, delta = self.stage_patch()
        expected = {self.package.name, manifest.name, delta.name}
        self.remote = {"assets": [{"name": name, "digest": "sha256:" + file_sha256(self.dist / name)}
                                  for name in expected]}
        with patch.object(gh_publish, "gh", side_effect=self.gh):
            gh_publish.publish(self.dist, gh_publish.SOURCE_REPO, True, source_revision="a" * 40,
                               with_incremental=True)
        uploads = [call for call in self.calls if call[:2] == ("release", "upload")]
        self.assertEqual({Path(call[3]).name for call in uploads}, expected)
        self.assertTrue(all(call[call.index("--repo") + 1] == "wuluoy-creator/Anima-Bot" for call in uploads))
        self.assertEqual(sum(call[:2] == ("release", "create") for call in self.calls), 1)
        self.assertFalse(any("--draft=false" in call for call in self.calls))

    def test_incremental_assets_are_omitted_without_opt_in(self):
        self.stage_patch()
        with patch.object(gh_publish, "gh", side_effect=self.gh):
            gh_publish.publish(self.dist, gh_publish.SOURCE_REPO, True, source_revision="a" * 40)
        self.assertEqual([Path(call[3]).name for call in self.calls if call[:2] == ("release", "upload")],
                         [self.package.name])

    def test_opt_in_omits_empty_manifests(self):
        with patch.object(gh_publish, "gh", side_effect=self.gh):
            gh_publish.publish(self.dist, gh_publish.SOURCE_REPO, True, source_revision="a" * 40,
                               with_incremental=True)
        self.assertEqual([Path(call[3]).name for call in self.calls if call[:2] == ("release", "upload")],
                         [self.package.name])

    def test_incremental_requires_the_corresponding_full_installer(self):
        self.stage_patch()
        self.package.unlink()
        (self.dist / f"operit2-cli-windows-aarch64-{self.version}.zip").write_bytes(b"other installer")
        with patch.object(gh_publish, "gh") as remote, self.assertRaisesRegex(ValueError, "requires its full installer"):
            gh_publish.publish(self.dist, gh_publish.SOURCE_REPO, True, source_revision="a" * 40,
                               with_incremental=True)
        remote.assert_not_called()

    def test_corrupt_patch_is_rejected_before_creating_draft(self):
        _, delta = self.stage_patch()
        delta.write_bytes(b"corrupt")
        with patch.object(gh_publish, "gh") as remote, self.assertRaisesRegex(RuntimeError, "Patch is missing or corrupt"):
            gh_publish.publish(self.dist, gh_publish.SOURCE_REPO, True, source_revision="a" * 40,
                               with_incremental=True)
        remote.assert_not_called()

    def test_rejects_both_upstream_destinations_before_calling_gh(self):
        for repo in ("AAswordman/Operit2", "AAswordman/Operit2-nightly"):
            with self.subTest(repo=repo), patch.object(gh_publish, "gh") as remote:
                with self.assertRaisesRegex(ValueError, "Release destination must be wuluoy-creator/Anima-Bot"):
                    gh_publish.publish(self.dist, repo, True, source_revision="a" * 40)
                remote.assert_not_called()

    def test_tag_pointing_to_different_source_prevents_draft_creation(self):
        def remote(*args, **kwargs):
            if args[0] == "api" and "/git/matching-refs/" in args[1]:
                return json.dumps([{"ref": "refs/tags/v" + self.version,
                                    "object": {"type": "tag", "sha": "c" * 40}}])
            if args[0] == "api" and "/git/tags/" in args[1]:
                return json.dumps({"object": {"type": "commit", "sha": "b" * 40}})
            return self.gh(*args, **kwargs)
        with patch.object(gh_publish, "gh", side_effect=remote), self.assertRaisesRegex(ValueError, "does not point to source revision"):
            gh_publish.publish(self.dist, gh_publish.SOURCE_REPO, True, source_revision="a" * 40)
        self.assertFalse(any(call[:2] in (("release", "create"), ("release", "upload")) for call in self.calls))

    def test_collected_builds_use_one_fork_and_default_to_full_installers(self):
        import download_action_artifacts
        revision = "a" * 40
        for options in ({}, {"with_incremental": True}):
            with self.subTest(options=options), tempfile.TemporaryDirectory() as temporary:
                dist = Path(temporary)
                history = self.dist / "history"

                def collect(run_id, work, destination, *, source_revision):
                    self.assertEqual(source_revision, revision)
                    self.assertEqual(run_id, "123")
                    shutil.copyfile(self.package, destination / self.package.name)

                with patch.object(incremental.subprocess, "check_output", return_value=revision), \
                        patch.object(incremental, "download_bases", return_value=[]) as bases, \
                        patch.object(download_action_artifacts, "collect_run", side_effect=collect), \
                        patch.object(gh_publish, "publish", return_value="release") as publish:
                    self.assertEqual(incremental.publish_runs(["123"], dist, 3, True, history_root=history,
                                                              **options), "release")
                self.assertEqual(bases.call_count, int(bool(options)))
                publish.assert_called_once_with(dist, gh_publish.SOURCE_REPO, True,
                                                "Build runs:\n- https://github.com/wuluoy-creator/Anima-Bot/actions/runs/123",
                                                source_revision=revision, with_incremental=bool(options))
                self.assertTrue((history / self.version / self.package.name).is_file())
                self.assertFalse(list(dist.glob("*.update.json")))

    def test_actions_collector_pins_repository_and_source_revision(self):
        import download_action_artifacts as collector
        revision = "a" * 40
        work = self.dist / "work"
        run = {"headSha": "b" * 40, "status": "completed", "conclusion": "success"}
        with patch.object(collector, "gh", return_value=json.dumps(run)) as remote:
            with self.assertRaisesRegex(ValueError, "not a successful build"):
                collector.download_run("123", work, revision)
            remote.assert_called_once_with("run", "view", "123", "--repo", "wuluoy-creator/Anima-Bot",
                                           "--json", "headSha,status,conclusion")
        run["headSha"] = revision
        with patch.object(collector, "gh", side_effect=[json.dumps(run), ""]) as remote:
            self.assertEqual(collector.download_run("123", work, revision), work / "123")
            remote.assert_called_with("run", "download", "123", "--repo", "wuluoy-creator/Anima-Bot",
                                      "--dir", str((work / "123").resolve()),
                                      "--pattern", f"operit2-android-{revision}",
                                      "--pattern", f"operit2-android-module-{revision}",
                                      "--pattern", f"operit2-windows-app-{revision}",
                                      "--pattern", f"operit2-windows-cli-*-{revision}")

    def test_cli_defaults_to_full_installers_and_requires_source_revision(self):
        args = ["gh_publish.py", "--dist", str(self.dist)]
        with patch.object(sys, "argv", [*args, "--source-revision", "a" * 40]), \
                patch.object(gh_publish, "publish", return_value="release") as publish:
            gh_publish.main()
        publish.assert_called_once_with(self.dist, "wuluoy-creator/Anima-Bot", False, None,
                                       source_revision="a" * 40, check_only=False, with_incremental=False)

    # The version controls the GitHub prerelease flag for both existing update channels.
    def test_release_and_preview_use_the_source_repository_and_exact_commit(self):
        for version, prerelease in (("2.0.0", "false"), ("2.0.1-preview.1", "true")):
            with self.subTest(version=version), patch.object(release_artifacts, "release_version", return_value=version), patch.object(prepare, "release_version", return_value=version), patch.object(gh_publish, "release_version", return_value=version):
                dist = self.dist / version
                dist.mkdir()
                (dist / f"operit2-cli-windows-x86_64-{version}.zip").write_bytes(b"PK\x03\x04" + b"signed" * 1000)
                prepare.prepare(dist, [])
                self.calls.clear()
                self.remote = {"assets": [{"name": path.name, "digest": "sha256:" + file_sha256(path)}
                                          for path in dist.iterdir() if path.suffix == ".zip"]}
                with patch.object(gh_publish, "gh", side_effect=self.gh):
                    gh_publish.publish(dist, gh_publish.SOURCE_REPO, False, source_revision="a" * 40)
                create = next(call for call in self.calls if call[:2] == ("release", "create"))
                self.assertIn(f"--prerelease={prerelease}", create)
                self.assertEqual(create[create.index("--repo") + 1], gh_publish.SOURCE_REPO)
                self.assertEqual(create[create.index("--target") + 1], "a" * 40)

    # Preview churn cannot evict stable bases, and newer or draft versions are never used.
    def test_retains_both_channels_in_semver_order(self):
        versions = ("2.0.0-preview.9", "2.0.0-preview.10", "1.9.0", "1.8.0", "2.0.0", "2.1.0-preview.1")
        releases = [{"tagName": "v" + version, "isDraft": False, "isPrerelease": "-" in version} for version in versions]
        releases.append({"tagName": "v2.0.0-preview.11", "isDraft": True, "isPrerelease": True})
        requested = []
        payload = b"PK\x03\x04signed base"
        digest = "sha256:" + hashlib.sha256(payload).hexdigest()

        # Supplies only selected full packages and verifies the repository of every gh request.
        def remote(*args, **kwargs):
            if args[:2] == ("release", "list"):
                self.assertEqual(args[args.index("--repo") + 1], gh_publish.SOURCE_REPO)
                return json.dumps(releases)
            if args[0] == "api":
                version = args[1].rsplit("/v", 1)[1]
                requested.append(version)
                return json.dumps({"assets": [{"name": f"operit2-cli-windows-x86_64-{version}.zip", "digest": digest}]})
            self.assertEqual(args[:2], ("release", "download"))
            self.assertEqual(args[args.index("--repo") + 1], gh_publish.SOURCE_REPO)
            (Path(args[args.index("--dir") + 1]) / args[args.index("--pattern") + 1]).write_bytes(payload)
            return ""

        for target in ("2.0.0-preview.11", "2.0.0"):
            requested.clear()
            with self.subTest(target=target), patch.object(incremental, "gh", side_effect=remote), patch.object(incremental, "release_version", return_value=target), patch.object(release_artifacts, "release_version", return_value=target):
                bases = incremental.download_bases(self.dist / "bases" / target, 1)
            self.assertEqual(requested, ["2.0.0-preview.10", "1.9.0"])
            self.assertEqual([path.name for path in bases], ["v2.0.0-preview.10", "v1.9.0"])

    # Empty history is a valid first release for either channel and requires no download.
    def test_first_release_and_preview_have_no_bases(self):
        for version in ("2.0.0", "2.0.0-preview.1"):
            with self.subTest(version=version), patch.object(incremental, "gh", return_value="[]") as mocked, patch.object(incremental, "release_version", return_value=version):
                self.assertEqual(incremental.download_bases(self.dist / "bases", 3), [])
                self.assertEqual(mocked.call_count, 1)


if __name__ == "__main__":
    unittest.main()
