#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path


SCRIPT_DIR = Path(__file__).resolve().parent
DIST_DIR = SCRIPT_DIR / "dist"
WORK_DIR = SCRIPT_DIR / "work" / "github-actions"
sys.path.insert(0, str(SCRIPT_DIR.parent / "build_scripts"))
from gh_publish import ROOT, SOURCE_REPO, gh
from release_artifacts import file_sha256, release_asset_names


# Parses command-line options for collecting GitHub Actions artifacts.
def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Download GitHub Actions release artifacts into tools/release/dist.")
    parser.add_argument("--run-id", action="append", required=True, help="GitHub Actions run id to download")
    parser.add_argument("--dist-dir", type=Path, default=DIST_DIR)
    parser.add_argument("--work-dir", type=Path, default=WORK_DIR)
    return parser.parse_args()


def require_successful_run(run_id: str, source_revision: str) -> None:
    if not run_id.isascii() or not run_id.isdecimal():
        raise ValueError("Build run ID must be numeric")
    status = json.loads(gh("run", "view", run_id, "--repo", SOURCE_REPO,
                           "--json", "headSha,status,conclusion"))
    if (status["headSha"] != source_revision or status["status"] != "completed"
            or status["conclusion"] != "success"):
        raise ValueError(f"Build {run_id} is not a successful build of {source_revision} in {SOURCE_REPO}")


# Returns every release asset file found under one downloaded run directory.
def release_assets(download_dir: Path) -> list[Path]:
    expected = release_asset_names()
    return sorted(
        path
        for path in download_dir.rglob("*")
        if path.is_file() and path.name in expected
    )


# Downloads one run's artifacts into the work directory.
def download_run(run_id: str, work_dir: Path, source_revision: str) -> Path:
    require_successful_run(run_id, source_revision)
    download_dir = work_dir / run_id
    if download_dir.exists():
        shutil.rmtree(download_dir)
    download_dir.mkdir(parents=True)
    gh("run", "download", run_id, "--repo", SOURCE_REPO, "--dir", str(download_dir.resolve()),
       "--pattern", f"animabot-app-android-{source_revision}",
       "--pattern", f"animabot-module-android-{source_revision}",
       "--pattern", f"animabot-app-windows-{source_revision}",
       "--pattern", f"animabot-cli-windows-*-{source_revision}")
    return download_dir


# Copies release assets from one downloaded run into the dist directory.
def collect_run(run_id: str, work_dir: Path, dist_dir: Path, *, source_revision: str) -> list[Path]:
    download_dir = download_run(run_id, work_dir, source_revision)
    assets = release_assets(download_dir)
    if not assets:
        raise RuntimeError(f"No release asset files were found in GitHub Actions run {run_id}")
    dist_dir.mkdir(parents=True, exist_ok=True)
    copied = []
    for asset in assets:
        destination = dist_dir / asset.name
        if destination.exists():
            if file_sha256(destination) != file_sha256(asset):
                raise ValueError(f"Collected builds disagree on {asset.name}; use a clean staging directory")
        else:
            shutil.copy2(asset, destination)
        copied.append(destination)
    return copied


# Downloads each selected run and prints the files copied into dist.
def main() -> int:
    args = parse_args()
    if args.dist_dir.exists() and any(args.dist_dir.iterdir()):
        raise ValueError("Use an empty dist directory for a new collected release")
    revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    copied = []
    for run_id in args.run_id:
        copied.extend(collect_run(run_id, args.work_dir, args.dist_dir, source_revision=revision))
    print("Collected release assets:")
    for asset in sorted(copied):
        print(f" - {asset}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as error:
        print(f"error: {error}", file=sys.stderr)
        raise SystemExit(1)
