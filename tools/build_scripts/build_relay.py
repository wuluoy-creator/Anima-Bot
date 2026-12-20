#!/usr/bin/env python3
"""Build and package the standalone relay with the shared release version."""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys
import time
import tomllib

from cargo_build import cargo_build_environment
from common import DIST_DIR, REPO_ROOT, compress_zip, host_arch, host_platform
from release_artifacts import file_sha256, release_asset_name, release_version


def main() -> int:
    """Build one native relay target and stage a credential-free deployment archive."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--target', help='Explicit Rust target triple for this host')
    parser.add_argument('--target-dir', type=Path,
                        default=REPO_ROOT / 'tools/release/work/relay-target')
    args = parser.parse_args()
    platform, arch = host_platform(), host_arch()
    if platform != 'windows' or arch != 'x86_64':
        raise ValueError('Relay packaging requires a Windows x86_64 host')
    target = args.target or 'x86_64-pc-windows-msvc'
    if target != 'x86_64-pc-windows-msvc':
        raise ValueError(f'Unsupported relay release target: {target}')
    version = release_version()
    relay_root = REPO_ROOT / 'tools/apps/external/relay'
    target_dir = args.target_dir.resolve()
    command = ['cargo', 'build', '--release', '--locked', '--manifest-path',
               str(relay_root / 'Cargo.toml'), '--target', target, '--target-dir', str(target_dir)]
    env = cargo_build_environment(command, cwd=REPO_ROOT)
    print('+ ' + ' '.join(command), flush=True)
    subprocess.run(command, cwd=REPO_ROOT, env=env, check=True)
    binary_name = 'animabot-relay.exe'
    binary = target_dir / target / 'release' / binary_name
    package = REPO_ROOT / 'tools/release/work' / f'relay-{platform}-{arch}-{version}'
    package.mkdir(parents=True, exist_ok=False)
    shutil.copy2(binary, package / binary_name)
    shutil.copy2(REPO_ROOT / 'LICENSE', package / 'LICENSE')
    shutil.copy2(relay_root / 'README.md', package / 'README.md')
    shutil.copy2(relay_root / 'start.ps1', package / 'start.ps1')
    quickstart = '.\\start.ps1 -Binary .\\animabot-relay.exe'
    (package / 'START-HERE.txt').write_text(
        f'Anima-Bot standalone relay {version}\nTarget: {target}\nProtocol: v3\n\n'
        f'Extract this archive, then run from the extracted directory:\n{quickstart}\n\n'
        'Allow inbound TCP and UDP port 37197. The launcher/installer generates a private\n'
        'server access token on first use. Configure both devices with the same relay\n'
        'address, server access token and discovery group token. See README.md.\n'
        'Keep the PowerShell terminal open while using the relay.\n',
        encoding='utf-8')
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=REPO_ROOT, text=True).strip()
    with (relay_root / 'Cargo.toml').open('rb') as source:
        crate_version = tomllib.load(source)['package']['version']
    manifest = {'version': version, 'crateVersion': crate_version, 'protocolVersion': 3,
                'target': target, 'sourceRevision': revision,
                'builtAt': time.strftime('%Y-%m-%dT%H:%M:%S%z'),
                'binary': {'name': binary_name, 'size': binary.stat().st_size,
                           'sha256': file_sha256(binary)}}
    (package / 'build-manifest.json').write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8')
    archive = DIST_DIR / release_asset_name('relay', platform, arch, 'zip')
    if archive.exists():
        raise FileExistsError(f'Relay release package already exists: {archive}')
    compress_zip(package, archive)
    manifest['archive'] = {'name': archive.name, 'size': archive.stat().st_size,
                           'sha256': file_sha256(archive)}
    (package.parent / f'{package.name}-manifest.json').write_text(
        json.dumps(manifest, indent=2) + '\n', encoding='utf-8')
    print(archive, flush=True)
    return 0


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f'error: {error}', file=sys.stderr)
        raise SystemExit(1)
