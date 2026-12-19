"""Publish immutable releases using the authenticated GitHub CLI."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/build_scripts"))
from release_artifacts import file_sha256, release_version, validate_release_assets

SOURCE_REPO = "wuluoy-creator/Anima-Bot"
UPSTREAM_REPO = "AAswordman/Operit2"


# Runs gh with its current authenticated session and retains structured output.
def gh(*args: str, payload: dict | None = None) -> str:
    command = ["gh", *args]
    if payload is not None:
        command.extend(["--input", "-"])
    result = subprocess.run(command, input=json.dumps(payload) if payload is not None else None,
                            text=True, encoding="utf-8", capture_output=True, check=False, cwd=ROOT,
                            env={**os.environ, "GH_HOST": "github.com"})
    if result.returncode:
        raise RuntimeError(result.stderr.strip())
    return result.stdout.strip()


def staged_assets(dist: Path, with_incremental: bool = False) -> list[Path]:
    assets = sorted(path for path in dist.iterdir() if path.is_file())
    installers = [path for path in assets if not path.name.endswith((".update.json", ".patch.gz"))]
    if not installers:
        raise ValueError("No staged full installers")
    if not with_incremental:
        validate_release_assets(installers)
        return installers

    validate_release_assets(assets)
    full_names = {path.name for path in installers}
    selected = []
    for path in assets:
        if path.name.endswith(".update.json"):
            if path.name.removesuffix(".update.json") not in full_names:
                raise ValueError(f"Incremental metadata requires its full installer: {path.name}")
            if not json.loads(path.read_text(encoding="utf-8"))["patches"]:
                continue
        selected.append(path)
    return selected


# GitHub ignores --target if the release tag already exists.
def require_tag_revision(repo: str, tag: str, revision: str) -> None:
    refs = json.loads(gh("api", f"repos/{repo}/git/matching-refs/tags/{tag}"))
    for ref in refs:
        if ref["ref"] != f"refs/tags/{tag}":
            continue
        target = ref["object"]
        if target["type"] == "tag":
            target = json.loads(gh("api", f"repos/{repo}/git/tags/{target['sha']}"))["object"]
        if target["type"] != "commit" or target["sha"] != revision:
            raise ValueError(f"Existing tag {tag} does not point to source revision {revision}")


def publish(dist: Path, repo: str, draft: bool, notes: str | None = None, *,
            source_revision: str, check_only: bool = False, with_incremental: bool = False) -> str:
    if repo != SOURCE_REPO:
        raise ValueError(f"Release destination must be {SOURCE_REPO}")
    if len(source_revision) != 40 or any(char not in "0123456789abcdef" for char in source_revision):
        raise ValueError("Source revision must be a full Git commit SHA")
    revision = source_revision
    version = release_version()
    assets = staged_assets(dist, with_incremental)
    if gh("api", f"repos/{repo}", "--jq", ".permissions.push") != "true":
        raise ValueError(f"The current gh account cannot publish to {repo}")
    releases = json.loads(gh("release", "list", "--repo", repo, "--limit", "1000", "--json", "tagName,isDraft,isPrerelease"))
    tag = "v" + version
    existing = next((release for release in releases if release["tagName"] == tag), None)
    prerelease = "-" in version
    if existing is not None and (not existing["isDraft"] or existing["isPrerelease"] != prerelease):
        raise ValueError("A published release is immutable; use a new release version")
    require_tag_revision(repo, tag, revision)
    source = f"https://github.com/{repo}"
    body = (
        f"Anima-Bot {version}\n\n"
        f"[Corresponding source]({source}/tree/{revision}) (commit `{revision}`) and "
        f"[build instructions]({source}/blob/{revision}/BUILDING.md).\n\n"
        f"Based on [Operit2](https://github.com/{UPSTREAM_REPO}). "
        f"[GNU AGPL v3.0 license]({source}/blob/{revision}/LICENSE).\n\n"
        + (notes or "Download the full installer for your platform and architecture.")
    )
    if check_only:
        return f"Validated {len(assets)} assets for {repo} {tag} from {revision}"
    with tempfile.TemporaryDirectory(prefix="animabot-release-") as temporary:
        notes_path = Path(temporary) / "notes.md"
        notes_path.write_text(body, encoding="utf-8")
        if existing is None:
            gh("release", "create", tag, "--repo", repo, "--title", f"Anima-Bot {version}",
               "--notes-file", str(notes_path), "--draft", f"--prerelease={str(prerelease).lower()}",
               "--target", revision)
        else:
            gh("release", "edit", tag, "--repo", repo, "--title", f"Anima-Bot {version}",
               "--notes-file", str(notes_path), "--target", revision)
        for asset in assets:
            gh("release", "upload", tag, str(asset), "--repo", repo, "--clobber")
        remote = json.loads(gh("release", "view", tag, "--repo", repo, "--json", "assets"))
        published = {asset["name"]: asset for asset in remote["assets"]}
        if set(published) != {asset.name for asset in assets}:
            raise ValueError("Draft contains unexpected or missing assets; inspect the draft before retrying")
        for asset in assets:
            if published[asset.name].get("digest") != "sha256:" + file_sha256(asset):
                raise ValueError(f"GitHub asset digest mismatch: {asset.name}")
        if not draft:
            require_tag_revision(repo, tag, revision)
            gh("release", "edit", tag, "--repo", repo, "--draft=false", "--target", revision)
    return f"https://github.com/{repo}/releases/tag/{tag}"


# Provides a CLI entry point that also works in GitHub Actions with GH_TOKEN.
def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", choices=(SOURCE_REPO,), default=SOURCE_REPO)
    parser.add_argument("--dist", type=Path, default=ROOT / "tools/release/dist")
    parser.add_argument("--draft", action="store_true")
    parser.add_argument("--with-incremental", action="store_true",
                        help="Include verified patches alongside their full installers")
    parser.add_argument("--check-only", action="store_true")
    parser.add_argument("--notes-file", type=Path)
    parser.add_argument("--source-revision", required=True, help="Full commit SHA used to build the assets")
    args = parser.parse_args()
    notes = args.notes_file.read_text(encoding="utf-8") if args.notes_file else None
    print(publish(args.dist, args.repo, args.draft, notes, source_revision=args.source_revision,
                  check_only=args.check_only, with_incremental=args.with_incremental))


if __name__ == "__main__":
    main()
